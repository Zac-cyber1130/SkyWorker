import 'package:material_ui/material_ui.dart';

enum AppThemeStyle {
  starluxGold,
  evaGreen,
  chinaAirlinesBlue,
}

extension AppThemeStyleX on AppThemeStyle {
  String get key => switch (this) {
        AppThemeStyle.starluxGold => 'starlux_gold',
        AppThemeStyle.evaGreen => 'eva_green',
        AppThemeStyle.chinaAirlinesBlue => 'china_airlines_blue',
      };

  String get displayName => switch (this) {
        AppThemeStyle.starluxGold => '星宇大地金（預設）',
        AppThemeStyle.evaGreen => '長榮經典綠',
        AppThemeStyle.chinaAirlinesBlue => '華航經典藍',
      };

  String get subtitle => switch (this) {
        AppThemeStyle.starluxGold => '象牙白 × 香檳大地金 × 曜石黑精品航空風格',
        AppThemeStyle.evaGreen => '淺霧綠白 × 長榮經典翠綠 × 暖橘細節',
        AppThemeStyle.chinaAirlinesBlue => '晨曦淺藍白 × 深海典雅藍 × 梅花緋紅細節',
      };

  Color get previewPrimary => switch (this) {
        AppThemeStyle.starluxGold => const Color(0xFF231F20),
        AppThemeStyle.evaGreen => const Color(0xFF005A32),
        AppThemeStyle.chinaAirlinesBlue => const Color(0xFF003B71),
      };

  Color get previewAccent => switch (this) {
        AppThemeStyle.starluxGold => const Color(0xFFA6895B),
        AppThemeStyle.evaGreen => const Color(0xFFE87722),
        AppThemeStyle.chinaAirlinesBlue => const Color(0xFFC8102E),
      };

  static AppThemeStyle fromKey(String? key) {
    return switch (key) {
      'eva_green' => AppThemeStyle.evaGreen,
      'china_airlines_blue' => AppThemeStyle.chinaAirlinesBlue,
      _ => AppThemeStyle.starluxGold,
    };
  }
}

/// Custom design tokens for SkyWorker Style 3 (Boutique Aviation × Cute Accents).
@immutable
class SkyThemeExtension extends ThemeExtension<SkyThemeExtension> {
  final Color canvasBg;
  final Color surfaceCard;
  final Color surfaceTint;
  final Color accentBrand;
  final Color accentSoft;
  final Color borderSubtle;
  final Color flightBarBg;
  final Color flightBarFg;
  final Color dayOffBg;
  final Color dayOffFg;
  final Color layoverBg;
  final Color layoverFg;
  final Color dutyBg;
  final Color dutyFg;
  final Color mutedText;

  const SkyThemeExtension({
    required this.canvasBg,
    required this.surfaceCard,
    required this.surfaceTint,
    required this.accentBrand,
    required this.accentSoft,
    required this.borderSubtle,
    required this.flightBarBg,
    required this.flightBarFg,
    required this.dayOffBg,
    required this.dayOffFg,
    required this.layoverBg,
    required this.layoverFg,
    required this.dutyBg,
    required this.dutyFg,
    required this.mutedText,
  });

  List<BoxShadow> get cardShadow => [
        BoxShadow(
          color: const Color(0xFF1E1C1A).withValues(alpha: 0.05),
          blurRadius: 16,
          offset: const Offset(0, 4),
        ),
        BoxShadow(
          color: const Color(0xFF1E1C1A).withValues(alpha: 0.02),
          blurRadius: 4,
          offset: const Offset(0, 1),
        ),
      ];

  List<BoxShadow> get navShadow => [
        BoxShadow(
          color: const Color(0xFF1E1C1A).withValues(alpha: 0.08),
          blurRadius: 22,
          offset: const Offset(0, 8),
        ),
      ];

  @override
  SkyThemeExtension copyWith({
    Color? canvasBg,
    Color? surfaceCard,
    Color? surfaceTint,
    Color? accentBrand,
    Color? accentSoft,
    Color? borderSubtle,
    Color? flightBarBg,
    Color? flightBarFg,
    Color? dayOffBg,
    Color? dayOffFg,
    Color? layoverBg,
    Color? layoverFg,
    Color? dutyBg,
    Color? dutyFg,
    Color? mutedText,
  }) {
    return SkyThemeExtension(
      canvasBg: canvasBg ?? this.canvasBg,
      surfaceCard: surfaceCard ?? this.surfaceCard,
      surfaceTint: surfaceTint ?? this.surfaceTint,
      accentBrand: accentBrand ?? this.accentBrand,
      accentSoft: accentSoft ?? this.accentSoft,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      flightBarBg: flightBarBg ?? this.flightBarBg,
      flightBarFg: flightBarFg ?? this.flightBarFg,
      dayOffBg: dayOffBg ?? this.dayOffBg,
      dayOffFg: dayOffFg ?? this.dayOffFg,
      layoverBg: layoverBg ?? this.layoverBg,
      layoverFg: layoverFg ?? this.layoverFg,
      dutyBg: dutyBg ?? this.dutyBg,
      dutyFg: dutyFg ?? this.dutyFg,
      mutedText: mutedText ?? this.mutedText,
    );
  }

