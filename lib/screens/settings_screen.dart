import 'package:flutter/material.dart';

import '../main.dart' show brandGold, ink;
import '../services/app_settings.dart';
import '../widgets/dashboard_widgets.dart';

/// Routing, DNS and general options. Every change is reported immediately
/// through [onChanged] (the caller saves it); connection-shaping options only
/// take effect on the next connection, so while connected a reconnect hint is shown.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.settings,
    required this.onChanged,
    required this.connected,
    required this.onReconnect,
    required this.onSecurity,
    required this.onLogs,
    required this.onBypassApps,
  });

  final AppSettings settings;
  final ValueChanged<AppSettings> onChanged;
  final bool connected;
  final Future<void> Function() onReconnect;
  final VoidCallback onSecurity;
  final VoidCallback onLogs;
  final VoidCallback onBypassApps;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late AppSettings _s = widget.settings;
  late final TextEditingController _dnsController = TextEditingController(text: widget.settings.customDns);
  bool _needsReconnect = false;

  @override
  void dispose() {
    _dnsController.dispose();
    super.dispose();
  }

  void _update(AppSettings next) {
    final shapesConnection = !next.sameConnectionAs(_s);
    setState(() {
      _s = next;
      if (shapesConnection && widget.connected) _needsReconnect = true;
    });
    widget.onChanged(next);
  }

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: const TextStyle(color: brandGold, fontSize: 12, fontWeight: FontWeight.w800)),
      );

  Widget _hint(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(3, 6, 3, 2),
        child: Text(text, style: const TextStyle(color: Colors.white38, fontSize: 11, height: 1.7)),
      );

  Widget _segmented(List<List<String>> options, String current, ValueChanged<String> onPick) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withAlpha(28)),
      ),
      child: Row(
        children: [
          for (final option in options)
            Expanded(
              child: GestureDetector(
                onTap: () => onPick(option[0]),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    color: current == option[0] ? brandGold : Colors.transparent,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Text(
                    option[1],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: current == option[0] ? ink : Colors.white60,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _switchRow(IconData icon, String label, String? hint, bool value, ValueChanged<bool> onChanged) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Icon(icon, size: 19, color: brandGold),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                if (hint != null) Text(hint, style: const TextStyle(fontSize: 10.5, color: Colors.white38, height: 1.6)),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeTrackColor: brandGold,
            inactiveTrackColor: Colors.white.withAlpha(36),
            trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
            thumbColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? ink : Colors.white70),
          ),
        ],
      ),
    );
  }

  Widget _linkRow(IconData icon, String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            Icon(icon, size: 19, color: brandGold),
            const SizedBox(width: 11),
            Expanded(child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
            const Icon(Icons.chevron_left_rounded, color: Colors.white38),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: AppBackdrop(
          child: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                GlassCard(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  child: Row(
                    children: [
                      IconButton(tooltip: 'بازگشت', onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.arrow_forward_rounded)),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('تنظیمات', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                            Text('مسیریابی، DNS و رفتار برنامه', style: TextStyle(color: Colors.white54, fontSize: 11.5)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (_needsReconnect) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: brandGold.withAlpha(24),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: brandGold.withAlpha(90)),
                    ),
                    child: Row(
                      children: [
                        const Expanded(child: Text('تغییرات مسیریابی و DNS با اتصال بعدی اعمال می‌شود.', style: TextStyle(fontSize: 12, height: 1.6))),
                        FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: brandGold, foregroundColor: ink, padding: const EdgeInsets.symmetric(horizontal: 12)),
                          onPressed: () async {
                            setState(() => _needsReconnect = false);
                            await widget.onReconnect();
                          },
                          child: const Text('اتصال دوباره', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                GlassCard(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _title('مسیریابی'),
                      _segmented(const [
                        ['ir-direct', 'ایران مستقیم'],
                        ['all', 'همه از VPN'],
                      ], _s.routing, (value) => _update(_s.copyWith(routing: value))),
                      _hint(_s.routing == 'ir-direct'
                          ? 'سایت‌ها و آی‌پی‌های ایرانی بدون VPN باز می‌شوند.'
                          : 'همهٔ ترافیک (به‌جز شبکهٔ محلی، اگر روشن باشد و اپ‌های مستثنی) از VPN می‌گذرد.'),
                      _switchRow(Icons.ad_units_outlined, 'مسدودسازی تبلیغات', 'دامنه‌های تبلیغاتی مسدود می‌شوند.', _s.blockAds, (v) => _update(_s.copyWith(blockAds: v))),
                      _switchRow(Icons.lan_outlined, 'دور زدن شبکهٔ محلی (LAN)', 'دستگاه‌های خانه بدون VPN در دسترس می‌مانند.', _s.bypassLan, (v) => _update(_s.copyWith(bypassLan: v))),
                      _switchRow(Icons.looks_6_outlined, 'IPv6', 'خاموش = آدرس‌های IPv6 مسدود می‌شوند.', _s.ipv6, (v) => _update(_s.copyWith(ipv6: v))),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                GlassCard(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _title('DNS'),
                      _segmented(const [
                        ['auto', 'خودکار'],
                        ['cloudflare', 'Cloudflare'],
                        ['google', 'Google'],
                        ['custom', 'سفارشی'],
                      ], _s.dns, (value) => _update(_s.copyWith(dns: value))),
                      if (_s.dns == 'custom')
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: TextField(
                            controller: _dnsController,
                            textDirection: TextDirection.ltr,
                            keyboardType: TextInputType.visiblePassword,
                            decoration: const InputDecoration(hintText: '9.9.9.9, 149.112.112.112', isDense: true),
                            onChanged: (value) => _update(_s.copyWith(customDns: value)),
                          ),
                        ),
                      _hint(_s.dns == 'custom' && AppSettings.parseDnsList(_s.customDns).isEmpty
                          ? 'آی‌پی معتبر وارد نشده؛ تا آن موقع DNS خودکار استفاده می‌شود.'
                          : 'DNS داخل تونل و از طریق سرور بشکن پرسیده می‌شود.'),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                GlassCard(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _title('عمومی'),
                      _switchRow(Icons.play_circle_outline, 'اتصال خودکار هنگام باز شدن برنامه', 'با اولین سرور سالم وصل می‌شود.', _s.autoConnect, (v) => _update(_s.copyWith(autoConnect: v))),
                      _switchRow(Icons.public, 'نمایش آی‌پی و کشور خروجی', 'فقط آی‌پی سرور بشکن به سرویس آی‌پی‌یاب می‌رسد.', _s.showIp, (v) => _update(_s.copyWith(showIp: v))),
                      _switchRow(Icons.bug_report_outlined, 'گزارش دقیق اتصال (فقط عیب‌یابی)', 'سرعت را کم می‌کند؛ بعد از عیب‌یابی خاموش کنید.', _s.debugLog, (v) => _update(_s.copyWith(debugLog: v))),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                GlassCard(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _title('ابزارها'),
                      _linkRow(Icons.apps_outlined, 'اپ‌های خارج از تونل (مثل بانک)', widget.onBypassApps),
                      _linkRow(Icons.verified_user_outlined, 'چرا بشکن امن است؟', widget.onSecurity),
                      _linkRow(Icons.bug_report_outlined, 'گزارش فنی اتصال', widget.onLogs),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
