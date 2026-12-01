import 'package:material_ui/material_ui.dart';

import '../state/roster_controller.dart';
import 'calendar_screen.dart';
import 'code_database_screen.dart';
import 'import_roster_screen.dart';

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

        return Scaffold(
          body: IndexedStack(
            index: _currentIndex,
            children: [
              ImportRosterScreen(
                controller: widget.controller,
                onImportCompleted: () => _switchTab(1),
              ),
              CalendarScreen(controller: widget.controller),
              CodeDatabaseScreen(controller: widget.controller),
            ],
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _currentIndex,
            onDestinationSelected: _switchTab,
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.document_scanner_outlined),
                selectedIcon: Icon(Icons.document_scanner),
                label: '班表匯入',
              ),
              NavigationDestination(
                icon: Icon(Icons.calendar_month_outlined),
                selectedIcon: Icon(Icons.calendar_month),
                label: '內建行事曆',
              ),
              NavigationDestination(
                icon: Icon(Icons.flight_class_outlined),
                selectedIcon: Icon(Icons.flight_class),
                label: '代碼資料庫',
              ),
            ],
          ),
        );
      },
    );
  }
}
