import 'package:flutter/material.dart';

import 'config.dart';

/// Thème AÏCHA SERVICES (identité du logo) : blanc, vert dégradé, noir ;
/// titres en Montserrat, boutons en pilule, cartes à fin contour.
ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppConfig.green,
    primary: AppConfig.green,
    onPrimary: Colors.white,
    secondary: AppConfig.black,
    onSecondary: Colors.white,
    surface: Colors.white,
    onSurface: AppConfig.black,
  );
  const head = AppConfig.headFont;
  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  final text = base.textTheme.copyWith(
    displaySmall: const TextStyle(fontFamily: head, fontWeight: FontWeight.w800, color: AppConfig.black),
    headlineLarge: const TextStyle(fontFamily: head, fontWeight: FontWeight.w800, color: AppConfig.black),
    headlineMedium: const TextStyle(fontFamily: head, fontWeight: FontWeight.w800, color: AppConfig.black),
    headlineSmall: const TextStyle(fontFamily: head, fontWeight: FontWeight.w800, color: AppConfig.black),
    titleLarge: const TextStyle(fontFamily: head, fontWeight: FontWeight.w800, color: AppConfig.black),
    titleMedium: const TextStyle(fontWeight: FontWeight.w700, color: AppConfig.black),
  );
  const pill = StadiumBorder();
  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: Colors.white,
    dividerColor: AppConfig.line,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: AppConfig.black,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0.5,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: head,
        color: AppConfig.black,
        fontSize: 18,
        fontWeight: FontWeight.w800,
      ),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppConfig.line),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 52),
        shape: pill,
        backgroundColor: AppConfig.green,
        foregroundColor: Colors.white,
        textStyle: const TextStyle(fontFamily: head, fontSize: 15, fontWeight: FontWeight.w700),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        minimumSize: const Size(48, 52),
        shape: pill,
        elevation: 0,
        backgroundColor: AppConfig.black,
        foregroundColor: Colors.white,
        textStyle: const TextStyle(fontFamily: head, fontSize: 15, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: pill,
        foregroundColor: AppConfig.black,
        side: const BorderSide(color: Color(0xFFCDD2CE), width: 1.3),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppConfig.green,
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: AppConfig.black,
      foregroundColor: Colors.white,
      shape: StadiumBorder(),
      elevation: 2,
      extendedTextStyle: TextStyle(fontFamily: head, fontWeight: FontWeight.w700),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFDDE1DD)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFDDE1DD)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppConfig.green, width: 1.6),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: const BorderSide(color: Color(0xFFDDE1DD)),
      selectedColor: AppConfig.softGreen,
      checkmarkColor: AppConfig.green,
      labelStyle: const TextStyle(fontWeight: FontWeight.w600, color: AppConfig.black),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStateProperty.all(const StadiumBorder()),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      indicatorColor: AppConfig.softGreen,
      height: 70,
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
            color: s.contains(WidgetState.selected) ? AppConfig.green : AppConfig.muted,
          )),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontSize: 11.5,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: s.contains(WidgetState.selected) ? AppConfig.green : AppConfig.muted,
          )),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: const TextStyle(
          fontFamily: head, fontSize: 19, fontWeight: FontWeight.w800, color: AppConfig.black),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    ),
    listTileTheme: const ListTileThemeData(iconColor: AppConfig.green),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.white : null),
      trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? AppConfig.green : null),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: AppConfig.green),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppConfig.black,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}
