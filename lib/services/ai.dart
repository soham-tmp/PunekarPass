import 'dart:convert';
import 'dart:typed_data';

import '../core/geo.dart';
import '../core/lang.dart';
import '../data/network.dart';
import '../planner/models.dart';
import 'gemini.dart';

class AssistantIntent {
  final String intent;
  final String? transcript, origin, destination, category, routeNumber;
  final int? dwellMinutes;
  final String reply;
  AssistantIntent(this.intent, this.reply,
      {this.transcript, this.origin, this.destination, this.category, this.routeNumber, this.dwellMinutes});

  factory AssistantIntent.fromJson(Map<String, dynamic> j) {
    String? s(String k) {
      final v = j[k];
      if (v is! String) return null;
      final t = v.trim();
      return t.isEmpty || t.toLowerCase() == 'none' || t.toLowerCase() == 'null' ? null : t;
    }

    final dm = j['dwellMinutes'];
    return AssistantIntent(
      s('intent') ?? 'general',
      s('reply') ?? '',
      transcript: s('transcript'),
      origin: s('origin'),
      destination: s('destination'),
      category: s('category'),
      routeNumber: s('routeNumber'),
      dwellMinutes: dm is num && dm > 0 ? dm.toInt() : null,
    );
  }
}

class SignItem {
  final String original, translation, transliteration, kind;
  SignItem(this.original, this.translation, this.transliteration, this.kind);
}

class SignResult {
  final List<SignItem> items;
  final String? routeNumber, destination, summary;
  SignResult(this.items, this.routeNumber, this.destination, this.summary);
}

/// All Gemini-powered features. Every prompt keeps the model away from inventing
/// transit facts: routes/times/fares come from the deterministic planner.
class AI {
  static String _placeList() {
    final names = <String>{for (final p in Network.I.places) p.name};
    return names.join('; ');
  }

  static String _langName(AppLang l) => switch (l) {
        AppLang.en => 'English',
        AppLang.hi => 'Hindi (Devanagari script)',
        AppLang.mr => 'Marathi (Devanagari script)',
      };

  static const _intentSchema = {
    'type': 'object',
    'properties': {
      'transcript': {'type': 'string', 'description': 'Exact words of the user (audio) in original script'},
      'intent': {
        'type': 'string',
        'enum': ['plan_trip', 'add_stop', 'set_stop_duration', 'bus_status', 'service_alerts', 'show_tickets', 'buy_tickets', 'general'],
      },
      'origin': {'type': 'string'},
      'destination': {'type': 'string'},
      'category': {
        'type': 'string',
        'enum': ['coffee', 'gift', 'food', 'books', 'none'],
      },
      'dwellMinutes': {'type': 'integer'},
      'routeNumber': {'type': 'string'},
      'reply': {'type': 'string'},
    },
    'required': ['intent', 'origin', 'destination', 'reply'],
    'propertyOrdering': ['transcript', 'intent', 'origin', 'destination', 'category', 'dwellMinutes', 'routeNumber', 'reply'],
  };

  static Future<AssistantIntent> understand({
    required AppLang lang,
    String? text,
    Uint8List? wavAudio,
    required List<(String role, String text)> history,
    String? tripContext,
  }) async {
    final system = '''
You are "Saathi", the voice/chat assistant inside PunekarPass, a Pune commuting app that plans trips across
Pune Metro (Purple Line 1 PCMC–Swargate, Aqua Line 2 Vanaz–Ramwadi, Pink Line 3 Hinjewadi/Maan–District Court; all meet at District Court),
PMPML city buses and PMPML shared autos (hubs: Hinjewadi Phase 1 metro, Balewadi High Street metro, Kalyani Nagar metro, Ramwadi metro for Kharadi, Hadapsar Gadital).
Users speak English, Hindi or Marathi, often romanised or mixed (e.g. "Mala Balewadi Phata varun Panchshil Towers la jaycha aahe").

Return JSON only. Rules:
- intent: plan_trip (user wants directions), add_stop (wants coffee/gift/food/books on the way), set_stop_duration (tells how many minutes they will stay),
  bus_status (asks about a bus number), service_alerts (asks about disruptions / bus not stopping), show_tickets, buy_tickets, general (anything else).
- origin/destination: map to the closest canonical name from KNOWN PLACES when it plausibly matches (fix phonetic/misheard spellings, e.g. "Bhalewadi Khata" -> "Balewadi Phata, Baner",
  "Panchsheel tower" -> "Panchshil Towers, Kharadi"). If not in the list, give the place name in Latin script. If the user does not give a start point or says "here"/"my location",
  set origin to "CURRENT_LOCATION". For follow-ups, reuse places from the conversation.
- ALWAYS fill both origin and destination keys (use "" when not applicable). For plan_trip the destination must never be empty if the user named a place.
- category: for add_stop. dwellMinutes: minutes the user wants to stay (set_stop_duration or add_stop if mentioned).
- reply: ONE or TWO short friendly sentences in ${_langName(lang)}, spoken style. Never state bus numbers, timings or fares yourself — the app computes and shows them.
  For plan_trip say you are finding the best route. For add_stop say you are checking shops on the route.
- If audio is given, put the verbatim transcript in "transcript".

KNOWN PLACES: ${_placeList()}
''';
    final convo = StringBuffer();
    for (final (r, t) in history.take(10)) {
      convo.writeln('$r: $t');
    }
    final ctx = [
      if (tripContext != null) 'Current planned trip: $tripContext',
      if (convo.isNotEmpty) 'Conversation so far:\n$convo',
      'Reply language: ${_langName(lang)}',
    ].join('\n');
    final parts = <Map<String, dynamic>>[
      Gemini.text(ctx),
      if (wavAudio != null) Gemini.inline('audio/wav', wavAudio),
      Gemini.text(wavAudio != null ? 'The user spoke the attached audio.' : 'User: ${text ?? ''}'),
    ];
    final j = await Gemini.I.generateJson(
      contents: [Gemini.user(parts)],
      schema: _intentSchema,
      system: system,
      hedgeAfter: Duration(seconds: wavAudio != null ? 6 : 4),
    );
    return AssistantIntent.fromJson(j);
  }

