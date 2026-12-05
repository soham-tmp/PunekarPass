import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config.dart';

class GeminiException implements Exception {
  final String message;
  final bool fatal;
  GeminiException(this.message, {this.fatal = false});
  @override
  String toString() => message;
}

/// Minimal Gemini REST client with a key pool.
/// - Rotates to the next key on 429 / 5xx / timeouts (failover).
/// - Marks invalid keys dead for the session.
/// - Falls back to a second model if the primary keeps failing.
class Gemini {
  Gemini._();
  static final Gemini I = Gemini._();

  final List<String> _keys = AppConfig.geminiKeys;
  final Set<int> _dead = {};
  late int _cursor = _keys.isEmpty ? 0 : math.Random().nextInt(_keys.length);
  final Set<String> _noThinking = {};

  /// Visible counters (debug panel) so we don't burn through quota unnoticed.
  final ValueNotifier<int> calls = ValueNotifier(0);
  final ValueNotifier<int> failures = ValueNotifier(0);

  bool get available => _keys.length > _dead.length;

  String _nextKey() {
    for (var n = 0; n < _keys.length; n++) {
      _cursor = (_cursor + 1) % _keys.length;
      if (!_dead.contains(_cursor)) return _keys[_cursor];
    }
    throw GeminiException('No working Gemini API key');
  }

  static Map<String, dynamic> text(String t) => {'text': t};
  static Map<String, dynamic> inline(String mime, Uint8List bytes) => {
        'inlineData': {'mimeType': mime, 'data': base64Encode(bytes)},
      };
  static Map<String, dynamic> user(List<Map<String, dynamic>> parts) => {'role': 'user', 'parts': parts};
  static Map<String, dynamic> model(String t) => {
        'role': 'model',
        'parts': [text(t)],
      };

  /// Returns the concatenated text of the first candidate.
  ///
  /// Uses *hedged requests*: if the first call hasn't answered within [hedgeAfter],
  /// a second call goes out on another key (and later on the fallback model).
  /// The first successful answer wins, so a single stalled request never blocks the UI.
  Future<String> generate({
    required List<Map<String, dynamic>> contents,
    String? system,
    Map<String, dynamic>? schema,
    double temperature = 0.4,
    String? modelName,
    Duration timeout = const Duration(seconds: 25),
    Duration hedgeAfter = const Duration(seconds: 4),
    int maxAttempts = 4,
  }) async {
    if (_keys.isEmpty) throw GeminiException('Gemini keys missing. Run with --dart-define-from-file=.env');
    final primary = modelName ?? AppConfig.geminiModel;
    final done = Completer<String>();
    final deadline = DateTime.now().add(timeout);
    var launched = 0, finished = 0;
    Object? lastErr;

    void launch() {
      if (done.isCompleted || launched >= maxAttempts || DateTime.now().isAfter(deadline)) return;
      // Alternate models so a model-wide overload doesn't stall us: primary, fallback, primary, fallback…
      final model = launched.isOdd ? AppConfig.geminiFallbackModel : primary;
      launched++;
      _attempt(model, contents, system, schema, temperature, deadline.difference(DateTime.now())).then((out) {
        if (!done.isCompleted) done.complete(out);
      }).catchError((Object e) {
        lastErr = e;
        finished++;
        if (done.isCompleted) return;
        final fatal = e is GeminiException && e.fatal;
        if (!fatal && launched < maxAttempts) {
          launch(); // immediate failover on errors
        } else if (finished >= launched) {
          done.completeError(e is GeminiException ? e : GeminiException('Gemini unavailable: $e'));
        }
      });
    }

    launch();
    // Hedge: add a parallel attempt every [hedgeAfter] while nothing has answered.
    final hedger = Timer.periodic(hedgeAfter, (_) => launch());
    try {
      return await done.future.timeout(timeout + const Duration(seconds: 1));
    } on TimeoutException {
      throw lastErr is GeminiException ? lastErr as GeminiException : GeminiException('Gemini timed out');
    } finally {
      hedger.cancel();
    }
  }

