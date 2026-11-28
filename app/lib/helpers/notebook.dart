import 'dart:convert';
import 'dart:math';

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:collection/collection.dart';
import 'package:dart_leap/dart_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Fixed internal area name used by Notebook Mode to define each page's paper frame.
/// Stored as a standard [Area] inside [DocumentPage.areas] so `.bfly` files stay
/// 100% compatible with upstream Linwood Butterfly.
const String kNotebookPageAreaName = '__notebook_page__';

/// Default pure white paper tint (#FFFFFF) & crisp notebook blue lines (#4A8FE7).
const SRGBColor kNotebookPaperColor = SRGBColor.white;
const Color kNotebookBlueLineFlutterColor = Color(0xFF4A8FE7);
const Color kNotebookDarkBlueLineFlutterColor = Color(0xFF3B6EA8);

/// Default camera margin around the page frame in Notebook Mode (logical pixels).
const double kDefaultNotebookCameraMargin = 24.0;
const double kMinNotebookCameraMargin = 0.0;
const double kMaxNotebookCameraMargin = 48.0;

/// Common notebook paper size presets shown in Create Note & Settings.
const List<AreaSizePreset> kNotebookPaperPresets = [
  AreaSizePreset.a4,
  AreaSizePreset.a5,
  AreaSizePreset.a3,
  AreaSizePreset.letter,
  AreaSizePreset.legal,
];

/// Common notebook paper templates shown in Create Note & Settings.
const List<PatternTemplate> kNotebookPaperTemplates = [
  PatternTemplate.plain,
  PatternTemplate.ruled,
  PatternTemplate.quad,
  PatternTemplate.dotted,
  PatternTemplate.music,
];

AreaSizePreset parseNotebookPaperPreset(String name) =>
    AreaSizePreset.values.firstWhere(
      (e) => e.name == name,
      orElse: () => AreaSizePreset.a4,
    );

PatternTemplate parseNotebookPaperTemplate(String name) =>
    PatternTemplate.values.firstWhere(
      (e) => e.name == name,
      orElse: () => PatternTemplate.plain,
    );

String notebookPaperTemplateLabel(PatternTemplate template) =>
    switch (template) {
      PatternTemplate.plain => 'Giấy trắng',
      PatternTemplate.plainDark => 'Giấy tối',
      PatternTemplate.ruled || PatternTemplate.ruledSimple => 'Kẻ dòng',
      PatternTemplate.ruledDark ||
      PatternTemplate.ruledSimpleDark => 'Kẻ dòng (tối)',
      PatternTemplate.quad || PatternTemplate.quadSimple => 'Ô ly',
      PatternTemplate.quadDark ||
      PatternTemplate.quadSimpleDark => 'Ô ly (tối)',
      PatternTemplate.dotted => 'Chấm bi',
      PatternTemplate.dottedDark => 'Chấm bi (tối)',
      PatternTemplate.music => 'Khuông nhạc',
      PatternTemplate.musicDark => 'Khuông nhạc (tối)',
    };

Size notebookPageDimensions(AreaSizePreset preset, {bool landscape = false}) {
  final width = preset.width;
  final height = preset.height;
  return landscape ? Size(height, width) : Size(width, height);
}

Area? findNotebookPageArea(DocumentPage page) =>
    page.areas.firstWhereOrNull((a) => a.name == kNotebookPageAreaName);

bool isNotebookPageArea(Area area) => area.name == kNotebookPageAreaName;

Area createNotebookPageArea({
  required AreaSizePreset preset,
  bool landscape = false,
}) {
  final size = notebookPageDimensions(preset, landscape: landscape);
  return Area(
    name: kNotebookPageAreaName,
    width: size.width,
    height: size.height,
    position: const Point<double>(0, 0),
    isInitial: true,
  );
}

InitialAreaDetails createNotebookInitialArea({
  Area? templateArea,
  required ButterflySettings settings,
}) {
  if (templateArea != null) {
    return InitialAreaDetails(
      name: kNotebookPageAreaName,
      width: templateArea.width,
      height: templateArea.height,
    );
  }
  final preset = parseNotebookPaperPreset(settings.notebookPaperPreset);
  final size = notebookPageDimensions(
    preset,
    landscape: settings.notebookLandscape,
  );
  return InitialAreaDetails(
    name: kNotebookPageAreaName,
    width: size.width,
    height: size.height,
  );
}

Background createNotebookPaperBackground(PatternTemplate template) {
  return Background.texture(texture: template.create());
}

/// Shared miniature paper pattern renderer using pure white paper + blue ruling lines
/// across New Notebook, New Canvas, and Background Template dialogs.
class PaperPatternPreviewPainter extends CustomPainter {
  final PatternTemplate template;

  const PaperPatternPreviewPainter({required this.template});

  @override
  void paint(Canvas canvas, Size size) {
    final isDarkPaper = template.background == PatternBackground.dark;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..color = isDarkPaper ? const Color(0xFF1E1E1E) : Colors.white,
    );

    final lineColor = isDarkPaper
        ? kNotebookDarkBlueLineFlutterColor.withValues(alpha: 0.72)
        : kNotebookBlueLineFlutterColor.withValues(alpha: 0.65);
    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 0.8;

