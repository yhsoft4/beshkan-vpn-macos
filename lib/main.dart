import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, MethodCall, MethodChannel;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:url_launcher/url_launcher.dart';

import 'config/app_config.dart';
import 'models/app_notice.dart';
import 'models/client_session.dart';
import 'screens/bypass_apps_screen.dart';
import 'screens/purchase_plans_screen.dart';
import 'screens/settings_screen.dart';
import 'services/api_service.dart';
import 'services/app_settings.dart';
import 'services/bypass_apps_store.dart';
import 'services/device_helper.dart';
import 'services/ip_service.dart';
import 'services/notice_store.dart';
import 'services/server_cache_store.dart';
import 'services/session_store.dart';
import 'services/vpn_service.dart';
import 'widgets/dashboard_widgets.dart';

const Color brandGold = Color(0xFFFFB20D);
const Color ink = Color(0xFF211710);
const Color page = Color(0xFF101116);
const Color panel = Color(0xFF1A1C22);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BeshkanApp());
}

class BeshkanApp extends StatelessWidget {
  const BeshkanApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      locale: const Locale('fa', 'IR'),
      supportedLocales: const [Locale('fa', 'IR'), Locale('en', 'US')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: page,
        colorScheme: ColorScheme.fromSeed(
          seedColor: brandGold,
          brightness: Brightness.dark,
          primary: brandGold,
          surface: panel,
        ),
        appBarTheme: const AppBarTheme(backgroundColor: page, foregroundColor: Colors.white),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF202127),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Colors.white12)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: brandGold, width: 1.5)),
          labelStyle: const TextStyle(color: Colors.white70),
        ),
      ),
      home: const Directionality(textDirection: TextDirection.rtl, child: BeshkanHome()),
    );
  }
}

enum LinkState { disconnected, connecting, connected }

class BeshkanHome extends StatefulWidget {
  const BeshkanHome({super.key});

  @override
  State<BeshkanHome> createState() => _BeshkanHomeState();
}

class _BeshkanHomeState extends State<BeshkanHome> with WidgetsBindingObserver {
  final _api = ApiService();
  final _store = SessionStore();
  final _serverCache = ServerCacheStore();
  bool _bootRefreshing = false;
  final _bypassAppsStore = BypassAppsStore();
  final _noticeStore = NoticeStore();
  final _settingsStore = SettingsStore();
  AppSettings _settings = AppSettings.defaults;
  ExitIp? _exitIp;
  bool _ipLoading = false;
  bool _ipFailed = false;
  int _ipTicket = 0;
  final List<double> _downHistory = [];
  final List<double> _upHistory = [];
  late final VpnService _vpn;
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  ClientSession? _session;
  List<VpnServer> _servers = [];
  VpnServer? _selected;
  LinkState _state = LinkState.disconnected;
  bool _busy = false;
  bool _booting = true;
  bool _showPassword = false;
  String? _message;
  Timer? _connectTimeout;
  Timer? _usageReportTimer;

  // "HH:MM:SS", tracked by the native core itself (see VpnService.onDuration)
  // rather than by a local Timer, so it survives the app being closed and
  // reopened while the VPN kept running in the background.
  String _durationText = '00:00:00';

  // Cumulative bytes for the current session, from the core's own traffic
  // counter, and how much of that has already been reported to the server.
  int _currentUpload = 0;
  int _currentDownload = 0;
  // Live speed shown on the dashboard, derived from successive traffic ticks.
  DateTime? _lastTrafficAt;
  int _lastTrafficUpload = 0;
  int _lastTrafficDownload = 0;
  double _upSpeed = 0;
  double _downSpeed = 0;
  int _lastReportedUpload = 0;
  int _lastReportedDownload = 0;
  // Whether the server currently believes this device is online.
  bool _reportedOnline = false;

  // Real measured ping per server id (ms). Absent = never tested yet,
  // null = a test is currently in progress. Falls back to the server's
  // static stored value (server.pingMs) until a real measurement lands.
  final Map<int, int?> _livePings = {};

  // Servers that did not answer the last health check are hidden from the
  // list (and from smart connect) until they answer again.
  final Set<int> _unreachable = {};
  Future<void>? _healthFuture;
  Timer? _healthTimer;
  bool _allDownNotified = false;

  // The native status stream can deliver a "connected" tick that was already
  // queued at the moment we called disconnect() -- stale by the time it
  // arrives, but indistinguishable from a real one without this guard. Set
  // right before any explicit disconnect, cleared once we truly settle to
  // disconnected or start a fresh connection attempt of our own.
  bool _ignoreNextConnectedEvent = false;

  // "Best server" connect: true while it is measuring/trying servers, and set
  // when the user taps the power button mid-way so we stop instead of fighting.
  bool _smartRunning = false;
  bool _smartCancelled = false;

  // Bridges the native Quick Settings tile (BeshkanQuickTileService, via
  // MainActivity) to Dart. The tile has no Flutter engine of its own, so it
  // just launches the app with a flag; this side decides what to do with it.
  static const _quickTileChannel = MethodChannel('com.beshkan.beshkan_vpn_client/quicktile');

