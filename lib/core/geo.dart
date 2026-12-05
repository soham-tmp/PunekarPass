import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

const _r = 6371000.0;

double haversine(LatLng a, LatLng b) {
  final la1 = a.latitude * math.pi / 180, la2 = b.latitude * math.pi / 180;
  final dla = la2 - la1, dlo = (b.longitude - a.longitude) * math.pi / 180;
  final h = math.pow(math.sin(dla / 2), 2) + math.cos(la1) * math.cos(la2) * math.pow(math.sin(dlo / 2), 2);
  return 2 * _r * math.asin(math.sqrt(h));
}

double bearing(LatLng a, LatLng b) {
  final la1 = a.latitude * math.pi / 180, la2 = b.latitude * math.pi / 180;
  final dlo = (b.longitude - a.longitude) * math.pi / 180;
  final y = math.sin(dlo) * math.cos(la2);
  final x = math.cos(la1) * math.sin(la2) - math.sin(la1) * math.cos(la2) * math.cos(dlo);
  return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
}

String compass(double deg) {
  const dirs = ['north', 'north-east', 'east', 'south-east', 'south', 'south-west', 'west', 'north-west'];
  return dirs[((deg + 22.5) % 360 ~/ 45)];
}

double pathLength(List<LatLng> pts) {
  var d = 0.0;
  for (var i = 0; i < pts.length - 1; i++) {
    d += haversine(pts[i], pts[i + 1]);
  }
  return d;
}

/// Index of the polyline vertex nearest to [p].
int nearestIndex(List<LatLng> pts, LatLng p) {
  var best = 0;
  var bd = double.infinity;
  for (var i = 0; i < pts.length; i++) {
    final d = haversine(pts[i], p);
    if (d < bd) {
      bd = d;
      best = i;
    }
  }
  return best;
}

/// Sub-polyline of [shape] between the vertices nearest to [a] and [b].
List<LatLng> slice(List<LatLng> shape, LatLng a, LatLng b) {
  if (shape.length < 2) return [a, b];
  final i = nearestIndex(shape, a), j = nearestIndex(shape, b);
  final List<LatLng> s = i <= j ? shape.sublist(i, j + 1) : shape.sublist(j, i + 1).reversed.toList();
  return [a, ...s, b];
}

/// Point at [fraction] (0..1) along polyline.
LatLng along(List<LatLng> pts, double fraction) {
  if (pts.isEmpty) return const LatLng(18.52, 73.85);
  if (pts.length == 1 || fraction <= 0) return pts.first;
  if (fraction >= 1) return pts.last;
  final total = pathLength(pts);
  var target = total * fraction;
  for (var i = 0; i < pts.length - 1; i++) {
    final seg = haversine(pts[i], pts[i + 1]);
    if (target <= seg) {
      final t = seg == 0 ? 0 : target / seg;
      return LatLng(
        pts[i].latitude + (pts[i + 1].latitude - pts[i].latitude) * t,
        pts[i].longitude + (pts[i + 1].longitude - pts[i].longitude) * t,
      );
    }
    target -= seg;
  }
  return pts.last;
}

String fmtDist(num m) => m < 1000 ? '${(m / 10).round() * 10} m' : '${(m / 1000).toStringAsFixed(1)} km';

String fmtDur(int seconds) {
  final m = (seconds / 60).round();
  if (m < 60) return '$m min';
  return '${m ~/ 60} h ${m % 60} min';
}

String fmtTime(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final mm = t.minute.toString().padLeft(2, '0');
  return '$h:$mm ${t.hour < 12 ? 'AM' : 'PM'}';
}

const puneCenter = LatLng(18.5385, 73.8420);

bool isInPune(LatLng p) => haversine(p, puneCenter) < 40000;

/// Devanagari digits -> ASCII digits (११४ -> 114).
String devanagariDigits(String s) {
  const d = '०१२३४५६७८९';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = d.indexOf(ch);
    b.write(i >= 0 ? '$i' : ch);
  }
  return b.toString();
}