    switch (template) {
      case PatternTemplate.plain:
      case PatternTemplate.plainDark:
        return;
      case PatternTemplate.ruled:
      case PatternTemplate.ruledSimple:
      case PatternTemplate.ruledDark:
      case PatternTemplate.ruledSimpleDark:
        const step = 10.0;
        for (double y = step; y < size.height - 4; y += step) {
          canvas.drawLine(Offset(6, y), Offset(size.width - 6, y), linePaint);
        }
      case PatternTemplate.quad:
      case PatternTemplate.quadSimple:
      case PatternTemplate.quadDark:
      case PatternTemplate.quadSimpleDark:
        const step = 9.0;
        for (double x = step; x < size.width; x += step) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), linePaint);
        }
        for (double y = step; y < size.height; y += step) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
        }
      case PatternTemplate.dotted:
      case PatternTemplate.dottedDark:
        final dotPaint = Paint()
          ..color = isDarkPaper
              ? kNotebookDarkBlueLineFlutterColor.withValues(alpha: 0.85)
              : kNotebookBlueLineFlutterColor.withValues(alpha: 0.78);
        const step = 9.0;
        for (double x = step; x < size.width - 3; x += step) {
          for (double y = step; y < size.height - 3; y += step) {
            canvas.drawCircle(Offset(x, y), 1.0, dotPaint);
          }
        }
      case PatternTemplate.music:
      case PatternTemplate.musicDark:
        for (double groupY = 14; groupY < size.height - 14; groupY += 26) {
          for (var i = 0; i < 5; i++) {
            final y = groupY + i * 3.0;
            canvas.drawLine(Offset(6, y), Offset(size.width - 6, y), linePaint);
          }
        }
    }
  }

  @override
  bool shouldRepaint(covariant PaperPatternPreviewPainter oldDelegate) =>
      oldDelegate.template != template;
}

/// Ensures every page in the currently loaded document has a `__notebook_page__`
/// [Area]. When [askConfirmation] is true and at least one page is missing the
/// frame, prompts the user before mutating the document.
Future<bool> ensureDocumentNotebookAreas(
  BuildContext context,
  DocumentBloc bloc, {
  required ButterflySettings settings,
  bool askConfirmation = true,
}) async {
  final state = bloc.state;
  if (state is! DocumentLoadSuccess) return false;

  final preset = parseNotebookPaperPreset(settings.notebookPaperPreset);
  final missingPages = <String>[];
  for (final (_, pageName) in state.data.getPagesWithNames()) {
    final page = pageName == state.pageName
        ? state.page
        : state.data.getPage(pageName);
    if (page != null && findNotebookPageArea(page) == null) {
      missingPages.add(pageName);
    }
  }

  if (missingPages.isEmpty) return true;

  if (askConfirmation) {
    final orientationLabel = settings.notebookLandscape ? 'Ngang' : 'Dọc';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Bật Chế độ sổ?'),
        content: Text(
          'Tài liệu có ${missingPages.length} trang chưa có khung trang sổ. '
          'Thêm khung trang ${preset.label} ($orientationLabel) cho các trang này để hiển thị như sổ ghi chú?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Huỷ'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Thêm khung trang'),
          ),
        ],
      ),
    );
    if (confirmed != true) return false;
  }

  final frameArea = createNotebookPageArea(
    preset: preset,
    landscape: settings.notebookLandscape,
  );
  bloc.add(
    AreasCreated([
      for (final pageName in missingPages)
        AreaPreset(page: pageName, area: frameArea),
    ]),
  );
  return true;
}

/// Checks whether a [PenTool] is configured as a GoodNotes-style semi-transparent Highlighter.
bool isHighlighterTool(Tool tool) =>
    tool is PenTool && tool.property.paint.previewColor.a < 200;

/// Creates a GoodNotes-style Highlighter preset (semi-transparent yellow, wide flat stroke).
PenTool createDefaultHighlighterTool() => PenTool(
  id: createUniqueId(),
  name: 'Bút nhớ dòng',
  property: PenProperty(
    strokeWidth: 20,
    thinning: 0,
    smoothing: 0.65,
    streamline: 0.55,
    paint: const ElementPaint.solid(
      color: SRGBColor(0x78FFE047), // translucent warm yellow
    ),
  ),
);

/// Persists per-document page bookmarks cleanly in SharedPreferences without
/// altering `.bfly` file format (`11-android-toolbar.png`, `36-pages-add-page.jpg`).
class PageBookmarkStore extends ChangeNotifier {
  PageBookmarkStore._();

  static final PageBookmarkStore instance = PageBookmarkStore._();
  static const _prefsKey = 'mynote_page_bookmarks_v1';

  final Map<String, Set<String>> _bookmarks = {};
  bool _loaded = false;

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        for (final entry in decoded.entries) {
          if (entry.key is String && entry.value is List) {
            _bookmarks[entry.key as String] = (entry.value as List)
                .whereType<String>()
                .toSet();
          }
        }
        notifyListeners();
      }
    } catch (_) {}
  }

  bool isBookmarked(String docKey, String pageName) =>
      _bookmarks[docKey]?.contains(pageName) ?? false;

  Set<String> bookmarksFor(String docKey) => _bookmarks[docKey] ?? const {};

  Future<void> toggle(String docKey, String pageName) async {
    await ensureLoaded();
    final set = _bookmarks.putIfAbsent(docKey, () => <String>{});
    if (!set.add(pageName)) {
      set.remove(pageName);
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode({
        for (final entry in _bookmarks.entries)
          if (entry.value.isNotEmpty) entry.key: entry.value.toList(),
      });
      await prefs.setString(_prefsKey, encoded);
    } catch (_) {}
  }
}
