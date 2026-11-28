import 'package:material_ui/material_ui.dart';

/// Design tokens defined in DESIGN.md (GoodNotes-inspired layout, original assets).
abstract final class MyNoteDesign {
  // Core brand & top bar colors
  static const Color primaryBlue = Color(0xFF2E5A9E);
  static const Color primaryBlueDark = Color(0xFF24497F);
  static const Color primaryBlueDarkMode = Color(0xFF1F3A63);
  static const Color onBlue = Color(0xFFFFFFFF);

  // Selection & active chips
  static const Color selectionBlue = Color(0xFF1E7FE0);
  static const Color selectedChipBg = Color(0xFFD6EBFA);

  // Library sidebar & folders (GoodNotes Windows/Android reference)
  static const Color sidebarBg = Color(0xFFF6F7F9);
  static const Color sidebarSelectedBg = Color(0xFFDCEBF9);
  static const Color folderCyan = Color(0xFF53D3F3);
  static const Color folderLavender = Color(0xFFB69FE6);
  static const Color folderPink = Color(0xFFF18CB8);
  static const Color folderMint = Color(0xFF34D399);
  static const Color folderBlue = Color(0xFF4DA6FF);
  static const Color folderYellow = Color(0xFFF5B731);
  static const Color newButtonBlue = Color(0xFF0072DC);
  static const Color sortPillTrackLight = Color(0xFFF0F1F5);
  static const Color sortPillTrackDark = Color(0xFF2B2D34);

  // Active tab & segmented control colors (02-document-view-tabs-toolbar.png)
  static const Color homeButtonBg = Color(0xFF1E3D6B);
  static const Color activeToolIconCyan = Color(0xFF38BDF8);
  static const Color bookmarkRed = Color(0xFFE5484D);

  // GoodNotes notebook cover swatches (12-new-notebook-paper-templates.jpg)
  static const List<Color> notebookCoverColors = [
    Color(0xFF2C2F36), // Classic Charcoal
    Color(0xFF2E5A9E), // GoodNotes Navy
    Color(0xFF34B3E4), // Sky Cyan
    Color(0xFF34D399), // Mint Green
    Color(0xFFF5B731), // Warm Honey
    Color(0xFFD9534F), // Crimson Rose
  ];

  // Paper & surfaces
  static const int paperBgValue = 0xFFFFFFFF;
  static const Color paperBg = Color(paperBgValue);
  static const Color canvasOutsideLight = Color(0xFFFFFFFF);
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color surfaceDark = Color(0xFF1E1E1E);
  static const Color surfaceVariantLight = Color(0xFFF2F4F7);

  // Text, ink, dividers & danger
  static const Color ink = Color(0xFF1A1A1A);
  static const Color textPrimary = Color(0xFF1A1A1A);
  static const Color textSecondary = Color(0xFF6B7280);
  static const Color dividerLight = Color(0xFFE5E7EB);
  static const Color danger = Color(0xFFD64545);

  // Spacing & grid (4dp base)
  static const double gridUnit = 4.0;
  static const double screenPadding = 16.0;
  static const double toolbarIconGap = 4.0;

  // Radii
  static const double pillRadius = 999.0;
  static const double cardRadius = 16.0;
  static const double popoverRadius = 16.0;
  static const double selectedToolRadius = 12.0;
  static const double buttonRadius = 12.0;
  static const double thumbnailRadius = 8.0;

  // Component dimensions & breakpoints
  static const double minTouchTarget = 48.0;
  static const double row1Height = 48.0;
  static const double row2Height = 56.0;
  static const double floatingPillHeight = 52.0;
  static const double floatingPillTopGap = 8.0;
  static const double sidebarWidth = 260.0;
  static const double pagePanelWidth = 300.0;
  static const double compactBreakpoint = 840.0;
  static const double expandedBreakpoint = 1200.0;

  // Elevation shadows
  static const List<BoxShadow> floatingPillShadow = [
    BoxShadow(
      color: Color(0x1F000000), // black 12%
      blurRadius: 12.0,
      offset: Offset(0, 4),
    ),
  ];

  static Color topBarRow1Color(Brightness brightness) =>
      brightness == Brightness.dark ? primaryBlueDarkMode : primaryBlueDark;

  static Color topBarRow2Color(Brightness brightness) =>
      brightness == Brightness.dark ? primaryBlueDarkMode : primaryBlue;
}

const kDefaultDesignName = 'MyNote';

const EdgeInsets settingsCardMargin = .all(8);
const EdgeInsets settingsCardPadding = .all(16);
const EdgeInsets settingsCardTitlePadding = .only(left: 12, top: 8, right: 12);

