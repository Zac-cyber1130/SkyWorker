import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../state/roster_controller.dart';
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
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        if (widget.controller.isLoading) {
          return const Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text('載入本機班表資料庫...'),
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
        final bottomInset =
            isIos && rawBottomInset > 14 ? (rawBottomInset - 20).clamp(10.0, 18.0) : rawBottomInset;

        return Scaffold(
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
          bottomNavigationBar: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border(
                top: BorderSide(
                  color: Theme.of(context)
                      .colorScheme
                      .outlineVariant
                      .withValues(alpha: 0.45),
                  width: 0.5,
                ),
              ),
            ),
            child: Padding(
              padding: EdgeInsets.only(top: 4, bottom: bottomInset),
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
                      selectedIcon: Icon(Icons.calendar_month),
                      label: '飛行行事曆',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.bar_chart_outlined),
                      selectedIcon: Icon(Icons.bar_chart),
                      label: '飛行統計',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.settings_outlined),
                      selectedIcon: Icon(Icons.settings),
                      label: '設定',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
