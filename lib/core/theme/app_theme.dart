import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// The app's light and dark themes, and the only source of its colours.
///
/// Colours, shadows and radii belong here, in [StatusColors], [AppShadows] or
/// [AppRadius]. Widgets should use these instead of raw `Colors.*` values.
class AppTheme {
  static const Color primaryColor = Color(0xFFC03355);
  static const Color secondaryColor = Color(0xFFFFFFFF);

  /// Pale primary tint behind tag chips and multi-select chips.
  static const Color primaryTint = Color(0xFFFCE7EE);

  /// The primary colour at 8%.
  static const Color primaryWash = Color(0x14C03355);

  /// [primaryWash] laid over white: the light-mode fill of filter option chips,
  /// Active Filters chips and date fields. Opaque, because the background would
  /// show through a translucent chip.
  static final Color primaryWashSolid = Color.alphaBlend(primaryWash, white);

  /// Fill of an unselected filter control (option chip, date field) in dark
  /// mode.
  static final Color darkOptionFill = Colors.grey[700]!;

  /// Border of an unselected filter control in dark mode.
  static final Color darkOptionBorder = Colors.grey[600]!;

  /// Fill of a selected filter control in dark mode: an Active Filters chip or
  /// a picked date.
  static final Color darkActiveFill = Color.alphaBlend(
    primaryColor.withValues(alpha: 0.3),
    darkSurface,
  );

  /// Border of a selected filter control in dark mode.
  static final Color darkActiveBorder = primaryColor.withValues(alpha: 0.6);

  /// Text of a selected filter control in dark mode. The primary colour,
  /// lightened to stay legible on [darkActiveFill].
  static final Color darkActiveText = HSLColor.fromColor(
    primaryColor,
  ).withLightness(0.62).toColor();

  static const Color white = Color(0xFFFFFFFF);

  /// Scaffold background (light theme).
  static const Color scaffoldBackground = Color(0xFFFAFAFA);

  /// Generic light background.
  static const Color background = Color(0xFFF3F3F3);
  static const Color lightGrey = background;

  /// Scaffold background (dark theme).
  static const Color darkScaffold = Color(0xFF181A20);

  /// Card/sheet/dialog surface (dark theme).
  static const Color darkSurface = Color(0xFF1E1E1E);

  /// Popup menu surface (dark theme).
  static const Color darkPopupSurface = Color(0xFF2C2C2E);

  /// Closed text-field fill (light theme).
  static const Color inputFill = Color(0xFFF2F4F6);

  static const Color dark = Color(0xFF101010);
  static const Color textPrimary = dark;
  static const Color textSecondary = Color(0xFF666666);
  static const Color divider = Color(0xFFE0E0E0);

  /// Reference shadow colour: black at 10%.
  static const Color shadow = Color(0x1A000000);

  /// Fill of an inactive submit button in light mode, on a form with nothing to
  /// save yet. Dark mode uses `grey[700]`.
  static const Color disabledButtonFill = Color(0xFFBDBDBD);

  /// Label and icon colour of an inactive submit button, in both themes.
  static const Color disabledButtonText = Color(0xFFFFFFFF);

  /// Gold of the star-rating controls.
  static const Color ratingStar = Color(0xFFFFC107);

  static const Color success = StatusColors.green;
  static const Color warning = StatusColors.orange;
  static const Color error = StatusColors.red;
  static const Color info = StatusColors.blue;

  /// Main text colour for the current theme.
  static Color labelColor(bool isDark) => isDark ? Colors.white : dark;

  /// Secondary text colour for the current theme.
  static Color secondaryLabelColor(bool isDark) =>
      isDark ? Colors.grey[400]! : Colors.grey[600]!;

  /// Inactive submit-button fill for the current theme.
  static Color disabledButtonFillFor(bool isDark) =>
      isDark ? Colors.grey[700]! : disabledButtonFill;

  /// Outline of a form field at rest.
  ///
  /// Light mode needs none, as the grey fill stands out on the white card. The
  /// dark fill has the dark card's own colour, so there a field would vanish
  /// without an outline.
  static Color restingBorderColor(bool isDark) =>
      isDark ? Colors.grey[700]! : Colors.transparent;

  /// [restingBorderColor] as a border side, or none in light mode.
  static BorderSide restingBorderSide(bool isDark) =>
      isDark ? BorderSide(color: restingBorderColor(isDark)) : BorderSide.none;

