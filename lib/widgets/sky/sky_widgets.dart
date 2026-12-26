import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';

/// The twelve SkyStar Crew aviation personas and daily poses that scatter
/// naturally across screens.
enum SkyMascotRole {
  captain,
  cabinCrew,
  engineer,
  dayOff,
  playfulWink,
  hardWork,
  coffeeFuel,
  yayCheer,
  dizzyJetLag,
  rushing,
  sleepyStandby,
  peekingHi,
}

extension SkyMascotRoleX on SkyMascotRole {
  String get assetPath => switch (this) {
        SkyMascotRole.captain => 'assets/mascots/star_captain.png',
        SkyMascotRole.cabinCrew => 'assets/mascots/star_cabin_crew.png',
        SkyMascotRole.engineer => 'assets/mascots/star_engineer.png',
        SkyMascotRole.dayOff => 'assets/mascots/star_day_off.png',
        SkyMascotRole.playfulWink => 'assets/mascots/star_playful_wink.png',
        SkyMascotRole.hardWork => 'assets/mascots/star_hard_work.png',
        SkyMascotRole.coffeeFuel => 'assets/mascots/star_coffee_fuel.png',
        SkyMascotRole.yayCheer => 'assets/mascots/star_yay_cheer.png',
        SkyMascotRole.dizzyJetLag => 'assets/mascots/star_dizzy_jetlag.png',
        SkyMascotRole.rushing => 'assets/mascots/star_rushing.png',
        SkyMascotRole.sleepyStandby => 'assets/mascots/star_sleepy_standby.png',
        SkyMascotRole.peekingHi => 'assets/mascots/star_peeking_hi.png',
      };
}

/// Renders a transparent SkyStar Crew mascot sticker.
///
/// Use [SkyMascotSticker.random] with a stable [seed] per screen or card so
/// characters scatter naturally across the app and rotate fresh each launch
/// without flickering on widget rebuilds.
class SkyMascotSticker extends StatelessWidget {
  static final int _sessionSalt = math.Random().nextInt(1000);

  final SkyMascotRole role;
  final double size;

  const SkyMascotSticker({
    super.key,
    required this.role,
    this.size = 76,
  });

  factory SkyMascotSticker.random({
    Key? key,
    required int seed,
    double size = 76,
    List<SkyMascotRole> pool = SkyMascotRole.values,
  }) {
    final effectivePool = pool.isEmpty ? SkyMascotRole.values : pool;
    final idx = (seed.abs() + _sessionSalt) % effectivePool.length;
    return SkyMascotSticker(
      key: key,
      role: effectivePool[idx],
      size: size,
    );
  }

  @override
  Widget build(BuildContext context) {
    final sky = context.sky;
    return SizedBox(
      width: size,
      height: size,
      child: Image.asset(
        role.assetPath,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => Icon(
          Icons.auto_awesome_rounded,
          size: size * 0.52,
          color: sky.accentBrand,
        ),
      ),
    );
  }
}

/// Minimalist boutique white card with subtle hairline border and soft shadow.
class SkySurfaceCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final Color? color;
  final bool showTopAccent;

  const SkySurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.borderRadius = 20,
    this.color,
    this.showTopAccent = false,
  });

  @override
  Widget build(BuildContext context) {
    final sky = context.sky;
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: color ?? sky.surfaceCard,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: sky.borderSubtle, width: 1),
        boxShadow: sky.cardShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showTopAccent)
              Container(
                height: 5,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      sky.accentBrand,
                      sky.accentBrand.withValues(alpha: 0.72),
                    ],
                  ),
                ),
              ),
            Padding(
              padding: padding,
              child: child,
            ),
          ],
        ),
      ),
    );
  }
}

/// Signature Style 3 boarding-pass card with optional top brand strip,
/// subtle vertical dashed tear line, semicircular notches, and trailing stub.
class SkyBoardingPassCard extends StatelessWidget {
  final Widget mainContent;
  final Widget? stubContent;
  final double stubWidth;
  final EdgeInsetsGeometry padding;
  final bool showTopStrip;
  final Color? accentColor;

