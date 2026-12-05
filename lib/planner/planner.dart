import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:collection/collection.dart';
import 'package:latlong2/latlong.dart';

import '../core/geo.dart';
import '../data/network.dart';
import '../theme.dart';
import 'models.dart';

/// Deterministic multimodal router over the bundled network.
/// Gemini never invents routes: it only parses requests and narrates the
/// itineraries produced here.
class Planner {
  static Planner? _i;
  static Planner get I => _i ??= Planner._(Network.I);

  final Network net;
  final List<_Node> nodes = [];
  final List<List<_Edge>> adj = [];
  final List<_Pattern> patterns = [];
  final Map<String, int> _stationNode = {};

  // Tunables
  static const walkSpeed = 1.25; // m/s
  static const walkDetour = 1.3;
  static const maxAccessMetro = 1600.0;
  static const maxAccessOther = 900.0;
  static const maxTransferWalk = 400.0;
  static const boardPenalty = 120.0;

  Planner._(this.net) {
    _build();
  }

  // ------------------------------------------------------------------ graph
  int _addNode(_Node n) {
    nodes.add(n);
    adj.add([]);
    return nodes.length - 1;
  }

  void _edge(int a, int b, double cost, _EK kind, {_Pattern? p, int idx = 0}) =>
      adj[a].add(_Edge(b, cost, kind, p, idx));

  int _stopNode(String name, LatLng pos, {double mergeSame = 150, double mergeAny = 35}) {
    for (var i = 0; i < nodes.length; i++) {
      final n = nodes[i];
      if (n.kind != _NK.stop || n.isStation) continue;
      final d = haversine(n.pos, pos);
      if (d < mergeAny || (d < mergeSame && n.name.toLowerCase() == name.toLowerCase())) return i;
    }
    return _addNode(_Node(_NK.stop, name, pos));
  }

  void _build() {
    // Metro stations
    for (final s in net.stations) {
      _stationNode[s.id] = _addNode(_Node(_NK.stop, '${s.name} Metro', s.pos, isStation: true, station: s));
    }
    for (final l in net.lines) {
      final ids = l.stationIds.map((id) => _stationNode[id]!).toList();
      final names = l.stationIds.map((id) => net.stationById[id]!.name).toList();
      final pos = l.stationIds.map((id) => net.stationById[id]!.pos).toList();
      for (final dir in [0, 1]) {
        final o = dir == 0 ? [0, ids.length] : [ids.length, 0];
        List<T> ord<T>(List<T> x) => o[0] == 0 ? x : x.reversed.toList();
        _addPattern(_Pattern(
          mode: Mode.metro,
          id: l.id,
          dir: dir,
          label: l.name,
          color: l.color,
          operator: l.operator,
          stopNodes: ord(ids),
          stopNames: ord(names),
          stopPos: ord(pos),
          shape: l.shape,
          headwaySec: (l.headwayPeak + l.headwayOff) * 30.0,
          speed: 9.4,
          dwell: 30,
          detour: 1.12,
          firstMin: _hm(l.firstTrain),
          lastMin: _hm(l.lastTrain),
          line: l,
        ));
      }
    }
    // Metro interchanges
    for (final t in net.transfers) {
      final a = _stationNode[t.a]!, b = _stationNode[t.b]!;
      _edge(a, b, t.minutes * 60.0, _EK.transfer);
      _edge(b, a, t.minutes * 60.0, _EK.transfer);
    }
    // PMPML buses
    for (final r in net.busRoutes) {
      final ids = [for (final s in r.stops) _stopNode(s.name, s.pos)];
      final names = [for (final s in r.stops) s.name];
      final pos = [for (final s in r.stops) s.pos];
      final hw = net.effectiveHeadway(r);
      for (final dir in [0, 1]) {
        List<T> ord<T>(List<T> x) => dir == 0 ? x : x.reversed.toList();
        final ns = ord(names);
        _addPattern(_Pattern(
          mode: Mode.bus,
          id: r.id,
          dir: dir,
          label: r.id,
          color: PP.bus,
          operator: 'PMPML',
          stopNodes: ord(ids),
          stopNames: ns,
          stopPos: ord(pos),
          shape: r.shape,
          headwaySec: hw * 60.0,
          speed: 5.0,
          dwell: 20,
          detour: 1.25,
          firstMin: _hm(r.first),
          lastMin: _hm(r.last),
          extraDelaySec: net.diversionDelayMin(r.id) * 60.0,
          skipped: {for (var i = 0; i < ns.length; i++) if (net.stopSkipped(r.id, ns[i])) i},
          bus: r,
        ));
      }
    }
    // Shared autos (fixed routes from hubs)
    for (final h in net.hubs) {
      final hubNode = h.stationId != null ? _stationNode[h.stationId]! : _stopNode(h.name, h.pos, mergeAny: 120);
      for (final r in h.routes) {
        final ids = [hubNode, for (final d in r.drops) _stopNode(d.name, d.pos, mergeAny: 50)];
        final names = [h.name, for (final d in r.drops) d.name];
        final pos = [h.pos, for (final d in r.drops) d.pos];
        for (final dir in [0, 1]) {
          List<T> ord<T>(List<T> x) => dir == 0 ? x : x.reversed.toList();
          _addPattern(_Pattern(
            mode: Mode.auto,
            id: r.id,
            dir: dir,
            label: r.id,
            color: PP.auto,
            operator: 'PMPML Shared Auto',
            stopNodes: ord(ids),
            stopNames: ord(names),
            stopPos: ord(pos),
            shape: r.shape,
            headwaySec: dir == 0 ? 360 : 600, // queue fill time
            speed: 6.0,
            dwell: 30,
            detour: 1.3,
            firstMin: 7 * 60,
            lastMin: 22 * 60,
            auto: r,
          ));
        }
      }
    }
    // Walking links between nearby stops
    final stopIdx = [for (var i = 0; i < nodes.length; i++) if (nodes[i].kind == _NK.stop) i];
    for (final a in stopIdx) {
      for (final b in stopIdx) {
        if (a == b) continue;
        if (nodes[a].isStation && nodes[b].isStation) continue; // interchanges use transfer edges
        final d = haversine(nodes[a].pos, nodes[b].pos);
        if (d <= maxTransferWalk) _edge(a, b, d * walkDetour / walkSpeed * 1.2 + 30, _EK.walk);
      }
    }
  }

