import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import '../core/geo.dart';

LatLng _ll(dynamic a) => LatLng((a[0] as num).toDouble(), (a[1] as num).toDouble());
LatLng _pos(Map m) => LatLng((m['lat'] as num).toDouble(), (m['lng'] as num).toDouble());

Color _hex(String h) => Color(int.parse('FF${h.replaceAll('#', '')}', radix: 16));

class Station {
  final String id, name, mr, line;
  final LatLng pos;
  Station(this.id, this.name, this.mr, this.line, this.pos);
  String get displayName => '$name Metro';
}

class MetroLine {
  final String id, name, short, operator, firstTrain, lastTrain;
  final Color color;
  final List<String> stationIds;
  final List<LatLng> shape;
  final int headwayPeak, headwayOff;
  MetroLine(this.id, this.name, this.short, this.operator, this.color, this.stationIds, this.shape, this.headwayPeak,
      this.headwayOff, this.firstTrain, this.lastTrain);

  bool get isMahaMetro => id != 'pink';
}

class Transfer {
  final String a, b, note;
  final int minutes;
  Transfer(this.a, this.b, this.minutes, this.note);
}

class BusStop {
  final String name;
  final String? mr;
  final LatLng pos;
  BusStop(this.name, this.mr, this.pos);
}

class BusRoute {
  final String id, name, from, to, first, last, source;
  final List<BusStop> stops;
  final List<LatLng> shape;
  final int headway;
  BusRoute(this.id, this.name, this.from, this.to, this.stops, this.shape, this.headway, this.first, this.last, this.source);
}

class AutoDrop {
  final String name;
  final LatLng pos;
  AutoDrop(this.name, this.pos);
}

class AutoRoute {
  final String id, name;
  final int fare, distanceM;
  final List<AutoDrop> drops;
  final List<LatLng> shape;
  late final AutoHub hub;
  AutoRoute(this.id, this.name, this.fare, this.distanceM, this.drops, this.shape);
}

class AutoHub {
  final String id, name, corridor;
  final String? stationId;
  final LatLng pos;
  final List<AutoRoute> routes;
  AutoHub(this.id, this.name, this.corridor, this.stationId, this.pos, this.routes) {
    for (final r in routes) {
      r.hub = this;
    }
  }
}

class Place {
  final String name, type;
  final LatLng pos;
  final List<String> aliases;
  final String? subtitle;
  Place(this.name, this.type, this.pos, this.aliases, {this.subtitle});
}

class Shop {
  final String name, category, location;
  final String? stationId, stationName, cuisine;
  final double? rating;
  final int serviceMin;
  final bool inStation;
  final LatLng pos;
  Shop(this.name, this.category, this.location, this.stationId, this.stationName, this.cuisine, this.rating, this.serviceMin,
      this.inStation, this.pos);
}

class ServiceAlert {
  final String id, type, routeId, since, evidence, title, advice;
  final String? stopName;
  final double confidence;
  final int? fromHeadway, toHeadway, delayMin;
  bool disputed = false;
  ServiceAlert(this.id, this.type, this.routeId, this.since, this.evidence, this.title, this.advice, this.stopName,
      this.confidence, this.fromHeadway, this.toHeadway, this.delayMin);
}

/// The whole bundled transit network (metro + PMPML + shared autos + places).
class Network {
  static late Network I;

  final List<Station> stations;
  final List<MetroLine> lines;
  final List<Transfer> transfers;
  final List<BusRoute> busRoutes;
  final List<AutoHub> hubs;
  final List<Place> places;
  final List<Shop> shops;
  final List<ServiceAlert> alerts;
  final String attribution;

  late final Map<String, Station> stationById = {for (final s in stations) s.id: s};
  late final Map<String, MetroLine> lineById = {for (final l in lines) l.id: l};
  late final Map<String, BusRoute> routeById = {for (final r in busRoutes) r.id: r};

  Network._(this.stations, this.lines, this.transfers, this.busRoutes, this.hubs, this.places, this.shops, this.alerts,
      this.attribution);

  static Future<void> load() async {
    final raw = await rootBundle.loadString('assets/data/network.json');
    final j = jsonDecode(raw) as Map<String, dynamic>;
    final stations = [
      for (final s in j['stations']) Station(s['id'], s['name'], s['mr'] ?? s['name'], s['line'], _pos(s)),
    ];
    final lines = [
      for (final l in j['metroLines'])
        MetroLine(l['id'], l['name'], l['short'], l['operator'], _hex(l['color']), List<String>.from(l['stationIds'] ?? l['stations']),
            [for (final p in l['shape']) _ll(p)], l['headwayPeak'], l['headwayOff'], l['firstTrain'], l['lastTrain']),
    ];
    final transfers = [for (final t in j['transfers']) Transfer(t['a'], t['b'], t['minutes'], t['note'])];
    final routes = [
      for (final r in j['busRoutes'])
        BusRoute(r['id'], r['name'], r['from'], r['to'], [for (final s in r['stops']) BusStop(s['name'], s['mr'], _pos(s))],
            [for (final p in r['shape']) _ll(p)], r['headway'], r['first'], r['last'], r['source']),
    ];
    final hubs = [
      for (final h in j['autoHubs'])
        AutoHub(h['id'], h['name'], h['corridor'], h['station'], _pos(h), [
          for (final r in h['routes'])
            AutoRoute(r['id'], r['name'], r['fare'], r['distanceM'], [for (final d in r['drops']) AutoDrop(d['name'], _pos(d))],
                [for (final p in r['shape']) _ll(p)]),
        ]),
    ];
    final places = <Place>[
      for (final p in j['places']) Place(p['name'], p['type'], _pos(p), List<String>.from(p['aliases'])),
    ];
    final shops = [
      for (final s in j['shops'])
        Shop(s['name'], s['category'], s['location'] ?? '', s['stationId'], s['stationName'], s['cuisine'],
            (s['rating'] as num?)?.toDouble(), s['serviceMin'], s['inStation'] == true, _pos(s)),
    ];
    final alerts = [
      for (final a in j['alerts'])
        ServiceAlert(a['id'], a['type'], a['routeId'], a['since'], a['evidence'], a['title'], a['advice'], a['stopName'],
            (a['confidence'] as num).toDouble(), a['from'], a['to'], a['delayMin']),
    ];
    final net = Network._(stations, lines, transfers, routes, hubs, places, shops, alerts, j['attribution'] ?? '');
    // Metro stations are searchable places too.
    final seen = <String>{};
    for (final s in stations) {
      if (!seen.add(s.name)) continue;
      final ls = stations.where((x) => x.name == s.name).map((x) => net.lineById[x.line]!.name).join(' · ');
      places.add(Place('${s.name} Metro Station', 'metro', s.pos, [s.name.toLowerCase(), s.mr], subtitle: ls));
    }
    I = net;
  }

  List<ServiceAlert> alertsForRoute(String routeId) => alerts.where((a) => a.routeId == routeId && !a.disputed).toList();

  bool stopSkipped(String routeId, String stopName) =>
      alerts.any((a) => !a.disputed && a.type == 'stop_not_served' && a.routeId == routeId && a.stopName == stopName);

  int effectiveHeadway(BusRoute r) {
    for (final a in alerts) {
      if (!a.disputed && a.type == 'frequency_change' && a.routeId == r.id && a.toHeadway != null) return a.toHeadway!;
    }
    return r.headway;
  }

  int diversionDelayMin(String routeId) {
    var d = 0;
    for (final a in alerts) {
      if (!a.disputed && a.type == 'diversion' && a.routeId == routeId) d += a.delayMin ?? 0;
    }
    return d;
  }

  List<Station> stationsNear(LatLng p, double radius) {
    final l = stations.where((s) => haversine(s.pos, p) <= radius).toList()
      ..sort((a, b) => haversine(a.pos, p).compareTo(haversine(b.pos, p)));
    return l;
  }
}
