import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';

import '../data/network.dart';
import '../services/live.dart';
import '../theme.dart';
import 'how_it_works_screen.dart';
import 'widgets.dart';

class LiveScreen extends StatefulWidget {
  final bool active;
  final String? initialRoute;
  const LiveScreen({super.key, required this.active, this.initialRoute});
  static final ValueNotifier<String?> routeFocus = ValueNotifier(null);
  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  Timer? timer;
  String? route;
  final map = MapController();
  List<LiveBus> buses = [];

  @override
  void initState() {
    super.initState();
    route = widget.initialRoute;
    LiveScreen.routeFocus.addListener(_focus);
    _tick();
    _sync();
  }

  void _focus() {
    final r = LiveScreen.routeFocus.value;
    if (r == null || !Network.I.routeById.containsKey(r)) return;
    setState(() => route = r);
    _tick();
    final shape = Network.I.routeById[r]!.shape;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        map.fitCamera(CameraFit.coordinates(coordinates: shape, padding: const EdgeInsets.fromLTRB(40, 160, 40, 260)));
      } catch (_) {}
    });
  }

  @override
  void didUpdateWidget(LiveScreen old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.active && timer == null) {
      timer = Timer.periodic(const Duration(seconds: 3), (_) => _tick());
      _tick();
    } else if (!widget.active) {
      timer?.cancel();
      timer = null;
    }
  }

  void _tick() {
    if (!mounted) return;
    setState(() => buses = LiveService.buses(routeFilter: route));
  }

  @override
  void dispose() {
    timer?.cancel();
    LiveScreen.routeFocus.removeListener(_focus);
    super.dispose();
  }

  void _showBus(LiveBus b) {
    final r = Network.I.routeById[b.routeId]!;
    final alerts = Network.I.alertsForRoute(b.routeId);
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: PP.bus, borderRadius: BorderRadius.circular(12)),
                child: Text(b.routeId, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 20)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('towards ${b.towards}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                  Text('${b.plate} · ${r.source}', style: const TextStyle(color: PP.sub, fontSize: 12)),
                ]),
              ),
            ]),
            const SizedBox(height: 16),
            _row(Icons.place_rounded, 'Next stop', '${b.nextStop} · ~${b.etaNextMin} min'),
            _row(Icons.schedule_rounded, 'Status', b.delayMin == 0 ? 'On time' : '${b.delayMin} min late'),
            _row(Icons.people_alt_rounded, 'Occupancy', '${b.occupancyPct}% (${b.occupancyPct > 80 ? 'crowded' : b.occupancyPct > 50 ? 'some seats' : 'seats available'})'),
            _row(
              Icons.phone_android_rounded,
              'Tracking',
              switch (b.tracking) {
                Tracking.crewBoth => 'Driver ✓ + Conductor ✓ phones · ping ${ago(b.lastPingSec)}',
                Tracking.crewOne => 'Conductor phone ✓ (driver offline) · ping ${ago(b.lastPingSec)}',
                Tracking.inferred => 'Inferred from duty-hour phone GPS (trip QR not scanned)',
              },
            ),
            if (alerts.isNotEmpty) ...[const SizedBox(height: 8), for (final a in alerts) AlertTile(a, compact: true)],
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.do_not_disturb_on_outlined, color: PP.danger),
                  label: const Text("Bus didn't stop"),
                  onPressed: () {
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('Thanks! Your report is added as evidence for the AI stop-service model.')));
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.groups_rounded),
                  label: const Text('Too crowded'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Thanks! Crowding report shared.')));
                  },
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _row(IconData i, String k, String v) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(i, size: 18, color: PP.sub),
          const SizedBox(width: 10),
          SizedBox(width: 82, child: Text(k, style: const TextStyle(color: PP.sub, fontWeight: FontWeight.w600))),
          Expanded(child: Text(v, style: const TextStyle(fontWeight: FontWeight.w700))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final net = Network.I;
    final routes = route == null ? net.busRoutes : [net.routeById[route]!];
    final tracked = buses.where((b) => b.tracking != Tracking.inferred).length;
    return Stack(children: [
      Positioned.fill(
        child: BaseMap(
          controller: map,
          zoom: 11.4,
          layers: [
            ...metroLayers(opacity: 0.35),
            PolylineLayer(polylines: [
              for (final r in routes) Polyline(points: r.shape, color: PP.bus.withValues(alpha: route == null ? 0.35 : 0.8), strokeWidth: route == null ? 3 : 5),
            ]),
            if (route != null)
              MarkerLayer(markers: [
                for (final s in net.routeById[route]!.stops)
                  Marker(
                    point: s.pos,
                    width: 12,
                    height: 12,
                    child: Container(
                      decoration: BoxDecoration(
                        color: net.stopSkipped(route!, s.name) ? PP.danger : Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: PP.bus, width: 2.5),
                      ),
                    ),
                  ),
              ]),
            MarkerLayer(markers: [
              for (final b in buses)
                Marker(
                  point: b.pos,
                  width: 62,
                  height: 26,
                  child: GestureDetector(onTap: () => _showBus(b), child: _BusMarker(b)),
                ),
            ]),
          ],
        ),
      ),
      SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
          child: Column(children: [
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), boxShadow: PP.shadow(0.12)),
              child: Row(children: [
                const _Pulse(),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${buses.length} PMPML buses live', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                    Text('$tracked tracked by crew phones · ${buses.length - tracked} inferred',
                        style: const TextStyle(color: PP.sub, fontSize: 12)),
                  ]),
                ),
                IconButton(
                  tooltip: 'How live tracking works',
                  icon: const Icon(Icons.info_outline_rounded, color: PP.ai),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HowItWorksScreen())),
                ),
              ]),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 38,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: const Text('All routes'),
                    selected: route == null,
                    showCheckmark: false,
                    selectedColor: PP.navy,
                    labelStyle: TextStyle(color: route == null ? Colors.white : PP.ink, fontWeight: FontWeight.w700),
                    onSelected: (_) {
                      setState(() => route = null);
                      _tick();
                    },
                  ),
                ),
                for (final r in net.busRoutes)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(r.id),
                      avatar: net.alertsForRoute(r.id).isNotEmpty ? const Icon(Icons.auto_awesome_rounded, size: 14, color: PP.ai) : null,
                      selected: route == r.id,
                      showCheckmark: false,
                      selectedColor: PP.bus,
                      labelStyle: TextStyle(color: route == r.id ? Colors.white : PP.ink, fontWeight: FontWeight.w800),
                      onSelected: (_) {
                        LiveScreen.routeFocus.value = null;
                        LiveScreen.routeFocus.value = r.id;
                      },
                    ),
                  ),
              ]),
            ),
          ]),
        ),
      ),
      DraggableScrollableSheet(
        initialChildSize: 0.28,
        minChildSize: 0.12,
        maxChildSize: 0.8,
        builder: (context, scroll) => Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
            boxShadow: PP.shadow(0.15),
          ),
          child: ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 100),
            children: [
              Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: PP.line, borderRadius: BorderRadius.circular(2)))),
              const SizedBox(height: 10),
              Row(children: [
                const Text('AI service updates', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                const SizedBox(width: 8),
                const AiBadge(text: 'auto-published'),
                const Spacer(),
                Text('${net.alerts.where((a) => !a.disputed).length}', style: const TextStyle(fontWeight: FontWeight.w900, color: PP.ai)),
              ]),
              const Text('Detected from crew-phone GPS traces + commuter reports. No manual updates needed.',
                  style: TextStyle(color: PP.sub, fontSize: 12.5)),
              const SizedBox(height: 10),
              for (final a in net.alerts.where((a) => route == null || a.routeId == route)) ...[
                Opacity(
                  opacity: a.disputed ? 0.45 : 1,
                  child: AlertTile(a, onDispute: a.disputed
                      ? null
                      : () {
                          setState(() => a.disputed = true);
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                              content: Text('Flagged for the PMPML ops desk. Trip plans ignore this update until it is re-confirmed.')));
                        }),
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ),
    ]);
  }
}