  void _addPattern(_Pattern p) {
    patterns.add(p);
    final ride = <int>[];
    for (var i = 0; i < p.stopNodes.length; i++) {
      ride.add(_addNode(_Node(_NK.ride, p.stopNames[i], p.stopPos[i], pattern: p, idx: i)));
    }
    p.rideNodes = ride;
    p.hopSec = [
      for (var i = 0; i < p.stopNodes.length - 1; i++)
        haversine(p.stopPos[i], p.stopPos[i + 1]) * p.detour / p.speed + p.dwell,
    ];
    for (var i = 0; i < ride.length; i++) {
      final canBoard = i < ride.length - 1 && !p.skipped.contains(i);
      final canAlight = i > 0 && !p.skipped.contains(i);
      if (canBoard) _edge(p.stopNodes[i], ride[i], p.headwaySec / 2 + boardPenalty, _EK.board, p: p, idx: i);
      if (canAlight) _edge(ride[i], p.stopNodes[i], p.mode == Mode.metro ? 60 : 10, _EK.alight, p: p, idx: i);
      if (i < ride.length - 1) _edge(ride[i], ride[i + 1], p.hopSec[i], _EK.ride, p: p, idx: i);
    }
  }

  static int _hm(String s) {
    final p = s.split(':');
    return int.parse(p[0]) * 60 + int.parse(p[1]);
  }

  // ------------------------------------------------------------------ search
  List<Itinerary> plan(PlaceRef origin, PlaceRef dest, {DateTime? at}) {
    final t0 = at ?? DateTime.now();
    final direct = haversine(origin.pos, dest.pos);
    final out = <Itinerary>[];
    if (direct < 700) {
      out.add(_walkOnly(origin, dest, t0));
      return out;
    }
    final variants = <Set<Mode>>[
      {Mode.metro, Mode.bus, Mode.auto},
      {Mode.metro, Mode.auto},
      {Mode.metro, Mode.bus},
      {Mode.metro},
      {Mode.bus, Mode.auto},
      {Mode.bus},
    ];
    final seen = <String>{};
    for (final v in variants) {
      final legs = _search(origin, dest, v);
      if (legs == null) continue;
      final it = Itinerary('${origin.name}>${dest.name}>${v.map((m) => m.name).join()}', legs);
      if (!it.legs.any((l) => l.isTransit)) continue;
      if (!seen.add(it.signature)) continue;
      _timeline(it, t0);
      out.add(it);
    }
    if (direct < 2500) out.add(_walkOnly(origin, dest, t0));
    out.sort((a, b) => a.end.compareTo(b.end));
    // Drop options that are much slower than the best, or dominated by another option.
    if (out.length > 1) {
      final best = out.first.durationSec;
      out.removeWhere((i) => i != out.first && i.durationSec > best * 1.8 + 900);
      out.removeWhere((i) => out.any((j) =>
          !identical(i, j) && j.fare <= i.fare && j.durationSec + 300 <= i.durationSec && j.walkM <= i.walkM + 300));
      out.removeWhere((i) => i != out.first && i.legs.where((l) => l.mode == Mode.bus).length >= 2 && i.durationSec > best * 1.5);
    }
    _tag(out);
    return out.take(4).toList();
  }

