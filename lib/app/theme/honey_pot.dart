import 'package:material_ui/material_ui.dart';

/// Colours, spacing, surfaces and typography for Kaamdown's Honey-Pot system.
abstract final class HoneyPot {
  static const teal = Color(0xFF105B63);
  static const todayTeal = Color(0xFF1F7A84);
  static const vanilla = Color(0xFFFFFAD5);
  static const honey = Color(0xFFFFD34E);
  static const ochre = Color(0xFFDB9E36);
  static const brick = Color(0xFFBD4932);
  static const night = Color(0xFF092F34);

  // Subtle tonal surfaces derived from the core Honey-Pot palette.
  static const _lightSoftSurface = Color(0xFFF6F2CC);
  static const _lightGroupSurface = Color(0xFFFFFCE6);
  static const _lightMutedInk = Color(0xFF33686E);
  static const _darkSoftSurface = Color(0xFF103E44);
  static const _darkGroupSurface = Color(0xFF0D383E);
  static const _darkMutedInk = Color(0xFFC5DBD9);

  // Consistent spacing & radius tokens.
  static const gutter = 20.0;
  static const sectionGap = 22.0;
  static const controlGap = 10.0;
  static const cardRadius = 16.0;
  static const controlRadius = 12.0;
  static const minTarget = 48.0;

  static const edge = BorderSide(color: teal, width: 1.25);

  static final theme = _theme(
    const ColorScheme.light(
      primary: teal,
      onPrimary: vanilla,
      secondary: honey,
      onSecondary: teal,
      surface: vanilla,
      onSurface: teal,
      surfaceContainerLowest: Color(0xFFFFFDF0),
      surfaceContainerLow: _lightGroupSurface,
      surfaceContainer: _lightSoftSurface,
      surfaceContainerHigh: Color(0xFFEDE8BA),
      surfaceContainerHighest: Color(0xFFE3DC9F),
      onSurfaceVariant: _lightMutedInk,
      outline: Color(0xFF5D898D),
      primaryContainer: honey,
      onPrimaryContainer: teal,
      secondaryContainer: Color(0xFFF6E7A8),
      onSecondaryContainer: teal,
      error: brick,
      onError: vanilla,
    ),
  );

  static final darkTheme = _theme(
    const ColorScheme.dark(
      primary: honey,
      onPrimary: night,
      secondary: ochre,
      onSecondary: night,
      surface: night,
      onSurface: vanilla,
      surfaceContainerLowest: Color(0xFF062327),
      surfaceContainerLow: _darkGroupSurface,
      surfaceContainer: _darkSoftSurface,
      surfaceContainerHigh: Color(0xFF14474D),
      surfaceContainerHighest: Color(0xFF1B5358),
      onSurfaceVariant: _darkMutedInk,
      outline: Color(0xFF93B9B7),
      primaryContainer: teal,
      onPrimaryContainer: vanilla,
      secondaryContainer: Color(0xFF164A51),
      onSecondaryContainer: vanilla,
      error: Color(0xFFFFAB97),
      onError: night,
    ),
  );

  static ThemeData _theme(ColorScheme colors) => ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: colors.surface,
    disabledColor: colors.onSurface.withValues(alpha: .60),
    iconTheme: IconThemeData(color: colors.onSurface),
    dividerTheme: DividerThemeData(
      color: colors.onSurface.withValues(
        alpha: colors.brightness == Brightness.dark ? 0.16 : 0.13,
      ),
      thickness: 1,
      space: 1,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.onSurface.withValues(alpha: 0.18)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: colors.brightness == Brightness.dark
          ? const Color(0xFF14474D)
          : teal,
      contentTextStyle: type(15, 650, color: vanilla),
      actionTextColor: honey,
      closeIconColor: vanilla.withValues(alpha: 0.85),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: honey.withValues(alpha: 0.45)),
      ),
    ),
    fontFamily: 'Nunito Sans',
    fontFamilyFallback: const [
      'Noto Devanagari',
      'Noto Bengali',
      'Noto Tamil',
      'Noto Arabic',
    ],
    visualDensity: VisualDensity.standard,
  );

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color surface(BuildContext context) =>
      Theme.of(context).colorScheme.surface;

  static Color ink(BuildContext context) =>
      Theme.of(context).colorScheme.onSurface;

  static Color mutedInk(BuildContext context) =>
      isDark(context) ? _darkMutedInk : _lightMutedInk;

  static Color softSurface(BuildContext context) =>
      isDark(context) ? _darkSoftSurface : _lightSoftSurface;

  static Color groupSurface(BuildContext context) =>
      isDark(context) ? _darkGroupSurface : _lightGroupSurface;

  static Color dividerColor(BuildContext context) =>
      ink(context).withValues(alpha: isDark(context) ? 0.18 : 0.13);

  static BorderSide outline(BuildContext context) =>
      edge.copyWith(color: ink(context));

  static BorderSide outlineSoft(BuildContext context) => BorderSide(
    color: ink(context).withValues(alpha: isDark(context) ? 0.24 : 0.18),
    width: 1.0,
  );

  static Color accentPanel(BuildContext context) =>
      isDark(context) ? teal : honey;

  static Color headerSurface(BuildContext context) =>
      isDark(context) ? const Color(0xFF0E4D54) : todayTeal;

  /// Strong paper card for hero tickets and primary dialogs.
  static BoxDecoration paper(BuildContext context, double radius) =>
      BoxDecoration(
        color: surface(context),
        borderRadius: BorderRadius.circular(radius),
        border: Border.fromBorderSide(outline(context)),
      );

  /// Calm grouped surface with a subtle border to reduce heavy outline clutter.
  static BoxDecoration groupedCard(
    BuildContext context, {
    double radius = cardRadius,
    Color? color,
  }) => BoxDecoration(
    color: color ?? groupSurface(context),
    borderRadius: BorderRadius.circular(radius),
    border: Border.fromBorderSide(outlineSoft(context)),
  );

  static TextStyle type(
    double size,
    int weight, {
    Color? color,
    double height = 1.4,
    double spacing = 0,
  }) => TextStyle(
    fontSize: size,
    fontWeight: FontWeight(weight),
    color: color,
    height: height,
    letterSpacing: spacing,
  );

  static bool largeText(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(16) >= 22;
}