  @override
  SkyThemeExtension lerp(ThemeExtension<SkyThemeExtension>? other, double t) {
    if (other is! SkyThemeExtension) return this;
    return SkyThemeExtension(
      canvasBg: Color.lerp(canvasBg, other.canvasBg, t) ?? canvasBg,
      surfaceCard: Color.lerp(surfaceCard, other.surfaceCard, t) ?? surfaceCard,
      surfaceTint: Color.lerp(surfaceTint, other.surfaceTint, t) ?? surfaceTint,
      accentBrand: Color.lerp(accentBrand, other.accentBrand, t) ?? accentBrand,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t) ?? accentSoft,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t) ?? borderSubtle,
      flightBarBg: Color.lerp(flightBarBg, other.flightBarBg, t) ?? flightBarBg,
      flightBarFg: Color.lerp(flightBarFg, other.flightBarFg, t) ?? flightBarFg,
      dayOffBg: Color.lerp(dayOffBg, other.dayOffBg, t) ?? dayOffBg,
      dayOffFg: Color.lerp(dayOffFg, other.dayOffFg, t) ?? dayOffFg,
      layoverBg: Color.lerp(layoverBg, other.layoverBg, t) ?? layoverBg,
      layoverFg: Color.lerp(layoverFg, other.layoverFg, t) ?? layoverFg,
      dutyBg: Color.lerp(dutyBg, other.dutyBg, t) ?? dutyBg,
      dutyFg: Color.lerp(dutyFg, other.dutyFg, t) ?? dutyFg,
      mutedText: Color.lerp(mutedText, other.mutedText, t) ?? mutedText,
    );
  }

  static const starlux = SkyThemeExtension(
    canvasBg: Color(0xFFF7F5F2),
    surfaceCard: Color(0xFFFFFFFF),
    surfaceTint: Color(0xFFFBF9F5),
    accentBrand: Color(0xFFA6895B),
    accentSoft: Color(0xFFEFE8DC),
    borderSubtle: Color(0xFFEAE4DA),
    flightBarBg: Color(0xFFA6895B),
    flightBarFg: Color(0xFFFFFFFF),
    dayOffBg: Color(0xFFF2EDFA),
    dayOffFg: Color(0xFF6E569E),
    layoverBg: Color(0xFFF7EFE2),
    layoverFg: Color(0xFF8A6B3E),
    dutyBg: Color(0xFFEEF4FA),
    dutyFg: Color(0xFF3A648C),
    mutedText: Color(0xFF6E675F),
  );

  static const eva = SkyThemeExtension(
    canvasBg: Color(0xFFF3F8F5),
    surfaceCard: Color(0xFFFFFFFF),
    surfaceTint: Color(0xFFF7FBF8),
    accentBrand: Color(0xFF007A43),
    accentSoft: Color(0xFFDCF0E4),
    borderSubtle: Color(0xFFDCEAE1),
    flightBarBg: Color(0xFF006E3C),
    flightBarFg: Color(0xFFFFFFFF),
    dayOffBg: Color(0xFFF2EDFA),
    dayOffFg: Color(0xFF6E569E),
    layoverBg: Color(0xFFFFF2E6),
    layoverFg: Color(0xFFB55812),
    dutyBg: Color(0xFFEAF4EE),
    dutyFg: Color(0xFF206342),
    mutedText: Color(0xFF5D6D64),
  );

  static const chinaAirlines = SkyThemeExtension(
    canvasBg: Color(0xFFF4F7FB),
    surfaceCard: Color(0xFFFFFFFF),
    surfaceTint: Color(0xFFF7FAFE),
    accentBrand: Color(0xFF1C5AA6),
    accentSoft: Color(0xFFDCE8F6),
    borderSubtle: Color(0xFFDCE6F2),
    flightBarBg: Color(0xFF0E4D8A),
    flightBarFg: Color(0xFFFFFFFF),
    dayOffBg: Color(0xFFF2EDFA),
    dayOffFg: Color(0xFF6E569E),
    layoverBg: Color(0xFFFCECEF),
    layoverFg: Color(0xFFA3162D),
    dutyBg: Color(0xFFEDF3FB),
    dutyFg: Color(0xFF28548A),
    mutedText: Color(0xFF5D6878),
  );
}