ColorScheme _buildMyNoteColorScheme() {
  final seeded = ColorScheme.fromSeed(
    seedColor: MyNoteDesign.primaryBlue,
    brightness: Brightness.light,
  );
  return seeded.copyWith(
    primary: MyNoteDesign.primaryBlue,
    onPrimary: MyNoteDesign.onBlue,
    primaryContainer: MyNoteDesign.selectedChipBg,
    onPrimaryContainer: MyNoteDesign.primaryBlueDark,
    secondary: MyNoteDesign.selectionBlue,
    onSecondary: MyNoteDesign.onBlue,
    secondaryContainer: MyNoteDesign.sidebarSelectedBg,
    onSecondaryContainer: MyNoteDesign.primaryBlueDark,
    surface: MyNoteDesign.surfaceLight,
    onSurface: MyNoteDesign.textPrimary,
    onSurfaceVariant: MyNoteDesign.textSecondary,
    surfaceContainerLowest: MyNoteDesign.surfaceLight,
    surfaceContainerLow: MyNoteDesign.sidebarBg,
    surfaceContainer: MyNoteDesign.surfaceVariantLight,
    surfaceContainerHigh: MyNoteDesign.surfaceVariantLight,
    surfaceContainerHighest: MyNoteDesign.surfaceVariantLight,
    outlineVariant: MyNoteDesign.dividerLight,
    error: MyNoteDesign.danger,
  );
}

TextTheme _applyDesignTypography(TextTheme base) {
  return base.copyWith(
    titleLarge: (base.titleLarge ?? const TextStyle()).copyWith(
      fontSize: 20,
      fontWeight: FontWeight.w600,
      color: MyNoteDesign.textPrimary,
    ),
    titleMedium: (base.titleMedium ?? const TextStyle()).copyWith(
      fontSize: 16,
      fontWeight: FontWeight.w600,
      color: MyNoteDesign.textPrimary,
    ),
    bodyMedium: (base.bodyMedium ?? const TextStyle()).copyWith(
      fontSize: 14,
      color: MyNoteDesign.textPrimary,
    ),
    bodySmall: (base.bodySmall ?? const TextStyle()).copyWith(
      fontSize: 12,
      color: MyNoteDesign.textSecondary,
    ),
    labelMedium: (base.labelMedium ?? const TextStyle()).copyWith(
      fontSize: 12,
      color: MyNoteDesign.textSecondary,
    ),
  );
}

ThemeData getThemeData(
  String name,
  bool dark, [
  VisualDensity? density,
  ColorScheme? overridden,
  bool highContrast = false,
]) {
  final scheme = _buildMyNoteColorScheme();
  final baseTheme = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: MyNoteDesign.surfaceLight,
    visualDensity: density,
    appBarTheme: const AppBarTheme(elevation: 0, scrolledUnderElevation: 0),
    inputDecorationTheme: defaultDropdownInputDecorationTheme(),
  );

  return baseTheme.copyWith(
    textTheme: _applyDesignTypography(baseTheme.textTheme),
    dividerTheme: const DividerThemeData(
      color: MyNoteDesign.dividerLight,
      thickness: 1,
      space: 1,
    ),
    dialogTheme: baseTheme.dialogTheme.copyWith(
      backgroundColor: MyNoteDesign.surfaceLight,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(
          Radius.circular(MyNoteDesign.cardRadius),
        ),
      ),
    ),
    cardTheme: baseTheme.cardTheme.copyWith(
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(
          Radius.circular(MyNoteDesign.cardRadius),
        ),
      ),
    ),
    tabBarTheme: const TabBarThemeData(tabAlignment: TabAlignment.center),
    dropdownMenuTheme: DropdownMenuThemeData(
      inputDecorationTheme: defaultDropdownInputDecorationTheme(),
    ),
    scrollbarTheme: switch (baseTheme.platform) {
      TargetPlatform.linux || TargetPlatform.macOS || TargetPlatform.windows =>
        baseTheme.scrollbarTheme.copyWith(crossAxisMargin: 0),
      _ => null,
    },
    sliderTheme: baseTheme.sliderTheme.copyWith(year2023: false),
    progressIndicatorTheme: baseTheme.progressIndicatorTheme.copyWith(
      year2023: false,
    ),
  );
}

InputDecorationTheme defaultDropdownInputDecorationTheme() {
  return const InputDecorationTheme(
    filled: true,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.all(
        Radius.circular(MyNoteDesign.buttonRadius),
      ),
      borderSide: BorderSide.none,
    ),
  );
}

List<String> getThemes() => const [kDefaultDesignName];
