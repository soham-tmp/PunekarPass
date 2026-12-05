/// Build-time configuration, injected with:
///   flutter run -d chrome --dart-define-from-file=.env
class AppConfig {
  static const String _keys = String.fromEnvironment('GEMINI_API_KEYS');
  static const String geminiModel =
      String.fromEnvironment('GEMINI_MODEL', defaultValue: 'gemini-3.6-flash');
  static const String geminiFallbackModel =
      String.fromEnvironment('GEMINI_FALLBACK_MODEL', defaultValue: 'gemini-3.5-flash-lite');
  static const String geminiTtsModel =
      String.fromEnvironment('GEMINI_TTS_MODEL', defaultValue: 'gemini-3.1-flash-tts-preview');

  static List<String> get geminiKeys =>
      _keys.split(',').map((k) => k.trim()).where((k) => k.isNotEmpty).toList();

  static bool get hasGemini => geminiKeys.isNotEmpty;

  /// Secret used to sign demo tickets (simulated issuer).
  static const String ticketSecret = 'punekarpass-demo-issuer-2026';

  static const String userAgentPackage = 'in.punekarpass.punekar_pass';
}
