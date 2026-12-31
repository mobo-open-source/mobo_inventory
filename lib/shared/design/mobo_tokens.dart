import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/app_theme.dart';

/// The colours of the current theme, as named design tokens.
///
/// Read it with `context.mobo` rather than constructing one. The widgets in
/// `shared/widgets/mobo/` take every colour from here instead of repeating raw
/// hex values. [primary] follows `Theme.of(context).primaryColor`, so a
/// re-branded theme reaches all of them; most other values are [AppTheme]
/// constants.
class MoboColors {
  const MoboColors._({
    required this.primary,
    required this.primaryTint,
    required this.scaffold,
    required this.surface,
    required this.popupSurface,
    required this.inputFill,
    required this.divider,
    required this.textPrimary,
    required this.textSecondary,
    required this.error,
    required this.searchIcon,
    required this.isDark,
  });

  /// Brand: selected states, focus borders, primary buttons.
  final Color primary;

  /// Selected rows, selected chips, tinted cards.
  final Color primaryTint;

  /// Page background.
  final Color scaffold;

  /// Cards, search field, panels.
  final Color surface;

  /// Overlay dropdown panels, which sit lifted off the page.
  final Color popupSurface;

  /// Closed field fill.
  final Color inputFill;

  /// Hairlines.
  final Color divider;

  /// Titles and values.
  final Color textPrimary;

  /// Labels, meta, hints.
  final Color textSecondary;

  /// Invalid borders and messages.
  final Color error;

  /// The search field's leading glyph, which sits lighter than
  /// [textSecondary] so it reads as decoration rather than as content.
  final Color searchIcon;

  final bool isDark;

  /// Resolves the palette for the light or dark theme around [context].
  static MoboColors of(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.primaryColor;
    final isDark = theme.brightness == Brightness.dark;

    return isDark
        ? MoboColors._(
            primary: primary,
            primaryTint: primary.withValues(alpha: 0.18),
            scaffold: AppTheme.darkScaffold,
            surface: Colors.grey[850]!,
            popupSurface: AppTheme.darkPopupSurface,
            inputFill: Colors.grey[850]!,
            divider: Colors.grey[800]!,
            textPrimary: Colors.white,
            textSecondary: Colors.grey[400]!,
            error: MoboStatusColors.red,
            searchIcon: Colors.white.withValues(alpha: 0.7),
            isDark: true,
          )
        : MoboColors._(
            primary: primary,
            primaryTint: AppTheme.primaryTint,
            scaffold: AppTheme.scaffoldBackground,
            surface: AppTheme.white,
            popupSurface: AppTheme.white,
            inputFill: AppTheme.inputFill,
            divider: AppTheme.divider,
            textPrimary: AppTheme.textPrimary,
            textSecondary: AppTheme.textSecondary,
            error: MoboStatusColors.red,
            searchIcon: const Color(0xFF99A1AF),
            isDark: false,
          );
  }
}

/// Gives every [BuildContext] a shortcut to the Mobo palette.
extension MoboColorsContext on BuildContext {
  /// The resolved Mobo palette for this context's theme.
  MoboColors get mobo => MoboColors.of(this);
}

/// Semantic status colours, one per stage.
///
/// [grey] is the fallback for a status the app does not recognise.
abstract final class MoboStatusColors {
  static const Color green = StatusColors.green;
  static const Color blue = StatusColors.blue;
  static const Color orange = StatusColors.orange;
  static const Color red = StatusColors.red;
  static const Color teal = StatusColors.teal;
  static const Color grey = StatusColors.grey;
}

/// Corner radii of the Mobo components, mostly aliases of [AppRadius].
abstract final class MoboRadius {
  static const double button = AppRadius.md;
  static const double card = AppRadius.md;

  /// Inputs, overlay panels and fields all share one radius.
  static const double field = AppRadius.md;
  static const double chip = AppRadius.pill;
  static const double pill = 999;
  static const double sheetTop = AppRadius.lg;
  static const double checkbox = AppRadius.xs;
}

/// Box shadows of the Mobo components.
///
/// Cards and search bars get their depth from these and keep Material
/// `elevation` at 0; only the overlay panels are elevated.
abstract final class MoboShadows {
  /// List items and form cards.
  static const List<BoxShadow> card = AppShadows.card;

  /// An alias of [card]; the design has a single card shadow.
  static const List<BoxShadow> soft = AppShadows.card;

  /// Pill and rounded search bars only.
  static const List<BoxShadow> search = AppShadows.search;
}

/// Text styles of the Mobo components, all in Manrope.
///
/// Each method takes the colour to use, except [button].
abstract final class MoboType {
  static TextStyle title(Color color) => GoogleFonts.manrope(
    fontSize: 24,
    fontWeight: FontWeight.w600,
    color: color,
  );

  static TextStyle h3(Color color) => GoogleFonts.manrope(
    fontSize: 18,
    fontWeight: FontWeight.w700,
    color: color,
  );

  static TextStyle body(Color color) => GoogleFonts.manrope(
    fontSize: 14,
    fontWeight: FontWeight.w400,
    color: color,
  );

  static TextStyle label(Color color) => GoogleFonts.manrope(
    fontSize: 16,
    fontWeight: FontWeight.w400,
    color: color,
  );

  static TextStyle fieldValue(Color color) => GoogleFonts.manrope(
    fontSize: 16,
    fontWeight: FontWeight.w600,
    color: color,
  );

  /// Placeholder text.
  ///
  /// Pass [italic] for a text field's placeholder; search boxes keep the
  /// upright hint.
  static TextStyle hint(Color color, {double size = 14, bool italic = false}) =>
      GoogleFonts.manrope(
        fontSize: size,
        fontWeight: FontWeight.w400,
        fontStyle: italic ? FontStyle.italic : FontStyle.normal,
        color: color,
      );

  static TextStyle chip(Color color) => GoogleFonts.manrope(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    color: color,
  );

  static TextStyle meta(Color color) => GoogleFonts.manrope(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    color: color,
  );

  static TextStyle badge(Color color, {FontWeight weight = FontWeight.w600}) =>
      GoogleFonts.manrope(fontSize: 11, fontWeight: weight, color: color);

  /// Button labels.
  ///
  /// Sets no colour: it comes from the button's own foreground, and one set
  /// here would override the disabled state.
  static TextStyle button() =>
      GoogleFonts.manrope(fontSize: 16, fontWeight: FontWeight.bold);
}

/// Gaps, field heights and tap-target sizes of the Mobo components.
abstract final class MoboSpacing {
  static const double page = 20;

  /// Between list cards.
  static const double listGap = 10;

  /// Between form fields.
  static const double fieldGap = 16;

  /// Height of a single-line form field (text, dropdown), so their text and
  /// values sit on the same centre line.
  ///
  /// Fields built from [AppTheme.fieldDecoration] size themselves instead.
  static const double fieldMinHeight = 56;
  static const double iconButton = 48;

  /// Height of a button, so a Cancel/Save pair sits level.
  static const double buttonHeight = 48;

  /// Smallest tap target a control should have.
  static const double minTouchTarget = 36;
}
