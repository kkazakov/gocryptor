import 'package:material_ui/material_ui.dart';

@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.paper,
    required this.surface,
    required this.surface2,
    required this.tile,
    required this.ink,
    required this.muted,
    required this.faint,
    required this.line,
    required this.accent,
    required this.onAccent,
    required this.tileBorder,
    required this.danger,
    required this.viewerBg,
    required this.scrim,
  });

  final Color paper;
  final Color surface;
  final Color surface2;
  final Color tile;
  final Color ink;
  final Color muted;
  final Color faint;
  final Color line;
  final Color accent;
  final Color onAccent;
  final Color tileBorder;
  final Color danger;
  final Color viewerBg;
  final Color scrim;

  static const light = AppColors(
    paper: Color(0xFFF4F6F2),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFE9EFE9),
    tile: Color(0xFFE5EDE6),
    ink: Color(0xFF13201A),
    muted: Color(0xFF5E6E64),
    faint: Color(0xFF8B9A90),
    line: Color(0xFFD9E1DA),
    accent: Color(0xFF1E6B4E),
    onAccent: Color(0xFFF3F8F5),
    tileBorder: Color(0xFFD7E0D8),
    danger: Color(0xFFB3382C),
    viewerBg: Color(0xFF070B09),
    scrim: Color(0x7A09100C),
  );

  static const dark = AppColors(
    paper: Color(0xFF0C1210),
    surface: Color(0xFF131C17),
    surface2: Color(0xFF1B2720),
    tile: Color(0xFF1B2720),
    ink: Color(0xFFE8EFE9),
    muted: Color(0xFF97A79D),
    faint: Color(0xFF6F8177),
    line: Color(0xFF24322A),
    accent: Color(0xFF7FD1AA),
    onAccent: Color(0xFF0C1B14),
    tileBorder: Color(0xFF2A3A31),
    danger: Color(0xFFF08A7E),
    viewerBg: Color(0xFF050806),
    scrim: Color(0xB3060B08),
  );

  @override
  AppColors copyWith({
    Color? paper,
    Color? surface,
    Color? surface2,
    Color? tile,
    Color? ink,
    Color? muted,
    Color? faint,
    Color? line,
    Color? accent,
    Color? onAccent,
    Color? tileBorder,
    Color? danger,
    Color? viewerBg,
    Color? scrim,
  }) {
    return AppColors(
      paper: paper ?? this.paper,
      surface: surface ?? this.surface,
      surface2: surface2 ?? this.surface2,
      tile: tile ?? this.tile,
      ink: ink ?? this.ink,
      muted: muted ?? this.muted,
      faint: faint ?? this.faint,
      line: line ?? this.line,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      tileBorder: tileBorder ?? this.tileBorder,
      danger: danger ?? this.danger,
      viewerBg: viewerBg ?? this.viewerBg,
      scrim: scrim ?? this.scrim,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      paper: Color.lerp(paper, other.paper, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surface2: Color.lerp(surface2, other.surface2, t)!,
      tile: Color.lerp(tile, other.tile, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      faint: Color.lerp(faint, other.faint, t)!,
      line: Color.lerp(line, other.line, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      tileBorder: Color.lerp(tileBorder, other.tileBorder, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      viewerBg: Color.lerp(viewerBg, other.viewerBg, t)!,
      scrim: Color.lerp(scrim, other.scrim, t)!,
    );
  }
}

extension AppColorsContext on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>()!;
  TextTheme get texts => Theme.of(this).textTheme;
}

const String kUiFont = 'Familjen Grotesk';
const String kSerifFont = 'Instrument Serif';

TextStyle serifStyle({
  double size = 32,
  Color? color,
  double height = 1.04,
  double letterSpacing = -0.02,
  FontStyle style = FontStyle.normal,
}) {
  return TextStyle(
    fontFamily: kSerifFont,
    fontSize: size,
    height: height,
    letterSpacing: letterSpacing * size,
    color: color,
    fontStyle: style,
    fontWeight: FontWeight.w400,
  );
}

TextStyle uiStyle({
  double size = 14,
  FontWeight weight = FontWeight.w400,
  Color? color,
  double height = 1.35,
  double letterSpacing = 0,
}) {
  return TextStyle(
    fontFamily: kUiFont,
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: height,
    letterSpacing: letterSpacing,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

ThemeData buildTheme(Brightness brightness) {
  final colors = brightness == Brightness.dark ? AppColors.dark : AppColors.light;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: colors.accent,
    onPrimary: colors.onAccent,
    secondary: colors.accent,
    onSecondary: colors.onAccent,
    error: colors.danger,
    onError: Colors.white,
    surface: colors.paper,
    onSurface: colors.ink,
    surfaceContainerHighest: colors.surface2,
    onSurfaceVariant: colors.muted,
    outline: colors.line,
    outlineVariant: colors.line,
    shadow: Colors.black,
    scrim: colors.scrim,
    inverseSurface: colors.ink,
    onInverseSurface: colors.paper,
    inversePrimary: colors.accent,
    surfaceTint: Colors.transparent,
  );
  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: colors.paper,
    canvasColor: colors.paper,
    fontFamily: kUiFont,
    splashFactory: InkSparkle.splashFactory,
    extensions: [colors],
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      fontFamily: kUiFont,
      bodyColor: colors.ink,
      displayColor: colors.ink,
    ),
    dividerColor: colors.line,
    dividerTheme: DividerThemeData(color: colors.line, thickness: 1, space: 1),
    splashColor: colors.accent.withValues(alpha: 0.08),
    highlightColor: colors.accent.withValues(alpha: 0.04),
    hoverColor: colors.accent.withValues(alpha: 0.05),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: colors.accent,
      selectionColor: colors.accent.withValues(alpha: 0.25),
      selectionHandleColor: colors.accent,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.surface,
      modalBackgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: colors.ink,
      contentTextStyle: uiStyle(size: 13.5, weight: FontWeight.w500, color: colors.paper),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: colors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.line),
      ),
      textStyle: uiStyle(size: 14, weight: FontWeight.w500, color: colors.ink),
    ),
  );
}

final ThemeData lightTheme = buildTheme(Brightness.light);
final ThemeData darkTheme = buildTheme(Brightness.dark);