  const SkyBoardingPassCard({
    super.key,
    required this.mainContent,
    this.stubContent,
    this.stubWidth = 82,
    this.padding = const EdgeInsets.fromLTRB(16, 14, 10, 14),
    this.showTopStrip = true,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final sky = context.sky;
    final stripColor = accentColor ?? sky.accentBrand;

    return Container(
      decoration: BoxDecoration(
        color: sky.surfaceCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: sky.borderSubtle, width: 1),
        boxShadow: sky.cardShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showTopStrip)
              Container(
                height: 6,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      stripColor,
                      stripColor.withValues(alpha: 0.65),
                    ],
                  ),
                ),
              ),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Padding(
                      padding: padding,
                      child: mainContent,
                    ),
                  ),
                  if (stubContent != null) ...[
                    SizedBox(
                      width: 12,
                      child: CustomPaint(
                        painter: _BoardingPassTearLinePainter(
                          dashColor: sky.borderSubtle,
                          notchColor: sky.canvasBg,
                        ),
                      ),
                    ),
                    Container(
                      width: stubWidth,
                      color: sky.surfaceTint,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 10,
                      ),
                      alignment: Alignment.center,
                      child: stubContent,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BoardingPassTearLinePainter extends CustomPainter {
  final Color dashColor;
  final Color notchColor;

  const _BoardingPassTearLinePainter({
    required this.dashColor,
    required this.notchColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final centerX = size.width / 2;
    final dashPaint = Paint()
      ..color = dashColor
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;

    const dashLen = 4.0;
    const gap = 4.0;
    double y = 10;
    while (y < size.height - 10) {
      final endY = math.min(y + dashLen, size.height - 10);
      canvas.drawLine(Offset(centerX, y), Offset(centerX, endY), dashPaint);
      y += dashLen + gap;
    }

    // Subtle semicircular ticket notches at top & bottom of tear line
    final notchPaint = Paint()..color = notchColor;
    canvas.drawCircle(Offset(centerX, 0), 5.5, notchPaint);
    canvas.drawCircle(Offset(centerX, size.height), 5.5, notchPaint);
  }

  @override
  bool shouldRepaint(covariant _BoardingPassTearLinePainter oldDelegate) {
    return oldDelegate.dashColor != dashColor ||
        oldDelegate.notchColor != notchColor;
  }
}

/// Cute pastel rounded status badge with optional tiny icon.
class SkyStatusPill extends StatelessWidget {
  final String label;
  final Color backgroundColor;
  final Color foregroundColor;
  final IconData? icon;
  final EdgeInsetsGeometry padding;
  final double fontSize;

  const SkyStatusPill({
    super.key,
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
    this.icon,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    this.fontSize = 11.5,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: fontSize + 1.5, color: foregroundColor),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w700,
                color: foregroundColor,
                height: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Dashed rounded dropzone card for OCR roster image upload.
class SkyDashedCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;

  const SkyDashedCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.borderRadius = 20,
  });

  @override
  Widget build(BuildContext context) {
    final sky = context.sky;
    return Container(
      decoration: BoxDecoration(
        color: sky.surfaceCard,
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: sky.cardShadow,
      ),
      child: CustomPaint(
        painter: _DashedRRectPainter(
          color: sky.accentBrand.withValues(alpha: 0.45),
          radius: borderRadius,
        ),
        child: Padding(
          padding: padding,
          child: child,
        ),
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  final Color color;
  final double radius;

  const _DashedRRectPainter({
    required this.color,
    required this.radius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;

    final rect = Rect.fromLTWH(5, 5, size.width - 10, size.height - 10);
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius - 4));
    final path = Path()..addRRect(rrect);

    const dashWidth = 6.0;
    const dashSpace = 4.5;
    for (final metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final next = math.min(distance + dashWidth, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dashWidth + dashSpace;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.radius != radius;
  }
}