  /// Label above a form field (light theme).
  static const Color fieldLabel = Color(0xFF7F7F7F);

  /// Icons inside a form field: a prefix, the clear × and the chevron.
  static Color fieldIconColor(bool isDark) =>
      isDark ? Colors.white : Colors.grey[700]!;

  /// Text typed into (or picked in) a form field.
  static TextStyle fieldValueStyle(bool isDark) => TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w600,
    color: labelColor(isDark),
  );

  /// Placeholder of a form field. It has the size of the value, so the field
  /// does not appear to resize once filled in.
  static TextStyle fieldHintStyle(bool isDark) => TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w400,
    color: isDark ? Colors.white54 : Colors.grey[600],
  );

  /// The grey label above a form field.
  static TextStyle fieldLabelStyle(bool isDark) => TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w500,
    color: isDark ? Colors.white70 : fieldLabel,
  );

  /// Padding inside a form field.
  static const EdgeInsets fieldContentPadding = EdgeInsets.symmetric(
    horizontal: 12,
    vertical: 14,
  );

  /// The filled form-field box, with a 2px primary focus ring.
  ///
  /// [hasError] outlines it in red. The message itself goes under the box, in a
  /// `FieldError`.
  static InputDecoration fieldDecoration(
    bool isDark, {
    String? hintText,
    Widget? prefixIcon,
    Widget? suffixIcon,
    bool hasError = false,
  }) {
    final idle = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: hasError
          ? const BorderSide(color: StatusColors.red)
          : restingBorderSide(isDark),
    );
    return InputDecoration(
      isDense: true,
      contentPadding: fieldContentPadding,
      hintText: hintText,
      hintStyle: fieldHintStyle(isDark),
      prefixIcon: prefixIcon,
      prefixIconConstraints: const BoxConstraints(minWidth: 22, minHeight: 22),
      suffixIcon: suffixIcon,
      suffixIconConstraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      filled: true,
      fillColor: isDark ? Colors.grey[850] : inputFill,
      border: idle,
      enabledBorder: idle,
      disabledBorder: idle,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: const BorderSide(color: primaryColor, width: 2),
      ),
    );
  }

  /// Checkbox with an outline in the primary colour, filled with it when
  /// ticked.
  static final CheckboxThemeData checkboxTheme = CheckboxThemeData(
    fillColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.selected)
          ? primaryColor
          : Colors.transparent,
    ),
    checkColor: WidgetStateProperty.all(white),
    side: WidgetStateBorderSide.resolveWith(
      (states) => const BorderSide(color: primaryColor, width: 2),
    ),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.xs),
    ),
  );

  static ThemeData lightTheme = ThemeData(
    brightness: Brightness.light,
    primaryColor: primaryColor,
    fontFamily: GoogleFonts.manrope().fontFamily,
    colorScheme: ColorScheme.fromSeed(
      seedColor: primaryColor,
      brightness: Brightness.light,
      primary: primaryColor,
      secondary: secondaryColor,
    ),
    scaffoldBackgroundColor: scaffoldBackground,
    appBarTheme: const AppBarTheme(
      backgroundColor: primaryColor,
      foregroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    cardTheme: _cardTheme(white),
    elevatedButtonTheme: _elevatedButtonTheme,
    outlinedButtonTheme: _outlinedButtonTheme,
    floatingActionButtonTheme: _fabTheme,
    inputDecorationTheme: _inputDecorationTheme,
    popupMenuTheme: _popupMenuTheme(white),
    dialogTheme: _dialogTheme(white),
    bottomSheetTheme: _bottomSheetTheme(Colors.grey[50]!),
    dividerTheme: const DividerThemeData(color: divider, thickness: 1),
    checkboxTheme: checkboxTheme,
  );

  /// Base colour of loading skeletons. Light grey in dark mode too, so the bars
  /// read clearly on the dark cards. [isDark] is ignored.
  static Color shimmerBase(bool isDark) => Colors.grey[300]!;

  /// Highlight colour of loading skeletons, the same in both themes. [isDark]
  /// is ignored.
  static Color shimmerHighlight(bool isDark) => Colors.grey[100]!;

  static ThemeData darkTheme = ThemeData(
    brightness: Brightness.dark,
    primaryColor: primaryColor,
    fontFamily: GoogleFonts.manrope().fontFamily,
    colorScheme: ColorScheme.fromSeed(
      seedColor: primaryColor,
      brightness: Brightness.dark,
      primary: primaryColor,
      secondary: secondaryColor,
      // Neutral dark surfaces: the seeded defaults are tinted red by the
      // primary colour.
      surface: darkSurface,
      onSurface: Colors.white,
      surfaceTint: Colors.transparent,
    ),
    scaffoldBackgroundColor: darkScaffold,
    appBarTheme: const AppBarTheme(
      backgroundColor: primaryColor,
      foregroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: primaryColor,
      selectionColor: primaryColor.withValues(alpha: 0.25),
      selectionHandleColor: primaryColor,
    ),
    cardTheme: _cardTheme(Colors.grey[850]!),
    elevatedButtonTheme: _elevatedButtonTheme,
    outlinedButtonTheme: _outlinedButtonTheme,
    floatingActionButtonTheme: _fabTheme,
    inputDecorationTheme: _inputDecorationTheme,
    popupMenuTheme: _popupMenuTheme(darkPopupSurface),
    dialogTheme: _dialogTheme(darkSurface),
    bottomSheetTheme: _bottomSheetTheme(darkSurface),
    dividerTheme: DividerThemeData(color: Colors.grey[800], thickness: 1),
    checkboxTheme: checkboxTheme,
    bottomNavigationBarTheme: const BottomNavigationBarThemeData(
      selectedItemColor: primaryColor,
    ),
  );

  static CardThemeData _cardTheme(Color color) => CardThemeData(
    color: color,
    elevation: 0,
    shadowColor: Colors.transparent,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
    ),
  );

  static final ElevatedButtonThemeData _elevatedButtonTheme =
      ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryColor,
          foregroundColor: Colors.white,
          elevation: 0,
          shadowColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
        ),
      );

  static final OutlinedButtonThemeData _outlinedButtonTheme =
      OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primaryColor,
          side: const BorderSide(color: primaryColor, width: 1.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
        ),
      );

  static const FloatingActionButtonThemeData _fabTheme =
      FloatingActionButtonThemeData(
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
      );

  static final InputDecorationTheme _inputDecorationTheme =
      InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: const BorderSide(color: primaryColor, width: 2),
        ),
      );

  static PopupMenuThemeData _popupMenuTheme(Color color) => PopupMenuThemeData(
    color: color,
    surfaceTintColor: Colors.transparent,
    elevation: 4,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.control),
    ),
  );

  static DialogThemeData _dialogTheme(Color color) => DialogThemeData(
    backgroundColor: color,
    elevation: 0,
    shadowColor: Colors.transparent,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.pill),
    ),
  );

  static BottomSheetThemeData _bottomSheetTheme(Color color) =>
      BottomSheetThemeData(
        backgroundColor: color,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.lg),
          ),
        ),
      );

  /// Flat card: plain fill, hairline border and [AppShadows.cardShadow].
  static BoxDecoration cardDecoration(bool isDark) => BoxDecoration(
    color: isDark ? Colors.grey[850] : white,
    borderRadius: BorderRadius.circular(AppRadius.md),
    border: Border.all(
      color: isDark ? Colors.grey[850]! : Colors.grey[200]!,
      width: 0.5,
    ),
    boxShadow: AppShadows.card,
  );

  /// Larger container for dashboard panels and sections.
  static BoxDecoration panelDecoration(bool isDark) => BoxDecoration(
    color: isDark ? Colors.grey[850] : white,
    borderRadius: BorderRadius.circular(AppRadius.lg),
    boxShadow: AppShadows.panel(isDark),
  );
}