  /// Plan with an intermediate stop (coffee, gifts...).
  Itinerary? planWithStop(PlaceRef origin, PlaceRef dest, Shop shop, int dwellMin, {DateTime? at}) {
    final t0 = at ?? DateTime.now();
    final mid = PlaceRef(shop.inStation ? '${shop.stationName} Metro' : shop.name, shop.pos);
    final a = plan(origin, mid, at: t0);
    if (a.isEmpty) return null;
    final first = a.first;
    final stopLeg = Leg(
      mode: Mode.stopover,
      fromName: shop.name,
      toName: shop.name,
      from: shop.pos,
      to: shop.pos,
      path: [shop.pos],
      distanceM: 0,
      rideSec: dwellMin * 60,
    )
      ..shop = shop
      ..dwellMin = dwellMin
      ..depart = first.end
      ..arrive = first.end.add(Duration(minutes: dwellMin));
    final b = plan(mid, dest, at: stopLeg.arrive);
    if (b.isEmpty) return null;
    final legs = [...first.legs, stopLeg, ...b.first.legs]..removeWhere((l) => l.mode == Mode.walk && l.distanceM < 25);
    final it = Itinerary('${first.id}+${shop.name}', legs)..tags.add('With stop');
    return it;
  }

  Itinerary _walkOnly(PlaceRef o, PlaceRef d, DateTime t0) {
    final dist = haversine(o.pos, d.pos) * walkDetour;
    final leg = Leg(
      mode: Mode.walk,
      fromName: o.name,
      toName: d.name,
      from: o.pos,
      to: d.pos,
      path: [o.pos, d.pos],
      distanceM: dist,
      rideSec: (dist / walkSpeed).round(),
    )
      ..depart = t0
      ..arrive = t0.add(Duration(seconds: (dist / walkSpeed).round()));
    return Itinerary('${o.name}>${d.name}>walk', [leg])..tags.add('Walk');
  }

  List<Leg>? _search(PlaceRef o, PlaceRef d, Set<Mode> modes) {
    final n = nodes.length;
    final src = n, dst = n + 1; // virtual
    final dist = List<double>.filled(n + 2, double.infinity);
    final prev = List<int>.filled(n + 2, -1);
    final prevEdge = List<_Edge?>.filled(n + 2, null);
    final destCost = <int, double>{};

    // Access/egress
    final access = <_Edge>[];
    for (var i = 0; i < n; i++) {
      final nd = nodes[i];
      if (nd.kind != _NK.stop) continue;
      final lim = nd.isStation ? maxAccessMetro : maxAccessOther;
      final da = haversine(o.pos, nd.pos);
      if (da <= lim) access.add(_Edge(i, da * walkDetour / walkSpeed * 1.15, _EK.walk, null, 0));
      final dd = haversine(nd.pos, d.pos);
      if (dd <= lim) destCost[i] = dd * walkDetour / walkSpeed * 1.15;
    }
    if (access.isEmpty || destCost.isEmpty) return null;

    final pq = PriorityQueue<(double, int)>((a, b) => a.$1.compareTo(b.$1));
    dist[src] = 0;
    pq.add((0, src));
    while (pq.isNotEmpty) {
      final (c, u) = pq.removeFirst();
      if (c > dist[u]) continue;
      if (u == dst) break;
      final edges = u == src ? access : (u < n ? adj[u] : const <_Edge>[]);
      for (final e in edges) {
        if (e.kind == _EK.board && !modes.contains(e.p!.mode)) continue;
        final nc = c + e.cost;
        if (nc < dist[e.to]) {
          dist[e.to] = nc;
          prev[e.to] = u;
          prevEdge[e.to] = e;
          pq.add((nc, e.to));
        }
      }
      if (u < n && destCost.containsKey(u)) {
        final nc = c + destCost[u]!;
        if (nc < dist[dst]) {
          dist[dst] = nc;
          prev[dst] = u;
          prevEdge[dst] = _Edge(dst, destCost[u]!, _EK.walk, null, 0);
          pq.add((nc, dst));
        }
      }
    }
    if (dist[dst] == double.infinity) return null;

    // Reconstruct node path
    final path = <int>[];
    for (var v = dst; v != -1; v = prev[v]) {
      path.add(v);
    }
    final rev = path.reversed.toList();
    return _toLegs(rev, prevEdge, o, d, src, dst);
  }

