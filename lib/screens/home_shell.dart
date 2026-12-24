import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../state/roster_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/sky/sky_widgets.dart';
import 'calendar_screen.dart';
import 'flight_stats_screen.dart';
import 'onboarding_screen.dart';
import 'settings_screen.dart';

class HomeShell extends StatefulWidget {
  final RosterController controller;

  const HomeShell({
    super.key,
    required this.controller,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  /// Default to index 0: 飛行行事曆
  int _currentIndex = 0;

  void _switchTab(int index) {
    setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final sky = context.sky;
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        if (widget.controller.isLoading) {
          return Scaffold(
            backgroundColor: sky.canvasBg,
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SkyMascotSticker.random(seed: 11, size: 88),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: sky.accentBrand,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '載入本機班表資料庫...',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: sky.mutedText,
                        ),
                  ),
                ],
              ),
            ),
          );
        }

        if (widget.controller.needsOnboarding) {
          return OnboardingScreen(controller: widget.controller);
        }

        final rawBottomInset = MediaQuery.paddingOf(context).bottom;
        final isIos = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
        // On iOS (home indicator ~34pt), keep a slim ~12pt clearance; on Android
        // preserve the full system navigation bar height so 3-button bars never overlap.
        final bottomInset = isIos && rawBottomInset > 14
            ? (rawBottomInset - 20).clamp(10.0, 18.0)
            : rawBottomInset;

        return Scaffold(
          backgroundColor: sky.canvasBg,
          body: IndexedStack(
            index: _currentIndex,
            children: [
              CalendarScreen(
                controller: widget.controller,
                onOpenSettings: () => _switchTab(2),
              ),
              FlightStatsScreen(controller: widget.controller),
              SettingsScreen(
                controller: widget.controller,
                onSwitchToCalendar: () => _switchTab(0),
              ),
            ],
          ),
          bottomNavigationBar: ColoredBox(
            color: sky.canvasBg,
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, bottomInset + 6),
              child: Container(
                decoration: BoxDecoration(
                  color: sky.surfaceCard,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: sky.borderSubtle, width: 1),
                  boxShadow: sky.navShadow,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: MediaQuery.removePadding(
                    context: context,
                    removeTop: true,
                    removeBottom: true,
                    child: NavigationBar(
                      height: 60,
                      selectedIndex: _currentIndex,
                      onDestinationSelected: _switchTab,
                      destinations: const [
                        NavigationDestination(
                          icon: Icon(Icons.calendar_month_outlined),
                          selectedIcon: Icon(Icons.calendar_month_rounded),
                          label: '飛行行事曆',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.bar_chart_outlined),
                          selectedIcon: Icon(Icons.bar_chart_rounded),
                          label: '飛行統計',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.settings_outlined),
                          selectedIcon: Icon(Icons.settings_rounded),
                          label: '設定',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
