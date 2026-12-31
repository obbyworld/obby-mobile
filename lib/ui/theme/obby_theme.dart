import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

abstract final class ObbyRadius {
  static const control = 12.0;
  static const panel = 16.0;
}

/// For a field with a label, which then stays inside of it.
final labeledFieldBorder = UnderlineInputBorder(
  borderRadius: BorderRadius.circular(ObbyRadius.control),
  borderSide: BorderSide.none,
);

/// Marks what a reader could type at the server, like nicks and channels.
extension Monospaced on TextStyle {
  TextStyle get mono =>
      copyWith(fontVariations: const [FontVariation('MONO', 1)]);
}

ThemeData obbyTheme(Brightness brightness) {
  final colors = brightness == Brightness.dark
      ? ObbyColors.dark
      : ObbyColors.light;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: colors.accent,
        brightness: brightness,
      ).copyWith(
        primary: colors.accent,
        onPrimary: colors.onAccent,
        surface: colors.chat,
        onSurface: colors.text,
        onSurfaceVariant: colors.muted,
        surfaceContainerLowest: colors.rail,
        surfaceContainerLow: colors.pane,
        surfaceContainer: colors.raised,
        surfaceContainerHigh: colors.raised,
        surfaceContainerHighest: colors.raised,
        error: colors.danger,
        onError: colors.onAccent,
        surfaceTint: Colors.transparent,
        shadow: Colors.transparent,
      );
  final text = _textTheme(colors);
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: colors.chat,
    textTheme: text,
    extensions: [colors],
    appBarTheme: AppBarTheme(
      backgroundColor: colors.chat,
      foregroundColor: colors.text,
      titleTextStyle: text.titleLarge,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      systemOverlayStyle: brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.raised,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(ObbyRadius.panel),
        ),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.raised,
      barrierColor: Colors.black54,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ObbyRadius.panel),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.raised,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(ObbyRadius.control),
        borderSide: BorderSide.none,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: colors.raised,
      contentTextStyle: text.bodyMedium,
      actionTextColor: colors.accent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ObbyRadius.control),
      ),
    ),
    chipTheme: ChipThemeData(
      color: WidgetStateProperty.fromMap({
        WidgetState.selected: colors.accent,
        WidgetState.any: colors.raised,
      }),
      labelStyle: text.labelLarge!.copyWith(
        // A color that is only a map cannot fade when the brightness changes.
        color: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colors.onAccent
              : colors.text,
        ),
      ),
      side: BorderSide.none,
      elevation: 0,
      showCheckmark: false,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ObbyRadius.control),
      ),
    ),
    badgeTheme: BadgeThemeData(
      backgroundColor: colors.mention,
      textColor: colors.onAccent,
      textStyle: text.labelSmall!.copyWith(fontWeight: FontWeight.w700),
      largeSize: 20,
      padding: const EdgeInsets.symmetric(horizontal: 6),
    ),
    dividerTheme: DividerThemeData(color: colors.raised, space: 1),
  );
}

TextTheme _textTheme(ObbyColors colors) {
  TextStyle style(double size, FontWeight weight, double height, Color color) =>
      TextStyle(
        fontFamily: 'Recursive',
        fontSize: size,
        fontWeight: weight,
        height: height,
        letterSpacing: 0,
        color: color,
      );
  return TextTheme(
    headlineSmall: style(24, FontWeight.w600, 1.25, colors.text),
    titleLarge: style(20, FontWeight.w600, 1.3, colors.text),
    titleMedium: style(16, FontWeight.w600, 1.35, colors.text),
    titleSmall: style(14, FontWeight.w600, 1.4, colors.muted),
    bodyLarge: style(16, FontWeight.w400, 1.4, colors.text),
    bodyMedium: style(14, FontWeight.w400, 1.4, colors.text),
    bodySmall: style(13, FontWeight.w400, 1.4, colors.muted),
    labelLarge: style(15, FontWeight.w600, 1.3, colors.text),
    labelMedium: style(13, FontWeight.w500, 1.3, colors.muted),
    labelSmall: style(12, FontWeight.w500, 1.3, colors.muted),
  );
}