  LatLng _posOf(int v, PlaceRef o, PlaceRef d, int src, int dst) =>
      v == src ? o.pos : (v == dst ? d.pos : nodes[v].pos);
  String _nameOf(int v, PlaceRef o, PlaceRef d, int src, int dst) =>
      v == src ? o.name : (v == dst ? d.name : nodes[v].name);

  List<Leg> _toLegs(List<int> path, List<_Edge?> prevEdge, PlaceRef o, PlaceRef d, int src, int dst) {
    final legs = <Leg>[];
    Leg? walk;
    _Pattern? curP;
    int boardIdx = 0;

    void flushWalk() {
      if (walk != null) {
        legs.add(walk!);
        walk = null;
      }
    }

    for (var k = 1; k < path.length; k++) {
      final u = path[k - 1], v = path[k];
      final e = prevEdge[v]!;
      switch (e.kind) {
        case _EK.walk:
          final a = _posOf(u, o, d, src, dst), b = _posOf(v, o, d, src, dst);
          final dm = haversine(a, b) * walkDetour;
          if (walk == null) {
            walk = Leg(
                mode: Mode.walk,
                fromName: _nameOf(u, o, d, src, dst),
                toName: _nameOf(v, o, d, src, dst),
                from: a,
                to: b,
                path: [a, b],
                distanceM: dm,
                rideSec: (dm / walkSpeed).round() + 20);
          } else {
            walk!
              ..toName = _nameOf(v, o, d, src, dst)
              ..to = b
              ..path = [...walk!.path, b]
              ..distanceM += dm
              ..rideSec += (dm / walkSpeed).round();
          }
        case _EK.transfer:
          flushWalk();
          final tr = net.transfers.firstWhere(
              (t) => _stationNode[t.a] == u && _stationNode[t.b] == v || _stationNode[t.b] == u && _stationNode[t.a] == v);
          final to = nodes[v].station!;
          legs.add(Leg(
              mode: Mode.transfer,
              fromName: nodes[u].name,
              toName: nodes[v].name,
              from: nodes[u].pos,
              to: nodes[v].pos,
              path: [nodes[u].pos, nodes[v].pos],
              distanceM: haversine(nodes[u].pos, nodes[v].pos) + 120,
              rideSec: tr.minutes * 60)
            ..note = (tr.minutes >= 6 ? 'Use the interchange skywalk' : 'Change level inside the station') +
                ' and follow signs for ${net.lineById[to.line]!.name} (${net.lineById[to.line]!.short}).'
            ..color = net.lineById[to.line]!.color);
        case _EK.board:
          flushWalk();
          curP = e.p;
          boardIdx = e.idx;
        case _EK.ride:
          break;
        case _EK.alight:
          final p = curP!;
          final alightIdx = e.idx;
          legs.add(_transitLeg(p, boardIdx, alightIdx));
          curP = null;
      }
    }
    flushWalk();
    // Merge "walk 0m" artefacts
    legs.removeWhere((l) => l.mode == Mode.walk && l.distanceM < 15);
    return legs;
  }

