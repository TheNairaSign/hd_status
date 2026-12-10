import 'package:flutter/material.dart';

/// HD Status 3.0 palette: quiet neutrals with one coral accent, used only for
/// the main action and progress. Green is reserved for "done / delivered".
/// Values are fixed per theme (not derived) and every text/background pair
/// meets WCAG AA (4.5:1) at body size.
class AppColors {
  const AppColors._();

  static const light = _Palette(
    background: Color(0xFFF5F5F3),
    card: Color(0xFFFFFFFF),
    primary: Color(0xFFBF4019),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFF18181B),
    onText: Color(0xFFFFFFFF),
    secondaryText: Color(0xFF5C5C66),
    faintText: Color(0xFF8A8A93),
    border: Color(0xFFE4E3DF),
    media: Color(0xFFDCDAD5),
    error: Color(0xFFB42318),
    success: Color(0xFF1B7049),
    successSoft: Color(0xFFE3EFE8),
  );

  static const dark = _Palette(
    background: Color(0xFF121214),
    card: Color(0xFF1C1C20),
    primary: Color(0xFFF07050),
    onPrimary: Color(0xFF121214),
    text: Color(0xFFF2F1EE),
    onText: Color(0xFF121214),
    secondaryText: Color(0xFFA3A3AD),
    faintText: Color(0xFF6E6E78),
    border: Color(0xFF2C2C32),
    media: Color(0xFF26262B),
    error: Color(0xFFFFB4AB),
    success: Color(0xFF5FD39A),
    successSoft: Color(0xFF1B2E25),
  );
}

class _Palette {
  const _Palette({
    required this.background,
    required this.card,
    required this.primary,
    required this.onPrimary,
    required this.text,
    required this.onText,
    required this.secondaryText,
    required this.faintText,
    required this.border,
    required this.media,
    required this.error,
    required this.success,
    required this.successSoft,
  });

  final Color background;
  final Color card;
  final Color primary;
  final Color onPrimary;
  final Color text;
  final Color onText;
  final Color secondaryText;
  final Color faintText;
  final Color border;
  final Color media;
  final Color error;
  final Color success;
  final Color successSoft;
}

/// Font families bundled in assets/fonts (Google Fonts, SIL OFL 1.1).
class AppFonts {
  const AppFonts._();

  /// Headings and big numbers.
  static const display = 'Bricolage Grotesque';

  /// Everything else.
  static const body = 'Manrope';
}

/// 4/8-point spacing system.
class AppSpacing {
  const AppSpacing._();

  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 24.0;
  static const screenPadding = 22.0;
}

/// Corner radii of the 3.0 design.
class AppRadius {
  const AppRadius._();

  static const sm = 12.0;
  static const md = 16.0;
  static const button = 18.0;
  static const card = 22.0;
  static const sheet = 30.0;
}

/// Minimum touch target size ("at least 48 dp touch areas").
const double kMinTouchTarget = 48.0;

class AppTheme {
  const AppTheme._();

  static ThemeData light() => _build(AppColors.light, Brightness.light);
  static ThemeData dark() => _build(AppColors.dark, Brightness.dark);

  static ThemeData _build(_Palette p, Brightness brightness) {
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: p.primary,
      onPrimary: p.onPrimary,
      secondary: p.text,
      onSecondary: p.onText,
      error: p.error,
      onError: p.onPrimary,
      surface: p.card,
      onSurface: p.text,
      outline: p.border,
      outlineVariant: p.border,
    );

    final base = Typography.material2021(platform: TargetPlatform.android)
        .black
        .apply(fontFamily: AppFonts.body, bodyColor: p.text, displayColor: p.text);
    TextStyle? heading(TextStyle? s, FontWeight w, {double spacing = -0.4}) =>
        s?.copyWith(fontFamily: AppFonts.display, fontWeight: w, letterSpacing: spacing, height: 1.08);
    final textTheme = base.copyWith(
      displayLarge: heading(base.displayLarge, FontWeight.w800, spacing: -1.2),
      displayMedium: heading(base.displayMedium, FontWeight.w800, spacing: -1),
      displaySmall: heading(base.displaySmall, FontWeight.w800, spacing: -0.8),
      headlineLarge: heading(base.headlineLarge, FontWeight.w800, spacing: -0.6),
      headlineMedium: heading(base.headlineMedium, FontWeight.w800),
      headlineSmall: heading(base.headlineSmall, FontWeight.w800, spacing: -0.3),
      titleLarge: heading(base.titleLarge, FontWeight.w700, spacing: -0.2),
      titleMedium: base.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      titleSmall: base.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      labelLarge: base.labelLarge?.copyWith(fontWeight: FontWeight.w700),
      bodyLarge: base.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
      bodyMedium: base.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
    );