class _BusMarker extends StatelessWidget {
  final LiveBus b;
  const _BusMarker(this.b);

  @override
  Widget build(BuildContext context) {
    final c = switch (b.tracking) {
      Tracking.crewBoth => PP.ok,
      Tracking.crewOne => const Color(0xFF65A30D),
      Tracking.inferred => PP.warn,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: PP.bus,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: PP.shadow(0.25),
      ),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Transform.rotate(angle: b.heading * math.pi / 180, child: const Icon(Icons.navigation_rounded, size: 11, color: Colors.white)),
        Flexible(
          child: Text(b.routeId,
              maxLines: 1, overflow: TextOverflow.clip, style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w900)),
        ),
        const SizedBox(width: 2),
        Container(width: 6, height: 6, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
      ]),
    );
  }
}

class _Pulse extends StatefulWidget {
  const _Pulse();
  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: c,
        builder: (_, _) => Stack(alignment: Alignment.center, children: [
          Container(
            width: 14 + 14 * c.value,
            height: 14 + 14 * c.value,
            decoration: BoxDecoration(color: PP.ok.withValues(alpha: 0.35 * (1 - c.value)), shape: BoxShape.circle),
          ),
          Container(width: 12, height: 12, decoration: const BoxDecoration(color: PP.ok, shape: BoxShape.circle)),
        ]),
      );
}