  Future<String> _attempt(String m, List<Map<String, dynamic>> contents, String? system, Map<String, dynamic>? schema,
      double temperature, Duration left) async {
    final key = _nextKey();
    final keyIdx = _cursor;
    final body = {
      'contents': contents,
      if (system != null)
        'systemInstruction': {
          'parts': [text(system)],
        },
      'generationConfig': {
        'temperature': temperature,
        if (schema != null) 'responseMimeType': 'application/json',
        if (schema != null) 'responseSchema': schema,
        if (!_noThinking.contains(m)) 'thinkingConfig': {'thinkingLevel': 'minimal'},
      },
    };
    calls.value++;
    final sw = Stopwatch()..start();
    http.Response res;
    try {
      res = await http
          .post(
            Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$m:generateContent'),
            headers: {'Content-Type': 'application/json', 'x-goog-api-key': key},
            body: jsonEncode(body),
          )
          .timeout(left.isNegative ? const Duration(seconds: 1) : left);
    } on TimeoutException {
      failures.value++;
      debugPrint('[gemini] $m key#$keyIdx -> timeout');
      throw GeminiException('Gemini timed out');
    }
    debugPrint('[gemini] $m key#$keyIdx -> ${res.statusCode} in ${sw.elapsedMilliseconds} ms');
    if (res.statusCode == 200) {
      final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final cands = j['candidates'] as List?;
      if (cands == null || cands.isEmpty) throw GeminiException('Empty response');
      final parts = (cands.first['content']?['parts'] as List?) ?? [];
      final out = parts.map((p) => p['text'] ?? '').join();
      if (out.trim().isEmpty) throw GeminiException('Empty text');
      return out;
    }
    failures.value++;
    final err = utf8.decode(res.bodyBytes);
    if (res.statusCode == 400 && err.contains('API key not valid')) {
      _dead.add(keyIdx);
      throw GeminiException('Invalid key');
    }
    if (res.statusCode == 400 && err.toLowerCase().contains('thinking')) {
      _noThinking.add(m);
      throw GeminiException('Thinking config unsupported');
    }
    if (res.statusCode == 429 || res.statusCode >= 500 || res.statusCode == 404) {
      throw GeminiException('Gemini busy (${res.statusCode})');
    }
    throw GeminiException('Gemini error ${res.statusCode}: ${err.length > 200 ? err.substring(0, 200) : err}', fatal: true);
  }

  Future<Map<String, dynamic>> generateJson({
    required List<Map<String, dynamic>> contents,
    required Map<String, dynamic> schema,
    String? system,
    double temperature = 0.2,
    Duration timeout = const Duration(seconds: 25),
    Duration hedgeAfter = const Duration(seconds: 4),
  }) async {
    final t = await generate(
        contents: contents, system: system, schema: schema, temperature: temperature, timeout: timeout, hedgeAfter: hedgeAfter);
    try {
      return jsonDecode(t) as Map<String, dynamic>;
    } catch (_) {
      final s = t.indexOf('{'), e = t.lastIndexOf('}');
      if (s >= 0 && e > s) return jsonDecode(t.substring(s, e + 1)) as Map<String, dynamic>;
      throw GeminiException('Could not parse AI response');
    }
  }

  /// Gemini TTS -> 16-bit PCM wrapped as WAV bytes.
  Future<Uint8List> speak(String text, {String voice = 'Kore'}) async {
    final key = _nextKey();
    calls.value++;
    final res = await http
        .post(
          Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/${AppConfig.geminiTtsModel}:generateContent'),
          headers: {'Content-Type': 'application/json', 'x-goog-api-key': key},
          body: jsonEncode({
            'contents': [
              {
                'parts': [
                  {'text': text},
                ],
              },
            ],
            'generationConfig': {
              'responseModalities': ['AUDIO'],
              'speechConfig': {
                'voiceConfig': {
                  'prebuiltVoiceConfig': {'voiceName': voice},
                },
              },
            },
          }),
        )
        .timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) {
      failures.value++;
      throw GeminiException('TTS error ${res.statusCode}');
    }
    final j = jsonDecode(res.body);
    final data = j['candidates'][0]['content']['parts'][0]['inlineData'];
    final mime = data['mimeType'] as String;
    final rate = int.tryParse(RegExp(r'rate=(\d+)').firstMatch(mime)?.group(1) ?? '') ?? 24000;
    return wavFromPcm16(base64Decode(data['data']), sampleRate: rate);
  }
}

Uint8List wavFromPcm16(Uint8List pcm, {int sampleRate = 16000, int channels = 1}) {
  final b = BytesBuilder();
  final byteRate = sampleRate * channels * 2;
  void u32(int v) => b.add(Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little));
  void u16(int v) => b.add(Uint8List(2)..buffer.asByteData().setUint16(0, v, Endian.little));
  b.add(ascii.encode('RIFF'));
  u32(36 + pcm.length);
  b.add(ascii.encode('WAVEfmt '));
  u32(16);
  u16(1);
  u16(channels);
  u32(sampleRate);
  u32(byteRate);
  u16(channels * 2);
  u16(16);
  b.add(ascii.encode('data'));
  u32(pcm.length);
  b.add(pcm);
  return b.toBytes();
}
