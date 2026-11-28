import 'dart:async';

import 'package:archive/archive.dart';
import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/api/save.dart';
import 'package:butterfly/dialogs/file_system/create_note.dart';
import 'package:butterfly/dialogs/file_system/move.dart';
import 'package:butterfly/helpers/notebook.dart';
import 'package:butterfly/models/defaults.dart';
import 'package:butterfly/services/import.dart';
import 'package:butterfly/services/document_state.dart';
import 'package:butterfly/theme.dart';
import 'package:butterfly/views/files/entity.dart';
import 'package:butterfly/views/files/grid.dart';
import 'package:butterfly/views/files/recent.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_leap/material_leap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:rxdart/rxdart.dart';
import 'package:synchronized/synchronized.dart';

import '../../api/open.dart';
import '../../cubits/settings.dart';

class FilesView extends StatefulWidget {
  final AssetLocation? activeAsset;
  final ExternalStorage? remote;
  final ValueChanged<ExternalStorage?>? onRemoteChanged;
  final ValueChanged<FileSystemFile<NoteFile>>? onPreview;
  final void Function(FileSystemEntity<NoteFile>)? onTap;
  final bool collapsed;
  final bool isMobile, isPage;
  final String? initialPath;
  final bool favoritesOnly;
  final VoidCallback? onOpenSettings;

  const FilesView({
    super.key,
    this.initialPath,
    this.activeAsset,
    this.remote,
    this.onRemoteChanged,
    this.onPreview,
    this.onTap,
    this.collapsed = false,
    this.isMobile = false,
    this.isPage = false,
    this.favoritesOnly = false,
    this.onOpenSettings,
  });

  @override
  State<FilesView> createState() => FilesViewState();
}

class FilesViewState extends State<FilesView> {
  final TextEditingController _locationController = .new();
  late final ButterflyFileSystem _fileSystem;
  late Future<List<FileSystemFile<NoteData>>> _templatesFuture;
  late DocumentFileSystem _documentSystem;
  late TemplateFileSystem _templateSystem;
  final GlobalKey<RecentFilesViewState> _recentFilesKey = GlobalKey();

  SortBy _sortBy = .name;
  SortOrder _sortOrder = .ascending;
  ExternalStorage? _remote;
  String _search = '';
  bool _showSearchInput = false;
  bool _selectionMode = false;
  late final SettingsCubit _settingsCubit;
  BehaviorSubject<FileSystemEntity<NoteFile>?>? _filesStream;
  StreamSubscription<FileSystemEntity<NoteFile>?>? _filesSubscription;
  final Set<String> _selectedFiles = {};
  final _fileReadLock = Lock();
  FileSystemDirectory<NoteFile>? _dateDirectory;
  Map<FileSystemFile<NoteFile>, FileMetadata?> _fileDates = {};

  bool get _loadFileDetailsOnDemand =>
      widget.isPage &&
      _remote is! RemoteStorage &&
      widget.onPreview == null &&
      widget.onTap == null;

  @override
  void initState() {
    super.initState();
    _fileSystem = context.read<ButterflyFileSystem>();
    _settingsCubit = context.read<SettingsCubit>();
    _sortBy = _settingsCubit.state.sortBy;
    _sortOrder = _settingsCubit.state.sortOrder;
    _remote = widget.remote ?? _settingsCubit.getRemote();
    final initialPath = widget.initialPath;
    if (initialPath != null) {
      _locationController.text = initialPath;
    }
    _setFilesStream();
  }

