import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Native (iOS / Android) launch splash overlay that plays the straight-climb
/// SkyStar Crew airplane animation paired with razor-sharp native vector
/// "Welcome aboard" typography.
///
/// Behavior mirrors the Web HTML splash in `web/index.html`:
/// - Renders the ascending airplane & contrails from `assets/splash_welcome_aboard.webp`.
/// - Renders "Welcome aboard", champagne-gold hairline, "SKYWORKER", and
///   twinkling 4-point stars as pure Retina vector graphics in deep black (`#080A0D`).
/// - Guarantees at least [minDisplayDuration] (default 3.6s) while allowing a
///   tap anywhere to enter early once [isAppLoading] becomes `false`.
class SkyLaunchSplashOverlay extends StatefulWidget {
  final Widget child;
  final bool isAppLoading;
  final Duration minDisplayDuration;

  const SkyLaunchSplashOverlay({
    super.key,
    required this.child,
    required this.isAppLoading,
    this.minDisplayDuration = const Duration(milliseconds: 3600),
  });

  @override
  State<SkyLaunchSplashOverlay> createState() => _SkyLaunchSplashOverlayState();
}

class _SkyLaunchSplashOverlayState extends State<SkyLaunchSplashOverlay>
    with SingleTickerProviderStateMixin {
  static const Color _splashBg = Color(0xFFF7F5F2);
  static const Color _titleInk = Color(0xFF080A0D);
  static const Color _goldAccent = Color(0xFFB0905C);
  static const Color _brandInk = Color(0xFF5C4E3C);
  static const Color _hintColor = Color(0xFF8A7A66);
  static const Duration _fadeDuration = Duration(milliseconds: 350);

  late final AnimationController _timelineCtrl;
  Timer? _minTimer;
  Timer? _removeTimer;
  bool _minDurationElapsed = false;
  bool _userRequestedSkip = false;
  bool _fadingOut = false;
  bool _removed = false;

  @override
  void initState() {
    super.initState();
    _timelineCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    )..forward();

    _minTimer = Timer(widget.minDisplayDuration, () {
      if (!mounted) return;
      _minDurationElapsed = true;
      _maybeDismiss();
    });
  }

  @override
  void didUpdateWidget(covariant SkyLaunchSplashOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isAppLoading && !widget.isAppLoading) {
      _maybeDismiss();
    }
  }

  void _handleTapToSkip() {
    if (_removed || _fadingOut) return;
    _userRequestedSkip = true;
    _maybeDismiss();
  }

  void _maybeDismiss() {
    if (_removed || _fadingOut || widget.isAppLoading) return;
    if (_minDurationElapsed || _userRequestedSkip) {
      _minTimer?.cancel();
      setState(() => _fadingOut = true);
      _removeTimer?.cancel();
      _removeTimer = Timer(_fadeDuration, () {
        if (!mounted) return;
        setState(() => _removed = true);
      });
    }
  }

  @override
  void dispose() {
    _timelineCtrl.dispose();
    _minTimer?.cancel();
    _removeTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_removed) {
      return widget.child;
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            ignoring: _fadingOut,
            child: AnimatedOpacity(
              opacity: _fadingOut ? 0.0 : 1.0,
              duration: _fadeDuration,
              curve: Curves.easeOut,
              child: GestureDetector(
                key: const Key('sky_native_launch_splash'),
                behavior: HitTestBehavior.opaque,
                onTap: _handleTapToSkip,
                child: ColoredBox(
                  color: _splashBg,
                  child: SafeArea(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 20,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(
                                maxWidth: 320,
                                maxHeight: 440,
                              ),
                              child: AspectRatio(
                                aspectRatio: 320 / 440,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Image.asset(
                                      'assets/splash_welcome_aboard.webp',
                                      fit: BoxFit.contain,
                                      gaplessPlayback: true,
                                      errorBuilder: (_, _, _) =>
                                          const SizedBox.shrink(),
                                    ),
                                    AnimatedBuilder(
                                      animation: _timelineCtrl,
                                      builder: (context, _) {
                                        final t = _timelineCtrl.value;
                                        // Reveal between 1.95s (0.54) and 2.75s (0.76)
                                        final raw = ((t - 0.54) / 0.22)
                                            .clamp(0.0, 1.0);
                                        final ease =
                                            Curves.easeOutCubic.transform(raw);
                                        final ruleRaw = ((t - 0.57) / 0.20)
                                            .clamp(0.0, 1.0);
                                        final ruleEase = Curves.easeOutCubic
                                            .transform(ruleRaw);
                                        final twinklePhase = t * math.pi * 6.0;

                                        return Opacity(
                                          opacity: ease,
                                          child: Transform.translate(
                                            offset: Offset(
                                              0,
                                              (1.0 - ease) * 16.0,
                                            ),
                                            child: Stack(
                                              alignment: Alignment.center,
                                              children: [
                                                _TwinkleStar(
                                                  alignment:
                                                      const Alignment(-0.84, -0.22),
                                                  size: 15,
                                                  phase: twinklePhase,
                                                ),
                                                _TwinkleStar(
                                                  alignment:
                                                      const Alignment(0.84, -0.26),
                                                  size: 13,
                                                  phase: twinklePhase + 1.4,
                                                ),
                                                _TwinkleStar(
                                                  alignment:
                                                      const Alignment(-0.70, 0.20),
                                                  size: 11,
                                                  phase: twinklePhase + 2.5,
                                                ),
                                                _TwinkleStar(
                                                  alignment:
                                                      const Alignment(0.74, 0.22),
                                                  size: 14,
                                                  phase: twinklePhase + 0.8,
                                                ),
                                                Column(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    const Text(
                                                      'Welcome aboard',
                                                      key: Key(
                                                        'sky_welcome_aboard_text',
                                                      ),
                                                      textAlign:
                                                          TextAlign.center,
                                                      style: TextStyle(
                                                        fontFamily: 'Georgia',
                                                        fontFamilyFallback: [
                                                          'serif',
                                                        ],
                                                        fontStyle:
                                                            FontStyle.italic,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        fontSize: 34,
                                                        height: 1.15,
                                                        letterSpacing: 0.4,
                                                        color: _titleInk,
                                                        decoration:
                                                            TextDecoration.none,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 11),
                                                    Container(
                                                      width: 120 * ruleEase,
                                                      height: 2,
                                                      decoration: BoxDecoration(
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(2),
                                                        gradient:
                                                            const LinearGradient(
                                                          colors: [
                                                            Color(0x26B0905C),
                                                            _goldAccent,
                                                            Color(0x26B0905C),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(height: 9),
                                                    const Text(
                                                      'S K Y W O R K E R',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        letterSpacing: 2.8,
                                                        color: _brandInk,
                                                        decoration:
                                                            TextDecoration.none,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              widget.isAppLoading ? '登機準備中...' : '輕觸畫面提前進入',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: _hintColor,
                                letterSpacing: 0.4,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TwinkleStar extends StatelessWidget {
  final Alignment alignment;
  final double size;
  final double phase;

  const _TwinkleStar({
    required this.alignment,
    required this.size,
    required this.phase,
  });

  @override
  Widget build(BuildContext context) {
    final pulse = 0.55 + 0.45 * math.sin(phase);
    return Align(
      alignment: alignment,
      child: Opacity(
        opacity: pulse.clamp(0.35, 1.0),
        child: Transform.scale(
          scale: 0.8 + 0.3 * pulse,
          child: CustomPaint(
            size: Size.square(size),
            painter: const _FourPointStarPainter(Color(0xFFB0905C)),
          ),
        ),
      ),
    );
  }
}

class _FourPointStarPainter extends CustomPainter {
  final Color color;

  const _FourPointStarPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = size.width / 2;
    final ri = r * 0.28;
    final path = Path()
      ..moveTo(cx, cy - r)
      ..lineTo(cx + ri, cy - ri)
      ..lineTo(cx + r, cy)
      ..lineTo(cx + ri, cy + ri)
      ..lineTo(cx, cy + r)
      ..lineTo(cx - ri, cy + ri)
      ..lineTo(cx - r, cy)
      ..lineTo(cx - ri, cy - ri)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _FourPointStarPainter oldDelegate) =>
      oldDelegate.color != color;
}
