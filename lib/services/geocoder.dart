import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../core/geo.dart';
import '../data/network.dart';
import '../planner/models.dart';

class SearchHit {
  final String name;
  final String subtitle;
  final LatLng pos;
  final String type;
  final double score;
  SearchHit(this.name, this.subtitle, this.pos, this.type, this.score);
  PlaceRef get ref => PlaceRef(name, pos, subtitle: subtitle);
}

/// Local fuzzy search over curated places + metro stations, then Nominatim (free OSM geocoder).
class Geocoder {
  static String _norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9ऀ-ॿ ]'), ' ')
      .replaceAll('phata', 'fata')
      .replaceAll('sh', 's')
      .replaceAll('ee', 'i')
      .replaceAll('oo', 'u')
      .replaceAll('w', 'v')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static int _lev(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    var prev = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 0; i < a.length; i++) {
      final cur = [i + 1];
      for (var j = 0; j < b.length; j++) {
        cur.add([cur[j] + 1, prev[j + 1] + 1, prev[j] + (a[i] == b[j] ? 0 : 1)].reduce((x, y) => x < y ? x : y));
      }
      prev = cur;
    }
    return prev[b.length];
  }

  static double _score(String q, Place p) {
    final nq = _norm(q);
    if (nq.isEmpty) return 0;
    var best = 0.0;
    for (final cand in [p.name, ...p.aliases]) {
      final nc = _norm(cand);
      if (nc == nq) return 1.0;
      if (nc.startsWith(nq)) best = best < 0.92 ? 0.92 : best;
      if (nc.contains(nq)) best = best < 0.85 ? 0.85 : best;
      final qt = nq.split(' ').where((t) => t.length > 1).toList();
      final ct = nc.split(' ');
      if (qt.isNotEmpty) {
        var hit = 0;
        for (final t in qt) {
          if (ct.any((c) => c.startsWith(t) || (t.length > 3 && _lev(c, t) <= 1))) hit++;
        }
        final s = 0.75 * hit / qt.length;
        if (s > best) best = s;
      }
      final d = _lev(nq, nc.length > nq.length + 3 ? nc.substring(0, nq.length) : nc);
      final s2 = 1 - d / (nq.length + 2);
      if (s2 * 0.8 > best) best = s2 * 0.8;
    }
    if (p.type == 'metro') best *= 0.97; // prefer the real place over its station for ties
    return best;
  }

  static List<SearchHit> local(String q, {int limit = 8}) {
    final hits = <SearchHit>[];
    for (final p in Network.I.places) {
      final s = _score(q, p);
      if (s >= 0.5) hits.add(SearchHit(p.name, p.subtitle ?? _typeLabel(p.type), p.pos, p.type, s));
    }
    hits.sort((a, b) => b.score.compareTo(a.score));
    return hits.take(limit).toList();
  }

  static String _typeLabel(String t) => switch (t) {
        'office' => 'Office / IT park',
        'mall' => 'Shopping',
        'transit' => 'Transit hub',
        'landmark' => 'Landmark',
        'leisure' => 'Leisure',
        'education' => 'Education',
        'residential' => 'Residential',
        'area' => 'Area',
        _ => 'Place',
      };

  static Future<List<SearchHit>> nominatim(String q) async {
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'q': q,
        'format': 'jsonv2',
        'limit': '6',
        'countrycodes': 'in',
        'viewbox': '73.65,18.75,74.10,18.40',
        'bounded': '1',
      });
      final res = await http.get(uri, headers: {'Accept-Language': 'en'}).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return [];
      final list = jsonDecode(utf8.decode(res.bodyBytes)) as List;
      return [
        for (final x in list)
          SearchHit(
            (x['name'] as String?)?.isNotEmpty == true ? x['name'] : (x['display_name'] as String).split(',').first,
            (x['display_name'] as String).split(',').skip(1).take(3).join(',').trim(),
            LatLng(double.parse(x['lat']), double.parse(x['lon'])),
            'osm',
            0.6,
          ),
      ];
    } catch (_) {
      return [];
    }
  }

  /// Known places literally mentioned in [text] (English or Devanagari aliases), in order of appearance.
  static List<PlaceRef> mentions(String text) {
    final t = text.toLowerCase();
    final found = <(int, Place)>[];
    for (final p in Network.I.places) {
      for (final a in [p.name.split(',').first.toLowerCase(), ...p.aliases.map((x) => x.toLowerCase())]) {
        if (a.length < 4) continue;
        var i = t.indexOf(a);
        // Marathi/Hindi case endings change the last vowel sign (फाटा -> फाट्यावरून): match on the stem.
        if (i < 0 && a.length >= 6 && RegExp(r'[\u0900-\u097F]').hasMatch(a)) i = t.indexOf(a.substring(0, a.length - 1));
        if (i >= 0) {
          found.add((i, p));
          break;
        }
      }
    }
    found.sort((a, b) => a.$1.compareTo(b.$1));
    final out = <PlaceRef>[];
    for (final (_, p) in found) {
      if (!out.any((o) => haversine(o.pos, p.pos) < 300)) out.add(PlaceRef(p.name, p.pos));
    }
    return out;
  }

  /// Best single match for free text (used by the assistant).
  static Future<PlaceRef?> resolve(String q) async {
    final l = local(q, limit: 1);
    if (l.isNotEmpty && l.first.score >= 0.7) return l.first.ref;
    final n = await nominatim(q.toLowerCase().contains('pune') ? q : '$q, Pune');
    if (n.isNotEmpty && isInPune(n.first.pos)) return n.first.ref;
    if (l.isNotEmpty) return l.first.ref;
    return null;
  }
}