  static Future<String> narrate(Itinerary it, AppLang lang) async {
    final facts = jsonEncode(it.toFacts());
    final t = await Gemini.I.generate(
      system: 'You write clear step-by-step public transport directions for commuters in Pune.',
      contents: [
        Gemini.user([
          Gemini.text('''
Write the directions in ${_langName(lang)} using ONLY the facts in this JSON (do not add stations, buses, times or fares that are not present).
Format: numbered steps, one short line each (max 9 lines), covering WHEN (clock time), WHERE (station/stop, direction "towards X"),
WHAT (metro line or bus/auto number) and HOW LONG. Transfers: say where to change. Stopover: say what to do there and for how long.
End with one line: arrival time and total fare in rupees. Keep line names recognisable (e.g. "Pink Line (Line 3)"), plain text, no markdown.
FACTS: $facts'''),
        ]),
      ],
      temperature: 0.3,
      hedgeAfter: const Duration(seconds: 6),
    );
    return t.replaceAll('**', '').trim();
  }

  static const _signSchema = {
    'type': 'object',
    'properties': {
      'items': {
        'type': 'array',
        'items': {
          'type': 'object',
          'properties': {
            'original': {'type': 'string'},
            'translation': {'type': 'string'},
            'transliteration': {'type': 'string'},
            'kind': {
              'type': 'string',
              'enum': ['route_number', 'destination', 'via', 'station', 'instruction', 'warning', 'other'],
            },
          },
          'required': ['original', 'translation', 'kind'],
        },
      },
      'routeNumber': {'type': 'string'},
      'destination': {'type': 'string'},
      'summary': {'type': 'string'},
    },
    'required': ['items'],
  };

  static Future<SignResult> readSign(Uint8List image, String mime, AppLang lang) async {
    final j = await Gemini.I.generateJson(
      system: 'You read signage in Pune public transport (PMPML bus destination boards, route numbers, metro station signs, notices) for newcomers who cannot read Marathi.',
      contents: [
        Gemini.user([
          Gemini.inline(mime, image),
          Gemini.text('''
Extract every readable text block (Marathi/Devanagari, Hindi or English) from the photo, in reading order.
For each: original text exactly as written; translation into ${_langName(lang)}; transliteration in Latin script; kind.
Convert Devanagari digits to Latin digits in routeNumber (e.g. ११४ -> 114). Place names should be transliterated, not literally translated.
summary: one helpful sentence in ${_langName(lang)} telling the commuter what this sign/bus is (e.g. "Bus 114 going to Mhalunge via Baner").
If there is no readable text, return an empty items list and say so in summary.'''),
        ]),
      ],
      schema: _signSchema,
      timeout: const Duration(seconds: 30),
      hedgeAfter: const Duration(seconds: 8),
    );
    final items = [
      for (final x in (j['items'] as List? ?? []))
        SignItem(x['original'] ?? '', x['translation'] ?? '', x['transliteration'] ?? '', x['kind'] ?? 'other'),
    ];
    final rn = j['routeNumber'] is String ? devanagariDigits(j['routeNumber'] as String).trim() : null;
    return SignResult(items, rn == null || rn.isEmpty ? null : rn, j['destination'], j['summary']);
  }
}
