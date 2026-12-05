import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import '../theme.dart';
import 'assistant_sheet.dart';
import 'home_screen.dart';
import 'live_screen.dart';
import 'tickets_screen.dart';
import 'translate_screen.dart';

class Shell extends StatelessWidget {
  const Shell({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppState.I;
    return ValueListenableBuilder<int>(
      valueListenable: app.tab,
      builder: (context, tab, _) => Scaffold(
        body: IndexedStack(
          index: tab,
          children: [
            const HomeScreen(),
            LiveScreen(active: tab == 1),
            TranslateScreen(active: tab == 2),
            const TicketsScreen(),
          ],
        ),
        floatingActionButton: tab == 2 ? null : AssistantFab(compact: tab != 0),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (i) => app.tab.value = i,
          destinations: const [
            NavigationDestination(icon: Icon(Icons.route_outlined), selectedIcon: Icon(Icons.route_rounded, color: PP.pink), label: 'Plan'),
            NavigationDestination(
                icon: Icon(Icons.sensors_outlined), selectedIcon: Icon(Icons.sensors_rounded, color: PP.pink), label: 'Live'),
            NavigationDestination(
                icon: Icon(Icons.translate_outlined), selectedIcon: Icon(Icons.translate_rounded, color: PP.pink), label: 'Translate'),
            NavigationDestination(
                icon: Icon(Icons.confirmation_number_outlined),
                selectedIcon: Icon(Icons.confirmation_number_rounded, color: PP.pink),
                label: 'Tickets'),
          ],
        ),
      ),
    );
  }
}

class AssistantFab extends StatelessWidget {
  final bool compact;
  const AssistantFab({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => openAssistant(context),
      child: Container(
        height: compact ? 56 : 60,
        width: compact ? 56 : null,
        padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 18),
        decoration: BoxDecoration(
          gradient: PP.heroGradient,
          borderRadius: BorderRadius.circular(30),
          boxShadow: [BoxShadow(color: PP.pink.withValues(alpha: 0.45), blurRadius: 20, offset: const Offset(0, 8))],
        ),
        child: compact
            ? const Icon(Icons.auto_awesome_rounded, color: Colors.white)
            : const Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.auto_awesome_rounded, color: Colors.white),
          SizedBox(width: 8),
          Text('Ask Saathi', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
          SizedBox(width: 6),
          Icon(Icons.mic_rounded, color: Colors.white70, size: 20),
        ]),
      ),
    );
  }
}
