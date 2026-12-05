import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:punekar_pass/core/geo.dart';
import 'package:punekar_pass/data/network.dart';
import 'package:punekar_pass/planner/models.dart';
import 'package:punekar_pass/planner/planner.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async => Network.load());

  PlaceRef place(String name) {
    final p = Network.I.places.firstWhere((p) => p.name.toLowerCase().contains(name.toLowerCase()));
    return PlaceRef(p.name, p.pos);
  }

  void dump(List<Itinerary> its) {
    for (final it in its) {
      // ignore: avoid_print
      print('--- ${it.tags.join(", ")} | ${fmtDur(it.durationSec)} | ₹${it.fare} | walk ${fmtDist(it.walkM)}');
      for (final l in it.legs) {
        // ignore: avoid_print
        print('   ${l.mode.name.padRight(8)} ${l.label ?? ''} ${l.fromName} -> ${l.toName} '
            '(${fmtDist(l.distanceM)}, ride ${fmtDur(l.rideSec)}, wait ${fmtDur(l.waitSec)}, '
            'stops ${l.stops}, fare ${l.fare}) ${l.note ?? ''}');
      }
    }
  }

  final at = DateTime(2026, 12, 6, 9, 0);

  test('hero: Balewadi Phata -> Panchshil Towers uses Pink + Aqua via District Court', () {
    final its = Planner.I.plan(place('Balewadi Phata, Baner'), place('Panchshil Towers'), at: at);
    dump(its);
    expect(its, isNotEmpty);
    final best = its.first;
    expect(best.legs.any((l) => l.mode == Mode.metro && l.routeId == 'pink'), isTrue);
    expect(best.legs.any((l) => l.mode == Mode.metro && l.routeId == 'aqua'), isTrue);
    expect(best.legs.any((l) => l.mode == Mode.transfer), isTrue);
    expect(its.any((i) => i.hasAuto), isTrue, reason: 'shared auto from Ramwadi should be offered');
  });

  test('Hinjewadi office from Deccan', () {
    final its = Planner.I.plan(place('Deccan Gymkhana'), place('Persistent Systems'), at: at);
    dump(its);
    expect(its, isNotEmpty);
  });

  test('Swargate to Magarpatta (bus heavy)', () {
    final its = Planner.I.plan(place('Swargate Bus Stand'), place('Magarpatta City'), at: at);
    dump(its);
    expect(its, isNotEmpty);
  });

  test('stopover with coffee at District Court', () {
    final shop = Network.I.shops.firstWhere((s) => s.inStation && s.stationName == 'District Court' && s.category == 'coffee');
    final it = Planner.I.planWithStop(place('Balewadi Phata, Baner'), place('Panchshil Towers'), shop, 15, at: at);
    dump([it!]);
    expect(it.stopover, isNotNull);
  });

  test('short trip is walk only', () {
    final its = Planner.I.plan(PlaceRef('A', const LatLng(18.5642, 73.7798)), place('Balewadi Phata Metro'), at: at);
    expect(its.single.legs.single.mode, Mode.walk);
  });
}
