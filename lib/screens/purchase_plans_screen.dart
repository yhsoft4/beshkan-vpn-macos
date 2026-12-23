import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../main.dart' show brandGold, ink, page, panel;
import '../models/plan.dart';
import '../models/storefront.dart';
import '../services/api_service.dart';

/// Lets the user browse subscription plans and open the purchase bot/contact
/// directly from the app, instead of needing to visit the website separately.
class PurchasePlansScreen extends StatefulWidget {
  const PurchasePlansScreen({super.key});

  @override
  State<PurchasePlansScreen> createState() => _PurchasePlansScreenState();
}

class _PurchasePlansScreenState extends State<PurchasePlansScreen> {
  final _api = ApiService();
  Storefront? _storefront;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _api.close();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final storefront = await _api.getStorefront();
      if (!mounted) return;
      setState(() {
        _storefront = storefront;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'فهرست پلن‌ها دریافت نشد. اتصال اینترنت خود را بررسی کنید.';
        _loading = false;
      });
    }
  }

  Future<void> _openPurchaseLink(String url) async {
    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لینک خرید هنوز توسط مدیریت تنظیم نشده است.')),
      );
      return;
    }
    final uri = Uri.tryParse(url);
    if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('باز کردن لینک خرید ممکن نشد.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: page,
      appBar: AppBar(
        backgroundColor: page,
        title: const Text('خرید / تمدید اشتراک'),
      ),
      body: SafeArea(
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
                : RefreshIndicator(
                    color: brandGold,
                    onRefresh: _load,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                      children: [
                        if (_storefront!.plans.isEmpty)
                          const Padding(
                            padding: EdgeInsets.only(top: 40),
                            child: Center(
                              child: Text('فعلاً پلنی برای فروش تنظیم نشده است.', style: TextStyle(color: Colors.white54)),
                            ),
                          )
                        else ...[
                          ..._storefront!.plans.where((plan) => !plan.isVip).map((plan) => _PlanCard(
                                plan: plan,
                                onBuy: () => _openPurchaseLink(_storefront!.purchaseUrl),
                              )),
                          if (_storefront!.plans.any((plan) => plan.isVip)) ...[
                            _VipHeader(count: _storefront!.vipServerCount, names: _storefront!.vipServerNames),
                            ..._storefront!.plans.where((plan) => plan.isVip).map((plan) => _PlanCard(
                                  plan: plan,
                                  onBuy: () => _openPurchaseLink(_storefront!.purchaseUrl),
                                )),
                          ],
                        ],
                      ],
                    ),
                  ),
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.plan, required this.onBuy});

  final Plan plan;
  final VoidCallback onBuy;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: plan.isPopular ? brandGold.withOpacity(0.6) : Colors.white12, width: plan.isPopular ? 1.5 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(plan.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white))),
              if (plan.isVip)
                Container(
                  margin: const EdgeInsets.only(left: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: brandGold, borderRadius: BorderRadius.circular(999)),
                  child: const Text('VIP', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: ink)),
                ),
              if (plan.isPopular)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: Colors.cyan.shade700, borderRadius: BorderRadius.circular(999)),
                  child: const Text('پیشنهادی', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text.rich(
            TextSpan(children: [
              TextSpan(text: plan.priceToman.toString(), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: brandGold)),
              const TextSpan(text: '  تومان', style: TextStyle(fontSize: 11, color: Colors.white60)),
            ]),
          ),
          const SizedBox(height: 8),
          Text('${plan.durationDays} روز  •  ${plan.trafficGb} گیگ  •  ${plan.maxDevices} دستگاه', style: const TextStyle(fontSize: 12, color: Colors.white70)),
          if (plan.isVip) ...[
            const SizedBox(height: 6),
            const Text('👑 شامل سرورهای ویژهٔ VIP', style: TextStyle(fontSize: 12, color: brandGold, fontWeight: FontWeight.w600)),
          ],
          if (plan.features.isNotEmpty) ...[
            const SizedBox(height: 10),
            ...plan.features.map((feature) => Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.check_circle, size: 14, color: Colors.greenAccent),
                      const SizedBox(width: 6),
                      Expanded(child: Text(feature, style: const TextStyle(fontSize: 11.5, color: Colors.white70, height: 1.5))),
                    ],
                  ),
                )),
          ],
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: brandGold, foregroundColor: ink, padding: const EdgeInsets.symmetric(vertical: 12)),
              onPressed: onBuy,
              icon: const Icon(Icons.send, size: 16),
              label: const Text('خرید این بسته', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Explains what a VIP plan adds, right above the VIP plans.
class _VipHeader extends StatelessWidget {
  const _VipHeader({required this.count, required this.names});

  final int count;
  final List<String> names;

  @override
  Widget build(BuildContext context) {
    final servers = count > 0 ? '$count سرور ویژه' : 'سرورهای ویژه';
    return Container(
      margin: const EdgeInsets.only(top: 6, bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: brandGold.withAlpha(24),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: brandGold.withAlpha(110)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('👑 پلن‌های VIP — دسترسی به $servers', style: const TextStyle(fontWeight: FontWeight.w800, color: brandGold, fontSize: 14)),
          const SizedBox(height: 6),
          if (names.isNotEmpty) Text(names.join('، '), style: const TextStyle(fontSize: 12, color: Colors.white70, height: 1.6)),
          const SizedBox(height: 4),
          const Text('پلن معمولی فقط به سرورهای عادی وصل می‌شود؛ سرورهای VIP (سرعت و ثبات بیشتر) فقط با پلن VIP باز می‌شوند.', style: TextStyle(fontSize: 11.5, color: Colors.white60, height: 1.6)),
        ],
      ),
    );
  }
}
