import 'package:material_ui/material_ui.dart';

/// All colors used in the app, picked from the prototype PDF.
/// Keeping them in one place means you change a color once and
/// every screen updates.
class AppColors {
  AppColors._(); // private constructor: this class is only a holder for constants

  static const background = Color(0xFF0F1320); // page background (dark navy)
  static const card = Color(0xFF1B2030); // card / panel background
  static const cardBorder = Color(0xFF2A3042);
  static const primary = Color(0xFF2F4BB8); // main blue buttons + header
  static const primaryLight = Color(0xFFA9B8FF); // progress bars, active tab
  static const accent = Color(0xFFF07F2E); // orange highlights
  static const textPrimary = Color(0xFFF2F4F8);
  static const textSecondary = Color(0xFF9AA3B5);

  // Status chip colors (Pending / Approved / Correction / Rejected)
  static const pending = Color(0xFFF5A524);
  static const approved = Color(0xFF3CCB7F);
  static const correction = Color(0xFFF26B4F);
  static const rejected = Color(0xFF9AA3B5); // grey in the design
}

/// The app-wide theme. MaterialApp reads this and every built-in widget
/// (buttons, text fields, nav bar...) picks up these styles automatically.
class AppTheme {
  AppTheme._();

  static ThemeData get dark {
    final base = ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.primary,
        brightness: Brightness.dark,
        primary: AppColors.primary,
        surface: AppColors.background,
      ),
    );

    return base.copyWith(
      scaffoldBackgroundColor: AppColors.background,

      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        centerTitle: false,
      ),

      cardTheme: CardThemeData(
        color: AppColors.card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AppColors.cardBorder),
        ),
      ),

      // Big blue full-width buttons like "Check in now"
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(52),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),

      // Text links like "See all" and "Forgot password?"
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: AppColors.primaryLight),
      ),

      // Text fields like "Employee ID or mobile"
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.background,
        labelStyle: const TextStyle(color: AppColors.textSecondary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.cardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.cardBorder),
        ),
      ),

      // Bottom navigation: Home / Visits / Attendance / Performance / Profile
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.card,
        indicatorColor: Colors.transparent,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            letterSpacing: 0,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? AppColors.primaryLight : AppColors.textSecondary,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? AppColors.primaryLight : AppColors.textSecondary,
          );
        }),
      ),
    );
  }
}
