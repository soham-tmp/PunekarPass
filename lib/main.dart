import 'package:material_ui/material_ui.dart';

import 'data/network.dart';
import 'services/tickets.dart';
import 'theme.dart';
import 'ui/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Network.load();
  await TicketStore.I.load();
  runApp(const PunekarPassApp());
}

class PunekarPassApp extends StatelessWidget {
  const PunekarPassApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PunekarPass',
      debugShowCheckedModeBanner: false,
      theme: PP.theme(),
      // On wide screens (laptop demo) render the app in a phone-width column.
      builder: (context, child) {
        final w = MediaQuery.sizeOf(context).width;
        if (w <= 640) return child!;
        return ColoredBox(
          color: const Color(0xFF15122E),
          child: Center(
            child: Container(
              width: 430,
              margin: const EdgeInsets.symmetric(vertical: 16),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(32),
                boxShadow: [BoxShadow(color: PP.pink.withValues(alpha: 0.25), blurRadius: 60, spreadRadius: 4)],
              ),
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(size: Size(430, MediaQuery.sizeOf(context).height - 32)),
                child: child!,
              ),
            ),
          ),
        );
      },
      home: const Shell(),
    );
  }
}