/// Layout constants shared across screens.
class AppSpacing {
  const AppSpacing._();

  /// Bottom padding for a scrolling list that has a floating action button
  /// over it: the button's 56px height, its 16px margin and a 16px gap, so the
  /// last row can scroll up clear of the button instead of ending under it.
  static const double fabClearance = 88;
}

/// Corner radii. Use [md] when unsure.
class AppRadius {
  const AppRadius._();

  /// Small chip corner, tiny inner accents.
  static const double xs = 4;

  /// Compact/status dropdown, icon-button container.
  static const double sm = 5;

  /// Small tab/segment chip.
  static const double chip = 6;

  /// Dropdown/filter control, popup menus, inner input border.
  static const double control = 8;

  /// Segmented view-selector, quantity/numeric field variant.
  static const double segment = 10;

  /// Default: cards, list tiles, buttons, text fields, tag chips.
  static const double md = 12;

  /// Kanban column, bottom sheet (top corners), panel/section container,
  /// compact confirm/delete dialogs.
  static const double lg = 16;

  /// Canonical status badge.
  static const double badge = 18;

  /// Pill buttons/chips, dialogs, pagination counter, active-filters pill.
  static const double pill = 20;

  /// Tall/full bottom-sheet variant (rare).
  static const double sheet = 28;
}

