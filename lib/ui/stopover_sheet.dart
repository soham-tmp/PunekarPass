import 'package:material_ui/material_ui.dart';

import '../planner/models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'widgets.dart';

/// "Grab a coffee / gift on the way" — returns the re-planned itinerary.
Future<Itinerary?> showStopoverSheet(BuildContext context, Itinerary it, {String category = 'coffee'}) {
  return showModalBottomSheet<Itinerary>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => _StopoverSheet(it: it, initial: category),
  );
}

class _StopoverSheet extends StatefulWidget {
  final Itinerary it;
  final String initial;
  const _StopoverSheet({required this.it, required this.initial});
  @override
  State<_StopoverSheet> createState() => _StopoverSheetState();
}

class _StopoverSheetState extends State<_StopoverSheet> {
  late String cat = widget.initial;
  StopCandidate? chosen;
  int minutes = 15;

  static const cats = [
    ('coffee', 'Coffee', Icons.local_cafe_rounded),
    ('gift', 'Gift shop', Icons.card_giftcard_rounded),
    ('food', 'Food', Icons.restaurant_rounded),
    ('books', 'Books', Icons.menu_book_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final list = AppState.I.stopsAlong(widget.it, cat);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.92,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: PP.line, borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: 14),
          const Text('Add a stop on the way', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          const Text('Shops inside stations on your route, plus places near where you get off.', style: TextStyle(color: PP.sub)),
          const SizedBox(height: 14),
          Wrap(spacing: 8, children: [
            for (final (id, label, icon) in cats)
              ChoiceChip(
                selected: cat == id,
                avatar: Icon(icon, size: 16, color: cat == id ? Colors.white : PP.pink),
                label: Text(label),
                selectedColor: PP.pink,
                labelStyle: TextStyle(color: cat == id ? Colors.white : PP.ink, fontWeight: FontWeight.w700),
                showCheckmark: false,
                onSelected: (_) => setState(() {
                  cat = id;
                  chosen = null;
                }),
              ),
          ]),
          const SizedBox(height: 14),
          if (list.isEmpty)
            const Panel(child: Text('Nothing in this category along this route. Try another category.')),
          for (final c in list) ...[
            Panel(
              color: chosen == c ? PP.pink.withValues(alpha: 0.06) : null,
              onTap: () => setState(() => chosen = c),
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                CircleAvatar(
                  backgroundColor: (c.shop.inStation ? PP.pink : PP.navy).withValues(alpha: 0.1),
                  child: Icon(categoryIcon(c.shop.category), color: c.shop.inStation ? PP.pink : PP.navy),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(c.shop.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text(c.where, style: const TextStyle(fontSize: 12.5, color: PP.sub)),
                    const SizedBox(height: 4),
                    Wrap(spacing: 6, children: [
                      Tag(c.shop.inStation ? 'On route · 0 min detour' : '${(c.offRouteM / 80).ceil()} min walk', color: c.shop.inStation ? PP.ok : PP.navy),
                      if (c.shop.rating != null) Tag('★ ${c.shop.rating}', color: PP.warn),
                      if (c.shop.inStation) const Tag('Station listing', color: PP.sub) else const Tag('OpenStreetMap', color: PP.sub),
                    ]),
                  ]),
                ),
                if (chosen == c) const Icon(Icons.check_circle_rounded, color: PP.pink),
              ]),
            ),
            const SizedBox(height: 8),
          ],
          if (chosen != null) ...[
            const SizedBox(height: 8),
            const Text('How long will you stay?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              for (final m in [10, 15, 20, 30, 45])
                ChoiceChip(
                  selected: minutes == m,
                  label: Text('$m min'),
                  selectedColor: PP.navy,
                  showCheckmark: false,
                  labelStyle: TextStyle(color: minutes == m ? Colors.white : PP.ink, fontWeight: FontWeight.w700),
                  onSelected: (_) => setState(() => minutes = m),
                ),
            ]),
            const SizedBox(height: 16),
            FilledButton.icon(
              icon: const Icon(Icons.update_rounded),
              label: Text('Add stop & update ETA (+$minutes min)'),
              onPressed: () {
                final it = AppState.I.addStop(chosen!.shop, minutes);
                Navigator.pop(context, it);
              },
            ),
          ],
        ],
      ),
    );
  }
}
