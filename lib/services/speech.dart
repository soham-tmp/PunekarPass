import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:just_audio/just_audio.dart';
import 'package:record/record.dart';

import '../core/lang.dart';
import 'gemini.dart';

/// Mic capture (PCM16 → WAV for Gemini audio understanding) and speech output.
class Speech {
  Speech._();
  static final Speech I = Speech._();

  final _rec = AudioRecorder();
  final _tts = FlutterTts();
  final _player = AudioPlayer();
  StreamSubscription<Uint8List>? _sub;
  final _buf = BytesBuilder();
  bool _recording = false;
  final ValueNotifier<bool> speaking = ValueNotifier(false);
  Set<String>? _voiceLocales;

  bool get recording => _recording;

  Future<bool> start() async {
    if (_recording) return true;
    if (!await _rec.hasPermission()) return false;
    _buf.clear();
    final stream = await _rec.startStream(const RecordConfig(
      encoder: AudioEncoder.pcm16bits,
      sampleRate: 16000,
      numChannels: 1,
      echoCancel: true,
      noiseSuppress: true,
    ));
    _sub = stream.listen(_buf.add);
    _recording = true;
    return true;
  }

  /// Stops recording and returns WAV bytes (null if too short).
  Future<Uint8List?> stop() async {
    if (!_recording) return null;
    _recording = false;
    await _rec.stop();
    await _sub?.cancel();
    final pcm = _buf.takeBytes();
    if (pcm.length < 16000) return null; // < 0.5 s
    return wavFromPcm16(pcm, sampleRate: 16000);
  }

  Future<void> cancel() async {
    if (_recording) {
      _recording = false;
      await _rec.stop();
      await _sub?.cancel();
      _buf.clear();
    }
  }

  Future<bool> _hasDeviceVoice(AppLang lang) async {
    if (_voiceLocales == null) {
      try {
        final v = await _tts.getVoices;
        _voiceLocales = {
          if (v is List)
            for (final x in v)
              if (x is Map && x['locale'] != null) (x['locale'] as String).toLowerCase().replaceAll('_', '-'),
        };
      } catch (_) {
        _voiceLocales = {};
      }
    }
    final want = lang.locale.toLowerCase();
    return _voiceLocales!.any((l) => l == want || l.startsWith('${want.split('-').first}-'));
  }

  Future<void> stopSpeaking() async {
    speaking.value = false;
    try {
      await _tts.stop();
      await _player.stop();
    } catch (_) {}
  }

  /// Speak [text]; uses the device voice if the language is installed,
  /// otherwise Gemini TTS (natural Indian-language voice).
  Future<void> say(String text, AppLang lang) async {
    final clean = text.replaceAll(RegExp(r'[*#_`]'), '').trim();
    if (clean.isEmpty) return;
    await stopSpeaking();
    speaking.value = true;
    try {
      if (lang == AppLang.en || await _hasDeviceVoice(lang)) {
        await _tts.setLanguage(lang.locale);
        await _tts.setSpeechRate(kIsWeb ? 0.95 : 0.5);
        final done = Completer<void>();
        _tts.setCompletionHandler(() {
          if (!done.isCompleted) done.complete();
        });
        _tts.setErrorHandler((_) {
          if (!done.isCompleted) done.complete();
        });
        await _tts.speak(clean);
        await done.future.timeout(const Duration(seconds: 60), onTimeout: () {});
      } else {
        final wav = await Gemini.I.speak(clean.length > 600 ? clean.substring(0, 600) : clean);
        await _player.setUrl('data:audio/wav;base64,${base64Encode(wav)}');
        await _player.play();
      }
    } catch (e) {
      debugPrint('TTS failed: $e');
    } finally {
      speaking.value = false;
    }
  }
}