  // Update prompts / admin broadcast messages: checked at launch and each
  // time the app returns to the foreground (throttled), since a VPN app
  // often stays alive in the background for days.
  bool _noticeDialogOpen = false;
  DateTime? _lastNoticeCheck;
  String? _dismissedUpdateVersion;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _quickTileChannel.setMethodCallHandler(_handleQuickTileCall);
    _vpn = VpnService(onStateChanged: _handleCoreState, onTraffic: _handleTraffic, onDuration: _handleDuration);
    _healthTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      final current = _session;
      if (current != null && _servers.isEmpty && !_booting) unawaited(_bootRefresh(current));
      if (_session != null && _state == LinkState.disconnected && !_smartRunning && !_booting) {
        unawaited(_healthCheck());
      }
    });
    _bootstrap();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_booting) {
      // The day counter is worked out from the expiry date when drawn: redraw after a day has passed in the background.
      if (mounted) setState(() {});
      unawaited(_validateSession());
      unawaited(_checkAppNotices());
    }
  }

  /// Called from native (MainActivity.onNewIntent) when the tile brings an
  /// already-running app to the foreground -- the cold-start case is handled
  /// separately in _bootstrap via consumeAutoConnectFlag.
  Future<void> _handleQuickTileCall(MethodCall call) async {
    if (call.method == 'autoConnect') {
      await _handleAutoConnectRequest();
    }
  }

  /// Connects to the currently selected (default: first) server if the user
  /// is already logged in and not already connected/connecting. No-ops
  /// silently otherwise -- e.g. the login screen just opens normally.
  Future<void> _handleAutoConnectRequest() async {
    if (!mounted || _session == null) return;
    if (_selected == null && _visibleServers.isNotEmpty) {
      setState(() => _selected = _visibleServers.first);
    }
    if (_selected == null || _state != LinkState.disconnected) return;
    await _toggleVpn();
  }

  /// Shows where the VPN server exits to the internet. Lookups are skipped when
  /// the result for this connection is already on screen, so the card does not
  /// flicker; [force] (the refresh button) always asks again.
  Future<void> _loadExitIp({bool force = false}) async {
    final ticket = ++_ipTicket;
    final server = _selected;
    if (_state != LinkState.connected || !_settings.showIp || server == null) {
      if (mounted && (_exitIp != null || _ipLoading || _ipFailed)) {
        setState(() {
          _exitIp = null;
          _ipLoading = false;
          _ipFailed = false;
        });
      }
      return;
    }
    if (!force && _exitIp != null) return;
    if (_exitIp == null) setState(() => _ipLoading = true);
    // Ask through the tunnel first: that is the address websites really see (an Iran-tunnel or CDN server exits
    // somewhere other than the address the app dials). Only if that fails, show the server's entrance, marked as such.
    final proxyPort = _vpn.localHttpPort;
    ExitIp? info = proxyPort == null ? null : await IpService().lookupExit(proxyPort: proxyPort);
    if (info == null) {
      final address = _vpn.serverAddress(server);
      if (address != null && mounted && ticket == _ipTicket) info = await IpService().lookupAddress(address);
    }
    if (!mounted || ticket != _ipTicket) return;
    setState(() {
      _ipLoading = false;
      _exitIp = info ?? _exitIp;
      _ipFailed = info == null && _exitIp == null;
    });
  }

  Future<void> _applySettings(AppSettings next) async {
    final showIpChanged = next.showIp != _settings.showIp;
    if (mounted) setState(() => _settings = next);
    _vpn.settings = next;
    await _settingsStore.save(next);
    if (showIpChanged) unawaited(_loadExitIp());
  }

  /// Disconnects and connects again so new routing/DNS settings take effect.
  Future<void> _reconnectNow() async {
    if (_state != LinkState.connected) return;
    await _toggleVpn();
    await Future.delayed(const Duration(milliseconds: 900));
    if (mounted && _state == LinkState.disconnected) await _toggleVpn();
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(
          settings: _settings,
          connected: _state == LinkState.connected,
          onChanged: _applySettings,
          onReconnect: _reconnectNow,
          onSecurity: _showSecurityInfo,
          onLogs: _showConnectionLogs,
          onBypassApps: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BypassAppsScreen())),
        ),
      ),
    );
  }

  void _handleDuration(String duration) {
    if (!mounted) return;
    setState(() => _durationText = duration);
  }

  void _handleTraffic(int uploadBytes, int downloadBytes) {
    _currentUpload = uploadBytes;
    _currentDownload = downloadBytes;
    final now = DateTime.now();
    final previous = _lastTrafficAt;
    if (previous == null) {
      _lastTrafficAt = now;
      _lastTrafficUpload = uploadBytes;
      _lastTrafficDownload = downloadBytes;
      return;
    }
    final seconds = now.difference(previous).inMilliseconds / 1000.0;
    if (seconds < 0.5) return;
    _upSpeed = math.max(0.0, (uploadBytes - _lastTrafficUpload) / seconds);
    _downSpeed = math.max(0.0, (downloadBytes - _lastTrafficDownload) / seconds);
    _lastTrafficAt = now;
    _lastTrafficUpload = uploadBytes;
    _lastTrafficDownload = downloadBytes;
    _downHistory.add(_downSpeed);
    _upHistory.add(_upSpeed);
    if (_downHistory.length > 40) _downHistory.removeAt(0);
    if (_upHistory.length > 40) _upHistory.removeAt(0);
    if (mounted && _state == LinkState.connected) setState(() {});
  }

  void _handleCoreState(String rawState) {
    if (!mounted) return;
    final value = rawState.toLowerCase();
    if (value.contains('connected') && !value.contains('disconnected')) {
      if (_ignoreNextConnectedEvent) return;
      _cancelConnectTimeout();
      _setStateValue(LinkState.connected);
      return;
    }
    if (value.contains('disconnect') || value.contains('stop') || value.contains('idle')) {
      _ignoreNextConnectedEvent = false;
      _cancelConnectTimeout();
      _setStateValue(LinkState.disconnected);
    }
  }

  void _armConnectTimeout() {
    _connectTimeout?.cancel();
    _connectTimeout = Timer(const Duration(seconds: 15), () {
      if (!mounted || _state != LinkState.connecting) return;
      _ignoreNextConnectedEvent = true;
      _vpn.disconnect().catchError((_) {});
      _setStateValue(LinkState.disconnected);
      _setMessage('اتصال به این سرور در زمان مناسب برقرار نشد. سرور دیگری را امتحان کنید یا با پشتیبانی تماس بگیرید.');
    });
  }

  void _cancelConnectTimeout() {
    _connectTimeout?.cancel();
    _connectTimeout = null;
  }

  void _setStateValue(LinkState value) {
    if (!mounted) return;
    // The core repeats its status every second; only a real change should refresh the IP card.
    final changed = _state != value;
    setState(() => _state = value);
    unawaited(_pushTileConnectionState(value == LinkState.connected));
    if (value == LinkState.connected) {
      if (changed) {
        Future.delayed(const Duration(milliseconds: 600), () {
          if (mounted && _state == LinkState.connected) unawaited(_loadExitIp(force: true));
        });
      }
      _usageReportTimer ??= Timer.periodic(const Duration(seconds: 60), (_) => _reportUsage());
      unawaited(_reportUsage());
    } else {
      _durationText = '00:00:00';
      _upSpeed = 0;
      _downSpeed = 0;
      _lastTrafficAt = null;
      _downHistory.clear();
      _upHistory.clear();
      _ipTicket++;
      _exitIp = null;
      _ipLoading = false;
      _ipFailed = false;
      _usageReportTimer?.cancel();
      _usageReportTimer = null;
      unawaited(_reportUsage());
      Future.delayed(const Duration(milliseconds: 2500), () {
        if (mounted && _session != null && _state == LinkState.disconnected && !_smartRunning) {
          unawaited(_healthCheck());
        }
      });
    }
  }

  Future<void> _pushTileConnectionState(bool connected) async {
    try {
      await _quickTileChannel.invokeMethod('updateConnectionState', {'connected': connected, 'server': _selected?.name ?? ''});
    } catch (_) {
      // Method channel unavailable (e.g. not actually on Android) -- ignore.
    }
  }

  Future<void> _bootstrap() async {
    // Everything the first screen needs is on the phone: read it with short caps (a slow keystore must not hold the
    // splash) and open straight onto the dashboard from the cached server list. The network work (fresh server list,
    // VPN core, notices) happens afterwards in the background.
    ClientSession? saved;
    try {
      _settings = await _settingsStore.read().timeout(const Duration(seconds: 3), onTimeout: () => AppSettings.defaults);
      _vpn.settings = _settings;
    } catch (_) {}
    try {
      saved = await _store.read().timeout(const Duration(seconds: 3));
    } catch (_) {}
    if (saved != null && saved.token.isNotEmpty) {
      var cached = <VpnServer>[];
      try {
        cached = await _serverCache.read().timeout(const Duration(seconds: 2));
      } catch (_) {}
      if (mounted) {
        setState(() {
          _session = saved;
          _servers = cached;
          _selected = cached.isEmpty ? null : cached.first;
          _booting = false;
        });
      }
    } else if (mounted) {
      setState(() => _booting = false);
    }
    unawaited(_vpn.initialize().timeout(const Duration(seconds: 15)).catchError((_) {}));
    if (saved != null && saved.token.isNotEmpty) unawaited(_bootRefresh(saved));
    unawaited(_checkAppNotices(force: true));
    // Cold-start case: the app was launched fresh by the Quick Settings
    // tile. A warm start (app already running) arrives separately via
    // _handleQuickTileCall from MainActivity.onNewIntent.
    try {
      final launchedFromTile = await _quickTileChannel.invokeMethod<bool>('consumeAutoConnectFlag') ?? false;
      if (launchedFromTile) {
        await _handleAutoConnectRequest();
      } else if (_settings.autoConnect && _session != null && _state == LinkState.disconnected) {
        await Future.delayed(const Duration(milliseconds: 800));
        if (mounted && _state == LinkState.disconnected) await _handleAutoConnectRequest();
      }
    } catch (_) {
      // Method channel unavailable (e.g. not actually on Android) -- ignore.
    }
  }

  /// Fetches the fresh server list once the dashboard is already on screen. Only a rejected login signs the user out;
  /// a slow or failed request keeps the cached list (and is retried by the periodic health timer while the list is empty).
  Future<void> _bootRefresh(ClientSession session) async {
    if (_bootRefreshing) return;
    _bootRefreshing = true;
    try {
      final list = await _api.getServers(session.token).timeout(const Duration(seconds: 12));
      if (!mounted || _session == null) return;
      setState(() {
        _servers = list;
        if (_selected == null || !list.any((server) => server.id == _selected!.id)) {
          _selected = list.isEmpty ? null : list.first;
        }
      });
      unawaited(_serverCache.save(list));
      _unreachable.clear();
      unawaited(_healthCheck());
    } on ApiException catch (error) {
      if (error.statusCode == 401 || error.statusCode == 403) {
        await _logout(showMessage: error.statusCode == 401 ? null : error.message);
      } else if (_servers.isEmpty) {
        _setMessage(error.message);
      }
    } catch (_) {
      if (_servers.isEmpty) _setMessage('اتصال به سرور بشکن برقرار نشد؛ دوباره تلاش می‌شود.');
    } finally {
      _bootRefreshing = false;
    }
  }

  Future<void> _checkAppNotices({bool force = false}) async {
    if (!mounted || _noticeDialogOpen) return;
    final last = _lastNoticeCheck;
    if (!force && last != null && DateTime.now().difference(last) < const Duration(minutes: 10)) return;
    _lastNoticeCheck = DateTime.now();

    final AppNotice notice;
    try {
      notice = await _api.getAppNotice();
    } catch (_) {
      return; // Offline or server unreachable: nothing to show.
    }
    if (!mounted) return;

    final update = notice.update;
    if (update.isAvailableFor(AppConfig.appVersion) && (update.force || _dismissedUpdateVersion != update.latestVersion)) {
      _noticeDialogOpen = true;
      try {
        await _showUpdateDialog(update);
      } finally {
        _noticeDialogOpen = false;
      }
      if (!update.force) _dismissedUpdateVersion = update.latestVersion;
      if (!mounted) return;
    }

    final message = notice.message;
    if (message == null || message.text.isEmpty) return;
    final dismissedId = await _noticeStore.readDismissedMessageId();
    if (!mounted || message.id == dismissedId) return;
    _noticeDialogOpen = true;
    try {
      await _showMessageDialog(message);
    } finally {
      _noticeDialogOpen = false;
    }
    await _noticeStore.saveDismissedMessageId(message.id);
  }

  Future<void> _openExternalUrl(String url) async {
    try {
      final uri = Uri.tryParse(url);
      if (uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    _setMessage('باز کردن لینک ممکن نشد: $url');
  }

  ShapeBorder get _dialogShape =>
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: const BorderSide(color: Colors.white12));

  Future<void> _showUpdateDialog(UpdateInfo update) {
    return showDialog<void>(
      context: context,
      barrierDismissible: !update.force,
      builder: (dialogContext) => PopScope(
        canPop: !update.force,
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: panel,
            shape: _dialogShape,
            icon: const Icon(Icons.system_update_alt_rounded, color: brandGold, size: 38),
            title: Text(
              update.force ? 'بروزرسانی ضروری' : 'نسخهٔ جدید بشکن آماده است',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'نسخهٔ شما: ${AppConfig.appVersion}  •  نسخهٔ جدید: ${update.latestVersion}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                  if (update.notes.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(update.notes, style: const TextStyle(color: Colors.white70, height: 1.8)),
                  ],
                  if (update.force) ...[
                    const SizedBox(height: 14),
                    const Text(
                      'برای ادامهٔ استفاده لازم است اپ را بروزرسانی کنید.',
                      style: TextStyle(color: brandGold, fontWeight: FontWeight.w600, height: 1.7),
                    ),
                  ],
                ],
              ),
            ),
            actionsAlignment: MainAxisAlignment.center,
            actions: [
              if (!update.force)
                TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('بعداً')),
              FilledButton.icon(
                onPressed: () {
                  unawaited(_openExternalUrl(update.downloadUrl));
                  if (!update.force) Navigator.of(dialogContext).pop();
                },
                icon: const Icon(Icons.download_rounded),
                label: const Text('دانلود و نصب'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showMessageDialog(AppMessage message) {
    final uri = Uri.tryParse(message.url);
    final hasLink = uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: panel,
          shape: _dialogShape,
          icon: const Icon(Icons.campaign_rounded, color: brandGold, size: 38),
          title: Text(
            message.title.isEmpty ? 'پیام بشکن' : message.title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
          ),
          content: SingleChildScrollView(
            child: SelectableText(message.text, style: const TextStyle(color: Colors.white70, height: 1.9)),
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('متوجه شدم')),
            if (hasLink)
              FilledButton(
                onPressed: () {
                  unawaited(_openExternalUrl(message.url));
                  Navigator.of(dialogContext).pop();
                },
                child: Text(message.buttonLabel.isEmpty ? 'مشاهده' : message.buttonLabel),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final deviceId = await DeviceHelper.id();
      final deviceModel = await DeviceHelper.model();
      final session = await _api.login(
        username: _username.text.trim(),
        password: _password.text,
        deviceId: deviceId,
        deviceModel: deviceModel,
      );
      await _store.save(session);
      final list = await _api.getServers(session.token);
      unawaited(_serverCache.save(list));
      if (!mounted) return;
      setState(() {
        _session = session;
        _servers = list;
        _selected = list.isEmpty ? null : list.first;
        _password.clear();
      });
      _unreachable.clear();
      unawaited(_healthCheck());
      if (list.isEmpty) {
        _setMessage('ورود موفق بود، اما سروری به حساب شما اختصاص داده نشده است. با پشتیبانی تماس بگیرید.');
      }
    } on ApiException catch (error) {
      _setMessage(error.message);
    } catch (error) {
      _setMessage('ارتباط با سرویس برقرار نشد. اتصال اینترنت خود را بررسی کنید و چند لحظه بعد دوباره تلاش کنید.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refreshServers() async {
    final session = _session;
    if (session == null) return;
    setState(() => _busy = true);
    try {
      final list = await _api.getServers(session.token);
      unawaited(_serverCache.save(list));
      if (!mounted) return;
      setState(() {
        _servers = list;
        if (_selected == null || !list.any((server) => server.id == _selected!.id)) {
          _selected = list.isEmpty ? null : list.first;
        }
      });
      _unreachable.clear();
      unawaited(_healthCheck());
    } on ApiException catch (error) {
      if (error.statusCode == 401) await _logout(showMessage: 'نشست شما پایان یافته؛ دوباره وارد شوید.');
      else _setMessage(error.message);
    } catch (_) {
      _setMessage('به‌روزرسانی فهرست سرورها ناموفق بود.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Apps excluded from the tunnel: the admin's server-side list plus
  /// whatever the user picked themselves on this device.
  Future<List<String>> _effectiveBypassApps() async {
    final serverList = _session?.bypassApps ?? const [];
    final localSet = await _bypassAppsStore.read();
    return {...serverList, ...localSet}.toList();
  }

  int? _pingFor(VpnServer server) => _livePings.containsKey(server.id) ? _livePings[server.id] : server.pingMs;

  /// [onUpdate], if given, fires after every state change in addition to the
  /// normal setState -- used so an open bottom sheet (a separate route that
  /// does not automatically rebuild when this State does) can refresh itself.
  Future<void> _testPing(VpnServer server, {VoidCallback? onUpdate}) async {
    if (!mounted) return;
    setState(() => _livePings[server.id] = null);
    onUpdate?.call();
    try {
      // A server that never answers must not keep the list on "testing" forever: cap each test and record the failure
      // (-1 = no answer; null stays reserved for "test in progress").
      final ms = await _vpn.ping(server).timeout(const Duration(seconds: 10), onTimeout: () => -1);
      if (!mounted) return;
      setState(() => _livePings[server.id] = ms > 0 ? ms : -1);
    } catch (_) {
      if (!mounted) return;
      setState(() => _livePings[server.id] = -1);
    }
    onUpdate?.call();
  }

  Future<void> _testAllPings({VoidCallback? onUpdate}) async {
    await Future.wait(_servers.map((server) => _testPing(server, onUpdate: onUpdate)));
  }

  /// Servers to offer. Silent ones (found by the health check) are left out, and so are backup routes (the paid CDN)
  /// as soon as any regular server has answered a ping -- judged from the live ping results every time the list is
  /// drawn, so a ping test made from the server picker hides them too, not just the periodic health check.
  List<VpnServer> get _visibleServers {
    final regularAlive = _servers.any((server) => server.isRegular && _answered(server));
    return _servers.where((server) => !_unreachable.contains(server.id) && !(server.isBackup && regularAlive)).toList();
  }

  bool _answered(VpnServer server) {
    final ping = _livePings[server.id];
    return ping != null && ping > 0;
  }

  /// Pings every server (one retry for failures), hides the silent ones and
  /// shows them again as soon as they answer. Skipped while a tunnel is up or
  /// being set up: pings would go through it and the list must not change
  /// under a live connection.
  Future<void> _healthCheck() {
    final running = _healthFuture;
    if (running != null) return running;
    final future = _runHealthCheck().whenComplete(() => _healthFuture = null);
    _healthFuture = future;
    return future;
  }

  Future<void> _runHealthCheck({int attempt = 0}) async {
    if (!mounted || _session == null || _servers.isEmpty) return;
    if (_state != LinkState.disconnected) return;
    final snapshot = _servers;
    await Future.wait(snapshot.map((server) => _testPing(server)));
    final failed = snapshot.where((server) => !_answered(server)).toList();
    if (failed.isNotEmpty && failed.length < snapshot.length) {
      await Future.delayed(const Duration(seconds: 1));
      if (!mounted) return;
      await Future.wait(failed.map((server) => _testPing(server)));
    }
    if (!mounted || _state != LinkState.disconnected) return;
    // The list was replaced (fresh download) while pinging. _healthCheck() calls made meanwhile were folded into
    // this run, so redo it for the new list instead of leaving every server visible until the next timer tick.
    if (!identical(snapshot, _servers)) {
      if (attempt < 2) await _runHealthCheck(attempt: attempt + 1);
      return;
    }

    final alive = snapshot.where(_answered).toList();
    setState(() {
      _unreachable.clear();
      // If nothing answered, the phone is probably offline: do not empty the list.
      if (alive.isNotEmpty) {
        _unreachable.addAll(snapshot.where((server) => !alive.contains(server)).map((server) => server.id));
        // Backup routes (the paid CDN) are only offered while no REGULAR server answers: a VIP / VIP+ server that answers
        // does not count, because ordinary users do not get those and the backup is for them.
        if (alive.any((server) => server.isRegular)) {
          _unreachable.addAll(alive.where((server) => server.isBackup).map((server) => server.id));
        }
      }
      final selected = _selected;
      if (selected == null || _unreachable.contains(selected.id)) {
        final pool = _visibleServers;
        pool.sort((a, b) => (_livePings[a.id] ?? 1 << 30).compareTo(_livePings[b.id] ?? 1 << 30));
        if (pool.isNotEmpty) _selected = pool.first;
      }
    });
    if (alive.isEmpty) {
      if (!_allDownNotified) {
        _allDownNotified = true;
        _setMessage('هیچ سروری به پینگ جواب نمی‌دهد؛ احتمالاً اینترنت شما مشکل دارد. همهٔ سرورها نمایش داده می‌شوند.');
      }
    } else {
      _allDownNotified = false;
    }
  }

  /// Sends the bytes used since the last report (not the running total) so
  /// the server can add them to the account's usage. Best-effort: a failed
  /// report is silently dropped rather than disrupting the VPN connection.
  Future<void> _reportUsage() async {
    final session = _session;
    if (session == null) return;
    final deltaUpload = _currentUpload - _lastReportedUpload;
    final deltaDownload = _currentDownload - _lastReportedDownload;
    final connected = _state == LinkState.connected;
    final hasTraffic = deltaUpload > 0 || deltaDownload > 0;
    // While connected, report even with zero traffic (presence heartbeat);
    // after a disconnect, send exactly one final "offline" report.
    if (!hasTraffic && !connected && !_reportedOnline) return;
    try {
      final result = await _api.reportUsage(
        session.token,
        uploadBytes: deltaUpload > 0 ? deltaUpload : 0,
        downloadBytes: deltaDownload > 0 ? deltaDownload : 0,
        connected: connected,
      );
      _reportedOnline = connected;
      _lastReportedUpload = _currentUpload;
      _lastReportedDownload = _currentDownload;
      if (!mounted) return;
      setState(() {
        _session = ClientSession(
          token: session.token,
          user: {
            ...session.user,
            if (result['trafficUsedGb'] != null) 'trafficUsedGb': result['trafficUsedGb'],
            if (result['remainingGb'] != null) 'remainingTrafficGb': result['remainingGb'],
            if (result['expireDate'] != null) 'expireDate': result['expireDate'],
            if (result['daysRemaining'] != null) 'daysRemaining': result['daysRemaining'],
          },
          system: session.system,
        );
      });
      unawaited(_store.save(_session!));
      if (result['limitExceeded'] == true && _state == LinkState.connected) {
        _ignoreNextConnectedEvent = true;
        await _vpn.disconnect();
        _setStateValue(LinkState.disconnected);
        _setMessage('حجم اشتراک شما تمام شده است. برای ادامه، اشتراک خود را تمدید کنید.');
      }
    } on ApiException catch (error) {
      // 401 = this phone was released from the account (device reset in the panel / app, or the account moved to
      // another phone) or the login expired: sign out right away, which also drops the tunnel.
      if (error.statusCode == 401) await _logout(showMessage: error.message);
    } catch (_) {
      // Network hiccup; the next periodic tick (or the final report on disconnect) will retry.
      // Not worth surfacing to the user.
    }
  }

  DateTime? _lastSessionCheck;

  /// Asks the server whether this login is still valid for this phone (a released device or a disabled account gets
  /// signed out). Cheap and silent: a network failure is ignored, only a clear 401/403 from the server signs out.
  Future<void> _validateSession({bool force = false}) async {
    final session = _session;
    if (session == null) return;
    final last = _lastSessionCheck;
    if (!force && last != null && DateTime.now().difference(last) < const Duration(minutes: 2)) return;
    _lastSessionCheck = DateTime.now();
    try {
      await _api.getServers(session.token).timeout(const Duration(seconds: 10));
    } on ApiException catch (error) {
      if (error.statusCode == 401 || error.statusCode == 403) await _logout(showMessage: error.message);
    } catch (_) {}
  }

  Future<void> _toggleVpn() async {
    if (_state == LinkState.connected || _state == LinkState.connecting) {
      if (_smartRunning) _smartCancelled = true;
      _cancelConnectTimeout();
      _ignoreNextConnectedEvent = true;
      try {
        await _vpn.disconnect();
        _setStateValue(LinkState.disconnected);
      } catch (_) {
        _setMessage('قطع اتصال انجام نشد. دوباره تلاش کنید.');
      }
      return;
    }

    final server = _selected;
    if (server == null) {
      _setMessage('ابتدا یک سرور از فهرست انتخاب کنید.');
      return;
    }
    // In the background, so connecting is not slowed down: a phone released from the account is signed out at once.
    unawaited(_validateSession(force: true));
    _ignoreNextConnectedEvent = false;
    setState(() {
      _state = LinkState.connecting;
      _message = null;
    });
    _currentUpload = 0;
    _currentDownload = 0;
    _lastReportedUpload = 0;
    _lastReportedDownload = 0;
    _armConnectTimeout();
    try {
      await _vpn.connect(server, bypassApps: await _effectiveBypassApps());
    } catch (_) {
      _cancelConnectTimeout();
      _setStateValue(LinkState.disconnected);
      _setMessage('اتصال برقرار نشد. اتصال اینترنت خود را بررسی کنید یا سرور دیگری را امتحان کنید.');
    }
  }

  /// Measures every server, then tries the fastest ones in order (at most
  /// three) until one connects.
  Future<void> _smartConnect() async {
    if (_smartRunning || _session == null || _visibleServers.isEmpty) return;
    if (_state == LinkState.connecting) return;
    unawaited(_validateSession(force: true));
    setState(() => _smartRunning = true);
    _smartCancelled = false;
    try {
      if (_state == LinkState.connected) {
        _cancelConnectTimeout();
        _ignoreNextConnectedEvent = true;
        await _vpn.disconnect();
        _setStateValue(LinkState.disconnected);
        await Future.delayed(const Duration(milliseconds: 600));
      }
      if (!mounted) return;
      _setMessage('در حال یافتن سریع‌ترین سرور…');
      await _healthCheck().timeout(const Duration(seconds: 15), onTimeout: () {});
      if (!mounted || _smartCancelled) return;

      final ranked = _visibleServers.asMap().entries.toList();
      ranked.sort((a, b) {
        final pingA = _pingFor(a.value);
        final pingB = _pingFor(b.value);
        final knownA = pingA != null && pingA > 0;
        final knownB = pingB != null && pingB > 0;
        if (knownA && knownB) {
          final byPing = pingA!.compareTo(pingB!);
          return byPing != 0 ? byPing : a.key.compareTo(b.key);
        }
        if (knownA) return -1;
        if (knownB) return 1;
        return a.key.compareTo(b.key);
      });
      final candidates = ranked.take(3).map((entry) => entry.value).toList();

      for (var i = 0; i < candidates.length; i++) {
        final server = candidates[i];
        setState(() => _selected = server);
        await _toggleVpn();
        final deadline = DateTime.now().add(const Duration(seconds: 25));
        while (mounted && _state == LinkState.connecting && DateTime.now().isBefore(deadline)) {
          await Future.delayed(const Duration(milliseconds: 300));
        }
        if (!mounted || _smartCancelled) return;
        if (_state == LinkState.connected) {
          setState(() => _message = null);
          return;
        }
        final hasNext = i < candidates.length - 1;
        _setMessage(hasNext
            ? 'اتصال به «${server.name}» انجام نشد؛ سرور بعدی امتحان می‌شود…'
            : 'به هیچ‌کدام از سریع‌ترین سرورها وصل نشد. اینترنت خود را بررسی کنید یا یک سرور را دستی انتخاب کنید.');
        // Give Android's VpnService time to finish tearing the failed attempt down.
        if (hasNext) await Future.delayed(const Duration(milliseconds: 900));
      }
    } finally {
      if (mounted) {
        setState(() => _smartRunning = false);
      } else {
        _smartRunning = false;
      }
    }
  }

  /// Gift/top-up code: adds days and/or GB to the current account.
  Future<void> _redeemCode() async {
    final session = _session;
    if (session == null) return;
    final controller = TextEditingController();
    String? errorText;
    var submitting = false;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          Future<void> submit() async {
            final code = controller.text.trim();
            if (code.isEmpty) {
              setDialogState(() => errorText = 'کد را وارد کنید.');
              return;
            }
            setDialogState(() {
              submitting = true;
              errorText = null;
            });
            try {
              final data = await _api.redeemCode(session.token, code);
              if (dialogContext.mounted) Navigator.of(dialogContext).pop(data);
            } on ApiException catch (error) {
              if (error.statusCode == 401) {
                if (dialogContext.mounted) Navigator.of(dialogContext).pop(<String, dynamic>{'sessionExpired': true});
                return;
              }
              if (dialogContext.mounted) {
                setDialogState(() {
                  submitting = false;
                  errorText = error.message;
                });
              }
            } catch (_) {
              if (dialogContext.mounted) {
                setDialogState(() {
                  submitting = false;
                  errorText = 'ارتباط با سرویس برقرار نشد. اتصال اینترنت خود را بررسی کنید.';
                });
              }
            }
          }

          return AlertDialog(
            title: const Text('ثبت کد هدیه / شارژ'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'حجم و روزِ کد به اشتراک فعلی شما اضافه می‌شود؛ اگر اشتراکتان تمام شده باشد دوباره فعال می‌شود.',
                  style: TextStyle(fontSize: 12.5, height: 1.6),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  autofocus: true,
                  enabled: !submitting,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.center,
                  textCapitalization: TextCapitalization.characters,
                  onSubmitted: (_) => submit(),
                  decoration: InputDecoration(hintText: 'BSH-XXXX-XXXX', errorText: errorText),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: submitting ? null : () => Navigator.of(dialogContext).pop(), child: const Text('انصراف')),
              FilledButton(onPressed: submitting ? null : submit, child: Text(submitting ? 'در حال ثبت...' : 'ثبت کد')),
            ],
          );
        },
      ),
    );
    if (!mounted || result == null) return;
    if (result['sessionExpired'] == true) {
      await _logout(showMessage: 'نشست شما پایان یافته؛ دوباره وارد شوید.');
      return;
    }
    final fresh = result['user'];
    setState(() {
      _session = ClientSession(
        token: session.token,
        user: {...session.user, if (fresh is Map) ...Map<String, dynamic>.from(fresh)},
        system: session.system,
      );
    });
    unawaited(_store.save(_session!));
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('کد ثبت شد 🎉'),
        content: Text((result['message'] ?? 'کد با موفقیت ثبت شد.').toString()),
        actions: [FilledButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('باشه'))],
      ),
    );
  }

  Future<void> _chooseServer() async {
    if (_servers.isEmpty) {
      await _refreshServers();
      return;
    }
    var triggeredRefresh = false;
    var sheetOpen = true;
    final result = await showModalBottomSheet<VpnServer>(
      context: context,
      backgroundColor: panel,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          if (!triggeredRefresh) {
            triggeredRefresh = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              unawaited(_testAllPings(onUpdate: () {
                if (sheetOpen) setSheetState(() {});
              }));
            });
          }
          return SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              children: [
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text('انتخاب سرور', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                ),
                ..._visibleServers.map((server) {
                  final ping = _pingFor(server);
                  return ListTile(
                    leading: Text(server.flag, style: const TextStyle(fontSize: 28)),
                    title: Text('${server.name}${server.badge.isEmpty ? "" : " ${server.badge}"}', maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${server.protocol} • ${server.city} • ${ping == null ? "در حال تست پینگ..." : ping <= 0 ? "بدون پاسخ" : "$ping ms"}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (server.isVipPlus)
                          const Padding(padding: EdgeInsets.only(left: 4), child: Text('VIP+', style: TextStyle(color: brandGold, fontSize: 11, fontWeight: FontWeight.w900)))
                        else if (server.isVip)
                          const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.star, color: brandGold, size: 18)),
                        IconButton(
                          tooltip: 'تست دوبارهٔ پینگ',
                          icon: const Icon(Icons.refresh, size: 18),
                          onPressed: () => _testPing(server, onUpdate: () {
                            if (sheetOpen) setSheetState(() {});
                          }),
                        ),
                      ],
                    ),
                    onTap: () => Navigator.of(sheetContext).pop(server),
                  );
                }),
              ],
            ),
          );
        },
      ),
    );
    sheetOpen = false;
    if (result == null || !mounted) return;
    final wasConnected = _state == LinkState.connected;
    if (wasConnected) {
      _ignoreNextConnectedEvent = true;
      await _vpn.disconnect();
      _setStateValue(LinkState.disconnected);
      // Android's VpnService needs a moment to actually tear down the old
      // TUN interface. Calling establish() for the new session before that
      // finishes can report a misleading "connected" (the status-bar VPN key
      // icon is purely an OS-level signal tied to any active VpnService) while
      // the real tunnel inside it is stale -- hence needing a second switch
      // to actually work. This gives the teardown time to genuinely finish.
      await Future.delayed(const Duration(milliseconds: 600));
      if (!mounted) return;
    }
    setState(() => _selected = result);
    if (wasConnected) {
      _ignoreNextConnectedEvent = false;
      setState(() => _state = LinkState.connecting);
      _currentUpload = 0;
      _currentDownload = 0;
      _lastReportedUpload = 0;
      _lastReportedDownload = 0;
      _armConnectTimeout();
      try {
        await _vpn.connect(result, bypassApps: await _effectiveBypassApps());
      } catch (_) {
        _cancelConnectTimeout();
        _setStateValue(LinkState.disconnected);
        _setMessage('اتصال به سرور انتخاب‌شده انجام نشد. دوباره تلاش کنید.');
      }
    }
  }

  Future<void> _resetDevice() async {
    final session = _session;
    if (session == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('ریست قفل دستگاه'),
        content: const Text('پس از ریست، دستگاه فعلی از قفل حساب آزاد می‌شود و ورود مجدد لازم است.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('ریست دستگاه')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      final message = await _api.resetDevice(session.token);
      await _logout(showMessage: message);
    } on ApiException catch (error) {
      _setMessage(error.message);
    } catch (_) {
      _setMessage('ارتباط با سرویس برقرار نشد. اتصال اینترنت خود را بررسی کنید.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showSecurityInfo() async {
    const points = [
      'بشکن هیچ‌کدام از دسترسی‌های دوربین، میکروفون، مخاطبین یا پیامک‌ها را از گوشی شما درخواست نمی‌کند.',
      'اتصال VPN فقط از طریق مجوز رسمی و استاندارد خودِ اندروید (Android VpnService) انجام می‌شود؛ همان مجوزی که سیستم‌عامل مستقیماً از شما می‌پرسد و برای همهٔ اپ‌های VPN یکسان است.',
      'ترافیک عبوری از تونل با پروتکل VLESS و رمزنگاری پیشرفته منتقل می‌شود؛ در سرورهایی که TLS روی آن‌ها فعال باشد، یک لایهٔ رمزنگاری اضافه هم اعمال می‌شود.',
      'شناسهٔ دستگاه فقط برای جلوگیری از استفادهٔ هم‌زمان یک حساب روی چند گوشی به‌کار می‌رود، نه ردیابی یا جمع‌آوری اطلاعات شخصی.',
      'ارتباط اپ با سرور مدیریت بشکن همیشه رمزنگاری‌شده و از طریق HTTPS انجام می‌شود.',
      'هستهٔ اتصال (Xray-core) یک پروژهٔ شناخته‌شده و متن‌باز بین‌المللی است، نه کدی اختصاصی و غیرقابل‌بازبینی.',
    ];
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: const [
            Icon(Icons.verified_user, color: brandGold),
            SizedBox(width: 8),
            Expanded(child: Text('چرا بشکن امن است؟')),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: points
                  .map((point) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.check_circle, size: 18, color: Colors.greenAccent),
                            const SizedBox(width: 8),
                            Expanded(child: Text(point, style: const TextStyle(fontSize: 13, height: 1.6))),
                          ],
                        ),
                      ))
                  .toList(),
            ),
          ),
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('متوجه شدم')),
        ],
      ),
    );
  }

  Future<void> _showConnectionLogs() async {
    final logs = await _vpn.fetchLogs();
    if (!mounted) return;
    // Thousands of lines in one text widget freeze the app (and the clipboard rejects huge payloads),
    // so show the latest lines in a lazy list and copy a bounded tail.
    const shownLines = 300;
    const copiedLines = 800;
    final shown = logs.length > shownLines ? logs.sublist(logs.length - shownLines) : logs;
    final copyText = (logs.length > copiedLines ? logs.sublist(logs.length - copiedLines) : logs).join('\n');
    var copied = false;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('گزارش فنی اتصال'),
          content: SizedBox(
            width: double.maxFinite,
            height: 380,
            child: logs.isEmpty
                ? const Center(child: Text('گزارشی برای نمایش وجود ندارد.'))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('آخرین ${shown.length} خط از ${logs.length}', style: const TextStyle(fontSize: 11, color: Colors.white54)),
                      const SizedBox(height: 6),
                      Expanded(
                        child: ListView.builder(
                          itemCount: shown.length,
                          itemBuilder: (_, i) => Text(shown[i], textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 10.5, fontFamily: 'monospace', height: 1.35)),
                        ),
                      ),
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: logs.isEmpty
                  ? null
                  : () async {
                      await Clipboard.setData(ClipboardData(text: copyText));
                      setDialogState(() => copied = true);
                    },
              child: Text(copied ? 'کپی شد ✓' : 'کپی (آخرین ${logs.length > copiedLines ? copiedLines : logs.length} خط)'),
            ),
            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('بستن')),
          ],
        ),
      ),
    );
  }

  Future<void> _logout({String? showMessage}) async {
    _cancelConnectTimeout();
    _ignoreNextConnectedEvent = true;
    try {
      await _vpn.disconnect();
    } catch (_) {}
    await _store.clear();
    await _serverCache.clear();
    if (!mounted) return;
    _setStateValue(LinkState.disconnected);
    setState(() {
      _session = null;
      _servers = [];
      _unreachable.clear();
      _selected = null;
      _state = LinkState.disconnected;
      _message = showMessage;
    });
  }

  void _setMessage(String message) {
    if (!mounted) return;
    setState(() => _message = message);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _connectTimeout?.cancel();
    _usageReportTimer?.cancel();
    _healthTimer?.cancel();
    _username.dispose();
    _password.dispose();
    _api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_booting) {
      return const Scaffold(body: Center(child: CircularProgressIndicator(color: brandGold)));
    }
    return _session == null ? _buildLogin() : _buildDashboard();
  }

  Widget _buildLogin() {
    return Scaffold(
      body: AppBackdrop(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 430),
                child: Column(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(30),
                        boxShadow: [BoxShadow(color: brandGold.withAlpha(80), blurRadius: 46, spreadRadius: 2)],
                      ),
                      child: _brandMark(size: 104),
                    ),
                    const SizedBox(height: 20),
                    ShaderMask(
                      shaderCallback: (rect) => const LinearGradient(colors: [brandGold, goldSoft]).createShader(rect),
                      child: const Text('بشکن وی‌پی‌ان', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: Colors.white)),
                    ),
                    const SizedBox(height: 6),
                    const Text('اتصال امن به سرورهای شما', style: TextStyle(color: Colors.white70)),
                    const SizedBox(height: 26),
                    _messageBox(),
                    GlassCard(
                      padding: const EdgeInsets.all(20),
                      radius: 26,
                      child: Form(
                        key: _formKey,
                        child: Column(
                          children: [
                            TextFormField(
                              controller: _username,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.username],
                              decoration: const InputDecoration(labelText: 'نام کاربری', prefixIcon: Icon(Icons.person_outline)),
                              validator: (value) => value == null || value.trim().isEmpty ? 'نام کاربری را وارد کنید' : null,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _password,
                              obscureText: !_showPassword,
                              textInputAction: TextInputAction.done,
                              autofillHints: const [AutofillHints.password],
                              onFieldSubmitted: (_) => _login(),
                              decoration: InputDecoration(
                                labelText: 'رمز عبور',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  onPressed: () => setState(() => _showPassword = !_showPassword),
                                  icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility),
                                ),
                              ),
                              validator: (value) => value == null || value.isEmpty ? 'رمز عبور را وارد کنید' : null,
                            ),
                            const SizedBox(height: 20),
                            SizedBox(
                              width: double.infinity,
                              height: 52,
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: brandGold,
                                  foregroundColor: ink,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                  textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                                ),
                                onPressed: _busy ? null : _login,
                                icon: _busy
                                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: ink))
                                    : const Icon(Icons.login),
                                label: Text(_busy ? 'در حال بررسی...' : 'ورود به بشکن'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PurchasePlansScreen())),
                        style: _goldOutline,
                        icon: const Icon(Icons.shopping_bag_outlined, size: 18),
                        label: const Text('هنوز حساب ندارید؟ مشاهدهٔ پلن‌ها و خرید اشتراک', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text('ارتباط امن با سرویس بشکن', textAlign: TextAlign.center, style: TextStyle(color: Colors.white38, fontSize: 11)),
                    const SizedBox(height: 6),
                    TextButton.icon(
                      onPressed: _showSecurityInfo,
                      icon: const Icon(Icons.verified_user_outlined, size: 16, color: brandGold),
                      label: const Text('چرا بشکن امن است؟', style: TextStyle(color: brandGold, fontSize: 12)),
                    ),
                    _versionLabel(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  ButtonStyle get _goldOutline => OutlinedButton.styleFrom(
        foregroundColor: brandGold,
        backgroundColor: brandGold.withAlpha(14),
        side: BorderSide(color: brandGold.withAlpha(140), width: 1.2),
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      );

  double _asDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse('${value ?? ''}') ?? 0;
  }

  int get _signalLevel {
    final selected = _selected;
    final ping = selected == null ? null : _pingFor(selected);
    if (ping == null || ping <= 0) return 0;
    if (ping < 80) return 4;
    if (ping < 150) return 3;
    if (ping < 300) return 2;
    return 1;
  }

  Widget _statusPill() {
    final connected = _state == LinkState.connected;
    final connecting = _state == LinkState.connecting;
    final color = connected ? Colors.greenAccent : (connecting ? brandGold : Colors.white60);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(24),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withAlpha(90)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 7, color: color),
          const SizedBox(width: 6),
          Text(
            connected ? 'محافظت فعال' : (connecting ? 'در حال اتصال' : 'محافظت غیرفعال'),
            style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  Widget _headerCard(Map<String, dynamic> user) {
    final connected = _state == LinkState.connected;
    final support = _supportUrl();
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: brandGold.withAlpha(90)),
            ),
            child: _brandMark(size: 46),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('بشکن وی‌پی‌ان', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                    const SizedBox(width: 7),
                    Icon(Icons.circle, size: 8, color: connected ? Colors.greenAccent : Colors.white30),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  (user['fullName'] ?? user['username'] ?? 'کاربر بشکن').toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
              ],
            ),
          ),
          if (support != null)
            IconButton(
              tooltip: 'پشتیبانی در تلگرام',
              onPressed: () => _openExternalUrl(support),
              icon: const Icon(Icons.support_agent_rounded, color: brandGold),
            ),
          IconButton(
            tooltip: 'تنظیمات',
            onPressed: _openSettings,
            icon: const Icon(Icons.tune_rounded, color: brandGold),
          ),
          PopupMenuButton<String>(
            tooltip: 'منو',
            color: const Color(0xFF1E2027),
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (value) {
              switch (value) {
                case 'security':
                  _showSecurityInfo();
                case 'logs':
                  _showConnectionLogs();
                case 'refresh':
                  if (!_busy) _refreshServers();
                case 'logout':
                  _logout();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'security', child: Text('چرا بشکن امن است؟')),
              PopupMenuItem(value: 'logs', child: Text('گزارش فنی اتصال')),
              PopupMenuItem(value: 'refresh', child: Text('به‌روزرسانی سرورها')),
              PopupMenuItem(value: 'logout', child: Text('خروج از حساب')),
            ],
          ),
        ],
      ),
    );
  }

  String? _supportUrl() {
    final raw = (_session?.system['supportTelegram'] ?? '').toString().trim();
    if (raw.isEmpty) return null;
    if (raw.startsWith('@')) return 'https://t.me/${raw.substring(1)}';
    if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
    if (raw.toLowerCase().startsWith('t.me/')) return 'https://$raw';
    return 'https://t.me/$raw';
  }

  Widget _announcementBanner() {
    final text = (_session?.system['announcement'] ?? '').toString().trim();
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(colors: [brandGold.withAlpha(42), brandGold.withAlpha(12)]),
          border: Border.all(color: brandGold.withAlpha(80)),
        ),
        child: Row(
          children: [
            const Icon(Icons.campaign_outlined, size: 18, color: brandGold),
            const SizedBox(width: 9),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 12.5, height: 1.7, color: Color(0xFFFFE7AD)))),
          ],
        ),
      ),
    );
  }

  Widget _connectCard() {
    final selected = _selected;
    final ping = selected == null ? null : _pingFor(selected);
    final connected = _state == LinkState.connected;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      radius: 26,
      child: Column(
        children: [
          _statusPill(),
          const SizedBox(height: 2),
          PowerButton(connected: connected, connecting: _state == LinkState.connecting, onTap: _toggleVpn, size: 188),
          Text(
            _statusText,
            style: TextStyle(color: connected ? Colors.greenAccent : Colors.white70, fontWeight: FontWeight.w800, fontSize: 15),
          ),
          const SizedBox(height: 3),
          Text(
            selected == null ? 'سروری انتخاب نشده' : '${selected.name}${selected.badge.isEmpty ? "" : " ${selected.badge}"}${ping != null && ping > 0 ? " • \u202A${toFaDigits('$ping')} ms\u202C" : ""}',
            style: const TextStyle(color: Colors.white60, fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: (_state == LinkState.connecting || _smartRunning || _visibleServers.isEmpty) ? null : _smartConnect,
              style: _goldOutline,
              icon: const Icon(Icons.bolt, size: 18),
              label: const Text('اتصال هوشمند (سریع‌ترین سرور)', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _exitIpCard() {
    if (!_settings.showIp) return const SizedBox.shrink();
    final info = _exitIp;
    final connected = _state == LinkState.connected;
    final String title;
    final String subtitle;
    if (info != null) {
      title = info.ip;
      subtitle = info.approximate ? 'ورودی سرور (مقصد واقعی در دسترس نیست) • ${info.summary}' : info.summary;
    } else if (_ipLoading) {
      title = 'در حال بررسی آی‌پی…';
      subtitle = '';
    } else if (connected && _ipFailed) {
      title = 'آی‌پی دریافت نشد';
      subtitle = 'اتصال برقرار است؛ فقط سرویس آی‌پی‌یاب جواب نداد';
    } else {
      title = 'آی‌پی خروجی';
      subtitle = 'بعد از اتصال اینجا نمایش داده می‌شود';
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        radius: 18,
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              decoration: BoxDecoration(
                color: info != null ? brandGold.withAlpha(36) : Colors.white.withAlpha(22),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                info != null && info.countryCode.isNotEmpty ? info.countryCode : 'IP',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: info != null ? brandGold : Colors.white70),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Directionality(
                    textDirection: info != null ? TextDirection.ltr : TextDirection.rtl,
                    child: Text(
                      title,
                      style: TextStyle(fontSize: info != null ? 14 : 12.5, fontWeight: FontWeight.w800, color: info != null ? Colors.white : Colors.white70),
                    ),
                  ),
                  if (subtitle.isNotEmpty) Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white38, fontSize: 11)),
                ],
              ),
            ),
            if (info != null)
              IconButton(
                tooltip: 'کپی آی‌پی',
                visualDensity: VisualDensity.compact,
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: info.ip));
                  if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('آی‌پی کپی شد.'), duration: Duration(seconds: 2)));
                },
                icon: const Icon(Icons.copy_rounded, size: 18),
              ),
            if (connected && !_ipLoading)
              IconButton(
                tooltip: 'بررسی دوبارهٔ آی‌پی',
                visualDensity: VisualDensity.compact,
                onPressed: () => _loadExitIp(force: true),
                icon: const Icon(Icons.refresh_rounded, size: 18),
              ),
          ],
        ),
      ),
    );
  }

  Widget _infoGrid(Map<String, dynamic> user) {
    final selected = _selected;
    final ping = selected == null ? null : _pingFor(selected);
    final connected = _state == LinkState.connected;
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: MiniStat(label: 'مدت اتصال', value: connected ? _durationText : '—')),
            const SizedBox(width: 8),
            Expanded(child: MiniStat(label: 'پینگ', value: ping != null && ping > 0 ? '$ping ms' : '—', labelTrailing: SignalBars(level: _signalLevel))),
            const SizedBox(width: 8),
            Expanded(child: MiniStat(label: '↓ دانلود', value: connected ? '${formatBytes(_downSpeed)}/s' : '—')),
            const SizedBox(width: 8),
            Expanded(child: MiniStat(label: '↑ آپلود', value: connected ? '${formatBytes(_upSpeed)}/s' : '—')),
          ],
        ),
        const SizedBox(height: 8),
        SpeedGraph(upload: _upHistory, download: _downHistory),
      ],
    );
  }

  Widget _actionChips() {
    return Row(
      children: [
        Expanded(child: QuickAction(icon: Icons.shopping_bag_outlined, label: 'خرید / تمدید', onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PurchasePlansScreen())))),
        const SizedBox(width: 8),
        Expanded(child: QuickAction(icon: Icons.card_giftcard, label: 'کد هدیه', onTap: _redeemCode)),
        const SizedBox(width: 8),
        Expanded(child: QuickAction(icon: Icons.apps_outlined, label: 'اپ‌های مستثنی', onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BypassAppsScreen())))),
        const SizedBox(width: 8),
        Expanded(child: QuickAction(icon: Icons.phonelink_erase, label: 'دستگاه جدید', onTap: _busy ? null : _resetDevice)),
      ],
    );
  }

  Widget _subscriptionCard(Map<String, dynamic> user) {
    final days = subscriptionDaysLeft(user);
    final remaining = _asDouble(user['remainingTrafficGb']);
    final limit = _asDouble(user['trafficLimitGb']);
    final trafficFraction = limit > 0 ? (remaining / limit).clamp(0.0, 1.0).toDouble() : 1.0;
    final expire = DateTime.tryParse('${user['expireDate'] ?? ''}');
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          DaysRing(days: days, progress: days / math.max(30, days)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('اشتراک شما', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                const SizedBox(height: 3),
                Text(
                  '${user['planTitle'] ?? 'اشتراک بشکن'} • ${toFaDigits('$days')} روز باقی‌مانده',
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
                if (expire != null) ...[
                  const SizedBox(height: 2),
                  Text('انقضا: ${jalaliDate(expire.toLocal())}', style: const TextStyle(color: Colors.white38, fontSize: 11)),
                ],
                const SizedBox(height: 9),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: trafficFraction,
                    minHeight: 5,
                    backgroundColor: Colors.white.withAlpha(24),
                    color: trafficFraction < 0.15 ? Colors.redAccent : brandGold,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(toFaDigits('${(remaining * 10).round() / 10}'), style: const TextStyle(color: brandGold, fontWeight: FontWeight.w900, fontSize: 22)),
              const Text('GB باقی‌مانده', style: TextStyle(fontSize: 10, color: Colors.white54)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDashboard() {
    final user = _session!.user;
    final selected = _selected;
    return Scaffold(
      body: AppBackdrop(
        child: SafeArea(
          child: RefreshIndicator(
            color: brandGold,
            onRefresh: _refreshServers,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                _headerCard(user),
                _announcementBanner(),
                const SizedBox(height: 12),
                _messageBox(),
                _connectCard(),
                const SizedBox(height: 12),
                GlassCard(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
                  child: ListTile(
                    dense: true,
                    leading: Text(selected?.flag ?? '🌐', style: const TextStyle(fontSize: 26)),
                    title: Text(selected?.name ?? 'سرور انتخاب نشده', maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(selected == null
                        ? 'فهرست سرورها را تازه کنید'
                        : '${selected.protocol} • ${selected.city} • ${_pingFor(selected) == null ? "در حال تست..." : (_pingFor(selected) ?? 0) <= 0 ? "بدون پاسخ" : "${_pingFor(selected)} ms"}'),
                    trailing: const Icon(Icons.expand_more),
                    onTap: _chooseServer,
                  ),
                ),
                if (_servers.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Text('برای این حساب هنوز سروری اختصاص داده نشده است. ابتدا از پنل مدیریت، یک اینباند 3x-ui اضافه کنید.', textAlign: TextAlign.center, style: TextStyle(color: Colors.orange.shade200)),
                  ),
                _exitIpCard(),
                const SizedBox(height: 12),
                _infoGrid(user),
                const SizedBox(height: 12),
                _subscriptionCard(user),
                const SizedBox(height: 12),
                _actionChips(),
                const SizedBox(height: 8),
                _versionLabel(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _versionLabel() => const Padding(
        padding: EdgeInsets.only(top: 10, bottom: 2),
        child: Center(
          child: Text(
            'v${AppConfig.appVersion}',
            textDirection: TextDirection.ltr,
            style: TextStyle(color: Colors.white24, fontSize: 9.5, letterSpacing: 0.4),
          ),
        ),
      );

  Widget _messageBox() {
    final text = _message;
    if (text == null || text.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(color: const Color(0xFF3A2522), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.redAccent.withOpacity(0.35))),
      child: Row(children: [const Icon(Icons.info_outline, color: Colors.orangeAccent), const SizedBox(width: 9), Expanded(child: Text(text, style: const TextStyle(fontSize: 12, height: 1.5))) ]),
    );
  }

  Widget _brandMark({required double size}) => ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.2),
        child: Image.asset('assets/beshkan-app-icon.png', width: size, height: size, fit: BoxFit.cover),
      );

  String get _statusText => switch (_state) {
        LinkState.disconnected => 'قطع • آمادهٔ اتصال',
        LinkState.connecting => 'در حال برقراری تونل امن…',
        LinkState.connected => 'تونل VPN برقرار است',
      };
}
