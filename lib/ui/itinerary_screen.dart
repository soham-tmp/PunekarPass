import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../core/geo.dart';
import '../core/lang.dart';
import '../data/network.dart';
import '../planner/models.dart';
import '../services/ai.dart';
import '../services/live.dart';
import '../services/speech.dart';
import '../services/walking.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'checkout_screen.dart';
import 'language_picker.dart';
import 'stopover_sheet.dart';
import 'widgets.dart';

class ItineraryScreen extends StatefulWidget {
  final Itinerary it;
  const ItineraryScreen({super.key, required this.it});
  @override
  State<ItineraryScreen> createState() => _ItineraryScreenState();
}

class _ItineraryScreenState extends State<ItineraryScreen> {
  late Itinerary it = widget.it;
  final Map<int, List<LatLng>> walkPaths = {};
  final Map<int, List<String>> walkSteps = {};
  String? narration;
  AppLang? narrationLang;
  bool narrating = false;
  final map = MapController();

  @override
  void initState() {
    super.initState();
    _loadWalks();
  }

  Future<void> _loadWalks() async {
    for (var i = 0; i < it.legs.length; i++) {
      final l = it.legs[i];
      if (l.mode != Mode.walk || l.distanceM < 60) continue;
      final r = await Walking.route(l.from, l.to);
      if (!mounted || r == null) continue;
      setState(() {
        walkPaths[i] = r.path;
        walkSteps[i] = r.steps;
      });
    }
  }

  List<LatLng> get _allPts => [for (final l in it.legs) ...l.path];

  Future<void> _explain() async {
    final lang = await pickLanguage(context, current: AppState.I.lastAssistantLang, title: 'Explain the route in…');
    if (lang == null) return;
    AppState.I.lastAssistantLang = lang;
    setState(() {
      narrating = true;
      narrationLang = lang;
    });
    try {
      final t = await AI.narrate(it, lang);
      if (!mounted) return;
      setState(() => narration = t);
      Speech.I.say(t, lang);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(lang.aiDown)));
    } finally {
      if (mounted) setState(() => narrating = false);
    }
  }

  Future<void> _addStop() async {
    final n = await showStopoverSheet(context, it);
    if (n != null && mounted) {
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => ItineraryScreen(it: n)));
    }
  }

  @override
  void dispose() {
    Speech.I.stopSpeaking();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CustomScrollView(slivers: [
        SliverAppBar(
          pinned: true,
          expandedHeight: 300,
          backgroundColor: PP.bg,
          leading: Padding(
            padding: const EdgeInsets.all(6),
            child: CircleAvatar(backgroundColor: Colors.white, child: BackButton(color: PP.ink, onPressed: () => Navigator.pop(context))),
          ),
          flexibleSpace: FlexibleSpaceBar(
            background: BaseMap(
              controller: map,
              fit: CameraFit.coordinates(coordinates: _allPts, padding: const EdgeInsets.fromLTRB(40, 70, 40, 30)),
              layers: [...metroLayers(opacity: 0.25), ...itineraryLayers(it, walkPaths: walkPaths)],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _summary(),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _addStop,
                    icon: const Icon(Icons.local_cafe_rounded, size: 18),
                    label: Text(it.stopover == null ? 'Add a stop' : 'Change stop'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: narrating ? null : _explain,
                    icon: narrating
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.record_voice_over_rounded, size: 18, color: PP.ai),
                    label: const Text('Explain (AI)'),
                  ),
                ),
              ]),
              if (narration != null) ...[
                const SizedBox(height: 12),
                Panel(
                  color: const Color(0xFFF5F3FF),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      AiBadge(text: 'Gemini · ${narrationLang?.native ?? ''}'),
                      const Spacer(),
                      ValueListenableBuilder<bool>(
                        valueListenable: Speech.I.speaking,
                        builder: (_, s, _) => IconButton(
                          icon: Icon(s ? Icons.stop_circle_rounded : Icons.volume_up_rounded, color: PP.ai),
                          onPressed: () => s ? Speech.I.stopSpeaking() : Speech.I.say(narration!, narrationLang!),
                        ),
                      ),
                    ]),
                    Text(narration!, style: const TextStyle(height: 1.5, fontSize: 14)),
                  ]),
                ),
              ],
              if (it.alerts.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final a in {...it.alerts}) ...[AlertTile(a, compact: true), const SizedBox(height: 8)],
              ],
              const SizedBox(height: 16),
              const Text('Step by step', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
            ]),
          ),
        ),
        SliverList.builder(
          itemCount: it.legs.length + 1,
          itemBuilder: (_, i) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: i == it.legs.length ? _arrival() : _StepTile(leg: it.legs[i], index: i, walkSteps: walkSteps[i]),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 130)),
      ]),
      bottomSheet: Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: SafeArea(
          top: false,
          child: Row(children: [
            Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('₹${it.fare}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
              Text('${_ticketCount()} tickets · one payment', style: const TextStyle(fontSize: 12, color: PP.sub)),
            ]),
            const SizedBox(width: 14),
            Expanded(
              child: FilledButton.icon(
                onPressed: it.fare == 0
                    ? null
                    : () => Navigator.push(context, MaterialPageRoute(builder: (_) => CheckoutScreen(it: it))),
                icon: const Icon(Icons.qr_code_2_rounded),
                label: const Text('Buy all tickets'),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  int _ticketCount() => it.legs.where((l) => l.fare > 0).length;

  Widget _summary() => Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(fmtDur(it.durationSec), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: -0.6)),
            Text('${fmtTime(it.start)} → ${fmtTime(it.end)}  ·  ${fmtDist(it.distanceM)}',
                style: const TextStyle(color: PP.sub, fontWeight: FontWeight.w600)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Wrap(spacing: 4, children: [for (final t in it.tags) Tag(t, color: t == 'With stop' ? PP.ai : PP.ok)]),
          const SizedBox(height: 4),
          Text('${fmtDist(it.walkM)} walking', style: const TextStyle(fontSize: 12, color: PP.sub)),
        ]),
      ]);

  Widget _arrival() => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(children: [
          const SizedBox(width: 4),
          const Icon(Icons.flag_circle_rounded, color: PP.pink, size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Arrive · ${fmtTime(it.end)}', style: const TextStyle(fontWeight: FontWeight.w800, color: PP.sub, fontSize: 12.5)),
              Text(it.legs.last.toName, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            ]),
          ),
        ]),
      );
}

