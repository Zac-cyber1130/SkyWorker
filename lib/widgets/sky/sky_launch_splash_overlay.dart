import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Native (iOS / Android) launch splash overlay that plays the 4-second
/// straight-climb SkyStar Crew × "Welcome aboard" animated WebP.
///
/// Behavior mirrors the Web HTML splash in `web/index.html`:
/// - Guarantees at least [minDisplayDuration] (default 3.6s) so users see the
///   full upward flight and "Welcome aboard" reveal.
/// - Allows tapping anywhere on the screen to enter early once [isAppLoading]
///   becomes `false` (or queues early exit if tapped while still loading).
/// - Smoothly fades out and unmounts from the tree once dismissed.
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

class _SkyLaunchSplashOverlayState extends State<SkyLaunchSplashOverlay> {
  static const Color _splashBg = Color(0xFFF7F5F2);
  static const Color _hintColor = Color(0xFF8A7A66);
  static const Duration _fadeDuration = Duration(milliseconds: 350);

  Timer? _minTimer;
  Timer? _removeTimer;
  bool _minDurationElapsed = false;
  bool _userRequestedSkip = false;
  bool _fadingOut = false;
  bool _removed = false;

  @override
  void initState() {
    super.initState();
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
                                child: Image.asset(
                                  'assets/splash_welcome_aboard.webp',
                                  fit: BoxFit.contain,
                                  gaplessPlayback: true,
                                  errorBuilder: (_, _, _) => const Center(
                                    child: Text(
                                      'Welcome aboard',
                                      style: TextStyle(
                                        fontSize: 24,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF1D2733),
                                      ),
                                    ),
                                  ),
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
