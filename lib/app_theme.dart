import 'package:flutter/material.dart';

const ink = Color(0xFF14140F);
const lime = Color(0xFFBEFF50);
const parchment = Color(0xFFF5F5EB);
const ash = Color(0xFFD2D2C8);
const graphite = Color(0xFF6E6E64);
const charcoal = Color(0xFF30302A);

/// Perk-inspired surfaces, adapted for a compact Korean transit interface.
ThemeData stationTheme() {
  const scheme = ColorScheme.light(
    primary: ink,
    onPrimary: Colors.white,
    primaryContainer: lime,
    onPrimaryContainer: ink,
    secondary: ink,
    onSecondary: Colors.white,
    secondaryContainer: lime,
    onSecondaryContainer: ink,
    surface: Colors.white,
    onSurface: ink,
    onSurfaceVariant: graphite,
    outline: ash,
    outlineVariant: ash,
    surfaceContainerHighest: parchment,
    error: Color(0xFF9C352C),
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(28));
  return base.copyWith(
    scaffoldBackgroundColor: Colors.white,
    textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: ink,
        fontSize: 20,
        fontWeight: FontWeight.w500,
      ),
    ),
    cardTheme: CardThemeData(
      color: parchment,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      margin: const EdgeInsets.symmetric(vertical: 6),
      shape: shape,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      hintStyle: const TextStyle(color: graphite, fontSize: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: ash),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: ash),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: ink, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 54),
        backgroundColor: lime,
        foregroundColor: ink,
        disabledBackgroundColor: parchment,
        disabledForegroundColor: graphite,
        elevation: 0,
        shape: shape,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 50),
        foregroundColor: ink,
        shape: shape,
        side: const BorderSide(color: ash),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      indicatorColor: lime,
      elevation: 0,
      labelTextStyle: const WidgetStatePropertyAll(
        TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: ink),
      ),
      iconTheme: const WidgetStatePropertyAll(IconThemeData(color: ink)),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: Colors.white,
      selectedColor: lime,
      side: const BorderSide(color: ash),
      shape: const StadiumBorder(),
      labelStyle: const TextStyle(color: ink, fontWeight: FontWeight.w500),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: shape,
    ),
    dividerTheme: const DividerThemeData(color: ash, thickness: 1),
    listTileTheme: const ListTileThemeData(
      iconColor: ink,
      textColor: ink,
      contentPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: ink,
      linearTrackColor: parchment,
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: lime,
      foregroundColor: ink,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
    ),
  );
}