  @override
  void dispose() {
    _filesSubscription?.cancel();
    _filesStream?.close();
    _locationController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant FilesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.remote != widget.remote) {
      final storageChanged = _remote?.identifier != widget.remote?.identifier;
      _remote = widget.remote;
      if (storageChanged) {
        _locationController.clear();
        _selectedFiles.clear();
      }
      _setFilesStream();
    }
  }

  String getLocalizedNameOfSortBy(SortBy sortBy) => switch (sortBy) {
    .name => LeapLocalizations.of(context).name,
    .created => AppLocalizations.of(context).created,
    .modified => AppLocalizations.of(context).modified,
  };

  PhosphorIconData getIconOfSortBy(SortBy sortBy) => switch (sortBy) {
    .name => PhosphorIconsLight.file,
    .created => PhosphorIconsLight.calendar,
    .modified => PhosphorIconsLight.clock,
  };

  void _setFilesStream({FileSystemEntity<NoteFile>? initialData}) {
    _filesSubscription?.cancel();
    _filesStream?.close();
    if (initialData == null) {
      _selectedFiles.clear();
      _dateDirectory = null;
      _fileDates = {};
    }
    _templateSystem = _fileSystem.buildTemplateSystem();
    _documentSystem = _fileSystem.buildDocumentSystem(_remote);
    final files = initialData == null
        ? BehaviorSubject<FileSystemEntity<NoteFile>?>()
        : BehaviorSubject<FileSystemEntity<NoteFile>?>.seeded(initialData);
    _filesStream = files;
    FileSystemEntity<NoteFile>? latest = initialData;
    _filesSubscription = _documentSystem
        .fetchAsset(
          _locationController.text,
          // The storage backend already returns the directory's direct children.
          listLevel: noListLevel,
          readData:
              !_loadFileDetailsOnDemand &&
              (widget.onPreview != null || _settingsCubit.state.showThumbnails),
        )
        .listen(
          (asset) => latest = asset,
          onError: files.addError,
          cancelOnError: true,
          onDone: () {
            if (files.isClosed) return;
            var entity = latest;
            if (entity == null &&
                _locationController.text.isEmpty &&
                _remote == null) {
              entity = FileSystemDirectory<NoteFile>(
                AssetLocation.local('/'),
                assets: const [],
              );
            }
            if (_selectedFiles.isNotEmpty) {
              setState(
                () => _selectedFiles.retainAll(
                  entity is FileSystemDirectory<NoteFile>
                      ? entity.assets.map((asset) => asset.path)
                      : const <String>[],
                ),
              );
            }
            files.add(entity);
            if (entity is FileSystemDirectory<NoteFile>) {
              _loadFileDates(entity);
            }
          },
        );
    _templatesFuture = _templateSystem.initialize().then(
      (_) => _templateSystem.getFiles(),
    );
  }

  void _changeSortBy(SortBy sortBy) {
    setState(() => _sortBy = sortBy);
    _settingsCubit.changeSortBy(sortBy);
    final directory = _filesStream?.valueOrNull;
    if (directory is FileSystemDirectory<NoteFile>) _loadFileDates(directory);
  }

  Future<void> _loadFileDates(FileSystemDirectory<NoteFile> directory) async {
    if (!_loadFileDetailsOnDemand ||
        !_settingsCubit.state.showThumbnails ||
        _sortBy == .name ||
        identical(_dateDirectory, directory)) {
      return;
    }
    _dateDirectory = directory;
    final files = _filesStream;
    final system = _documentSystem;
    bool isCurrent() =>
        mounted &&
        identical(_filesStream, files) &&
        identical(files?.valueOrNull, directory);

    // Give the viewport a chance to display names and request its thumbnails.
    await WidgetsBinding.instance.endOfFrame;
    final dates = <FileSystemFile<NoteFile>, FileMetadata?>{};
    for (final file in directory.assets.whereType<FileSystemFile<NoteFile>>()) {
      if (!isCurrent()) return;
      if (_fileDates.containsKey(file)) {
        dates[file] = _fileDates[file];
        continue;
      }
      try {
        dates[file] = await _fileReadLock.synchronized(() async {
          if (!isCurrent()) return null;
          final loaded = file.data != null
              ? file
              : await system.readAsset(file.path);
          if (loaded is! FileSystemFile<NoteFile> || loaded.data == null) {
            return null;
          }
          return loaded.data?.load()?.getMetadata();
        });
      } catch (_) {
        // A missing or unreadable note can still use its filesystem timestamps.
      }
    }
    if (isCurrent()) setState(() => _fileDates = dates);
  }

  void reloadFileSystem() {
    if (!mounted) return;
    _recentFilesKey.currentState?.reload();
    final current = _filesStream?.valueOrNull;
    final sameDirectory =
        current != null &&
        current.remote == (_remote?.identifier ?? '') &&
        _documentSystem.normalizePath(current.path) ==
            _documentSystem.normalizePath(_locationController.text);
    setState(
      () => _setFilesStream(initialData: sameDirectory ? current : null),
    );
  }

  String _normalizeDirectoryKey(String path) {
    final normalized = _documentSystem.normalizePath(path);
    return normalized == '.' || normalized.isEmpty ? '/' : normalized;
  }

  void _updateAsset(
    AssetLocation original,
    FileSystemEntity<NoteFile>? replacement,
  ) {
    if (!mounted) return;
    final directory = _filesStream?.valueOrNull;
    final currentPath = _normalizeDirectoryKey(_locationController.text);
    final parentPath = _normalizeDirectoryKey(original.parent);
    if (directory is! FileSystemDirectory<NoteFile>) {
      if (replacement != null &&
          original.remote == (_remote?.identifier ?? '') &&
          currentPath == parentPath) {
        _filesSubscription?.cancel();
        _filesSubscription = null;
        final createdDir = FileSystemDirectory<NoteFile>(
          AssetLocation(path: currentPath, remote: original.remote),
          assets: [replacement],
        );
        _filesStream?.add(createdDir);
        _loadFileDates(createdDir);
      } else {
        reloadFileSystem();
      }
      return;
    }
    if (directory.remote != original.remote ||
        _normalizeDirectoryKey(directory.path) != parentPath) {
      return;
    }
    // A pending refresh must not overwrite a successful file change.
    _filesSubscription?.cancel();
    _filesSubscription = null;
    final assets = directory.assets
        .where((asset) => asset.location != original)
        .toList();
    if (replacement != null) assets.add(replacement);
    if (_selectedFiles.contains(original.path)) {
      setState(() {
        _selectedFiles.remove(original.path);
        if (replacement != null) _selectedFiles.add(replacement.path);
      });
    }
    final updated = directory.withAssets(assets);
    _filesStream!.add(updated);
    _loadFileDates(updated);
  }

  Future<void> _createFile(
    NoteData? template, {
    bool isTextBased = false,
    bool loadDefaultTemplate = false,
  }) async {
    if (template == null && loadDefaultTemplate) {
      try {
        template = await _templateSystem.getDefaultFile(
          _templateSystem.storage?.defaults['template'] ??
              _settingsCubit.state.defaultTemplate,
        );
      } catch (error) {
        debugPrint('Could not load default template: $error');
      }
    }
    template ??= await DocumentDefaults.createTemplate();
    if (!mounted) return;
    final suffix = isTextBased ? '.tbfly' : '.bfly';
    final settings = _settingsCubit.state;
    final result = await showDialog<CreateNoteResult>(
      context: context,
      builder: (context) => CreateNoteDialog(
        suffix: suffix,
        initialNotebookMode: settings.notebookMode,
        initialPaperPreset: parseNotebookPaperPreset(
          settings.notebookPaperPreset,
        ),
        initialLandscape: settings.notebookLandscape,
        initialPaperTemplate: parseNotebookPaperTemplate(
          settings.notebookPaperTemplate,
        ),
      ),
    );
    if (result == null || !mounted) return;
    final name = result.name;
    var document = template.createDocument(name: name);
    final firstPageName = document.getPages(true).firstOrNull ?? '';
    final firstPage = document.getPage(firstPageName) ?? const DocumentPage();
    final paperBg = createNotebookPaperBackground(result.paperTemplate);
    if (result.isNotebook) {
      final frameArea = createNotebookPageArea(
        preset: result.paperPreset,
        landscape: result.landscape,
      );
      final updatedPage = firstPage.copyWith(
        areas: [
          ...firstPage.areas.where((a) => !isNotebookPageArea(a)),
          frameArea,
        ],
        backgrounds: [paperBg],
      );
      document = document.setPage(updatedPage, firstPageName).$1;
      try {
        final coverThumb = await DocumentDefaults.createNotebookCoverThumbnail(
          result.coverColor,
          title: name,
        );
        document = document.setThumbnail(coverThumb);
      } catch (_) {}
      await _settingsCubit.changeNotebookMode(true);
    } else {
      final updatedPage = firstPage.copyWith(backgrounds: [paperBg]);
      document = document.setPage(updatedPage, firstPageName).$1;
      if (settings.notebookMode) {
        await _settingsCubit.changeNotebookMode(false);
      }
    }
    final path = _locationController.text;
    final remote = _remote;
    late final FileSystemFile<NoteFile> file;
    try {
      file = await _documentSystem.createFileWithName(
        directory: path,
        name: name,
        suffix: suffix,
        document.toFile(isTextBased: isTextBased),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không thể tạo ghi chú: $error')),
        );
      }
      return;
    }
    final pathKey = documentStatePathKeyOrNull(file.location);
    if (pathKey != null) {
      try {
        await DocumentStateService(
          _fileSystem.buildDocumentStateSystem(remote),
          settingsProvider: () => _settingsCubit.state.documentStatePersistence,
        ).save(
          const PersistedDocumentState(autoThumbnail: true)
              .touch(pathKey: pathKey),
          pathKey: pathKey,
          persistentChanged: true,
        );
      } catch (error) {
        debugPrint('Could not save automatic thumbnail setting: $error');
      }
    }
    _updateAsset(file.location, file);
    if (mounted) {
      await _onFileTap(file);
    }
  }

  void Function(bool) _updateSelection(String path) => (bool value) {
    setState(() {
      if (value) {
        _selectedFiles.add(path);
      } else {
        _selectedFiles.remove(path);
      }
    });
  };

  @override
  Widget build(BuildContext context) {
    final index = _locationController.text.lastIndexOf('/');
    final parent = _locationController.text.substring(0, index < 0 ? 0 : index);

    return BlocListener<SettingsCubit, ButterflySettings>(
      listenWhen: (previous, current) =>
          previous.showThumbnails != current.showThumbnails,
      listener: (_, _) => reloadFileSystem(),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return BlocBuilder<SettingsCubit, ButterflySettings>(
            buildWhen: (previous, current) =>
                previous.gridView != current.gridView,
            builder: (context, state) {
              final isDark = Theme.of(context).brightness == Brightness.dark;
              final orderButton = IconButton(
                icon: PhosphorIcon(
                  _sortOrder == .ascending
                      ? PhosphorIconsLight.sortAscending
                      : PhosphorIconsLight.sortDescending,
                ),
                tooltip: _sortOrder == .ascending
                    ? AppLocalizations.of(context).ascending
                    : AppLocalizations.of(context).descending,
                onPressed: () => setState(() {
                  _sortOrder = _sortOrder == .ascending
                      ? SortOrder.descending
                      : SortOrder.ascending;
                  _settingsCubit.changeSortOrder(_sortOrder);
                }),
              );
              final primary = ColorScheme.of(context).primary;
              final actionsChildren = [
                if (!widget.collapsed)
                  IconButton(
                    onPressed: () =>
                        context.read<SettingsCubit>().toggleGridView(),
                    tooltip: AppLocalizations.of(context).switchView,
                    icon: state.gridView
                        ? const PhosphorIcon(PhosphorIconsLight.list)
                        : const PhosphorIcon(PhosphorIconsLight.gridFour),
                  ),
                MenuAnchor(
                  builder: defaultMenuButton(
                    tooltip: AppLocalizations.of(context).sortBy,
                    icon: PhosphorIcon(getIconOfSortBy(_sortBy)),
                  ),
                  menuChildren: SortBy.values
                      .map(
                        (e) => MenuItemButton(
                          leadingIcon: PhosphorIcon(
                            getIconOfSortBy(e),
                            color: e == _sortBy ? primary : null,
                          ),
                          child: Text(
                            getLocalizedNameOfSortBy(e),
                            style: e == _sortBy
                                ? TextStyle(color: primary)
                                : null,
                          ),
                          onPressed: () => _changeSortBy(e),
                        ),
                      )
                      .toList(),
                ),
                orderButton,
              ];
              final mobileActions = OverflowBar(
                spacing: 4,
                overflowSpacing: 4,
                children: actionsChildren,
              );
              final searchBar = Row(
                children: [
                  Expanded(
                    child: SearchBar(
                      elevation: const WidgetStatePropertyAll(0),
                      backgroundColor: WidgetStatePropertyAll(
                        isDark
                            ? ColorScheme.of(context).surfaceContainerHigh
                            : MyNoteDesign.surfaceVariantLight,
                      ),
                      shape: const WidgetStatePropertyAll(
                        RoundedRectangleBorder(
                          borderRadius: BorderRadius.all(
                            Radius.circular(MyNoteDesign.pillRadius),
                          ),
                        ),
                      ),
                      constraints: const BoxConstraints(
                        minHeight: 44,
                        maxHeight: 44,
                      ),
                      padding: const WidgetStatePropertyAll(
                        EdgeInsets.symmetric(horizontal: 14),
                      ),
                      onChanged: (value) => setState(() => _search = value),
                      hintText: AppLocalizations.of(context).search,
                      leading: PhosphorIcon(
                        PhosphorIconsLight.magnifyingGlass,
                        size: 20,
                        color: isDark
                            ? ColorScheme.of(context).onSurfaceVariant
                            : MyNoteDesign.textSecondary,
                      ),
                    ),
                  ),
                ],
              );
              final cleanPath = _locationController.text
                  .split('/')
                  .where((e) => e.isNotEmpty)
                  .toList();
              final isInSubfolder = cleanPath.isNotEmpty;
              final currentFolderName = isInSubfolder ? cleanPath.last : '';
              final rootTitle = widget.favoritesOnly
                  ? 'Yêu thích'
                  : (_remote?.label.isNotEmpty == true
                        ? _remote!.label
                        : 'Tài liệu');

              String sortPillLabel() => switch (_sortBy) {
                SortBy.modified => 'Ngày',
                SortBy.name => 'Tên',
                SortBy.created => 'Ngày tạo',
              };

              final header = widget.collapsed
                  ? Column(
                      crossAxisAlignment: .stretch,
                      children: [
                        Center(child: mobileActions),
                        const SizedBox(height: 8),
                        searchBar,
                        const SizedBox(height: 8),
                        _buildLocationBar(parent),
                        const SizedBox(height: 8),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: .stretch,
                      children: [
                        // Top-right Search & Settings row (matching GoodNotes Windows/Android reference)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (_showSearchInput) ...[
                              SizedBox(width: 260, child: searchBar),
                              const SizedBox(width: 6),
                            ],
                            IconButton(
                              tooltip: AppLocalizations.of(context).search,
                              icon: PhosphorIcon(
                                _showSearchInput
                                    ? PhosphorIconsLight.x
                                    : PhosphorIconsLight.magnifyingGlass,
                                size: 22,
                              ),
                              onPressed: () {
                                setState(() {
                                  _showSearchInput = !_showSearchInput;
                                  if (!_showSearchInput) _search = '';
                                });
                              },
                            ),
                            if (widget.onOpenSettings != null)
                              IconButton(
                                tooltip: AppLocalizations.of(context).settings,
                                icon: const PhosphorIcon(
                                  PhosphorIconsLight.gearSix,
                                  size: 22,
                                ),
                                onPressed: widget.onOpenSettings,
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        // Main Header Bar: Title / Subfolder Breadcrumb on left; [+ Mới ⌄] | [Ngày ⌄] [✓] on right
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: isInSubfolder
                                  ? Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        InkWell(
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                          onTap: () {
                                            _locationController.clear();
                                            reloadFileSystem();
                                          },
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 4,
                                              vertical: 2,
                                            ),
                                            child: Text(
                                              rootTitle,
                                              style: TextStyle(
                                                fontSize: 13,
                                                color: isDark
                                                    ? ColorScheme.of(
                                                        context,
                                                      ).onSurfaceVariant
                                                    : MyNoteDesign
                                                          .textSecondary,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              constraints: const BoxConstraints(
                                                minWidth: 36,
                                                minHeight: 36,
                                              ),
                                              padding: EdgeInsets.zero,
                                              tooltip: AppLocalizations.of(
                                                context,
                                              ).goUp,
                                              icon: const PhosphorIcon(
                                                PhosphorIconsLight.arrowLeft,
                                                size: 22,
                                              ),
                                              onPressed: () {
                                                _locationController.text =
                                                    parent;
                                                reloadFileSystem();
                                              },
                                            ),
                                            const SizedBox(width: 6),
                                            Flexible(
                                              child: Text(
                                                currentFolderName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 22,
                                                  fontWeight: FontWeight.w600,
                                                  color: isDark
                                                      ? MyNoteDesign.onBlue
                                                      : MyNoteDesign
                                                            .textPrimary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    )
                                  : Text(
                                      rootTitle,
                                      style: TextStyle(
                                        fontSize: 28,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.4,
                                        color: isDark
                                            ? MyNoteDesign.onBlue
                                            : MyNoteDesign.textPrimary,
                                      ),
                                    ),
                            ),
                            const SizedBox(width: 12),
                            // Right action controls: [+ Mới ⌄] | [Ngày ⌄] [✓]
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                MenuAnchor(
                                  alignmentOffset: const Offset(0, 6),
                                  style: const MenuStyle(
                                    shape: WidgetStatePropertyAll(
                                      RoundedRectangleBorder(
                                        borderRadius: BorderRadius.all(
                                          Radius.circular(
                                            MyNoteDesign.popoverRadius,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  menuChildren: _buildCreateMenuChildren(
                                    context,
                                    state,
                                  ),
                                  builder: (context, controller, child) =>
                                      FilledButton(
                                        style: FilledButton.styleFrom(
                                          backgroundColor:
                                              MyNoteDesign.newButtonBlue,
                                          foregroundColor: Colors.white,
                                          minimumSize: const Size(0, 38),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 8,
                                          ),
                                          shape: const StadiumBorder(),
                                          elevation: 0,
                                        ),
                                        onPressed: () => controller.isOpen
                                            ? controller.close()
                                            : controller.open(),
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            PhosphorIcon(
                                              PhosphorIconsBold.plus,
                                              size: 15,
                                              color: Colors.white,
                                            ),
                                            SizedBox(width: 6),
                                            Text(
                                              'Mới',
                                              style: TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            SizedBox(width: 6),
                                            PhosphorIcon(
                                              PhosphorIconsLight.caretDown,
                                              size: 14,
                                              color: Colors.white,
                                            ),
                                          ],
                                        ),
                                      ),
                                ),
                                Container(
                                  width: 1,
                                  height: 22,
                                  color: isDark
                                      ? ColorScheme.of(context).outlineVariant
                                      : MyNoteDesign.dividerLight,
                                ),
                                MenuAnchor(
                                  alignmentOffset: const Offset(0, 6),
                                  style: const MenuStyle(
                                    shape: WidgetStatePropertyAll(
                                      RoundedRectangleBorder(
                                        borderRadius: BorderRadius.all(
                                          Radius.circular(
                                            MyNoteDesign.popoverRadius,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  menuChildren: [
                                    for (final option in SortBy.values)
                                      MenuItemButton(
                                        leadingIcon: PhosphorIcon(
                                          getIconOfSortBy(option),
                                          color: option == _sortBy
                                              ? primary
                                              : null,
                                        ),
                                        child: Text(
                                          getLocalizedNameOfSortBy(option),
                                          style: option == _sortBy
                                              ? TextStyle(
                                                  color: primary,
                                                  fontWeight: FontWeight.w600,
                                                )
                                              : null,
                                        ),
                                        onPressed: () => _changeSortBy(option),
                                      ),
                                    const Divider(height: 1),
                                    MenuItemButton(
                                      leadingIcon: PhosphorIcon(
                                        _sortOrder == .ascending
                                            ? PhosphorIconsLight.sortAscending
                                            : PhosphorIconsLight.sortDescending,
                                      ),
                                      child: Text(
                                        _sortOrder == .ascending
                                            ? AppLocalizations.of(
                                                context,
                                              ).descending
                                            : AppLocalizations.of(
                                                context,
                                              ).ascending,
                                      ),
                                      onPressed: () => setState(() {
                                        _sortOrder = _sortOrder == .ascending
                                            ? SortOrder.descending
                                            : SortOrder.ascending;
                                        _settingsCubit.changeSortOrder(
                                          _sortOrder,
                                        );
                                      }),
                                    ),
                                    MenuItemButton(
                                      leadingIcon: PhosphorIcon(
                                        state.gridView
                                            ? PhosphorIconsLight.list
                                            : PhosphorIconsLight.gridFour,
                                      ),
                                      child: Text(
                                        AppLocalizations.of(context).switchView,
                                      ),
                                      onPressed: () => context
                                          .read<SettingsCubit>()
                                          .toggleGridView(),
                                    ),
                                  ],
                                  builder: (context, controller, child) =>
                                      OutlinedButton(
                                        style: OutlinedButton.styleFrom(
                                          minimumSize: const Size(0, 38),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 8,
                                          ),
                                          shape: const StadiumBorder(),
                                          side: BorderSide(
                                            color: isDark
                                                ? ColorScheme.of(
                                                    context,
                                                  ).outlineVariant
                                                : MyNoteDesign.dividerLight,
                                          ),
                                          foregroundColor: isDark
                                              ? MyNoteDesign.onBlue
                                              : MyNoteDesign.textPrimary,
                                        ),
                                        onPressed: () => controller.isOpen
                                            ? controller.close()
                                            : controller.open(),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              sortPillLabel(),
                                              style: const TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            const PhosphorIcon(
                                              PhosphorIconsLight.caretDown,
                                              size: 14,
                                            ),
                                          ],
                                        ),
                                      ),
                                ),
                                IconButton(
                                  constraints: const BoxConstraints(
                                    minWidth: 38,
                                    minHeight: 38,
                                  ),
                                  tooltip: AppLocalizations.of(context).select,
                                  icon: PhosphorIcon(
                                    _selectionMode || _selectedFiles.isNotEmpty
                                        ? PhosphorIconsFill.checkCircle
                                        : PhosphorIconsLight.checkCircle,
                                    size: 24,
                                    color:
                                        _selectionMode ||
                                            _selectedFiles.isNotEmpty
                                        ? MyNoteDesign.newButtonBlue
                                        : (isDark
                                              ? MyNoteDesign.onBlue
                                              : MyNoteDesign.textPrimary),
                                  ),
                                  onPressed: () => setState(() {
                                    _selectionMode = !_selectionMode;
                                    if (!_selectionMode) {
                                      _selectedFiles.clear();
                                    }
                                  }),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Divider(
                          height: 1,
                          thickness: 1,
                          color: isDark
                              ? ColorScheme.of(context).outlineVariant
                              : const Color(0xFFECEEF2),
                        ),
                        const SizedBox(height: 20),
                        if (_selectedFiles.isNotEmpty) ...[
                          _buildLocationBar(parent),
                          const SizedBox(height: 12),
                        ],
                      ],
                    );
              final listing = _buildFileListing(
                state.gridView && !widget.collapsed,
              );
              const bottomSpacing = SizedBox(height: 32);
              if (widget.isPage) {
                return Scaffold(
                  appBar: WindowTitleBar<SettingsCubit, ButterflySettings>(
                    title: Text(AppLocalizations.of(context).files),
                    actions: actionsChildren,
                  ),
                  body: Padding(
                    padding: .symmetric(horizontal: 8),
                    child: CustomScrollView(
                      slivers: [
                        SliverToBoxAdapter(child: header),
                        listing,
                        const SliverToBoxAdapter(child: bottomSpacing),
                      ],
                    ),
                  ),
                );
              }
              return Column(
                crossAxisAlignment: .stretch,
                children: [header, listing, bottomSpacing],
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildFileListing(
    bool gridView,
  ) => BlocBuilder<SettingsCubit, ButterflySettings>(
    buildWhen: (previous, current) => previous.starred != current.starred,
    builder: (context, settings) => StreamBuilder<FileSystemEntity<NoteFile>?>(
      stream: _filesStream?.stream,
      builder: (context, snapshot) {
        Widget box(Widget child) =>
            widget.isPage ? SliverToBoxAdapter(child: child) : child;
        if (snapshot.hasError) {
          return box(Text(snapshot.error.toString()));
        }
        if (snapshot.connectionState == ConnectionState.waiting &&
            !(_filesStream?.hasValue ?? false)) {
          return box(const Center(child: CircularProgressIndicator()));
        }
        final entity = snapshot.data;
        if (entity != null && entity is! FileSystemDirectory<NoteFile>) {
          return box(const SizedBox.shrink());
        }
        final search = _search.toLowerCase();
        final assets =
            (entity as FileSystemDirectory<NoteFile>?)?.assets
                .where(
                  (asset) =>
                      asset.fileName.toLowerCase().contains(search) &&
                      (!widget.favoritesOnly ||
                          settings.isStarred(asset.location)),
                )
                .toList() ??
            <FileSystemEntity<NoteFile>>[];
        if (assets.isEmpty) {
          return box(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: Text(
                  widget.favoritesOnly
                      ? 'Chưa có tài liệu yêu thích nào'
                      : AppLocalizations.of(context).noElements,
                  style: TextStyle(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? ColorScheme.of(context).onSurfaceVariant
                        : MyNoteDesign.textSecondary,
                  ),
                ),
              ),
            ),
          );
        }
        final metadata = <NoteFile, FileMetadata?>{};
        assets.sort((a, b) => _sortAssets(a, b, metadata));

        final system = _documentSystem;
        Widget buildItem(FileSystemEntity<NoteFile> asset) => FileEntityItem(
          key: ValueKey(asset.location),
          entity: asset,
          active: widget.activeAsset == asset.location,
          collapsed: widget.collapsed,
          gridView: gridView,
          isMobile: widget.isMobile,
          selected: _selectionMode || _selectedFiles.isNotEmpty
              ? _selectedFiles.contains(asset.path)
              : null,
          onTap: () => _onFileTap(asset),
          onPreview: widget.onPreview == null
              ? null
              : () {
                  if (asset is FileSystemFile<NoteFile>) {
                    widget.onPreview!(asset);
                  } else {
                    _onFileTap(asset);
                  }
                },
          loadDetails:
              _loadFileDetailsOnDemand &&
                  _settingsCubit.state.showThumbnails &&
                  asset is FileSystemFile<NoteFile> &&
                  asset.data == null
              ? (isCurrent) => _fileReadLock.synchronized(() async {
                  if (!isCurrent()) return null;
                  final file = await system.readAsset(asset.path);
                  return file is FileSystemFile<NoteFile> ? file.data : null;
                })
              : null,
          onSelected: _updateSelection(asset.path),
          onChanged: (updated) => _updateAsset(asset.location, updated),
          onReload: reloadFileSystem,
        );
        final indices = {
          for (var index = 0; index < assets.length; index++)
            ValueKey(assets[index].location): index,
        };
        final delegate = SliverChildBuilderDelegate(
          (_, index) => buildItem(assets[index]),
          childCount: assets.length,
          findChildIndexCallback: (key) => indices[key],
        );
        if (widget.isPage) {
          if (!gridView) return SliverList(delegate: delegate);
          return SliverLayoutBuilder(
            builder: (context, constraints) {
              const spacing = 16.0;
              const minTileWidth = 156.0;
              final width = constraints.crossAxisExtent;
              final columns = ((width + spacing) / (minTileWidth + spacing))
                  .floor()
                  .clamp(1, 12);
              return SliverPadding(
                padding: const EdgeInsets.symmetric(
                  horizontal: MyNoteDesign.gridUnit * 2,
                  vertical: MyNoteDesign.gridUnit * 2,
                ),
                sliver: SliverGrid(
                  delegate: delegate,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisExtent: FileEntityGridItem.height,
                    crossAxisSpacing: spacing,
                    mainAxisSpacing: 20,
                  ),
                ),
              );
            },
          );
        }
        if (gridView) {
          return LayoutBuilder(
            builder: (context, constraints) {
              const spacing = 16.0;
              const minTileWidth = 156.0;
              final width = constraints.maxWidth;
              final columns = ((width + spacing) / (minTileWidth + spacing))
                  .floor()
                  .clamp(1, 12);
              return GridView.custom(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisExtent: FileEntityGridItem.height,
                  crossAxisSpacing: spacing,
                  mainAxisSpacing: 20,
                ),
                childrenDelegate: delegate,
              );
            },
          );
        }
        return ListView.custom(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childrenDelegate: delegate,
        );
      },
    ),
  );

  List<Widget> _buildCreateMenuChildren(
    BuildContext context,
    ButterflySettings settings,
  ) => [
    MenuItemButton(
      leadingIcon: const PhosphorIcon(PhosphorIconsLight.folder),
      child: Text(AppLocalizations.of(context).newFolder),
      onPressed: () async {
        final name = await showDialog<String>(
          context: context,
          builder: (context) =>
              NameDialog(validator: defaultFileNameValidator(context)),
        );
        if (name == null) return;
        final path = _locationController.text;
        final newPath = '$path/$name';
        final directory = await _documentSystem.createDirectory(newPath);
        _updateAsset(directory.location, directory);
      },
    ),
    MenuItemButton(
      onPressed: () => _createFile(null, loadDefaultTemplate: true),
      leadingIcon: const PhosphorIcon(
        PhosphorIconsLight.filePlus,
        textDirection: .ltr,
      ),
      child: Text(AppLocalizations.of(context).newNote),
    ),
    FutureBuilder<List<FileSystemFile<NoteData>>>(
      future: _templatesFuture,
      builder: (context, snapshot) => SubmenuButton(
        leadingIcon: const PhosphorIcon(
          PhosphorIconsLight.file,
          textDirection: .ltr,
        ),
        menuChildren:
            snapshot.data?.map((e) {
              final data = e.data!;
              final metadata = data.getMetadata();
              final thumbnail = context.read<SettingsCubit>().state.showThumbnails
                  ? data.getThumbnail()
                  : null;
              return MenuItemButton(
                leadingIcon: thumbnail == null
                    ? null
                    : Image.memory(
                        thumbnail,
                        width: 32,
                        height: 18,
                        gaplessPlayback: true,
                        cacheWidth: 32,
                        cacheHeight: 18,
                      ),
                child: Text(metadata?.name ?? ''),
                onPressed: () => _createFile(data),
              );
            }).toList() ??
            [],
        child: Text(AppLocalizations.of(context).templates),
      ),
    ),
    FutureBuilder<List<FileSystemFile<NoteData>>>(
      future: _templatesFuture,
      builder: (context, snapshot) => SubmenuButton(
        leadingIcon: const PhosphorIcon(
          PhosphorIconsLight.fileTxt,
          textDirection: .ltr,
        ),
        menuChildren:
            snapshot.data?.map((e) {
              final data = e.data!;
              final metadata = data.getMetadata();
              final thumbnail = context.read<SettingsCubit>().state.showThumbnails
                  ? data.getThumbnail()
                  : null;
              return MenuItemButton(
                leadingIcon: thumbnail == null
                    ? null
                    : Image.memory(
                        thumbnail,
                        width: 32,
                        height: 18,
                        gaplessPlayback: true,
                        cacheWidth: 32,
                        cacheHeight: 18,
                      ),
                child: Text(metadata?.name ?? ''),
                onPressed: () => _createFile(data, isTextBased: true),
              );
            }).toList() ??
            [],
        child: Text(AppLocalizations.of(context).createRawNote),
      ),
    ),
    MenuItemButton(
      leadingIcon: const PhosphorIcon(PhosphorIconsLight.arrowSquareIn),
      onPressed: () async {
        final files = await pickImportFiles();
        if (files.isEmpty) return;

        final defaultTemplate = _settingsCubit.state.defaultTemplate;
        final templateFile = await _templateSystem.getDefaultFile(
          defaultTemplate,
        );

        for (final file in files) {
          final (result, extension, nameWithoutExtension) =
              await readImportFile(file);
          var fileExtension = extension;

          if (fileExtension == 'bin') {
            // see https://github.com/LinwoodDev/Butterfly/issues/839
            fileExtension = '';
          }

          final importService = ImportService(
            context,
            storage: _remote,
            path: _locationController.text,
            useDefaultStorage: false,
          );
          final importResult = await importService.load(
            data: result,
            type: fileExtension,
            document:
                templateFile?.createDocument(name: nameWithoutExtension) ??
                DocumentDefaults.createDocument(name: nameWithoutExtension),
            preserveEncrypted: true,
          );
          if (importResult == null) {
            continue;
          }
          final noteFile = importResult.file;
          final note = noteFile == null ? await importResult.export() : null;

          var docName = note?.name ?? noteFile?.display()?.name;
          if (docName == null || docName.trim().isEmpty) {
            docName = nameWithoutExtension;
          }
          if (docName.trim().isEmpty) {
            docName = null;
          } else {
            docName = sanitizeExportFileName(docName);
          }

          final bytes = noteFile == null
              ? note!.exportAsStream()
              : Stream.value(noteFile.data);
          final newFile = await _documentSystem.createFileStreamWithName(
            bytes,
            directory: _locationController.text,
            name: docName,
            suffix: '.bfly',
          );

          if (files.length == 1 && context.mounted) {
            _onFileTap(newFile);
          }
        }
      },
      child: Text(AppLocalizations.of(context).import),
    ),
  ];

  SizedBox _buildLocationBar(String parent) {
    return SizedBox(
      height: 64,
      child: _selectedFiles.isEmpty
          ? BlocBuilder<SettingsCubit, ButterflySettings>(
              buildWhen: (previous, current) => previous.flags != current.flags,
              builder: (context, settings) => Row(
                mainAxisSize: .min,
                children: [
                  MenuAnchor(
                    menuChildren: _buildCreateMenuChildren(context, settings),
                    builder: (context, controller, child) =>
                        FloatingActionButton.small(
                          heroTag: null,
                          onPressed: controller.toggle,
                          tooltip: LeapLocalizations.of(context).create,
                          child: const PhosphorIcon(PhosphorIconsLight.plus),
                        ),
                  ),
                  DragTarget<String>(
                    builder: (context, candidateData, rejectedData) =>
                        IconButton(
                          onPressed: _locationController.text.isEmpty
                              ? null
                              : () => setState(() {
                                  _locationController.text = parent;
                                  _setFilesStream();
                                }),
                          icon: const PhosphorIcon(PhosphorIconsLight.arrowUp),
                          tooltip: AppLocalizations.of(context).goUp,
                        ),
                    onWillAcceptWithDetails: (data) => true,
                    onAcceptWithDetails: (data) async {
                      final source = await _documentSystem.getAsset(data.data);
                      final destination =
                          '$parent/${data.data.split('/').last}';
                      await _documentSystem.moveAsset(data.data, destination);
                      await _settingsCubit.moveAssetReferences(
                        AssetLocation(
                          path: data.data,
                          remote: _documentSystem.storage?.identifier ?? '',
                        ),
                        AssetLocation(
                          path: destination,
                          remote: _documentSystem.storage?.identifier ?? '',
                        ),
                        directory: source is FileSystemDirectory<NoteFile>,
                      );
                      reloadFileSystem();
                    },
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: TextFormField(
                      decoration: InputDecoration(
                        hintText: AppLocalizations.of(context).location,
                        prefixIcon: const PhosphorIcon(
                          PhosphorIconsLight.folder,
                        ),
                        filled: true,
                        contentPadding: const EdgeInsets.only(
                          left: 16,
                          right: 16,
                          bottom: 6,
                        ),
                      ),
                      textAlignVertical: TextAlignVertical.center,
                      controller: _locationController,
                      onFieldSubmitted: (value) => reloadFileSystem(),
                    ),
                  ),
                ],
              ),
            )
          : Center(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    mainAxisAlignment: .spaceBetween,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            icon: const PhosphorIcon(
                              PhosphorIconsLight.selectionSlash,
                            ),
                            tooltip: AppLocalizations.of(context).deselect,
                            onPressed: () =>
                                setState(() => _selectedFiles.clear()),
                          ),
                          IconButton(
                            icon: const PhosphorIcon(
                              PhosphorIconsLight.selectionInverse,
                            ),
                            tooltip: AppLocalizations.of(context)
                                .invertSelection,
                            onPressed: () {
                              final directory = _filesStream?.valueOrNull;
                              if (directory is! FileSystemDirectory<NoteFile>) {
                                return;
                              }
                              setState(() {
                                final all = _selectedFiles.toSet();
                                _selectedFiles.clear();
                                _selectedFiles.addAll(
                                  directory.assets
                                      .map((e) => e.path)
                                      .toSet()
                                      .difference(all),
                                );
                              });
                            },
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          IconButton(
                            icon: const PhosphorIcon(
                              PhosphorIconsLight.paperPlaneRight,
                            ),
                            tooltip: AppLocalizations.of(context).export,
                            onPressed: _exportSelectedFiles,
                          ),
                          IconButton(
                            icon: const PhosphorIcon(
                              PhosphorIconsLight.arrowsDownUp,
                            ),
                            tooltip: AppLocalizations.of(context).move,
                            onPressed: () =>
                                showDialog(
                                  context: context,
                                  builder: (context) =>
                                      FileSystemAssetMoveDialog(
                                        assets: _selectedFiles
                                            .map(
                                              (e) => AssetLocation(
                                                path: e,
                                                remote:
                                                    _remote?.identifier ?? '',
                                              ),
                                            )
                                            .toList(),
                                        fileSystem: _documentSystem,
                                      ),
                                ).then((value) {
                                  if (value == null) return;
                                  reloadFileSystem();
                                }),
                          ),
                          Builder(
                            builder: (context) => IconButton(
                              icon: const PhosphorIcon(
                                PhosphorIconsLight.trash,
                              ),
                              tooltip: AppLocalizations.of(context).delete,
                              onPressed: () => _deleteSelectedFiles(context),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  void _deleteSelectedFiles(BuildContext context) {
    final documentSystem = _documentSystem;
    deleteEntities(
      context: context,
      entities: _selectedFiles,
      documentSystem: documentSystem,
      isMobile: widget.isMobile,
      onDelete: (paths) {
        for (final path in paths) {
          _updateAsset(
            AssetLocation(
              path: path,
              remote: documentSystem.storage?.identifier ?? '',
            ),
            null,
          );
        }
      },
    );
  }

  Future<void> _exportSelectedFiles() async {
    final selected = _selectedFiles.toList()..sort();
    if (selected.isEmpty) return;

    try {
      final output = OutputMemoryStream();
      final encoder = ZipEncoder()..startEncode(output);
      final archivePaths = <String>{};
      for (final path in selected) {
        final entity = await _documentSystem.getAsset(path, listLevel: 0);
        if (entity == null) continue;
        await _addEntityToArchive(
          encoder,
          archivePaths,
          entity,
          entity.fileName,
        );
      }
      if (archivePaths.isEmpty) return;
      encoder.endEncode();
      if (!mounted) return;
      await exportZip(context, output.getBytes());
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).error)),
      );
    }
  }

  Future<void> _addEntityToArchive(
    ZipEncoder encoder,
    Set<String> archivePaths,
    FileSystemEntity<NoteFile> entity,
    String archivePath,
  ) async {
    final normalizedPath = archivePath.replaceAll('\\', '/');
    if (normalizedPath.isEmpty) return;
    if (entity is FileSystemFile<NoteFile>) {
      final file = entity.hasData
          ? entity
          : await _documentSystem.getAsset(entity.path, listLevel: 0);
      if (file is! FileSystemFile<NoteFile>) return;
      final data = file.data?.data;
      if (data == null || !archivePaths.add(normalizedPath)) return;
      encoder.add(ArchiveFile.bytes(normalizedPath, data));
      return;
    }

    if (entity is FileSystemDirectory<NoteFile>) {
      final directory = await _documentSystem.getAsset(
        entity.path,
        listLevel: noListLevel,
        readData: false,
      );
      if (directory is! FileSystemDirectory<NoteFile>) return;
      final directoryPath = normalizedPath.endsWith('/')
          ? normalizedPath
          : '$normalizedPath/';
      if (archivePaths.add(directoryPath)) {
        encoder.add(ArchiveFile.directory(directoryPath));
      }
      for (final child in directory.assets) {
        await _addEntityToArchive(
          encoder,
          archivePaths,
          child,
          '$directoryPath${child.fileName}',
        );
      }
    }
  }

  Future<void> _onFileTap(FileSystemEntity<NoteFile> entity) async {
    if (entity is! FileSystemFile<NoteFile>) {
      setState(() {
        _locationController.text = entity.pathWithoutLeadingSlash;
        _setFilesStream();
      });
      return;
    }
    final location = entity.location;
    if (widget.onTap != null) {
      widget.onTap!(entity);
      return;
    }
    await openFile(context, widget.collapsed, location);
    if (mounted && !widget.collapsed) {
      reloadFileSystem();
    }
  }

  int _sortAssets(
    FileSystemEntity<NoteFile> a,
    FileSystemEntity<NoteFile> b,
    Map<NoteFile, FileMetadata?> metadataCache,
  ) {
    try {
      final settings = _settingsCubit.state;
      // Test if starred
      final aStarred = settings.isStarred(a.location);
      final bStarred = settings.isStarred(b.location);
      if (aStarred && !bStarred) {
        return -1;
      }
      if (bStarred && !aStarred) {
        return 1;
      }
      if (a is FileSystemDirectory<NoteFile>) {
        return b is FileSystemDirectory<NoteFile>
            ? a.fileName.compareTo(b.fileName)
            : -1;
      }
      if (b is FileSystemDirectory<NoteFile>) {
        return 1;
      }
      final aFile = a as FileSystemFile<NoteFile>;
      final bFile = b as FileSystemFile<NoteFile>;
      FileMetadata? metadata(FileSystemFile<NoteFile> file) {
        final data = file.data;
        if (data == null) {
          return settings.showThumbnails ? _fileDates[file] : null;
        }
        return metadataCache.putIfAbsent(
          data,
          () => data.load()?.getMetadata(),
        );
      }

      switch (_sortBy) {
        case .name:
          final compared = aFile.fileName.compareTo(bFile.fileName);
          return _sortOrder == .ascending ? compared : -compared;
        case .created:
          final aCreatedAt = metadata(aFile)?.createdAt ?? aFile.creationTime;
          final bCreatedAt = metadata(bFile)?.createdAt ?? bFile.creationTime;
          if (aCreatedAt == null && bCreatedAt == null) {
            return aFile.fileName.compareTo(bFile.fileName);
          }
          if (aCreatedAt == null) {
            return 1;
          }
          if (bCreatedAt == null) {
            return -1;
          }
          final compared = bCreatedAt.compareTo(aCreatedAt);
          return _sortOrder == .ascending ? compared : -compared;
        case .modified:
          final aModifiedAt = metadata(aFile)?.updatedAt ?? aFile.lastModified;
          final bModifiedAt = metadata(bFile)?.updatedAt ?? bFile.lastModified;
          if (aModifiedAt == null && bModifiedAt == null) {
            return aFile.fileName.compareTo(bFile.fileName);
          }
          if (aModifiedAt == null) {
            return 1;
          }
          if (bModifiedAt == null) {
            return -1;
          }
          final compared = bModifiedAt.compareTo(aModifiedAt);
          return _sortOrder == .ascending ? compared : -compared;
      }
    } catch (e) {
      return 0;
    }
  }
}
