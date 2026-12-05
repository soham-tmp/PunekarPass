import 'package:flutter_test/flutter_test.dart';
import 'package:punekar_pass/data/network.dart';
import 'package:punekar_pass/services/geocoder.dart';
import 'package:punekar_pass/services/tickets.dart';
import 'package:punekar_pass/planner/planner.dart';
import 'package:punekar_pass/planner/models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => Network.load());

  test('local search tolerates misspellings', () {
    expect(Geocoder.local('panchsheel towers').first.name, 'Panchshil Towers, Kharadi');
    expect(Geocoder.local('balewadi fata').first.name, contains('Balewadi Phata'));
    expect(Geocoder.local('hinjawadi phase 1 metro').first.name, contains('Hinjawadi Phase 1'));
  });

  test('mentions finds Marathi places with case endings', () {
    final m = Geocoder.mentions('मला बालेवाडी फाट्यावरून पंचशील टॉवर्सला जायचं आहे');
    expect(m.length, greaterThanOrEqualTo(2));
    expect(m.first.name, contains('Balewadi Phata'));
    expect(m.last.name, 'Panchshil Towers, Kharadi');
  });

  test('mentions finds English places', () {
    final m = Geocoder.mentions('I want to go from Deccan to Phoenix mall');
    expect(m.map((p) => p.name), containsAll(['Deccan Gymkhana', 'Phoenix Marketcity, Viman Nagar']));
  });

  test('tickets split per operator and QR signatures verify', () {
    final o = Network.I.places.firstWhere((p) => p.name.startsWith('Balewadi Phata, Baner'));
    final d = Network.I.places.firstWhere((p) => p.name.startsWith('Panchshil Towers'));
    final it = Planner.I.plan(PlaceRef(o.name, o.pos), PlaceRef(d.name, d.pos), at: DateTime(2026, 12, 6, 9)).first;
    final lines = TicketStore.linesFor(it);
    expect(lines.map((l) => l.kind), containsAll([TicketKind.pink, TicketKind.maha]));
    expect(lines.fold(0, (a, l) => a + l.fare), it.fare);
    expect(TicketStore.verify('PPASS1.abc.0000000000000000'), isFalse);
  });
}