extension SkyThemeContext on BuildContext {
  SkyThemeExtension get sky =>
      Theme.of(this).extension<SkyThemeExtension>() ?? SkyThemeExtension.starlux;
}

class AppTheme {
  static ThemeData build(AppThemeStyle style) {
    return switch (style) {
      AppThemeStyle.starluxGold => _buildTheme(
          seed: const Color(0xFFA6895B),
          primary: const Color(0xFF231F20),
          secondary: const Color(0xFFA6895B),
          sky: SkyThemeExtension.starlux,
        ),
      AppThemeStyle.evaGreen => _buildTheme(
          seed: const Color(0xFF006E3C),
          primary: const Color(0xFF005A32),
          secondary: const Color(0xFFE87722),
          sky: SkyThemeExtension.eva,
        ),
      AppThemeStyle.chinaAirlinesBlue => _buildTheme(
          seed: const Color(0xFF0E4D8A),
          primary: const Color(0xFF003B71),
          secondary: const Color(0xFFC8102E),
          sky: SkyThemeExtension.chinaAirlines,
        ),
    };
  }

  static ThemeData _buildTheme({
    required Color seed,
    required Color primary,
    required Color secondary,
    required SkyThemeExtension sky,
  }) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: seed,
      primary: primary,
      onPrimary: Colors.white,
      secondary: secondary,
      onSecondary: Colors.white,
      surface: sky.surfaceCard,
      brightness: Brightness.light,
    );

    final textTheme = TextTheme(
      headlineSmall: TextStyle(
        fontSize: 20,
        height: 1.25,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: primary,
      ),
      titleLarge: TextStyle(
        fontSize: 17.5,
        height: 1.30,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.1,
        color: primary,
      ),
      titleMedium: TextStyle(
        fontSize: 15,
        height: 1.30,
        fontWeight: FontWeight.w600,
        color: primary,
      ),
      titleSmall: TextStyle(
        fontSize: 14,
        height: 1.35,
        fontWeight: FontWeight.w600,
        color: primary,
      ),
      bodyLarge: TextStyle(
        fontSize: 14,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: primary,
      ),
      bodyMedium: TextStyle(
        fontSize: 13,
        height: 1.50,
        fontWeight: FontWeight.w400,
        color: primary,
      ),
      bodySmall: TextStyle(
        fontSize: 12,
        height: 1.40,
        fontWeight: FontWeight.w400,
        color: sky.mutedText,
      ),
      labelLarge: const TextStyle(
        fontSize: 13.5,
        height: 1.25,
        fontWeight: FontWeight.w600,
      ),
      labelMedium: const TextStyle(
        fontSize: 12,
        height: 1.20,
        fontWeight: FontWeight.w600,
      ),
      labelSmall: const TextStyle(
        fontSize: 11,
        height: 1.20,
        fontWeight: FontWeight.w600,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: sky.canvasBg,
      textTheme: textTheme,
      extensions: [sky],
      appBarTheme: AppBarTheme(
        centerTitle: false,
        backgroundColor: sky.canvasBg,
        foregroundColor: primary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        iconTheme: IconThemeData(color: primary, size: 22),
        titleTextStyle: TextStyle(
          fontSize: 18,
          height: 1.25,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          color: primary,
        ),
      ),
      cardTheme: CardThemeData(
        color: sky.surfaceCard,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: sky.borderSubtle, width: 1),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: sky.borderSubtle,
        thickness: 1,
        space: 1,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          side: BorderSide(color: sky.borderSubtle, width: 1.2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: sky.accentBrand,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          backgroundColor: sky.surfaceCard,
          selectedBackgroundColor: primary,
          selectedForegroundColor: Colors.white,
          foregroundColor: primary,
          side: BorderSide(color: sky.borderSubtle),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
          textStyle: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: sky.surfaceTint,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: sky.borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: sky.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: sky.accentBrand, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: sky.surfaceCard,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: sky.surfaceCard,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 60,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        indicatorColor: sky.accentSoft,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? primary : sky.mutedText,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: sky.accentBrand, size: 22);
          }
          return IconThemeData(color: sky.mutedText, size: 21);
        }),
      ),
    );
  }
}
