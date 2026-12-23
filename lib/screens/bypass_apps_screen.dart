import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:installed_apps/app_info.dart';
import 'package:installed_apps/installed_apps.dart';

import '../main.dart' show brandGold, ink, page, panel;
import '../services/bypass_apps_store.dart';

/// Lets the user pick their own installed apps to exclude from the VPN
/// tunnel (e.g. a bank app the admin's server-side list does not cover).
/// Selections are stored locally on the device and merged with the admin's
/// list at connect time.
class BypassAppsScreen extends StatefulWidget {
  const BypassAppsScreen({super.key});

  @override
  State<BypassAppsScreen> createState() => _BypassAppsScreenState();
}

class _BypassAppsScreenState extends State<BypassAppsScreen> {
  final _store = BypassAppsStore();
  final _search = TextEditingController();
  List<AppInfo> _apps = [];
  Set<String> _selected = {};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    if (!Platform.isAndroid) {
      if (!mounted) return;
      setState(() {
        _error = 'انتخاب اپ‌های خارج از تونل در این نسخه از macOS هنوز فعال نیست.';
        _loading = false;
      });
      return;
    }
    try {
      final results = await Future.wait([
        InstalledApps.getInstalledApps(excludeSystemApps: true, withIcon: true),
        _store.read(),
      ]);
      final apps = results[0] as List<AppInfo>;
      final selected = results[1] as Set<String>;
      if (!mounted) return;
      setState(() {
        _apps = apps;
        _selected = selected;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'فهرست اپ‌های نصب‌شده دریافت نشد. دوباره تلاش کنید.';
        _loading = false;
      });
    }
  }

  Future<void> _toggle(String packageName, bool value) async {
    setState(() {
      if (value) {
        _selected.add(packageName);
      } else {
        _selected.remove(packageName);
      }
    });
    await _store.save(_selected);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final visible = query.isEmpty
        ? _apps
        : _apps.where((app) => app.name.toLowerCase().contains(query) || app.packageName.toLowerCase().contains(query)).toList();

    return Scaffold(
      backgroundColor: page,
      appBar: AppBar(
        backgroundColor: page,
        title: const Text('اپ‌های خارج از تونل'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'اپ‌هایی که اینجا روشن می‌کنید مستقیم از اینترنت گوشی وصل می‌شوند، نه از تونل بشکن — برای اپ‌هایی مثل بانک که با VPN باز نمی‌شوند.',
                    style: TextStyle(color: Colors.white70, fontSize: 12, height: 1.6),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'جست‌وجوی اپ...',
                      prefixIcon: const Icon(Icons.search),
                      filled: true,
                      fillColor: panel,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                  ),
                ],
              ),
            ),
            if (_selected.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text('${_selected.length} اپ خارج از تونل', style: const TextStyle(color: brandGold, fontSize: 12, fontWeight: FontWeight.bold)),
                ),
              ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator(color: brandGold))
                  : _error != null
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_error!, style: const TextStyle(color: Colors.white70)),
                              const SizedBox(height: 12),
                              FilledButton(onPressed: _load, child: const Text('تلاش دوباره')),
                            ],
                          ),
                        )
                      : visible.isEmpty
                          ? const Center(child: Text('اپی پیدا نشد.', style: TextStyle(color: Colors.white54)))
                          : ListView.builder(
                              padding: const EdgeInsets.only(bottom: 24),
                              itemCount: visible.length,
                              itemBuilder: (context, index) {
                                final app = visible[index];
                                final checked = _selected.contains(app.packageName);
                                return CheckboxListTile(
                                  value: checked,
                                  onChanged: (value) => _toggle(app.packageName, value ?? false),
                                  activeColor: brandGold,
                                  checkColor: ink,
                                  secondary: app.icon != null
                                      ? ClipRRect(
                                          borderRadius: BorderRadius.circular(8),
                                          child: Image.memory(app.icon!, width: 36, height: 36, gaplessPlayback: true),
                                        )
                                      : const Icon(Icons.apps, color: Colors.white38),
                                  title: Text(app.name, style: const TextStyle(fontSize: 13)),
                                  subtitle: Text(app.packageName, style: const TextStyle(fontSize: 10, color: Colors.white38), maxLines: 1, overflow: TextOverflow.ellipsis),
                                );
                              },
                            ),
            ),
          ],
        ),
      ),
    );
  }
}
