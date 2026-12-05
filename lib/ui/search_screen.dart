import 'dart:async';

import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../planner/models.dart';
import '../services/geocoder.dart';
import '../state/app_state.dart';
import '../theme.dart';

class SearchScreen extends StatefulWidget {
  final bool forOrigin;
  const SearchScreen({super.key, required this.forOrigin});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final ctl = TextEditingController();
  List<SearchHit> local = [];
  List<SearchHit> remote = [];
  bool loading = false;
  Timer? _deb;

  @override
  void initState() {
    super.initState();
    local = Geocoder.local('', limit: 0);
  }

  @override
  void dispose() {
    _deb?.cancel();
    ctl.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    setState(() {
      local = q.trim().isEmpty ? [] : Geocoder.local(q);
      remote = [];
    });
    _deb?.cancel();
    if (q.trim().length >= 3) {
      _deb = Timer(const Duration(milliseconds: 650), () async {
        setState(() => loading = true);
        final r = await Geocoder.nominatim('$q, Pune');
        if (!mounted || ctl.text != q) return;
        setState(() {
          remote = r.where((h) => !local.any((l) => l.name.toLowerCase() == h.name.toLowerCase())).toList();
          loading = false;
        });
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = ctl.text.trim();
    return Scaffold(
      appBar: AppBar(title: Text(widget.forOrigin ? 'Starting point' : 'Where to?')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            controller: ctl,
            autofocus: true,
            onChanged: _onChanged,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: 'Office, mall, metro station, area…',
              suffixIcon: loading
                  ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)))
                  : null,
            ),
          ),
        ),
        Expanded(
          child: ListView(children: [
            if (widget.forOrigin && q.isEmpty) ...[
              ListTile(
                leading: const CircleAvatar(backgroundColor: Color(0x1A2563EB), child: Icon(Icons.my_location_rounded, color: Color(0xFF2563EB))),
                title: const Text('Use my current location', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('GPS (falls back to demo location outside Pune)'),
                onTap: () => Navigator.pop(context, const PlaceRef('__gps__', LatLng(0, 0))),
              ),
              ListTile(
                leading: const CircleAvatar(backgroundColor: Color(0x1AF91C91), child: Icon(Icons.home_rounded, color: PP.pink)),
                title: const Text('Balewadi Phata, Baner', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Demo home · 400 m from Balewadi Phata Metro'),
                onTap: () => Navigator.pop(context, AppState.demoHome),
              ),
              const Divider(),
            ],
            if (q.isEmpty) ...[
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Text('POPULAR', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: PP.sub, letterSpacing: 1)),
              ),
              for (final n in ['Panchshil Towers', 'EON IT Park', 'Hinjewadi', 'Phoenix', 'Pune Railway', 'Magarpatta', 'District Court'])
                ...Geocoder.local(n, limit: 1).map(_tile),
            ],
            ...local.map(_tile),
            if (remote.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text('MORE PLACES (OpenStreetMap)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: PP.sub, letterSpacing: 1)),
              ),
              ...remote.map(_tile),
            ],
            if (q.isNotEmpty && local.isEmpty && remote.isEmpty && !loading)
              const Padding(padding: EdgeInsets.all(24), child: Text('No matches yet — try another spelling.', textAlign: TextAlign.center)),
          ]),
        ),
      ]),
    );
  }

  Widget _tile(SearchHit h) {
    final (icon, color) = switch (h.type) {
      'metro' => (Icons.subway_rounded, PP.pink),
      'office' => (Icons.business_rounded, PP.navy),
      'mall' => (Icons.shopping_bag_rounded, PP.purple),
      'transit' => (Icons.directions_bus_rounded, PP.bus),
      'landmark' => (Icons.account_balance_rounded, PP.warn),
      _ => (Icons.place_rounded, PP.sub),
    };
    return ListTile(
      leading: CircleAvatar(backgroundColor: color.withValues(alpha: 0.1), child: Icon(icon, color: color, size: 20)),
      title: Text(h.name, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(h.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: () => Navigator.pop(context, h.ref),
    );
  }
}
