import 'package:material_ui/material_ui.dart';

import '../core/geo.dart';
import '../planner/models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'itinerary_screen.dart';
import 'widgets.dart';

class ResultsScreen extends StatefulWidget {
  const ResultsScreen({super.key});
  @override
  State<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends State<ResultsScreen> {
  final app = AppState.I;

  @override
  void initState() {
    super.initState();
    app.addListener(_l);
  }

  @override
  void dispose() {
    app.removeListener(_l);
    super.dispose();
  }

  void _l() => mounted ? setState(() {}) : null;

  Future<void> _pickTime() async {
    final now = app.departTime;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(now));
    if (t == null) return;
    app.leaveAt = DateTime(now.year, now.month, now.day, t.hour, t.minute);
    app.plan();
  }

  @override
  Widget build(BuildContext context) {
    final r = app.results;
    return Scaffold(
      appBar: AppBar(title: const Text('Trip options')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
        children: [
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.radio_button_checked_rounded, size: 14, color: Color(0xFF2563EB)),
                const SizedBox(width: 8),
                Expanded(child: Text(app.origin.name, style: const TextStyle(fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis)),
              ]),
              const SizedBox(height: 6),
              Row(children: [
                const Icon(Icons.place_rounded, size: 16, color: PP.pink),
                const SizedBox(width: 6),
                Expanded(
                    child: Text(app.destination?.name ?? '',
                        style: const TextStyle(fontWeight: FontWeight.w800), overflow: TextOverflow.ellipsis)),
              ]),
              const SizedBox(height: 10),
              Wrap(spacing: 8, children: [
                ActionChip(
                  avatar: const Icon(Icons.schedule_rounded, size: 16),
                  label: Text(app.leaveAt == null ? 'Leave now (${fmtTime(app.departTime)})' : 'Leave at ${fmtTime(app.leaveAt!)}'),
                  onPressed: _pickTime,
                ),
                if (app.leaveAt != null)
                  ActionChip(
                    label: const Text('Now'),
                    onPressed: () {
                      app.leaveAt = null;
                      app.plan();
                    },
                  ),
              ]),
            ]),
          ),
          const SizedBox(height: 14),
          if (r.isEmpty)
            const Panel(child: Text('No route found within walking distance of the network. Try a nearby landmark.')),
          for (final it in r) ...[
            ItineraryCard(it, onTap: () {
              app.select(it);
              Navigator.push(context, MaterialPageRoute(builder: (_) => ItineraryScreen(it: it)));
            }),
            const SizedBox(height: 12),
          ],
          if (r.length > 1 && r.any((i) => i.hasAuto) && r.any((i) => !i.hasAuto && i.hasBus)) _autoInsight(r),
        ],
      ),
    );
  }

  Widget _autoInsight(List<Itinerary> r) {
    final auto = r.firstWhere((i) => i.hasAuto);
    final bus = r.firstWhere((i) => !i.hasAuto && i.hasBus);
    final saved = ((bus.durationSec - auto.durationSec) / 60).round();
    if (saved < 5) return const SizedBox.shrink();
    return Panel(
      color: const Color(0xFFFFFBEB),
      child: Row(children: [
        const Icon(Icons.electric_rickshaw_rounded, color: PP.autoDark, size: 30),
        const SizedBox(width: 12),
        Expanded(
          child: Text('Last-mile shared auto saves you $saved min over the bus option today.',
              style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
      ]),
    );
  }
}

class ItineraryCard extends StatelessWidget {
  final Itinerary it;
  final VoidCallback? onTap;
  const ItineraryCard(this.it, {super.key, this.onTap});

  @override
  Widget build(BuildContext context) {
    final firstTransit = it.legs.where((l) => l.isTransit).firstOrNull;
    return Panel(
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          for (final t in it.tags)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Tag(t,
                  color: switch (t) {
                    'Fastest' => PP.ok,
                    'Cheapest' => PP.navy,
                    'Shared auto' => const Color(0xFFB45309),
                    'With stop' => PP.ai,
                    _ => PP.sub,
                  }),
            ),
          const Spacer(),
          Text('₹${it.fare}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
        ]),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(fmtDur(it.durationSec), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: -0.5)),
          const SizedBox(width: 10),
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text('${fmtTime(it.start)} – ${fmtTime(it.end)}', style: const TextStyle(color: PP.sub, fontWeight: FontWeight.w600)),
          ),
        ]),
        const SizedBox(height: 10),
        LegStrip(it),
        const SizedBox(height: 10),
        Row(children: [
          const Icon(Icons.directions_walk_rounded, size: 15, color: PP.sub),
          Text(' ${fmtDist(it.walkM)} walk', style: const TextStyle(fontSize: 12.5, color: PP.sub)),
          const SizedBox(width: 12),
          const Icon(Icons.sync_alt_rounded, size: 15, color: PP.sub),
          Text(' ${it.transfers} change${it.transfers == 1 ? '' : 's'}', style: const TextStyle(fontSize: 12.5, color: PP.sub)),
          const Spacer(),
          if (firstTransit != null)
            Text('${firstTransit.mode == Mode.auto ? 'Auto' : 'Next'} ${fmtTime(firstTransit.depart)}',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: PP.ok)),
        ]),
        if (it.alerts.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(children: [
            const Icon(Icons.warning_amber_rounded, size: 16, color: PP.warn),
            const SizedBox(width: 6),
            Expanded(
              child: Text(it.alerts.first.title,
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF9A3412)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
            ),
            const AiBadge(text: 'AI'),
          ]),
        ],
      ]),
    );
  }
}
