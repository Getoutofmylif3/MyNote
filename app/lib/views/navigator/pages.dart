import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/handlers/handler.dart';
import 'package:butterfly/helpers/notebook.dart';
import 'package:butterfly/services/import.dart';
import 'package:butterfly/theme.dart';
import 'package:butterfly/widgets/document_page_preview.dart';

import '../../widgets/multi_select.dart';

import 'package:butterfly_api/butterfly_api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_leap/l10n/leap_localizations.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../dialogs/delete.dart';
import '../../dialogs/pages.dart' as pages_dialog;

typedef PageEntity = ({String path, String name, bool isFile});

String _normalizePagePath(String path) =>
    path.split('/').where((e) => e.isNotEmpty).join('/');

String _normalizeRelativePagePath(String location, String name) {
  final segments = [
    ..._normalizePagePath(location).split('/').where((e) => e.isNotEmpty),
  ];
  for (final segment in name.split('/')) {
    if (segment.isEmpty || segment == '.') continue;
    if (segment == '..') {
      if (segments.isNotEmpty) segments.removeLast();
      continue;
    }
    segments.add(segment);
  }
  return segments.join('/');
}

@visibleForTesting
List<PageEntity> buildPageEntitiesForLocation(
  List<(String, String)> pages,
  String location,
) {
  final normalizedLocation = _normalizePagePath(location);
  final query = normalizedLocation.isEmpty ? '' : '$normalizedLocation/';
  final queried = pages
      .where((element) => element.$1.startsWith(query))
      .map(
        (e) => (
          path: e.$2,
          name: query.isEmpty ? e.$1 : e.$1.substring(query.length),
          isFile: true,
        ),
      )
      .toList();
  final files = queried.where((element) => !element.name.contains('/'));
  final folders = queried
      .where((element) => element.name.contains('/'))
      .map((e) => e.name.split('/').first)
      .map((e) {
        final path = normalizedLocation.isEmpty ? e : '$normalizedLocation/$e';
        return (path: path, name: e, isFile: false);
      })
      .toSet();
  return [...folders, ...files];
}

@visibleForTesting
String resolvePageRename(String location, String name) {
  final normalizedName = name.startsWith('/')
      ? _normalizePagePath(name)
      : _normalizeRelativePagePath(location, name);
  if (normalizedName.isEmpty) return '';
  return normalizedName;
}

class PagesView extends StatefulWidget {
  const PagesView({super.key});

  @override
  State<PagesView> createState() => _PagesViewState();
}

class _PagesViewState extends State<PagesView> {
  final TextEditingController _locationController = .new();
  final TextEditingController _rangeController = .new();
  final FocusNode _rangeFocusNode = .new();
  final MultiSelectController<String> _selectionController =
      MultiSelectController<String>();
  String? _rangeError;
  bool _updatingRangeText = false;
  bool _showInternalPageNumbers = false;
  bool _bookmarkedOnly = false;

  @override
  void dispose() {
    _locationController.dispose();
    _rangeController.dispose();
    _rangeFocusNode.dispose();
    _selectionController.dispose();
    super.dispose();
  }

  void _setRangeText(String text) {
    if (_rangeController.text == text) return;
    _updatingRangeText = true;
    _rangeController.value = TextEditingValue(
      text: text,
      selection: .collapsed(offset: text.length),
    );
    _updatingRangeText = false;
  }

  void _toggleInternalPageNumbers() {
    setState(() {
      _showInternalPageNumbers = !_showInternalPageNumbers;
      if (!_showInternalPageNumbers) {
        _rangeError = null;
        _setRangeText('');
      }
    });
  }

  void _clearSelection() {
    setState(() {
      _rangeError = null;
      _selectionController.clear();
      _setRangeText('');
    });
  }

  void _selectPageIndexes(
    Iterable<int> indexes,
    List<PageEntity> selectablePages,
  ) {
    _selectionController.clear();
    _selectionController.selectAll(
      indexes.map((index) => selectablePages[index].path),
    );
  }

  void _toggleAllPages(List<PageEntity> selectablePages) {
    final everythingSelected =
        _selectionController.selectedIds.length == selectablePages.length;
    setState(() {
      _rangeError = null;
      _selectionController.clear();
      if (!everythingSelected) {
        _selectionController.selectAll(
          selectablePages.map((entity) => entity.path),
        );
      }
    });
  }