  Leg _transitLeg(_Pattern p, int i, int j) {
    final names = p.stopNames.sublist(i, j + 1);
    final from = p.stopPos[i], to = p.stopPos[j];
    final ride = p.hopSec.sublist(i, j).fold(0.0, (a, b) => a + b) + (p.mode == Mode.bus ? p.extraDelaySec : 0);
    final path = slice(p.shape, from, to);
    final leg = Leg(
      mode: p.mode,
      fromName: p.mode == Mode.metro ? '${names.first} Metro' : names.first,
      toName: p.mode == Mode.metro ? '${names.last} Metro' : names.last,
      from: from,
      to: to,
      path: path,
      distanceM: pathLength(path),
      rideSec: ride.round(),
    )
      ..routeId = p.id
      ..label = p.label
      ..headsign = p.stopNames.last
      ..color = p.color
      ..operator = p.operator
      ..stopNames = names;
    if (p.mode == Mode.bus) {
      leg.alerts = net.alertsForRoute(p.id);
      final skippedOnLeg = [for (var k = i; k <= j; k++) if (p.skipped.contains(k)) p.stopNames[k]];
      if (skippedOnLeg.isNotEmpty) {
        leg.note = 'AI-detected: this bus no longer halts at ${skippedOnLeg.join(', ')}.';
      }
    }
    if (p.mode == Mode.auto) {
      leg.autoRoute = p.auto;
      leg.fare = p.auto!.fare;
      leg.fareGroup = 'auto:${p.id}:$i:$j';
      leg.label = p.auto!.id;
    }
    leg.extra = p;
    leg.extraIdx = i;
    return leg;
  }

  // ------------------------------------------------------------------ timeline & fares
  void _timeline(Itinerary it, DateTime t0) {
    var t = t0;
    for (final l in it.legs) {
      if (l.isTransit) {
        final p = l.extra!;
        final deps = _departures(p, l.extraIdx, t, 3);
        l.departures = deps;
        final dep = deps.first.time.add(Duration(minutes: deps.first.delayMin));
        l.waitSec = dep.difference(t).inSeconds.clamp(0, 1 << 30);
        l.depart = dep;
        l.arrive = dep.add(Duration(seconds: l.rideSec));
      } else {
        l.depart = t;
        l.arrive = t.add(Duration(seconds: l.rideSec));
      }
      t = l.arrive;
    }
    _fares(it);
  }

  /// Next departures of [p] from stop index [i] at/after [t].
  List<Departure> _departures(_Pattern p, int i, DateTime t, int count) {
    if (p.mode == Mode.auto) {
      final fill = _autoFillMin(p.id, t);
      return [
        for (var k = 0; k < count; k++) Departure(t.add(Duration(minutes: fill + k * 4)), live: true),
      ];
    }
    final offset = p.hopSec.sublist(0, i).fold(0.0, (a, b) => a + b);
    final day = DateTime(t.year, t.month, t.day);
    final hwMin = p.mode == Mode.metro ? _metroHeadway(p.line!, t) : p.headwaySec / 60;
    final first = day.add(Duration(minutes: p.firstMin, seconds: offset.round()));
    final out = <Departure>[];
    var k = t.isBefore(first) ? 0 : (t.difference(first).inSeconds / (hwMin * 60)).ceil();
    while (out.length < count) {
      final dep = first.add(Duration(seconds: (k * hwMin * 60).round()));
      if (!dep.isBefore(t)) {
        final delay = p.mode == Mode.bus ? _busDelay(p.id, k) : 0;
        out.add(Departure(dep, delayMin: delay, live: p.mode == Mode.bus && out.isEmpty));
      }
      k++;
    }
    return out;
  }

  static double _metroHeadway(MetroLine l, DateTime t) {
    final h = t.hour;
    final peak = (h >= 8 && h < 11) || (h >= 17 && h < 21);
    return (peak ? l.headwayPeak : l.headwayOff).toDouble();
  }

  static int _busDelay(String id, int k) => (id.codeUnits.fold(0, (a, b) => a + b) * 7 + k * 13) % 5;
  static int _autoFillMin(String id, DateTime t) => 2 + (id.codeUnits.last + t.minute) % 4;

  void _fares(Itinerary it) {
    // Metro: consecutive Maha Metro legs (Lines 1+2) share one journey; Line 3 is a separate operator.
    double mahaDist = 0;
    Leg? mahaFirst;
    void closeMaha() {
      if (mahaFirst != null) {
        mahaFirst!.fare = metroFare(mahaDist);
        mahaFirst!.fareGroup = 'maha';
      }
      mahaFirst = null;
      mahaDist = 0;
    }

    for (final l in it.legs) {
      if (l.mode == Mode.metro && l.routeId != 'pink') {
        mahaFirst ??= l;
        mahaDist += l.distanceM;
      } else if (l.mode == Mode.transfer) {
        // stays inside the paid area for Lines 1<->2
      } else {
        closeMaha();
      }
      if (l.mode == Mode.metro && l.routeId == 'pink') {
        closeMaha();
        l.fare = pinkFare(l.distanceM);
        l.fareGroup = 'pink';
      }
      if (l.mode == Mode.bus) {
        l.fare = busFare(l.distanceM);
        l.fareGroup = 'bus:${l.routeId}';
      }
    }
    closeMaha();
  }

