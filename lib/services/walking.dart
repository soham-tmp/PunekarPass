import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

class WalkRoute {
  final List<LatLng> path;
  final List<String> steps;
  final double distance;
  WalkRoute(this.path, this.steps, this.distance);
}

/// Turn-by-turn walking directions from the free FOSSGIS OSRM foot router.
class Walking {
  static final Map<String, WalkRoute?> _cache = {};

  static Future<WalkRoute?> route(LatLng a, LatLng b) async {
    final key = '${a.latitude.toStringAsFixed(5)},${a.longitude.toStringAsFixed(5)}>${b.latitude.toStringAsFixed(5)},${b.longitude.toStringAsFixed(5)}';
    if (_cache.containsKey(key)) return _cache[key];
    try {
      final uri = Uri.parse('https://routing.openstreetmap.de/routed-foot/route/v1/foot/'
          '${a.longitude},${a.latitude};${b.longitude},${b.latitude}?overview=full&geometries=geojson&steps=true');
      final res = await http.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return _cache[key] = null;
      final j = jsonDecode(res.body);
      final r = j['routes'][0];
      final path = [for (final c in r['geometry']['coordinates']) LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble())];
      final steps = <String>[];
      for (final leg in r['legs']) {
        for (final s in leg['steps']) {
          final m = s['maneuver'];
          final type = m['type'] as String? ?? '';
          final mod = (m['modifier'] as String? ?? '').replaceAll('uturn', 'U-turn');
          final name = (s['name'] as String? ?? '').trim();
          final dist = (s['distance'] as num).round();
          final onto = name.isEmpty ? '' : ' onto $name';
          String text;
          switch (type) {
            case 'depart':
              text = 'Head ${_dirWord(m['bearing_after'])}${name.isEmpty ? '' : ' on $name'}';
            case 'arrive':
              text = 'Arrive at destination';
            case 'turn':
            case 'end of road':
            case 'fork':
              text = 'Turn $mod$onto';
            case 'continue':
            case 'new name':
              text = 'Continue $mod$onto'.replaceAll('  ', ' ');
            case 'roundabout':
            case 'rotary':
              text = 'Take the roundabout$onto';
            default:
              text = '${type[0].toUpperCase()}${type.substring(1)} $mod$onto';
          }
          if (dist > 0 && type != 'arrive') text += ' · ${dist < 1000 ? '$dist m' : '${(dist / 1000).toStringAsFixed(1)} km'}';
          steps.add(text.replaceAll(RegExp(r'\s+'), ' ').trim());
        }
      }
      return _cache[key] = WalkRoute(path, steps, (r['distance'] as num).toDouble());
    } catch (_) {
      return _cache[key] = null;
    }
  }

  static String _dirWord(dynamic b) {
    final d = (b as num? ?? 0).toDouble();
    const dirs = ['north', 'north-east', 'east', 'south-east', 'south', 'south-west', 'west', 'north-west'];
    return dirs[((d + 22.5) % 360 ~/ 45)];
  }
}