  void _syncRangeTextFromSelection(
    MultiSelectController<String> controller,
    List<PageEntity> selectablePages,
  ) {
    if (_rangeError != null || _rangeFocusNode.hasFocus) return;
    final selectedIndexes = selectablePages
        .asMap()
        .entries
        .where((entry) => controller.selectedIds.contains(entry.value.path))
        .map((entry) => entry.key);
    _setRangeText(pages_dialog.formatPageSelection(selectedIndexes));
  }

  void _applyRangeSelection(
    String value,
    List<PageEntity> selectablePages, {
    bool normalizeText = false,
  }) {
    if (_updatingRangeText) return;
    final selectedIndexes = pages_dialog.parsePageSelection(
      value,
      selectablePages.length,
    );
    setState(() {
      if (selectedIndexes == null) {
        _rangeError = AppLocalizations.of(context).error;
        return;
      }
      _rangeError = null;
      _selectPageIndexes(selectedIndexes, selectablePages);
      if (normalizeText) {
        _setRangeText(pages_dialog.formatPageSelection(selectedIndexes));
      }
    });
  }

  Future<void> _deleteSelectedPages(BuildContext context) async {
    if (_selectionController.selectedIds.isEmpty) return;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => const DeleteDialog(),
    );
    if (result != true) return;
    if (!context.mounted) return;
    final bloc = context.read<DocumentBloc>();
    for (final id in _selectionController.selectedIds) {
      bloc.add(PageRemoved(id));
    }
    _clearSelection();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<DocumentBloc, DocumentState>(
      buildWhen: (previous, current) =>
          previous.data != current.data ||
          previous.pageName != current.pageName ||
          previous.currentArea != current.currentArea,
      builder: (context, state) {
        if (state is! DocumentLoadSuccess) return const SizedBox.shrink();
        final currentName = state.pageName;
        final pages = state.data.getPagesWithNames();
        final index = state.data.getPageIndex(state.pageName);
        final currentArea = state.currentArea;
        void addPage([int? index, PatternTemplate? template]) {
          final settings = context.read<SettingsCubit>().state;
          final InitialAreaDetails? initialArea;
          if (settings.notebookMode) {
            initialArea = createNotebookInitialArea(
              templateArea: findNotebookPageArea(state.page),
              settings: settings,
            );
          } else if (currentArea != null) {
            initialArea = InitialAreaDetails(
              width: currentArea.width,
              height: currentArea.height,
              name: AppLocalizations.of(context).areaIndex(1),
            );
          } else {
            initialArea = null;
          }
          final backgrounds = template != null
              ? [createNotebookPaperBackground(template)]
              : state.page.backgrounds;
          final details = PageAddedDetails(
            index: index,
            name: AppLocalizations.of(
              context,
            ).pageIndex(state.data.getPages().length + 1),
            initialArea: initialArea,
          );
          context.read<DocumentBloc>().add(
            PagesAdded([
              details.copyWith(
                page: details.resolvePage(backgrounds),
              ),
            ]),
          );
        }

        Future<void> showAddPageTemplateSheet() async {
          final bloc = context.read<DocumentBloc>();
          final importService = context.read<ImportService>();
          final chosen = await showDialog<String>(
            context: context,
            builder: (dialogCtx) => AlertDialog(
              title: const Text('Thêm trang mới'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(
                    leading: const PhosphorIcon(PhosphorIconsLight.copySimple),
                    title: const Text('Mẫu trang hiện tại'),
                    onTap: () => Navigator.of(dialogCtx).pop('current'),
                  ),
                  ListTile(
                    leading: const PhosphorIcon(PhosphorIconsLight.file),
                    title: const Text('Giấy trắng'),
                    onTap: () => Navigator.of(dialogCtx).pop('plain'),
                  ),
                  ListTile(
                    leading: const PhosphorIcon(PhosphorIconsLight.textAlignLeft),
                    title: const Text('Giấy kẻ dòng'),
                    onTap: () => Navigator.of(dialogCtx).pop('ruled'),
                  ),
                  ListTile(
                    leading: const PhosphorIcon(PhosphorIconsLight.gridFour),
                    title: const Text('Giấy ô ly'),
                    onTap: () => Navigator.of(dialogCtx).pop('quad'),
                  ),
                  ListTile(
                    leading: const PhosphorIcon(PhosphorIconsLight.dotsNine),
                    title: const Text('Giấy chấm bi'),
                    onTap: () => Navigator.of(dialogCtx).pop('dotted'),
                  ),
                  const Divider(height: 12),
                  ListTile(
                    leading: const PhosphorIcon(PhosphorIconsLight.imageSquare),
                    title: const Text('Nhập trang từ Ảnh / PDF...'),
                    onTap: () => Navigator.of(dialogCtx).pop('import'),
                  ),
                ],
              ),
            ),
          );
          if (chosen == null || !context.mounted) return;
          if (chosen == 'import') {
            showImportAssetWizard(
              ImportType.file,
              context,
              bloc,
              importService,
            );
            return;
          }
          if (chosen == 'current') {
            addPage();
            return;
          }
          addPage(null, parseNotebookPaperTemplate(chosen));
        }

        final editorController = context.read<EditorController>();
        final docKey =
            editorController.saveCubit.state.location.path.isNotEmpty
            ? editorController.saveCubit.state.location.path
            : state.metadata.name;
        PageBookmarkStore.instance.ensureLoaded();

        return Column(
          children: [
            const SizedBox(height: 8),
            // GoodNotes All Pages / Bookmarks filter pill (`36-pages-add-page.jpg`)
            Row(
              children: [
                ChoiceChip(
                  label: const Text('Tất cả trang'),
                  selected: !_bookmarkedOnly,
                  onSelected: (_) => setState(() => _bookmarkedOnly = false),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  avatar: PhosphorIcon(
                    _bookmarkedOnly
                        ? PhosphorIconsFill.bookmarkSimple
                        : PhosphorIconsLight.bookmarkSimple,
                    size: 16,
                    color: _bookmarkedOnly ? MyNoteDesign.bookmarkRed : null,
                  ),
                  label: const Text('Đánh dấu'),
                  selected: _bookmarkedOnly,
                  onSelected: (_) => setState(() => _bookmarkedOnly = true),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _locationController,
              decoration: InputDecoration(
                labelText: AppLocalizations.of(context).location,
                suffixIcon: Row(
                  mainAxisSize: .min,
                  children: [
                    IconButton(
                      icon: const Icon(PhosphorIconsLight.listNumbers),
                      selectedIcon: const Icon(PhosphorIconsFill.listNumbers),
                      isSelected: _showInternalPageNumbers,
                      tooltip: AppLocalizations.of(context).pages,
                      onPressed: _toggleInternalPageNumbers,
                    ),
                    IconButton(
                      icon: const Icon(PhosphorIconsLight.arrowUp),
                      tooltip: AppLocalizations.of(context).goUp,
                      onPressed: () {
                        final paths = _locationController.text.split('/');
                        if (paths.length <= 1) {
                          _locationController.text = '';
                          return;
                        }
                        paths.removeLast();
                        _locationController.text = paths.join('/');
                      },
                    ),
                  ],
                ),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListenableBuilder(
                listenable: PageBookmarkStore.instance,
                builder: (context, _) => ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _locationController,
                  builder: (context, value, child) {
                    var all = buildPageEntitiesForLocation(pages, value.text);
                    if (_bookmarkedOnly) {
                      all = all
                          .where(
                            (e) =>
                                e.isFile &&
                                PageBookmarkStore.instance.isBookmarked(
                                  docKey,
                                  e.path,
                                ),
                          )
                          .toList();
                    }
                    return Material(
                      type: .transparency,
                      child: MultiSelectRegion<String>(
                        controller: _selectionController,
                        builder: (context, controller, child) => GridView.builder(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 8,
                          ),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 14,
                                childAspectRatio: 0.66,
                              ),
                          itemCount: _bookmarkedOnly
                              ? all.length
                              : all.length + 1,
                          itemBuilder: (context, idx) {
                            if (!_bookmarkedOnly && idx == all.length) {
                              return _AddPageGridTile(
                                onTap: showAddPageTemplateSheet,
                              );
                            }
                            final entity = all[idx];
                            return _PageThumbnailGridTile(
                              key: ValueKey(entity.path),
                              entity: entity,
                              state: state,
                              docKey: docKey,
                              selected: entity.path == currentName,
                              data: state.data,
                              index: idx,
                              locationController: _locationController,
                              controller: controller,
                              onSelectionChanged: () {
                                setState(() => _rangeError = null);
                              },
                            );
                          },
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _locationController,
              builder: (context, value, child) {
                final selectablePages = buildPageEntitiesForLocation(
                  pages,
                  value.text,
                ).where((entity) => entity.isFile).toList();
                return ListenableBuilder(
                  listenable: _selectionController,
                  builder: (context, child) {
                    if (_selectionController.selectionMode) {
                      if (_showInternalPageNumbers) {
                        _syncRangeTextFromSelection(
                          _selectionController,
                          selectablePages,
                        );
                      }
                      return _PagesSelectionBar(
                        controller: _selectionController,
                        showRangeField: _showInternalPageNumbers,
                        rangeController: _rangeController,
                        rangeFocusNode: _rangeFocusNode,
                        rangeError: _rangeError,
                        selectablePages: selectablePages,
                        onRangeChanged: (value) =>
                            _applyRangeSelection(value, selectablePages),
                        onRangeSubmitted: (value) => _applyRangeSelection(
                          value,
                          selectablePages,
                          normalizeText: true,
                        ),
                        onClear: _clearSelection,
                        onSelectAllChanged: () =>
                            _toggleAllPages(selectablePages),
                        onDelete: _selectionController.selectedIds.isEmpty
                            ? null
                            : () => _deleteSelectedPages(context),
                      );
                    }
                    return _PagesCreateBar(index: index, onAddPage: addPage);
                  },
                );
              },
            ),
          ],
        );
      },
    );
  }
}

class _PagesSelectionBar extends StatelessWidget {
  const _PagesSelectionBar({
    required this.controller,
    required this.showRangeField,
    required this.rangeController,
    required this.rangeFocusNode,
    required this.rangeError,
    required this.selectablePages,
    required this.onRangeChanged,
    required this.onRangeSubmitted,
    required this.onClear,
    required this.onSelectAllChanged,
    required this.onDelete,
  });

  final MultiSelectController<String> controller;
  final bool showRangeField;
  final TextEditingController rangeController;
  final FocusNode rangeFocusNode;
  final String? rangeError;
  final List<PageEntity> selectablePages;
  final ValueChanged<String> onRangeChanged;
  final ValueChanged<String> onRangeSubmitted;
  final VoidCallback onClear;
  final VoidCallback onSelectAllChanged;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final everythingSelected =
        controller.selectedIds.length == selectablePages.length;
    return Card.filled(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Column(
          mainAxisSize: .min,
          children: [
            Row(
              children: [
                IconButton(
                  icon: const PhosphorIcon(PhosphorIconsLight.x),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: onClear,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    loc.countPages(controller.selectedIds.length),
                    style: TextTheme.of(context).titleSmall,
                    overflow: .ellipsis,
                  ),
                ),
                IconButton.filledTonal(
                  icon: PhosphorIcon(
                    everythingSelected
                        ? PhosphorIconsLight.selectionSlash
                        : PhosphorIconsLight.selectionAll,
                  ),
                  tooltip: everythingSelected ? loc.deselect : loc.selectAll,
                  onPressed: onSelectAllChanged,
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  icon: const PhosphorIcon(PhosphorIconsLight.trash),
                  tooltip: loc.delete,
                  onPressed: onDelete,
                ),
              ],
            ),
            if (showRangeField) ...[
              const SizedBox(height: 6),
              TextField(
                controller: rangeController,
                focusNode: rangeFocusNode,
                decoration: InputDecoration(
                  prefixIcon: const PhosphorIcon(
                    PhosphorIconsLight.listNumbers,
                  ),
                  labelText: loc.pages,
                  hintText: '1-3, 5',
                  errorText: rangeError,
                  filled: true,
                  isDense: true,
                ),
                onChanged: onRangeChanged,
                onSubmitted: onRangeSubmitted,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PagesCreateBar extends StatelessWidget {
  const _PagesCreateBar({required this.index, required this.onAddPage});

  final int? index;
  final void Function([int? index]) onAddPage;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Card.filled(
      child: SizedBox(
        height: 64,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Row(
            crossAxisAlignment: .stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8.0),
                child: Row(
                  spacing: 8,
                  children: [
                    const PhosphorIcon(PhosphorIconsLight.plus),
                    Text(
                      LeapLocalizations.of(context).create,
                      style: TextTheme.of(context).titleMedium,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: SingleChildScrollView(
                    scrollDirection: .horizontal,
                    child: Row(
                      children: [
                        IconButton.filledTonal(
                          icon: const PhosphorIcon(PhosphorIconsLight.arrowUp),
                          tooltip: loc.insertBefore,
                          onPressed: () => onAddPage(index),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          icon: const PhosphorIcon(
                            PhosphorIconsLight.arrowDown,
                          ),
                          tooltip: loc.insertAfter,
                          onPressed: () => onAddPage((index ?? -1) + 1),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          icon: const PhosphorIcon(
                            PhosphorIconsLight.arrowLineUp,
                          ),
                          tooltip: loc.insertFirst,
                          onPressed: () => onAddPage(0),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          icon: const PhosphorIcon(
                            PhosphorIconsLight.arrowLineDown,
                          ),
                          tooltip: loc.insertLast,
                          onPressed: () => onAddPage(),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddPageGridTile extends StatelessWidget {
  final VoidCallback onTap;

  const _AddPageGridTile({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark
        ? MyNoteDesign.selectionBlue
        : MyNoteDesign.primaryBlue;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Material(
            color: accent.withValues(alpha: 0.05),
            borderRadius: const BorderRadius.all(
              Radius.circular(MyNoteDesign.thumbnailRadius),
            ),
            child: InkWell(
              onTap: onTap,
              borderRadius: const BorderRadius.all(
                Radius.circular(MyNoteDesign.thumbnailRadius),
              ),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.all(
                    Radius.circular(MyNoteDesign.thumbnailRadius),
                  ),
                  border: Border.all(color: accent, width: 1.5),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    PhosphorIcon(
                      PhosphorIconsLight.plus,
                      size: 28,
                      color: accent,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      AppLocalizations.of(context).add,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: accent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 22),
      ],
    );
  }
}

class _PageThumbnailGridTile extends StatelessWidget {
  const _PageThumbnailGridTile({
    required this.entity,
    required this.state,
    required this.docKey,
    required this.selected,
    required this.locationController,
    required this.controller,
    required this.data,
    required this.index,
    required this.onSelectionChanged,
    super.key,
  });

  final PageEntity entity;
  final DocumentLoadSuccess state;
  final String docKey;
  final bool selected;
  final NoteData data;
  final int index;
  final TextEditingController locationController;
  final MultiSelectController<String> controller;
  final VoidCallback onSelectionChanged;

  @override
  Widget build(BuildContext context) {
    final editable = entity.isFile;
    final isSelectionMode = controller.selectionMode;
    final isSelected = isSelectionMode
        ? controller.selectedIds.contains(entity.path)
        : selected;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = ColorScheme.of(context);
    final pageNumber = (data.getPageIndex(entity.path) ?? index) + 1;
    final label = editable
        ? (entity.name.isEmpty ? '$pageNumber' : entity.name)
        : entity.name;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: const BorderRadius.all(
                Radius.circular(MyNoteDesign.thumbnailRadius),
              ),
              onTap: () {
                if (isSelectionMode && editable) {
                  controller.toggle(entity.path);
                  onSelectionChanged();
                  return;
                }
                if (editable) {
                  context.read<DocumentBloc>().add(PageChanged(entity.path));
                } else {
                  locationController.text = entity.path;
                }
              },
              onLongPress: () {
                if (!isSelectionMode && editable) {
                  controller.enableSelectionMode();
                  controller.select(entity.path);
                  onSelectionChanged();
                }
              },
              child: Container(
                decoration: BoxDecoration(
                  color: editable
                      ? MyNoteDesign.paperBg
                      : (isDark
                            ? MyNoteDesign.primaryBlueDarkMode
                            : MyNoteDesign.selectedChipBg),
                  borderRadius: const BorderRadius.all(
                    Radius.circular(MyNoteDesign.thumbnailRadius),
                  ),
                  border: Border.all(
                    color: isSelected
                        ? MyNoteDesign.selectionBlue
                        : (isDark
                              ? colorScheme.outlineVariant
                              : MyNoteDesign.dividerLight),
                    width: isSelected ? 2 : 1,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (editable)
                      BlocSelector<SettingsCubit, ButterflySettings, bool>(
                        selector: (settings) => settings.showNavigatorPreviews,
                        builder: (context, showPreview) {
                          if (showPreview) {
                            return Center(
                              child: DeferredDocumentPagePreview(
                                state: state,
                                pageName: entity.path,
                                page: entity.path == state.pageName
                                    ? state.page
                                    : null,
                              ),
                            );
                          }
                          return const Center(
                            child: PhosphorIcon(
                              PhosphorIconsLight.file,
                              size: 28,
                              color: MyNoteDesign.textSecondary,
                            ),
                          );
                        },
                      )
                    else
                      const Center(
                        child: PhosphorIcon(
                          PhosphorIconsFill.folderSimple,
                          size: 32,
                          color: MyNoteDesign.primaryBlue,
                        ),
                      ),
                    if (isSelectionMode && editable)
                      Positioned(
                        top: 2,
                        left: 2,
                        child: Checkbox(
                          value: isSelected,
                          onChanged: (_) {
                            controller.toggle(entity.path);
                            onSelectionChanged();
                          },
                        ),
                      ),
                    if (editable && !isSelectionMode)
                      Positioned(
                        top: 4,
                        right: 4,
                        child: ListenableBuilder(
                          listenable: PageBookmarkStore.instance,
                          builder: (context, _) {
                            final bookmarked = PageBookmarkStore.instance
                                .isBookmarked(docKey, entity.path);
                            return GestureDetector(
                              onTap: () => PageBookmarkStore.instance.toggle(
                                docKey,
                                entity.path,
                              ),
                              child: Container(
                                width: 26,
                                height: 26,
                                decoration: BoxDecoration(
                                  color: colorScheme.surface.withValues(
                                    alpha: bookmarked ? 0.92 : 0.72,
                                  ),
                                  shape: BoxShape.circle,
                                ),
                                child: Center(
                                  child: PhosphorIcon(
                                    bookmarked
                                        ? PhosphorIconsFill.bookmarkSimple
                                        : PhosphorIconsLight.bookmarkSimple,
                                    size: 16,
                                    color: bookmarked
                                        ? MyNoteDesign.bookmarkRed
                                        : MyNoteDesign.textSecondary,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                  color: isSelected
                      ? MyNoteDesign.selectionBlue
                      : (isDark
                            ? colorScheme.onSurfaceVariant
                            : MyNoteDesign.textSecondary),
                ),
              ),
            ),
            if (editable && !isSelectionMode)
              MenuAnchor(
                menuChildren: [
                  MenuItemButton(
                    leadingIcon: const PhosphorIcon(PhosphorIconsLight.check),
                    onPressed: () {
                      controller.enableSelectionMode();
                      controller.select(entity.path);
                      onSelectionChanged();
                    },
                    child: Text(AppLocalizations.of(context).select),
                  ),
                  MenuItemButton(
                    leadingIcon: const PhosphorIcon(PhosphorIconsLight.copy),
                    onPressed: () {
                      final page = data.getPage(entity.path);
                      if (page == null) return;
                      context.read<DocumentBloc>().add(
                        PagesAdded([
                          PageAddedDetails(
                            page: page,
                            name: entity.name,
                            index: pageNumber,
                          ),
                        ]),
                      );
                    },
                    child: Text(AppLocalizations.of(context).duplicate),
                  ),
                  MenuItemButton(
                    leadingIcon: const PhosphorIcon(
                      PhosphorIconsLight.trash,
                      color: MyNoteDesign.danger,
                    ),
                    onPressed: selected
                        ? null
                        : () async {
                            final result = await showDialog<bool>(
                              context: context,
                              builder: (context) => const DeleteDialog(),
                            );
                            if (result != true || !context.mounted) {
                              return;
                            }
                            context.read<DocumentBloc>().add(
                              PageRemoved(entity.path),
                            );
                          },
                    child: Text(
                      AppLocalizations.of(context).delete,
                      style: const TextStyle(color: MyNoteDesign.danger),
                    ),
                  ),
                ],
                builder: (context, menuController, child) => InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => menuController.isOpen
                      ? menuController.close()
                      : menuController.open(),
                  child: const SizedBox(
                    width: 24,
                    height: 24,
                    child: Center(
                      child: PhosphorIcon(
                        PhosphorIconsLight.caretDown,
                        size: 14,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
