import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../data/network.dart';
import '../planner/models.dart';
import '../services/live.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'results_screen.dart';
import 'search_screen.dart';
import 'widgets.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final map = MapController();
  final app = AppState.I;

  static const quick = [
    ('Panchshil Towers, Kharadi', Icons.apartment_rounded),
    ('Infosys Phase 1, Hinjewadi', Icons.business_rounded),
    ('Phoenix Marketcity, Viman Nagar', Icons.shopping_bag_rounded),
    ('Pune Railway Station', Icons.train_rounded),
    ('Magarpatta City', Icons.business_center_rounded),
    ('Shaniwar Wada', Icons.account_balance_rounded),
  ];

  @override
  void initState() {
    super.initState();
    app.addListener(_onApp);
  }

  @override
  void dispose() {
    app.removeListener(_onApp);
    super.dispose();
  }

  void _onApp() {
    if (mounted) setState(() {});
  }

  Future<void> _pick({required bool origin}) async {
    final hit = await Navigator.push<PlaceRef>(
      context,
      MaterialPageRoute(builder: (_) => SearchScreen(forOrigin: origin)),
    );
    if (hit == null) return;
    if (hit.name == '__gps__') {
      final msg = await app.locate();
      if (msg != null && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } else if (origin) {
      app.setOrigin(hit);
    } else {
      app.setDestination(hit);
    }
    _fit();
    if (!origin && app.destination != null) _plan();
  }

  void _fit() {
    final pts = [app.origin.pos, if (app.destination != null) app.destination!.pos];
    if (pts.length == 2) {
      map.fitCamera(CameraFit.coordinates(coordinates: pts, padding: const EdgeInsets.fromLTRB(60, 300, 60, 140)));
    } else {
      map.move(pts.first, 13);
    }
  }

  void _plan() {
    app.plan();
    Navigator.push(context, MaterialPageRoute(builder: (_) => const ResultsScreen()));
  }

  void _quick(String name) {
    final p = Network.I.places.firstWhere((p) => p.name == name);
    app.setDestination(PlaceRef(p.name, p.pos));
    _fit();
    _plan();
  }

  @override
  Widget build(BuildContext context) {
    final alerts = Network.I.alerts.where((a) => !a.disputed).length;
    return Stack(children: [
      Positioned.fill(
        child: BaseMap(
          controller: map,
          center: const LatLng(18.545, 73.83),
          zoom: 11.6,
          layers: [
            ...metroLayers(labels: false),
            MarkerLayer(markers: [
              originMarker(app.origin.pos),
              if (app.destination != null) pinMarker(app.destination!.pos),
            ]),
          ],
        ),
      ),
      // Top: brand + search card
      SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
          child: Column(children: [
            Row(children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(gradient: PP.heroGradient, borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.subway_rounded, color: Colors.white, size: 20),
              ),
              const SizedBox(width: 10),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('PunekarPass', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: PP.ink, letterSpacing: -0.4)),
                Text('Metro · PMPML · Shared Auto', style: TextStyle(fontSize: 11.5, color: PP.sub.withValues(alpha: 0.9), fontWeight: FontWeight.w600)),
              ]),
              const Spacer(),
              if (LiveService.isDemoClock)
                const Tooltip(
                  message: 'Outside service hours: the demo simulates 9 AM schedules',
                  child: Tag('Demo 9 AM', color: PP.navy, icon: Icons.schedule_rounded),
                ),
            ]),
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22), boxShadow: PP.shadow(0.12)),
              padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
              child: Row(children: [
                Column(children: [
                  const Icon(Icons.radio_button_checked_rounded, size: 16, color: Color(0xFF2563EB)),
                  Container(width: 2, height: 26, color: PP.line),
                  const Icon(Icons.place_rounded, size: 18, color: PP.pink),
                ]),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(children: [
                    _field(
                      app.originIsGps ? 'My location' : app.origin.name,
                      app.origin.subtitle == 'Demo home' ? 'Demo home · tap to change' : (app.originIsGps ? 'GPS' : 'From'),
                      () => _pick(origin: true),
                    ),
                    const Divider(height: 1, color: PP.line),
                    _field(app.destination?.name ?? 'Where to?', app.destination == null ? 'Search office, mall, station…' : 'To',
                        () => _pick(origin: false),
                        bold: app.destination != null, hint: app.destination == null),
                  ]),
                ),
                IconButton(
                  tooltip: 'Swap',
                  onPressed: app.destination == null ? null : app.swap,
                  icon: const Icon(Icons.swap_vert_rounded),
                ),
              ]),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 38,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final (name, icon) in quick)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ActionChip(
                        avatar: Icon(icon, size: 16, color: PP.pink),
                        label: Text(name.split(',').first),
                        backgroundColor: Colors.white,
                        onPressed: () => _quick(name),
                      ),
                    ),
                ],
              ),
            ),
          ]),
        ),
      ),
      // Bottom: plan button + AI alerts teaser
      Positioned(
        left: 14,
        right: 14,
        bottom: 84,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (app.destination != null)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(onPressed: _plan, icon: const Icon(Icons.route_rounded), label: const Text('Plan my trip')),
            ),
          if (app.destination == null)
            Panel(
              onTap: () => app.tab.value = 1,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: PP.ai.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.auto_awesome_rounded, color: PP.ai, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('$alerts AI-detected service updates', style: const TextStyle(fontWeight: FontWeight.w800)),
                    const Text('Skipped stops & frequency changes from crew-phone GPS',
                        style: TextStyle(fontSize: 12, color: PP.sub)),
                  ]),
                ),
                const Icon(Icons.chevron_right_rounded, color: PP.sub),
              ]),
            ),
        ]),
      ),
      Positioned(
        right: 14,
        bottom: app.destination == null ? 160 : 150,
        child: FloatingActionButton.small(
          heroTag: 'locate',
          backgroundColor: Colors.white,
          onPressed: () async {
            final msg = await app.locate();
            if (msg != null && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
            map.move(app.origin.pos, 14);
          },
          child: const Icon(Icons.my_location_rounded, color: PP.navy),
        ),
      ),
    ]);
  }

  Widget _field(String title, String sub, VoidCallback onTap, {bool bold = true, bool hint = false}) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(sub, style: const TextStyle(fontSize: 11, color: PP.sub, fontWeight: FontWeight.w600)),
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15.5, fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: hint ? PP.sub : PP.ink)),
              ]),
            ),
          ]),
        ),
      );
}
