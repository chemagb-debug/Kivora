import 'package:material_ui/material_ui.dart';

/// Identidad visual KIVORA: negro, grafito, morado eléctrico, azul neón y turquesa.
class K {
  static const black = Color(0xFF07070B);
  static const graphite = Color(0xFF12121A);
  static const surface = Color(0xFF1A1A26);
  static const surface2 = Color(0xFF232333);
  static const stroke = Color(0x22FFFFFF);
  static const purple = Color(0xFF8B5CF6);
  static const violet = Color(0xFFA855F7);
  static const neonBlue = Color(0xFF3B82F6);
  static const cyan = Color(0xFF00D4FF);
  static const turquoise = Color(0xFF2DD4BF);
  static const pink = Color(0xFFEC4899);
  static const text = Color(0xFFF4F4F8);
  static const textDim = Color(0xFF9A9AB0);
  static const danger = Color(0xFFFF5470);

  static const brand = LinearGradient(colors: [purple, neonBlue, turquoise], begin: Alignment.topLeft, end: Alignment.bottomRight);
  static const privateGrad = LinearGradient(colors: [Color(0xFF0EA5A0), Color(0xFF2563EB)], begin: Alignment.topLeft, end: Alignment.bottomRight);
  static const worldGrad = LinearGradient(colors: [Color(0xFFA855F7), Color(0xFFEC4899), Color(0xFFF97316)], begin: Alignment.topLeft, end: Alignment.bottomRight);
  static const retroGrad = LinearGradient(colors: [Color(0xFF008080), Color(0xFF000080)], begin: Alignment.topLeft, end: Alignment.bottomRight);
  static const aiGrad = LinearGradient(colors: [Color(0xFF00D4FF), Color(0xFF8B5CF6), Color(0xFFEC4899)], begin: Alignment.topLeft, end: Alignment.bottomRight);
  static const vaultGrad = LinearGradient(colors: [Color(0xFF475569), Color(0xFF1E293B)], begin: Alignment.topLeft, end: Alignment.bottomRight);

  static ThemeData theme() {
    final base = ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      colorScheme: const ColorScheme.dark(
        primary: purple,
        secondary: turquoise,
        tertiary: cyan,
        surface: graphite,
        error: danger,
        onPrimary: Colors.white,
        onSurface: text,
      ),
      scaffoldBackgroundColor: black,
    );
    return base.copyWith(
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: text, letterSpacing: -0.3),
      ),
      textTheme: base.textTheme.apply(bodyColor: text, displayColor: text),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: stroke)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: stroke)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: purple, width: 1.5)),
        labelStyle: const TextStyle(color: textDim),
        hintStyle: const TextStyle(color: textDim),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: surface2,
        contentTextStyle: const TextStyle(color: text),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: graphite.withValues(alpha: 0.92),
        indicatorColor: purple.withValues(alpha: 0.25),
        labelTextStyle: WidgetStateProperty.all(const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
        height: 68,
      ),
      dividerTheme: const DividerThemeData(color: stroke, thickness: 0.5),
      bottomSheetTheme: const BottomSheetThemeData(backgroundColor: graphite, showDragHandle: true),
      dialogTheme: DialogThemeData(backgroundColor: surface, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder()}),
    );
  }
}