/// Box shadows that give surfaces their depth, used instead of Material
/// `elevation`.
class AppShadows {
  const AppShadows._();

  /// Standard card shadow: list items, list-style cards, form cards.
  static const BoxShadow cardShadow = BoxShadow(
    color: Color(0x0D000000), // black @ 5%
    offset: Offset(0, 6),
    blurRadius: 16,
    spreadRadius: 2,
  );

  /// Shadow of bigger surfaces such as chart containers and dashboard sections.
  static BoxShadow panelShadow(bool isDark) => BoxShadow(
    color: isDark ? Colors.black26 : Colors.black.withValues(alpha: 0.08),
    blurRadius: 12,
    offset: const Offset(0, 4),
  );

  /// Soft shadow for pill-shaped search bars only.
  static const BoxShadow searchShadow = BoxShadow(
    color: Color(0x0A000000), // black @ 4%
    offset: Offset(3, 11),
    blurRadius: 8.5,
    spreadRadius: -3,
  );

  static const List<BoxShadow> card = <BoxShadow>[cardShadow];
  static const List<BoxShadow> search = <BoxShadow>[searchShadow];
  static List<BoxShadow> panel(bool isDark) => <BoxShadow>[panelShadow(isDark)];
}

/// Colours of Odoo statuses, and the badge that shows them.
///
/// Widgets should get a status colour from [forState], so a state has the same
/// colour on every screen.
class StatusColors {
  const StatusColors._();

  /// Approved, done, ready, posted, won, paid, planned.
  static const Color green = Color(0xFF00A63E);

  /// Sent, confirmed, waiting, in progress.
  static const Color blue = Color(0xFF3B82F6);

  /// Draft.
  static const Color orange = Color(0xFFF97316);

  /// Cancelled, rejected, lost.
  static const Color red = Color(0xFFEF4444);

  /// Secondary "complete" colour. [forState] does not use it.
  static const Color teal = Color(0xFF14B8A6);

  /// Any state [forState] does not know.
  static const Color grey = Color(0xFF6B7280);

  /// Lighter variant of [blue] for icons on dark surfaces. The three below are
  /// the same for the other statuses.
  static const Color infoIcon = Color(0xFF60A5FA);
  static const Color successIcon = Color(0xFF4ADE80);
  static const Color warningIcon = Color(0xFFFBBF24);
  static const Color errorIcon = Color(0xFFF87171);

  /// Pale fill of [color] behind an icon.
  static Color iconBackground(Color color) => color.withValues(alpha: 0.12);

  /// Pale fill of [color] for the light theme.
  static Color backgroundLight(Color color) => color.withValues(alpha: 0.12);

  /// Pale fill of [color] for the dark theme.
  static Color backgroundDark(Color color) => color.withValues(alpha: 0.2);

  /// Returns the colour of an Odoo `state` value (`stock.picking`,
  /// `stock.move`, `mrp.production`, `stock.quant` and others).
  ///
  /// "waiting" and "confirmed" count as in progress (blue). "assigned" (Ready),
  /// "to_close" and "locked" count as complete (green).
  static Color forState(String? state) {
    switch (state?.toLowerCase().trim()) {
      case 'done':
      case 'posted':
      case 'paid':
      case 'approved':
      case 'planned':
      case 'won':
      case 'assigned':
      case 'ready':
      case 'to_close':
      case 'locked':
        return green;
      case 'draft':
        return orange;
      case 'cancel':
      case 'cancelled':
      case 'canceled':
      case 'rejected':
      case 'lost':
        return red;
      case 'waiting':
      case 'confirmed':
      case 'sent':
      case 'progress':
      case 'in_progress':
      case 'partially_available':
        return blue;
      default:
        return grey;
    }
  }

  /// Builds the status badge: [label] in [color] on a pale fill of it, without
  /// a border.
  ///
  /// It looks the same in both themes, so [isDark] is ignored.
  static Widget buildStatusBadge(
    String label,
    Color color, {
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.badge),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
          letterSpacing: 0.1,
        ),
      ),
    );
  }
}
