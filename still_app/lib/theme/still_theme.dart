import 'package:flutter/material.dart';

/// Swiss / Braun Editorial Minimalism ("STILL") design tokens.
class StillColors {
  StillColors._();

  static const Color canvas = Color(0xFFF6F4EF);
  static const Color surface = Color(0xFFFDFCFA);
  static const Color well = Color(0xFFECE9E1);
  static const Color wellDeep = Color(0xFFE2DED4);

  static const Color hairline = Color(0xFFDDD9CE);
  static const Color hairlineStrong = Color(0xFFC6C1B4);

  static const Color ink = Color(0xFF171715);
  static const Color inkSecondary = Color(0xFF5B5952);
  static const Color inkMuted = Color(0xFF8B887F);

  // Muted Editorial Data Accents
  static const Color sage = Color(0xFF3B6E5C);
  static const Color sageSoft = Color(0xFFE6EFEA);
  static const Color cobalt = Color(0xFF355E8C);
  static const Color cobaltSoft = Color(0xFFE5ECF4);
  static const Color terracotta = Color(0xFFC25838);
  static const Color terracottaSoft = Color(0xFFF6E8E2);
  static const Color ochre = Color(0xFFB08026);
  static const Color ochreSoft = Color(0xFFF4ECDD);

  // Voice Exclusion Accent
  static const Color voiceAccent = Color(0xFF5D5388);
  static const Color voiceSoft = Color(0xFFEDEAF5);

  static const List<Color> carPalette = [
    sage,
    cobalt,
    terracotta,
    ochre,
    Color(0xFF6B5B7B),
    Color(0xFF4A6B6E),
  ];

  static Color softFor(Color accent) {
    if (accent == sage) return sageSoft;
    if (accent == cobalt) return cobaltSoft;
    if (accent == terracotta) return terracottaSoft;
    if (accent == ochre) return ochreSoft;
    return accent.withValues(alpha: 0.13);
  }
}

class StillTheme {
  StillTheme._();

  static const TextStyle monoStyle = TextStyle(
    fontFamily: 'monospace',
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle tabularStyle = TextStyle(
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static TextStyle eyebrow({Color? color}) => TextStyle(
        fontFamily: 'monospace',
        fontSize: 10.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.9,
        color: color ?? StillColors.inkMuted,
      );

  static TextStyle sectionTitle() => const TextStyle(
        fontFamily: 'monospace',
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.7,
        color: StillColors.inkSecondary,
      );

  static ThemeData build() {
    return ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: StillColors.canvas,
      colorScheme: const ColorScheme.light(
        surface: StillColors.surface,
        primary: StillColors.ink,
        secondary: StillColors.terracotta,
        onSurface: StillColors.ink,
        outline: StillColors.hairline,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: StillColors.canvas,
        foregroundColor: StillColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      dividerColor: StillColors.hairline,
      textTheme: const TextTheme(
        bodyLarge: TextStyle(color: StillColors.ink, fontSize: 15),
        bodyMedium: TextStyle(color: StillColors.ink, fontSize: 13.5),
        bodySmall: TextStyle(color: StillColors.inkSecondary, fontSize: 12),
      ),
    );
  }
}
