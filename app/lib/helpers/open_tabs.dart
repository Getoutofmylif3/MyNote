import 'package:flutter/foundation.dart';
import 'package:lw_file_system/lw_file_system.dart';

/// Represents a document tab shown in the GoodNotes-style Row 1 Tabs Bar
/// (`02-document-view-tabs-toolbar.png`, `03-tabs-bar-closeup.png`).
class OpenDocumentTab {
  final AssetLocation location;
  final String title;

  const OpenDocumentTab({
    required this.location,
    required this.title,
  });

  OpenDocumentTab copyWith({AssetLocation? location, String? title}) =>
      OpenDocumentTab(
        location: location ?? this.location,
        title: title ?? this.title,
      );

  @override
  bool operator ==(Object other) =>
      other is OpenDocumentTab && other.location == location;

  @override
  int get hashCode => location.hashCode;
}

/// Lightweight in-memory session tracker for open document tabs in Row 1.
/// Switching tabs reuses Butterfly's existing router/open flow without altering
/// `.bfly` storage or keeping multiple heavy DocumentBlocs alive in RAM.
class OpenTabsController extends ValueNotifier<List<OpenDocumentTab>> {
  OpenTabsController._() : super(const []);

  static final OpenTabsController instance = OpenTabsController._();

  static const int maxTabs = 8;

  void registerOrUpdate(AssetLocation location, String title) {
    if (location.path.isEmpty) return;
    final cleanTitle = title.trim().isEmpty
        ? location.fileNameWithoutExtension
        : title.trim();
    final existingIdx = value.indexWhere((t) => t.location == location);
    if (existingIdx >= 0) {
      if (value[existingIdx].title == cleanTitle) return;
      final next = List<OpenDocumentTab>.from(value);
      next[existingIdx] = next[existingIdx].copyWith(title: cleanTitle);
      value = next;
      return;
    }
    final next = List<OpenDocumentTab>.from(value)
      ..add(OpenDocumentTab(location: location, title: cleanTitle));
    if (next.length > maxTabs) {
      next.removeAt(0);
    }
    value = next;
  }

  /// Removes [location] from open tabs and returns the adjacent tab to switch to,
  /// or `null` if no other tabs remain.
  OpenDocumentTab? closeTab(AssetLocation location) {
    final idx = value.indexWhere((t) => t.location == location);
    if (idx < 0) return value.lastOrNull;
    final next = List<OpenDocumentTab>.from(value)..removeAt(idx);
    value = next;
    if (next.isEmpty) return null;
    final targetIdx = idx >= next.length ? next.length - 1 : idx;
    return next[targetIdx];
  }
}