    const buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(AppRadius.button)),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: p.background,
      canvasColor: p.background,
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: p.background,
        surfaceTintColor: Colors.transparent,
        foregroundColor: p.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: textTheme.titleLarge?.copyWith(fontSize: 22),
      ),
      cardTheme: CardThemeData(
        color: p.card,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: BorderSide(color: p.border),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: p.primary,
          foregroundColor: p.onPrimary,
          elevation: 0,
          minimumSize: const Size.fromHeight(kMinTouchTarget + 8),
          shape: buttonShape,
          textStyle: textTheme.labelLarge?.copyWith(fontSize: 16, fontWeight: FontWeight.w800),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.text,
          foregroundColor: p.onText,
          minimumSize: const Size.fromHeight(kMinTouchTarget + 8),
          shape: buttonShape,
          textStyle: textTheme.labelLarge?.copyWith(fontSize: 15, fontWeight: FontWeight.w800),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.text,
          side: BorderSide(color: p.border),
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(AppRadius.sm)),
          ),
          textStyle: textTheme.labelLarge?.copyWith(fontSize: 14, fontWeight: FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.primary,
          minimumSize: const Size(kMinTouchTarget, kMinTouchTarget),
          textStyle: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.card,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide(color: p.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide(color: p.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide(color: p.text, width: 1.5),
        ),
        hintStyle: TextStyle(color: p.secondaryText, fontWeight: FontWeight.w500),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.background,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: p.border,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.card)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.text,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: p.onText, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.card,
        selectedColor: p.text,
        side: BorderSide(color: p.border),
        labelStyle: textTheme.labelLarge?.copyWith(fontSize: 13),
        shape: const StadiumBorder(),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.onText : null),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.text : null),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.primary,
        linearTrackColor: p.border,
        circularTrackColor: p.border,
      ),
      dividerColor: p.border,
      dividerTheme: DividerThemeData(color: p.border, thickness: 1),
      extensions: [
        AppPaletteExtension(
          secondaryText: p.secondaryText,
          faintText: p.faintText,
          border: p.border,
          media: p.media,
          success: p.success,
          successSoft: p.successSoft,
          ink: p.text,
          onInk: p.onText,
        ),
      ],
    );
  }
}

/// Palette roles that don't have a direct [ColorScheme] slot.
class AppPaletteExtension extends ThemeExtension<AppPaletteExtension> {
  const AppPaletteExtension({
    required this.secondaryText,
    required this.faintText,
    required this.border,
    required this.media,
    required this.success,
    required this.successSoft,
    required this.ink,
    required this.onInk,
  });

  final Color secondaryText;

  /// Upcoming / inactive steps. Decorative only, not for body text.
  final Color faintText;
  final Color border;

  /// Placeholder behind thumbnails while they load.
  final Color media;

  /// Done / delivered only.
  final Color success;
  final Color successSoft;

  /// The near-black (light) / near-white (dark) used for secondary filled
  /// buttons and selected segments, and the text drawn on it.
  final Color ink;
  final Color onInk;

  @override
  AppPaletteExtension copyWith({
    Color? secondaryText,
    Color? faintText,
    Color? border,
    Color? media,
    Color? success,
    Color? successSoft,
    Color? ink,
    Color? onInk,
  }) {
    return AppPaletteExtension(
      secondaryText: secondaryText ?? this.secondaryText,
      faintText: faintText ?? this.faintText,
      border: border ?? this.border,
      media: media ?? this.media,
      success: success ?? this.success,
      successSoft: successSoft ?? this.successSoft,
      ink: ink ?? this.ink,
      onInk: onInk ?? this.onInk,
    );
  }

  @override
  AppPaletteExtension lerp(ThemeExtension<AppPaletteExtension>? other, double t) {
    if (other is! AppPaletteExtension) return this;
    return AppPaletteExtension(
      secondaryText: Color.lerp(secondaryText, other.secondaryText, t)!,
      faintText: Color.lerp(faintText, other.faintText, t)!,
      border: Color.lerp(border, other.border, t)!,
      media: Color.lerp(media, other.media, t)!,
      success: Color.lerp(success, other.success, t)!,
      successSoft: Color.lerp(successSoft, other.successSoft, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      onInk: Color.lerp(onInk, other.onInk, t)!,
    );
  }
}

extension AppThemeContext on BuildContext {
  AppPaletteExtension get appPalette =>
      Theme.of(this).extension<AppPaletteExtension>()!;
}
