import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../config.dart';
import '../planner/models.dart';

enum TicketKind { maha, pink, bus, auto }

class Ticket {
  final String id, title, operator, from, to, label;
  final TicketKind kind;
  final int fare;
  final DateTime issuedAt, validUntil;
  final String qr;
  final Map<String, String> extra;
  Ticket({
    required this.id,
    required this.kind,
    required this.title,
    required this.operator,
    required this.from,
    required this.to,
    required this.label,
    required this.fare,
    required this.issuedAt,
    required this.validUntil,
    required this.qr,
    this.extra = const {},
  });

  bool get active => DateTime.now().isBefore(validUntil);

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'title': title,
        'operator': operator,
        'from': from,
        'to': to,
        'label': label,
        'fare': fare,
        'issuedAt': issuedAt.toIso8601String(),
        'validUntil': validUntil.toIso8601String(),
        'qr': qr,
        'extra': extra,
      };

  factory Ticket.fromJson(Map<String, dynamic> j) => Ticket(
        id: j['id'],
        kind: TicketKind.values.byName(j['kind']),
        title: j['title'],
        operator: j['operator'],
        from: j['from'],
        to: j['to'],
        label: j['label'],
        fare: j['fare'],
        issuedAt: DateTime.parse(j['issuedAt']),
        validUntil: DateTime.parse(j['validUntil']),
        qr: j['qr'],
        extra: Map<String, String>.from(j['extra'] ?? {}),
      );
}

class Booking {
  final String id, from, to, paidVia;
  final DateTime createdAt;
  final int total;
  final List<Ticket> tickets;
  Booking(this.id, this.from, this.to, this.paidVia, this.createdAt, this.total, this.tickets);

  Map<String, dynamic> toJson() => {
        'id': id,
        'from': from,
        'to': to,
        'paidVia': paidVia,
        'createdAt': createdAt.toIso8601String(),
        'total': total,
        'tickets': [for (final t in tickets) t.toJson()],
      };

  factory Booking.fromJson(Map<String, dynamic> j) => Booking(j['id'], j['from'], j['to'], j['paidVia'],
      DateTime.parse(j['createdAt']), j['total'], [for (final t in j['tickets']) Ticket.fromJson(t)]);
}

class TicketLine {
  final TicketKind kind;
  final String title, operator, from, to, label;
  final int fare;
  final DateTime validUntil;
  final Map<String, String> extra;
  TicketLine(this.kind, this.title, this.operator, this.from, this.to, this.label, this.fare, this.validUntil,
      [this.extra = const {}]);
}

/// Issues signed demo tickets (simulated issuer until ONDC / PMPML integration).
class TicketStore extends ChangeNotifier {
  TicketStore._();
  static final TicketStore I = TicketStore._();
  static const _key = 'pp_bookings_v1';
  final List<Booking> bookings = [];

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key);
    if (raw != null) {
      try {
        bookings
          ..clear()
          ..addAll([for (final b in jsonDecode(raw)) Booking.fromJson(b)]);
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode([for (final b in bookings) b.toJson()]));
  }

  /// Splits an itinerary into operator tickets (Maha Metro L1+L2 / Line 3 / PMPML / Shared auto).
  static List<TicketLine> linesFor(Itinerary it) {
    final out = <TicketLine>[];
    final legs = it.legs;
    for (var i = 0; i < legs.length; i++) {
      final l = legs[i];
      if (l.fare <= 0) continue;
      switch (l.fareGroup) {
        case 'maha':
          var end = l;
          for (var k = i + 1; k < legs.length; k++) {
            final n = legs[k];
            if (n.mode == Mode.transfer) continue;
            if (n.mode == Mode.metro && n.routeId != 'pink' && n.fare == 0) {
              end = n;
              continue;
            }
            break;
          }
          out.add(TicketLine(TicketKind.maha, 'Pune Metro QR', 'Maha Metro · Lines 1 & 2', l.fromName, end.toName,
              end == l ? l.label! : 'Purple + Aqua', l.fare, l.depart.add(const Duration(hours: 3))));
        case 'pink':
          out.add(TicketLine(TicketKind.pink, 'Pune Metro Line 3 QR', 'Pink Line · Hinjewadi–Shivajinagar', l.fromName, l.toName,
              'Pink Line', l.fare, l.depart.add(const Duration(hours: 3))));
        default:
          if (l.mode == Mode.bus) {
            out.add(TicketLine(TicketKind.bus, 'PMPML e-Ticket', 'PMPML · Route ${l.label}', l.fromName, l.toName, l.label!,
                l.fare, l.arrive.add(const Duration(minutes: 60)), {'towards': l.headsign ?? ''}));
          } else if (l.mode == Mode.auto) {
            out.add(TicketLine(TicketKind.auto, 'Shared Auto Seat', 'PMPML Shared Auto · ${l.autoRoute?.name ?? ''}', l.fromName,
                l.toName, l.label!, l.fare, l.arrive.add(const Duration(minutes: 30)), {'hub': l.autoRoute?.hub.name ?? ''}));
          }
      }
    }
    return out;
  }

  static String _sign(Map<String, dynamic> payload) {
    final body = base64Url.encode(utf8.encode(jsonEncode(payload))).replaceAll('=', '');
    final mac = Hmac(sha256, utf8.encode(AppConfig.ticketSecret)).convert(utf8.encode(body)).toString().substring(0, 16);
    return 'PPASS1.$body.$mac';
  }

  static bool verify(String qr) {
    final p = qr.split('.');
    if (p.length != 3 || p[0] != 'PPASS1') return false;
    final mac = Hmac(sha256, utf8.encode(AppConfig.ticketSecret)).convert(utf8.encode(p[1])).toString().substring(0, 16);
    return mac == p[2];
  }

  Future<Booking> purchase(Itinerary it, String paidVia) async {
    final now = DateTime.now();
    final uuid = const Uuid();
    final tickets = <Ticket>[];
    var seat = 1;
    for (final tl in linesFor(it)) {
      final id = uuid.v4().substring(0, 8).toUpperCase();
      final extra = Map<String, String>.from(tl.extra);
      if (tl.kind == TicketKind.auto) {
        extra['queue'] = 'Q-${(now.minute * 7 + seat) % 90 + 10}';
        extra['seat'] = '${seat++}';
      }
      tickets.add(Ticket(
        id: id,
        kind: tl.kind,
        title: tl.title,
        operator: tl.operator,
        from: tl.from,
        to: tl.to,
        label: tl.label,
        fare: tl.fare,
        issuedAt: now,
        validUntil: tl.validUntil.isBefore(now) ? now.add(const Duration(hours: 2)) : tl.validUntil,
        qr: _sign({'t': id, 'k': tl.kind.name, 'f': tl.from, 'to': tl.to, 'r': tl.label, 'amt': tl.fare, 'iat': now.millisecondsSinceEpoch ~/ 1000}),
        extra: extra,
      ));
    }
    final total = tickets.fold(0, (a, t) => a + t.fare);
    final first = it.legs.first.fromName, last = it.legs.last.toName;
    final b = Booking(uuid.v4().substring(0, 8).toUpperCase(), first, last, paidVia, now, total, tickets);
    bookings.insert(0, b);
    await _save();
    notifyListeners();
    return b;
  }

  Future<void> clear() async {
    bookings.clear();
    await _save();
    notifyListeners();
  }
}
