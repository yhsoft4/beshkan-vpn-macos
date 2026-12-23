import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../main.dart' show brandGold, ink;

/// Lighter shade of the brand gold, used for gradients and highlights.
const Color goldSoft = Color(0xFFFFD36B);

String toFaDigits(String input) {
  const digits = '۰۱۲۳۴۵۶۷۸۹';
  final out = StringBuffer();
  for (final unit in input.codeUnits) {
    if (unit >= 48 && unit <= 57) {
      out.write(digits[unit - 48]);
    } else {
      out.writeCharCode(unit);
    }
  }
  return out.toString();
}

/// Gregorian -> Jalali (Persian) calendar date as "yyyy/m/d" in Persian digits.
String jalaliDate(DateTime date) {
  const monthDays = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334];
  final gy = date.year;
  final gm = date.month;
  final gd = date.day;
  final gy2 = gm > 2 ? gy + 1 : gy;
  var days = 355666 + (365 * gy) + ((gy2 + 3) ~/ 4) - ((gy2 + 99) ~/ 100) + ((gy2 + 399) ~/ 400) + gd + monthDays[gm - 1];
  var jy = -1595 + (33 * (days ~/ 12053));
  days %= 12053;
  jy += 4 * (days ~/ 1461);
  days %= 1461;
  if (days > 365) {
    jy += (days - 1) ~/ 365;
    days = (days - 1) % 365;
  }
  final int jm;
  final int jd;
  if (days < 186) {
    jm = 1 + (days ~/ 31);
    jd = 1 + (days % 31);
  } else {
    jm = 7 + ((days - 186) ~/ 30);
    jd = 1 + ((days - 186) % 30);
  }
  return toFaDigits('$jy/$jm/$jd');
}

String formatBytes(num bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes < 0 ? 0.0 : bytes.toDouble();
  var i = 0;
  while (value >= 1024 && i < units.length - 1) {
    value /= 1024;
    i++;
  }
  final text = (value >= 100 || i == 0) ? value.round().toString() : value.toStringAsFixed(1);
  return '$text ${units[i]}';
}

/// Dark warm gradient with a soft gold glow in the corner, behind every screen.
class AppBackdrop extends StatelessWidget {
  const AppBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF17181F), Color(0xFF0E0F13)],
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0.95, -1.0),
                  radius: 0.95,
                  colors: [brandGold.withAlpha(52), Colors.transparent],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-1.0, 1.05),
                  radius: 0.9,
                  colors: [brandGold.withAlpha(26), Colors.transparent],
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.radius = 22,
    this.highlight = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: highlight ? null : Colors.white.withAlpha(14),
        gradient: highlight
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [brandGold.withAlpha(40), brandGold.withAlpha(14)],
              )
            : null,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: highlight ? brandGold.withAlpha(150) : Colors.white.withAlpha(28)),
        boxShadow: [BoxShadow(color: Colors.black.withAlpha(60), blurRadius: 24, offset: const Offset(0, 8))],
      ),
      child: child,
    );
  }
}

class _DashedRingPainter extends CustomPainter {
  _DashedRingPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final rect = (Offset.zero & size).deflate(1);
    const dashes = 48;
    const sweep = 2 * math.pi / dashes;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(rect, i * sweep, sweep * 0.55, false, paint);
    }
  }

  @override
  bool shouldRepaint(_DashedRingPainter oldDelegate) => oldDelegate.color != color;
}

/// Big round connect button surrounded by a slowly rotating dashed ring.
class PowerButton extends StatefulWidget {
  const PowerButton({super.key, required this.connected, required this.connecting, required this.onTap, this.size = 230});

  final bool connected;
  final bool connecting;
  final VoidCallback onTap;
  final double size;

  @override
  State<PowerButton> createState() => _PowerButtonState();
}

