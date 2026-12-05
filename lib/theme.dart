import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

/// "Metro" design system: Pune Metro inspired, Pink Line as hero colour.
class PP {
  // Line + mode colours
  static const pink = Color(0xFFF91C91);
  static const pinkDeep = Color(0xFFC2126F);
  static const aqua = Color(0xFF00A9CE);
  static const purple = Color(0xFF7B2D8E);
  static const bus = Color(0xFFE4572E); // PMPML red-orange
  static const auto = Color(0xFFF2B705); // auto-rickshaw yellow
  static const autoDark = Color(0xFF1F3D2B); // auto green-black
  static const walk = Color(0xFF6B7280);

  // Surfaces
  static const navy = Color(0xFF1B1F4B);
  static const ink = Color(0xFF14152B);
  static const sub = Color(0xFF5E6278);
  static const bg = Color(0xFFF6F5FA);
  static const card = Colors.white;
  static const line = Color(0xFFE7E5EF);
  static const ok = Color(0xFF12A150);
  static const warn = Color(0xFFF59E0B);
  static const danger = Color(0xFFDC2626);
  static const ai = Color(0xFF6D28D9);

  static const heroGradient = LinearGradient(
    colors: [Color(0xFFF91C91), Color(0xFF8E2DE2)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const navyGradient = LinearGradient(
    colors: [Color(0xFF1B1F4B), Color(0xFF3A1C71)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static Color lineColor(String id) => switch (id) {
        'pink' => pink,
        'aqua' => aqua,
        'purple' => purple,
        _ => navy,
      };

  static List<BoxShadow> shadow([double o = 0.08]) => [
        BoxShadow(color: Colors.black.withValues(alpha: o), blurRadius: 18, offset: const Offset(0, 6)),
      ];

  static ThemeData theme() {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: pink, primary: pink, secondary: navy, surface: Colors.white),
      scaffoldBackgroundColor: bg,
    );
    final deva = GoogleFonts.notoSansDevanagari().fontFamily;
    final text = GoogleFonts.plusJakartaSansTextTheme(base.textTheme).apply(
      bodyColor: ink,
      displayColor: ink,
      fontFamilyFallback: [if (deva != null) deva],
    );
    return base.copyWith(
      textTheme: text,
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: ink),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: pink,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: navy,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          side: const BorderSide(color: line, width: 1.4),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: const BorderSide(color: line),
        labelStyle: const TextStyle(fontWeight: FontWeight.w600, color: ink),
      ),
      cardTheme: CardThemeData(
        color: card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: pink.withValues(alpha: 0.12),
        labelTextStyle: WidgetStateProperty.all(const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: pink, width: 1.6)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    );
  }
}
