import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../core/geo.dart';
import '../core/lang.dart';
import '../data/network.dart';
import '../planner/models.dart';
import '../planner/planner.dart';
import '../services/live.dart';

class StopCandidate {
  final Shop shop;
  final double offRouteM;
  final String where; // "Inside District Court Metro" / "300 m from Ramwadi Metro"
  StopCandidate(this.shop, this.offRouteM, this.where);
}

class AppState extends ChangeNotifier {
  AppState._();
  static final AppState I = AppState._();

  static final demoHome = PlaceRef('Balewadi Phata, Baner', const LatLng(18.56180, 73.77760), subtitle: 'Demo home');

  PlaceRef origin = demoHome;
  PlaceRef? destination;
  bool originIsGps = false;
  DateTime? leaveAt; // null = now

  List<Itinerary> results = [];
  Itinerary? selected;
  bool planning = false;

  AppLang? lastAssistantLang;
  AppLang translatorLang = AppLang.en;

  // Navigation (bottom tabs) — 0 plan, 1 live, 2 translate, 3 tickets
  final ValueNotifier<int> tab = ValueNotifier(0);

  DateTime get departTime => leaveAt ?? LiveService.clock();

  void setOrigin(PlaceRef p, {bool gps = false}) {
    origin = p;
    originIsGps = gps;
    notifyListeners();
  }

  void setDestination(PlaceRef? p) {
    destination = p;
    notifyListeners();
  }

  void swap() {
    if (destination == null) return;
    final o = origin;
    origin = destination!;
    destination = o;
    originIsGps = false;
    notifyListeners();
  }

  Future<String?> locate() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        return 'Location permission denied — using demo location.';
      }
      final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high))
          .timeout(const Duration(seconds: 12));
      final ll = LatLng(pos.latitude, pos.longitude);
      if (!isInPune(ll)) {
        setOrigin(demoHome);
        return 'You seem to be outside Pune — using demo location (Balewadi Phata).';
      }
      setOrigin(PlaceRef('My location', ll, subtitle: 'GPS'), gps: true);
      return null;
    } catch (e) {
      return 'Could not get location — using demo location.';
    }
  }

  List<Itinerary> plan() {
    if (destination == null) return [];
    planning = true;
    notifyListeners();
    results = Planner.I.plan(origin, destination!, at: departTime);
    selected = results.isNotEmpty ? results.first : null;
    planning = false;
    notifyListeners();
    return results;
  }

  void select(Itinerary it) {
    selected = it;
    notifyListeners();
  }

  /// Replace selected itinerary with one that includes a stop.
  Itinerary? addStop(Shop shop, int minutes) {
    if (destination == null) return null;
    final it = Planner.I.planWithStop(origin, destination!, shop, minutes, at: departTime);
    if (it != null) {
      results = [it, ...results.where((r) => r.stopover == null)];
      selected = it;
      notifyListeners();
    }
    return it;
  }

  void removeStop() {
    plan();
  }

  /// Shops along an itinerary: inside stations passed (zero detour) and near stops/exits.
  List<StopCandidate> stopsAlong(Itinerary it, String category) {
    final net = Network.I;
    final out = <StopCandidate>[];
    final seen = <String>{};
    // stations on metro legs (boarding, intermediate, alighting)
    final stationNames = <String>{};
    for (final l in it.legs.where((l) => l.mode == Mode.metro)) {
      stationNames.addAll(l.stopNames);
    }
    for (final s in net.shops.where((s) => s.inStation && s.category == category)) {
      if (stationNames.contains(s.stationName) && seen.add('${s.name}|${s.stationName}')) {
        out.add(StopCandidate(s, 0, 'Inside ${s.stationName} Metro · ${s.location}'));
      }
    }
    // Points where the commuter is on foot (leg ends) – off-route shops within 350 m
    final points = <(String, LatLng)>[];
    for (final l in it.legs) {
      if (l.isTransit) {
        points.add((l.toName, l.to));
      }
    }
    if (it.legs.isNotEmpty) points.add((it.legs.last.toName, it.legs.last.to));
    for (final s in net.shops.where((s) => !s.inStation && s.category == category)) {
      for (final (name, p) in points) {
        final d = haversine(s.pos, p);
        if (d <= 350 && seen.add('${s.name}|${s.pos}')) {
          out.add(StopCandidate(s, d, '${fmtDist(d)} from $name'));
        }
      }
    }
    out.sort((a, b) => a.offRouteM.compareTo(b.offRouteM));
    return out.take(8).toList();
  }

  String? tripContext() {
    final it = selected;
    if (it == null || destination == null) return null;
    final legs = it.legs.where((l) => l.isTransit).map((l) => '${l.label} ${l.fromName}→${l.toName}').join(', ');
    return 'From ${origin.name} to ${destination!.name}; arrives ${fmtTime(it.end)}; legs: $legs'
        '${it.stopover != null ? '; stop at ${it.stopover!.shop!.name} ${it.stopover!.dwellMin} min' : ''}';
  }
}