class _PowerButtonState extends State<PowerButton> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(seconds: 24));

  @override
  void initState() {
    super.initState();
    _syncSpin();
  }

  @override
  void didUpdateWidget(PowerButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncSpin();
  }

  void _syncSpin() {
    if (widget.connected || widget.connecting) {
      if (!_spin.isAnimating) _spin.repeat();
    } else {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connected = widget.connected;
    final connecting = widget.connecting;
    final active = connected || connecting;
    final size = widget.size;
    return GestureDetector(
      onTap: connecting ? null : widget.onTap,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            RotationTransition(
              turns: _spin,
              child: CustomPaint(
                size: Size(size, size),
                painter: _DashedRingPainter(color: active ? brandGold.withAlpha(160) : Colors.white.withAlpha(50)),
              ),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: size * 0.8,
              height: size * 0.8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: active ? brandGold.withAlpha(80) : Colors.white.withAlpha(26)),
                boxShadow: connected ? [BoxShadow(color: brandGold.withAlpha(40), blurRadius: 44, spreadRadius: 6)] : const [],
              ),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: size * 0.6,
              height: size * 0.6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: connected
                    ? const RadialGradient(center: Alignment(0, -0.35), colors: [goldSoft, brandGold])
                    : const RadialGradient(center: Alignment(0, -0.35), colors: [Color(0xFF2A2C36), Color(0xFF16171D)]),
                border: Border.all(color: connected ? goldSoft : (connecting ? brandGold : Colors.white24), width: 2),
                boxShadow: [BoxShadow(color: Colors.black.withAlpha(110), blurRadius: 24, offset: const Offset(0, 10))],
              ),
              child: Center(
                child: connecting
                    ? SizedBox(width: size * 0.2, height: size * 0.2, child: const CircularProgressIndicator(strokeWidth: 3, color: brandGold))
                    : Icon(Icons.power_settings_new_rounded, size: size * 0.26, color: connected ? ink : Colors.white.withAlpha(225)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArcPainter extends CustomPainter {
  _ArcPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 6.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final track = Paint()
      ..color = Colors.white.withAlpha(26)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, 2 * math.pi, false, track);
    final arc = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * math.min(1.0, math.max(0.02, progress)), false, arc);
  }

  @override
  bool shouldRepaint(_ArcPainter oldDelegate) => oldDelegate.progress != progress || oldDelegate.color != color;
}

/// Circular days-remaining indicator for the subscription card.
class DaysRing extends StatelessWidget {
  const DaysRing({super.key, required this.days, required this.progress});

  final int days;
  final double progress;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 68,
      height: 68,
      child: CustomPaint(
        painter: _ArcPainter(progress: progress, color: days <= 3 ? Colors.redAccent : brandGold),
        child: Center(child: Text(toFaDigits('$days'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900))),
      ),
    );
  }
}

/// Four ascending bars; [level] is 0..4.
class SignalBars extends StatelessWidget {
  const SignalBars({super.key, required this.level});

  final int level;

  @override
  Widget build(BuildContext context) {
    final color = level <= 1 ? Colors.redAccent : brandGold;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < 4; i++)
            Container(
              width: 5,
              height: 5.0 + i * 3,
              margin: const EdgeInsets.only(right: 3),
              decoration: BoxDecoration(color: i < level ? color : Colors.white.withAlpha(36), borderRadius: BorderRadius.circular(2)),
            ),
        ],
      ),
    );
  }
}

/// Small stat box: caption on top, value (and an optional trailing widget) below.
class MiniStat extends StatelessWidget {
  const MiniStat({super.key, required this.label, required this.value, this.labelTrailing});

  final String label;
  final String value;

  /// Shown at the end of the caption row (e.g. signal bars).
  final Widget? labelTrailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withAlpha(28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54, fontSize: 10.5))),
              if (labelTrailing != null) labelTrailing!,
            ],
          ),
          const SizedBox(height: 3),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }
}

class _GraphPainter extends CustomPainter {
  _GraphPainter({required this.upload, required this.download});

  final List<double> upload;
  final List<double> download;

  void _line(Canvas canvas, Size size, List<double> values, double peak, Color color, double width) {
    if (values.length < 2) return;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = size.width * i / (values.length - 1);
      final y = size.height - 4 - (size.height - 8) * math.min(1.0, values[i] / peak);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(path, paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    var peak = 200000.0;
    for (final v in [...upload, ...download]) {
      if (v > peak) peak = v;
    }
    _line(canvas, size, upload, peak, Colors.white.withAlpha(120), 1.4);
    _line(canvas, size, download, peak, brandGold, 2);
  }

  @override
  bool shouldRepaint(_GraphPainter oldDelegate) => true;
}

/// Rolling live-speed graph: gold = download, white = upload.
class SpeedGraph extends StatelessWidget {
  const SpeedGraph({super.key, required this.upload, required this.download, this.height = 46});

  final List<double> upload;
  final List<double> download;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withAlpha(28)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: CustomPaint(painter: _GraphPainter(upload: upload, download: download)),
      ),
    );
  }
}

/// Compact icon + caption button for the row of secondary actions.
class QuickAction extends StatelessWidget {
  const QuickAction({super.key, required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(14);
    return Material(
      color: Colors.white.withAlpha(14),
      shape: RoundedRectangleBorder(borderRadius: radius, side: BorderSide(color: Colors.white.withAlpha(28))),
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 21, color: onTap == null ? Colors.white30 : brandGold),
              const SizedBox(height: 4),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10.5, color: Colors.white70)),
            ],
          ),
        ),
      ),
    );
  }
}
