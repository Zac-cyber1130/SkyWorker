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
        AppThemeStyle.starluxGold => '曜石黑 × 大地金 × 暖象牙白精品航空風格',
        AppThemeStyle.evaGreen => '長榮深綠 × 經典翠綠 × 暖橘細節',
        AppThemeStyle.chinaAirlinesBlue => '深海典雅藍 × 梅花緋紅 × 晨曦淺藍白',
      };

  Color get previewPrimary => switch (this) {
        AppThemeStyle.starluxGold => const Color(0xFF231F20),
        AppThemeStyle.evaGreen => const Color(0xFF005A32),
        AppThemeStyle.chinaAirlinesBlue => const Color(0xFF003B71),
      };

  Color get previewAccent => switch (this) {
        AppThemeStyle.starluxGold => const Color(0xFF9B7E52),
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

class AppTheme {
  static ThemeData build(AppThemeStyle style) {
    return switch (style) {
      AppThemeStyle.starluxGold => _buildTheme(
          seed: const Color(0xFF9B7E52),
          primary: const Color(0xFF231F20),
          secondary: const Color(0xFF9B7E52),
          scaffoldBg: const Color(0xFFF8F6F2),
          appBarBg: const Color(0xFF231F20),
          appBarFg: const Color(0xFFF8F6F2),
          navIndicator: const Color(0xFFF2ECE1),
          navSelectedIcon: const Color(0xFF9B7E52),
        ),
      AppThemeStyle.evaGreen => _buildTheme(
          seed: const Color(0xFF00653A),
          primary: const Color(0xFF005A32),
          secondary: const Color(0xFFE87722),
          scaffoldBg: const Color(0xFFF3F8F5),
          appBarBg: const Color(0xFF005A32),
          appBarFg: const Color(0xFFFFFFFF),
          navIndicator: const Color(0xFFDDF0E5),
          navSelectedIcon: const Color(0xFF00653A),
        ),
      AppThemeStyle.chinaAirlinesBlue => _buildTheme(
          seed: const Color(0xFF003B71),
          primary: const Color(0xFF003B71),
          secondary: const Color(0xFFC8102E),
          scaffoldBg: const Color(0xFFF4F7FB),
          appBarBg: const Color(0xFF003B71),
          appBarFg: const Color(0xFFFFFFFF),
          navIndicator: const Color(0xFFDDE9F7),
          navSelectedIcon: const Color(0xFF003B71),
        ),
    };
  }

  static ThemeData _buildTheme({
    required Color seed,
    required Color primary,
    required Color secondary,
    required Color scaffoldBg,
    required Color appBarBg,
    required Color appBarFg,
    required Color navIndicator,
    required Color navSelectedIcon,
  }) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: seed,
      primary: primary,
      onPrimary: Colors.white,
      secondary: secondary,
      onSecondary: Colors.white,
      surface: Colors.white,
      brightness: Brightness.light,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBg,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        backgroundColor: appBarBg,
        foregroundColor: appBarFg,
        elevation: 0,
        scrolledUnderElevation: 1,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 58,
        backgroundColor: Colors.white,
        indicatorColor: navIndicator,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? primary : const Color(0xFF7A7269),
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: navSelectedIcon, size: 22);
          }
          return const IconThemeData(color: Color(0xFF7A7269), size: 22);
        }),
      ),
    );
  }
}
