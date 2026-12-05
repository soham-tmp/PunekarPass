import 'package:flutter/painting.dart' show Color;
import 'package:latlong2/latlong.dart';

import '../data/network.dart';

enum Mode { walk, metro, bus, auto, transfer, stopover }

class Departure {
  final DateTime time;
  final int delayMin;
  final bool live;
  Departure(this.time, {this.delayMin = 0, this.live = false});
}

class Leg {
  final Mode mode;
  String fromName, toName;
  LatLng from, to;
  List<LatLng> path;
  double distanceM;
  int rideSec;
  int waitSec = 0;
  DateTime depart = DateTime.now();
  DateTime arrive = DateTime.now();

  // Transit specifics
  String? routeId; // metro line id / bus route id / auto route id
  String? label; // "Pink Line", "148", "KH1"
  String? headsign; // towards ...
  Color? color;
  String? operator;
  List<String> stopNames = const []; // from .. to inclusive
  List<Departure> departures = const [];
  int fare = 0;
  String? fareGroup;
  String? note;
  List<ServiceAlert> alerts = const [];
  AutoRoute? autoRoute;
  Shop? shop;
  int dwellMin = 0;
  List<String> walkSteps = const [];

  Leg({
    required this.mode,
    required this.fromName,
    required this.toName,
    required this.from,
    required this.to,
    required this.path,
    required this.distanceM,
    required this.rideSec,
  });

  int get stops => stopNames.isEmpty ? 0 : stopNames.length - 1;
  bool get isTransit => mode == Mode.metro || mode == Mode.bus || mode == Mode.auto;
}

class Itinerary {
  final String id;
  final List<Leg> legs;
  final List<String> tags = [];
  Itinerary(this.id, this.legs);

  DateTime get start => legs.first.depart;
  DateTime get end => legs.last.arrive;
  int get durationSec => end.difference(start).inSeconds;
  int get fare => legs.fold(0, (a, l) => a + l.fare);
  double get walkM => legs.where((l) => l.mode == Mode.walk).fold(0.0, (a, l) => a + l.distanceM);
  double get distanceM => legs.fold(0.0, (a, l) => a + l.distanceM);
  int get transfers => (legs.where((l) => l.isTransit).length - 1).clamp(0, 99);
  bool get hasAuto => legs.any((l) => l.mode == Mode.auto);
  bool get hasBus => legs.any((l) => l.mode == Mode.bus);
  bool get hasMetro => legs.any((l) => l.mode == Mode.metro);
  List<ServiceAlert> get alerts => [for (final l in legs) ...l.alerts];
  Leg? get stopover => legs.where((l) => l.mode == Mode.stopover).firstOrNull;

  String get signature => legs.where((l) => l.isTransit).map((l) => '${l.mode.name}:${l.label}:${l.fromName}:${l.toName}').join('|');

  /// Compact JSON for Gemini narration (facts only).
  Map<String, dynamic> toFacts() => {
        'start': start.toIso8601String(),
        'arrive': end.toIso8601String(),
        'durationMin': (durationSec / 60).round(),
        'fareRupees': fare,
        'walkMeters': walkM.round(),
        'steps': [
          for (final l in legs)
            {
              'mode': l.mode.name,
              'from': l.fromName,
              'to': l.toName,
              if (l.label != null) 'line': l.label,
              if (l.headsign != null) 'towards': l.headsign,
              'distanceM': l.distanceM.round(),
              'minutes': (l.rideSec / 60).round(),
              if (l.waitSec > 60) 'waitMin': (l.waitSec / 60).round(),
              'departAt': '${l.depart.hour.toString().padLeft(2, '0')}:${l.depart.minute.toString().padLeft(2, '0')}',
              if (l.stops > 0) 'stops': l.stops,
              if (l.note != null) 'note': l.note,
              if (l.shop != null) 'shop': '${l.shop!.name} (${l.shop!.location})',
              if (l.dwellMin > 0) 'stayMin': l.dwellMin,
              if (l.fare > 0) 'fare': l.fare,
            },
        ],
      };
}

class PlaceRef {
  final String name;
  final LatLng pos;
  final String? subtitle;
  const PlaceRef(this.name, this.pos, {this.subtitle});
}