class _StepTile extends StatefulWidget {
  final Leg leg;
  final int index;
  final List<String>? walkSteps;
  const _StepTile({required this.leg, required this.index, this.walkSteps});
  @override
  State<_StepTile> createState() => _StepTileState();
}

class _StepTileState extends State<_StepTile> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final l = widget.leg;
    final color = switch (l.mode) {
      Mode.walk || Mode.transfer => PP.walk,
      Mode.stopover => PP.ai,
      _ => l.color ?? PP.navy,
    };
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 52,
          child: Column(children: [
            Text(fmtTime(l.depart).replaceAll(' AM', '').replaceAll(' PM', ''),
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
            const SizedBox(height: 4),
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: Icon(modeIcon(l.mode), color: l.mode == Mode.auto ? PP.autoDark : Colors.white, size: 17),
            ),
            Expanded(
              child: Container(
                width: l.isTransit ? 6 : 3,
                margin: const EdgeInsets.symmetric(vertical: 2),
                decoration: BoxDecoration(color: l.isTransit ? color : PP.line, borderRadius: BorderRadius.circular(3)),
              ),
            ),
          ]),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 18, top: 2),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: _content(l)),
          ),
        ),
      ]),
    );
  }

  TextStyle get _t => const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5);
  TextStyle get _s => const TextStyle(color: PP.sub, fontSize: 13, height: 1.35);

  Widget _bullet(IconData icon, String text, {Color color = PP.sub, bool bold = false}) => Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 6),
          Expanded(child: Text(text, style: _s.copyWith(color: bold ? PP.ink : PP.sub, fontWeight: bold ? FontWeight.w700 : null))),
        ]),
      );

  List<Widget> _content(Leg l) {
    switch (l.mode) {
      case Mode.walk:
        final dir = compass(bearing(l.from, l.to));
        final steps = widget.walkSteps;
        return [
          Text('Walk ${fmtDist(l.distanceM)} to ${l.toName}', style: _t),
          Text('About ${fmtDur(l.rideSec)} · head $dir', style: _s),
          if (steps != null && steps.isNotEmpty) ...[
            InkWell(
              onTap: () => setState(() => expanded = !expanded),
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(expanded ? 'Hide directions' : 'Show turn-by-turn (${steps.length})',
                    style: const TextStyle(color: PP.pink, fontWeight: FontWeight.w700, fontSize: 13)),
              ),
            ),
            if (expanded) for (final s in steps) _bullet(Icons.turn_right_rounded, s),
          ],
        ];
      case Mode.transfer:
        return [
          Text('Change at ${l.fromName.replaceAll(' Metro', '')}', style: _t),
          Text('${fmtDur(l.rideSec)} · ${l.note ?? ''}', style: _s),
        ];
      case Mode.stopover:
        final s = l.shop!;
        return [
          Row(children: [Flexible(child: Text(s.name, style: _t)), const SizedBox(width: 6), const AiBadge(text: 'Stop')]),
          Text(s.inStation ? '${s.stationName} Metro · ${s.location}' : 'Near the route${s.location.isNotEmpty ? ' · ${s.location}' : ''}',
              style: _s),
          _bullet(Icons.timer_outlined, 'Stay ${l.dwellMin} min — resume at ${fmtTime(l.arrive)}', bold: true, color: PP.ai),
          if (s.inStation) _bullet(Icons.info_outline_rounded, 'You exit the paid area for this stop — a fresh metro QR for the rest of the ride is included in your tickets.'),
        ];
      case Mode.metro:
        final line = Network.I.lineById[l.routeId]!;
        return [
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
            Text('Board ${line.name}', style: _t),
            Tag(line.short, color: line.color),
          ]),
          Text('at ${l.fromName} · towards ${l.headsign}', style: _s.copyWith(color: PP.ink, fontWeight: FontWeight.w600)),
          _bullet(Icons.signpost_outlined, 'Go to the platform marked "towards ${l.headsign}"'),
          _bullet(Icons.schedule_rounded, 'Next trains ${l.departures.map((d) => fmtTime(d.time)).join(' · ')}', bold: true, color: PP.ok),
          _bullet(Icons.timelapse_rounded, 'Ride ${l.stops} stop${l.stops == 1 ? '' : 's'} · ${fmtDur(l.rideSec)}'),
          InkWell(
            onTap: () => setState(() => expanded = !expanded),
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(expanded ? 'Hide stations' : 'Show ${l.stops} stations',
                  style: TextStyle(color: line.color, fontWeight: FontWeight.w700, fontSize: 13)),
            ),
          ),
          if (expanded)
            for (final n in l.stopNames.skip(1)) _bullet(Icons.circle, n, color: line.color),
          _bullet(Icons.logout_rounded, 'Get off at ${l.toName}${l.fare > 0 ? ' · ₹${l.fare}' : ''}', bold: true, color: PP.ink),
        ];
      case Mode.bus:
        final d = l.departures.first;
        return [
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
            Text('PMPML bus ${l.label}', style: _t),
            Tag('towards ${l.headsign}', color: PP.bus),
          ]),
          Text('Board at ${l.fromName} stop', style: _s.copyWith(color: PP.ink, fontWeight: FontWeight.w600)),
          _bullet(Icons.sensors_rounded,
              'Next bus ${fmtTime(d.time.add(Duration(minutes: d.delayMin)))}${d.delayMin > 0 ? ' (live: ${d.delayMin} min late)' : ' (live: on time)'} · crew-phone tracked',
              bold: true,
              color: PP.ok),
          if (l.departures.length > 1)
            _bullet(Icons.schedule_rounded, 'Then ${l.departures.skip(1).map((d) => fmtTime(d.time)).join(' · ')}'),
          _bullet(Icons.timelapse_rounded, 'Ride ${l.stops} stop${l.stops == 1 ? '' : 's'} · ${fmtDur(l.rideSec)}'),
          if (l.note != null) _bullet(Icons.auto_awesome_rounded, l.note!, color: PP.ai, bold: true),
          _bullet(Icons.logout_rounded, 'Get off at ${l.toName} · ₹${l.fare}', bold: true, color: PP.ink),
        ];
      case Mode.auto:
        final r = l.autoRoute!;
        final q = LiveService.autoQueue(r.id);
        return [
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
            Text('Shared auto ${r.id}', style: _t),
            const Tag('PMPML partner', color: Color(0xFFB45309)),
          ]),
          Text('${r.hub.name} · ${r.name}', style: _s.copyWith(color: PP.ink, fontWeight: FontWeight.w600)),
          _bullet(Icons.event_seat_rounded, 'Now boarding ${q.plate}: ${q.seatsFilled}/${q.seats} seats · leaves when full (≤ ${q.leavesInMin + 2} min)',
              bold: true, color: PP.ok),
          _bullet(Icons.directions_walk_rounded, 'Walk to the PMPML shared-auto bay outside the station exit'),
          _bullet(Icons.route_rounded, 'Fixed route: ${r.drops.map((d) => d.name).join(' → ')}'),
          _bullet(Icons.logout_rounded, 'Your drop: ${l.toName} · ₹${l.fare}/seat', bold: true, color: PP.ink),
        ];
    }
  }
}
