import 'package:flutter/material.dart';

/// Interface neutre, un accent, couleurs sémantiques réservées aux données.
class Brand {
  static const teal = Color(0xFF06574F);
  static const tealLight = Color(0xFF0F766E);
  static const gold = Color(0xFFCBD5E1);
  static const up = Color(0xFF16A34A);
  static const down = Color(0xFFDC2626);
  static const flat = Color(0xFF94A3B8);

  static const tabular = [FontFeature.tabularFigures()];

  static const heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF263442), Color(0xFF263442)],
  );

  /// Les secteurs sont identifiés par leur libellé, pas par un arc-en-ciel.
  static Color sector(String s) => const Color(0xFF64748B);

  static ThemeData theme(Brightness b) {
    final dark = b == Brightness.dark;
    final cs = ColorScheme.fromSeed(seedColor: tealLight, brightness: b).copyWith(
      surface: dark ? const Color(0xFF171C22) : const Color(0xFFFCFCFD),
      onSurface: dark ? const Color(0xFFE6EAF0) : const Color(0xFF1E2933),
    );
    final base = ThemeData(colorScheme: cs, useMaterial3: true);
    final radius = BorderRadius.circular(16);
    return base.copyWith(
      scaffoldBackgroundColor: dark ? const Color(0xFF11161C) : const Color(0xFFF5F6F8),
      appBarTheme: AppBarTheme(
        backgroundColor: dark ? const Color(0xFF11161C) : const Color(0xFFF5F6F8),
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 2,
        titleTextStyle: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, color: cs.onSurface),
      ),
      // Grandes polices : segments compacts, sans coche, texte sur une ligne
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          visualDensity: const VisualDensity(horizontal: -2, vertical: -1),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
          textStyle: WidgetStatePropertyAll(base.textTheme.labelLarge?.copyWith(fontSize: 13)),
        ),
      ),
      dialogTheme: DialogThemeData(
        titleTextStyle: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, color: cs.onSurface),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: const EdgeInsets.symmetric(vertical: 5),
        color: dark ? const Color(0xFF171C22) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: cs.outlineVariant.withValues(alpha: .5)),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? const Color(0xFF171C22) : Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: cs.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: cs.outlineVariant),
        ),
        isDense: true,
      ),
      chipTheme: base.chipTheme.copyWith(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        backgroundColor: dark ? const Color(0xFF171C22) : Colors.white,
        indicatorColor: cs.primary.withValues(alpha: dark ? .22 : .10),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => TextStyle(fontSize: 12, fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: dark ? const Color(0xFF171C22) : Colors.white,
        indicatorColor: cs.primary.withValues(alpha: dark ? .22 : .10),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          minimumSize: const Size(48, 48),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          minimumSize: const Size(48, 48),
        ),
      ),
      listTileTheme: const ListTileThemeData(minVerticalPadding: 10),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        },
      ),
      dividerTheme: DividerThemeData(color: cs.outlineVariant.withValues(alpha: .5), space: 1),
    );
  }
}