  static int metroFare(double m) {
    final km = m / 1000;
    if (km <= 2) return 10;
    if (km <= 4) return 15;
    if (km <= 8) return 20;
    if (km <= 12) return 25;
    if (km <= 18) return 30;
    return 35;
  }

  static int pinkFare(double m) {
    final km = m / 1000;
    if (km <= 2) return 10;
    if (km <= 5) return 20;
    if (km <= 10) return 25;
    if (km <= 15) return 30;
    if (km <= 20) return 35;
    return 40;
  }

  static int busFare(double m) {
    final km = m / 1000;
    if (km <= 5) return 10;
    if (km <= 10) return 15;
    if (km <= 15) return 20;
    if (km <= 20) return 25;
    return 30;
  }

  void _tag(List<Itinerary> list) {
    if (list.isEmpty) return;
    list.first.tags.add('Fastest');
    final cheapest = list.reduce((a, b) => a.fare <= b.fare ? a : b);
    if (cheapest != list.first && cheapest.fare < list.first.fare) cheapest.tags.add('Cheapest');
    final leastWalk = list.reduce((a, b) => a.walkM <= b.walkM ? a : b);
    if (!leastWalk.tags.contains('Fastest') && leastWalk.walkM < list.first.walkM - 200) leastWalk.tags.add('Least walking');
    for (final i in list) {
      if (i.hasAuto && !i.tags.contains('Shared auto')) i.tags.add('Shared auto');
      if (i.transfers == 0 && i.legs.any((l) => l.isTransit)) i.tags.add('No change');
    }
  }

  /// Utility for the live map: position of a vehicle on a pattern.
  static double rideSeconds(List<double> hops) => hops.fold(0.0, (a, b) => a + b);
  int get patternCount => patterns.length;
  double totalRide(_Pattern p) => math.max(1, p.hopSec.fold(0.0, (a, b) => a + b));
}

enum _NK { stop, ride }

enum _EK { walk, board, ride, alight, transfer }

class _Node {
  final _NK kind;
  final String name;
  final LatLng pos;
  final bool isStation;
  final Station? station;
  final _Pattern? pattern;
  final int idx;
  _Node(this.kind, this.name, this.pos, {this.isStation = false, this.station, this.pattern, this.idx = 0});
}

class _Edge {
  final int to;
  final double cost;
  final _EK kind;
  final _Pattern? p;
  final int idx;
  const _Edge(this.to, this.cost, this.kind, this.p, this.idx);
}

class _Pattern {
  final Mode mode;
  final String id, label, operator;
  final int dir;
  final Color color;
  final List<int> stopNodes;
  final List<String> stopNames;
  final List<LatLng> stopPos;
  final List<LatLng> shape;
  final double headwaySec, speed, dwell, detour, extraDelaySec;
  final int firstMin, lastMin;
  final Set<int> skipped;
  final MetroLine? line;
  final BusRoute? bus;
  final AutoRoute? auto;
  late List<int> rideNodes;
  late List<double> hopSec;

  _Pattern({
    required this.mode,
    required this.id,
    required this.dir,
    required this.label,
    required this.color,
    required this.operator,
    required this.stopNodes,
    required this.stopNames,
    required this.stopPos,
    required this.shape,
    required this.headwaySec,
    required this.speed,
    required this.dwell,
    required this.detour,
    required this.firstMin,
    required this.lastMin,
    this.extraDelaySec = 0,
    this.skipped = const {},
    this.line,
    this.bus,
    this.auto,
  });
}

// Private link from a leg back to its pattern (for departures).
extension on Leg {
  static final _p = Expando<_Pattern>();
  static final _i = Expando<int>();
  _Pattern? get extra => _p[this];
  set extra(_Pattern? v) => _p[this] = v;
  int get extraIdx => _i[this] ?? 0;
  set extraIdx(int v) => _i[this] = v;
}
