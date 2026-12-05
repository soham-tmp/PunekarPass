import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../core/geo.dart';
import '../data/network.dart';

enum Tracking { crewBoth, crewOne, inferred }

class LiveBus {
  final String routeId, plate, towards, nextStop;
  final int dir, delayMin, occupancyPct, etaNextMin;
  final LatLng pos;
  final double heading;
  final Tracking tracking;
  final int lastPingSec;
  LiveBus(this.routeId, this.dir, this.plate, this.towards, this.nextStop, this.pos, this.heading, this.delayMin, this.tracking,
      this.occupancyPct, this.lastPingSec, this.etaNextMin);
}

class AutoQueueState {
  final String plate;
  final int seatsFilled, seats, leavesInMin, queueLength;
  AutoQueueState(this.plate, this.seatsFilled, this.seats, this.leavesInMin, this.queueLength);
}

/// Simulated crew-phone GPS feed. In production each bus position comes from the
/// driver's and conductor's phones (QR trip start/end), fused on the server.
class LiveService {
  static DateTime clock() => demoClock(DateTime.now());

  /// Outside service hours the demo runs at 9 AM so judges always see live buses.
  static DateTime demoClock(DateTime now) {
    if (now.hour >= 6 && now.hour < 23) return now;
    return DateTime(now.year, now.month, now.day, 9, now.minute, now.second);
  }

  static bool get isDemoClock => DateTime.now().hour < 6 || DateTime.now().hour >= 23;

  static int _h(String s) => s.codeUnits.fold(7, (a, b) => (a * 31 + b) & 0x7fffffff);

  static List<LiveBus> buses({String? routeFilter}) {
    final now = clock();
    final net = Network.I;
    final out = <LiveBus>[];
    for (final r in net.busRoutes) {
      if (routeFilter != null && r.id != routeFilter) continue;
      final hw = net.effectiveHeadway(r);
      final shape = r.shape;
      final len = pathLength(shape);
      final tripMin = len / 5.0 / 60 + r.stops.length * 0.35 + net.diversionDelayMin(r.id);
      final p = r.first.split(':');
      final first = DateTime(now.year, now.month, now.day, int.parse(p[0]), int.parse(p[1]));
      for (final dir in [0, 1]) {
        final pts = dir == 0 ? shape : shape.reversed.toList();
        final stops = dir == 0 ? r.stops : r.stops.reversed.toList();
        for (var k = 0; k < 400; k++) {
          final dep = first.add(Duration(minutes: k * hw + (dir == 1 ? hw ~/ 2 : 0)));
          if (dep.isAfter(now)) break;
          final h = _h('${r.id}$dir$k');
          final delay = h % 6;
          final elapsed = now.difference(dep).inSeconds / 60 - delay;
          if (elapsed < 0 || elapsed > tripMin) continue;
          final f = (elapsed / tripMin).clamp(0.0, 1.0);
          final pos = along(pts, f);
          final ahead = along(pts, math.min(1.0, f + 0.01));
          // next stop = first stop further along than the bus
          final idxBus = nearestIndex(pts, pos);
          var next = stops.last;
          for (final s in stops) {
            if (nearestIndex(pts, s.pos) > idxBus) {
              next = s;
              break;
            }
          }
          final tracking = h % 10 < 7 ? Tracking.crewBoth : (h % 10 < 9 ? Tracking.crewOne : Tracking.inferred);
          out.add(LiveBus(
            r.id,
            dir,
            'MH12 ${String.fromCharCode(65 + h % 26)}${String.fromCharCode(65 + (h ~/ 26) % 26)} ${1000 + h % 9000}',
            stops.last.name,
            next.name,
            pos,
            bearing(pos, ahead),
            delay,
            tracking,
            20 + h % 75,
            (now.second + h) % 9 + 1,
            math.max(1, (haversine(pos, next.pos) / 300).round()),
          ));
        }
      }
    }
    return out;
  }

  static AutoQueueState autoQueue(String routeId) {
    final now = DateTime.now();
    final h = _h(routeId);
    final filled = 1 + (now.minute + h) % 3;
    return AutoQueueState(
      'MH12 R${String.fromCharCode(65 + h % 26)} ${2000 + h % 7000}',
      filled,
      3,
      filled >= 3 ? 0 : 2 + (h + now.minute) % 4,
      2 + h % 4,
    );
  }
}
