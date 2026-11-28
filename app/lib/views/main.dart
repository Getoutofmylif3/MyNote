import 'dart:async';
import 'dart:ui';

import 'package:butterfly/actions/shortcuts.dart';
import 'package:butterfly/api/close.dart';
import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/cubits/editor_session.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/embed/embedding.dart';
import 'package:butterfly/embed/view_state.dart';
import 'package:butterfly/helpers/notebook.dart';
import 'package:butterfly/models/defaults.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/services/document_state.dart';
import 'package:butterfly/services/display_calibration.dart';
import 'package:butterfly/services/export.dart';
import 'package:butterfly/services/font.dart';
import 'package:butterfly/services/import.dart';
import 'package:butterfly/services/tool_preferences.dart';
import 'package:butterfly/theme.dart';
import 'package:butterfly/views/app_bar.dart';
import 'package:butterfly/views/navigator/view.dart';
import 'package:butterfly/views/toolbar/view.dart';
import 'package:butterfly/views/edit.dart';
import 'package:butterfly/views/error.dart';
import 'package:butterfly/views/property.dart';
import 'package:butterfly/widgets/document_page_preview.dart';
import 'package:butterfly/widgets/global_shortcuts.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:lw_sysapi/lw_sysapi.dart' show isBrowserPasteShortcut;
import 'package:material_leap/material_leap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../actions/color_palette.dart';
import '../models/viewport.dart';
import '../services/asset.dart';
import '../api/changes.dart';
import 'pen_only_toggle.dart';
import 'view.dart';
import 'zoom.dart';

class ProjectPage extends StatefulWidget {
  // Route exit callbacks run above the page, outside its widget context.
  static final Map<(GoRouter, LocalKey), FutureOr<bool> Function()>
  _exitChecks = {};

  static FutureOr<bool> onExit(BuildContext context, GoRouterState state) =>
      _exitChecks[(GoRouter.of(context), state.pageKey)]?.call() ?? true;

  final bool absolute;
  final bool isNewDocument;
  final AssetLocation? location;
  final String? initialDirectory;
  final Embedding? embedding;
  final String type;
  final Object? data;
  final String? uri;

  const ProjectPage({
    super.key,
    this.location,
    this.initialDirectory,
    this.embedding,
    this.type = '',
    this.data,
    this.uri,
    this.absolute = false,
    this.isNewDocument = false,
  });

  @override
  _ProjectPageState createState() => _ProjectPageState();
}

class _ProjectDocumentRuntime {
  final DocumentBloc bloc;
  final TransformCubit transformCubit;
  final EditorSessionCubit? editorSessionCubit;
  final EditorController editorController;
  final ImportService? importService;
  final ExportService? exportService;
  final Embedding? embedding;
  var _closed = false;

  _ProjectDocumentRuntime({
    required this.bloc,
    required this.transformCubit,
    this.editorSessionCubit,
    required this.editorController,
    this.importService,
    this.exportService,
    this.embedding,
  });

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    clearDocumentPagePreviewCache(bloc);
    try {
      await bloc.captureAutomaticThumbnail();
    } catch (error, stackTrace) {
      debugPrint('Could not update automatic thumbnail: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
    embedding?.handler?.unregister();
    if (!bloc.isClosed) {
      await bloc.close();
    }
    if (editorSessionCubit != null && !editorSessionCubit!.isClosed) {
      await editorSessionCubit!.close();
    }
  }
}

class _ProjectPageState extends State<ProjectPage> with WidgetsBindingObserver {
  _ProjectDocumentRuntime? _runtime;
  (GoRouter, LocalKey)? _exitKey;
  Future<bool>? _exitConfirmation;
  final SearchController _searchController = .new();
  late final CloseSubscription _closeSubscription;
  final GlobalKey<MainViewViewportState> _viewportKey = GlobalKey();
  int _loadGeneration = 0;
  int _calibrationGeneration = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    _closeSubscription = onPreventClose(context, _preventClose);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_exitKey == null) _registerExitCheck();
    _refreshDisplayCalibration();
  }

  void _registerExitCheck() {
    if (widget.embedding != null) return;
    final settings = ModalRoute.of(context)?.settings;
    final key = settings is Page ? settings.key : null;
    if (key == null) return;
    final exitKey = (GoRouter.of(context), key);
    _exitKey = exitKey;
    ProjectPage._exitChecks[exitKey] = _confirmExit;
  }

  void _refreshDisplayCalibration() => unawaited(_updateDisplayCalibration());

  Future<void> _updateDisplayCalibration() async {
    final runtime = _runtime;
    final generation = ++_calibrationGeneration;
    if (runtime == null ||
        !mounted ||
        !context.read<SettingsCubit>().state.hasFlag('calibratedZoom')) {
      return;
    }
    final profile = await readDisplayCalibrationProfile(context);
    if (mounted &&
        identical(runtime, _runtime) &&
        !runtime.transformCubit.isClosed &&
        generation == _calibrationGeneration) {
      runtime.editorController.viewCubit.setDisplayCalibration(profile);
    }
  }

  @override
  void didChangeMetrics() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refreshDisplayCalibration();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshDisplayCalibration();
  }

  @override
  void didUpdateWidget(ProjectPage oldWidget) {
    if (oldWidget.location != widget.location ||
        oldWidget.initialDirectory != widget.initialDirectory ||
        oldWidget.absolute != widget.absolute ||
        oldWidget.isNewDocument != widget.isNewDocument ||
        oldWidget.type != widget.type ||
        !identical(oldWidget.data, widget.data) ||
        oldWidget.uri != widget.uri) {
      unawaited(_reloadDocumentState());
    }
    super.didUpdateWidget(oldWidget);
  }

  Future<void> _reloadDocumentState() async {
    await _disposeDocumentState();
    if (mounted) {
      unawaited(_load());
    }
  }

  Future<void> _disposeDocumentState() async {
    _loadGeneration++;
    final runtime = _runtime;
    _runtime = null;
    await runtime?.close();
  }

  Future<void> _load() async {
    final loadGeneration = ++_loadGeneration;
    bool isCurrentLoad() => mounted && loadGeneration == _loadGeneration;
    final settingsCubit = context.read<SettingsCubit>();
    final windowCubit = context.read<WindowCubit>();
    final fileSystem = context.read<ButterflyFileSystem>();
    final absolute = widget.absolute || (widget.location?.absolute ?? false);
    var location = widget.location?.copyWith(absolute: absolute);
    var initialDirectory = widget.initialDirectory;
    final remote = settingsCubit.getRemote(location?.remote);
    final documentSystem = fileSystem.buildDocumentSystem(remote);
    final embedding = widget.embedding;

    if (embedding != null) {
      var language = embedding.language;
      if (language == 'system') {
        language = '';
      }
      if (language != 'user') {
        settingsCubit.changeLocaleTemporarily(language);
      }
    }
    final pendingRenderers = <Renderer>[];
    final pendingBackgrounds = <Renderer>[];
    AssetService? pendingAssetService;
    TransformCubit? pendingTransformCubit;
    var runtimeCommitted = false;

    Future<void> disposePendingRuntime() async {
      if (runtimeCommitted) {
        return;
      }
      final transformCubit = pendingTransformCubit;
      if (transformCubit != null && !transformCubit.isClosed) {
        await transformCubit.close();
      }
      pendingTransformCubit = null;
      final assetService = pendingAssetService;
      pendingAssetService = null;
      if (assetService != null) {
        await assetService.dispose();
      }
      for (final renderer in pendingRenderers) {
        renderer.dispose();
      }
      pendingRenderers.clear();
      for (final renderer in pendingBackgrounds) {
        renderer.dispose();
      }
      pendingBackgrounds.clear();
    }

    Future<void> cancelLoad() async {
      await disposePendingRuntime();
      if (mounted) context.go('/');
    }

    bool isEncryptedNote(Object? data) {
      try {
        return switch (data) {
          NoteFile file => file.isEncrypted(),
          Uint8List bytes => NoteFile(bytes).isEncrypted(),
          FileSystemFile<NoteFile> file => file.data?.isEncrypted() ?? false,
          _ => false,
        };
      } catch (_) {
        return false;
      }
    }

    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    try {
      if (!absolute && (location?.isRemote ?? false) && remote == null) {
        throw StateError(
          'Storage connection "${location!.remote}" is unavailable',
        );
      }
      final globalImportService = ImportService(
        context,
        storage: remote,
        useDefaultStorage: false,
      );
      final fileType = AssetFileTypeHelper.fromFileExtension(
        location?.fileExtension,
      )?.name;
      NoteData? document;
      final embedData =
          widget.embedding == null || widget.data is! EmbedDocumentData
          ? null
          : widget.data as EmbedDocumentData;
      var data = embedData?.data ?? widget.data;
      Uint8List? loadedDocumentBytes;
      var type = widget.type.isEmpty ? (fileType ?? widget.type) : widget.type;
      final name = absolute ? location!.fileNameWithoutExtension : '';
      NoteData? defaultDocument;
      final defaultTemplate = settingsCubit.state.defaultTemplate;
      if (embedding == null) {
        try {
          final template = await fileSystem
              .buildTemplateSystem()
              .getDefaultFile(defaultTemplate);
          if (template != null && mounted) {
            defaultDocument = template.createDocument(
              name: name,
              createdAt: DateTime.now(),
            );
          }
        } catch (_) {}
      }
      defaultDocument ??= DocumentDefaults.createDocument(name: name);
      bool failedToLoad = false;
      if (data != null) {
        final encrypted = isEncryptedNote(data);
        if (data is Uint8List) {
          loadedDocumentBytes = data;
        } else if (data is NoteFile) {
          loadedDocumentBytes = data.data;
        }
        document ??= await globalImportService
            .load(type: type, data: data, document: defaultDocument)
            .then((e) => e?.export());
        if (document == null) {
          if (encrypted) {
            await cancelLoad();
            return;
          }
          failedToLoad = true;
        }
      }
      if (location != null &&
          location.path.isNotEmpty &&
          document == null &&
          !failedToLoad) {
        if (!absolute) {
          final asset = await documentSystem.getAsset(location.path);
          if (!isCurrentLoad()) {
            await disposePendingRuntime();
            return;
          }
          if (asset is FileSystemFile<NoteFile>) {
            final encrypted = isEncryptedNote(asset);
            loadedDocumentBytes = asset.data?.data;
            final NoteData? noteData = await globalImportService
                .load(
                  document: defaultDocument,
                  type: widget.type.isEmpty
                      ? (fileType ?? widget.type)
                      : widget.type,
                  data: asset.data,
                )
                .then((e) => e?.export());
            if (noteData != null) {
              document = noteData;
            } else {
              if (encrypted) {
                await cancelLoad();
                return;
              }
              failedToLoad = true;
            }
          }
        } else {
          final data = await documentSystem.loadAbsolute(location.path);
          if (data != null) {
            final encrypted = isEncryptedNote(data);
            loadedDocumentBytes = data;
            document = await globalImportService
                .load(
                  document: defaultDocument,
                  type: widget.type.isEmpty
                      ? (fileType ?? widget.type)
                      : widget.type,
                  data: data,
                )
                .then((e) => e?.export());
            if (document == null) {
              if (encrypted) {
                await cancelLoad();
                return;
              }
              failedToLoad = true;
            }
          }
        }
      }
      if (document != null) {
        document = await checkFileChanges(context, document);
        if (!isCurrentLoad()) {
          await disposePendingRuntime();
          return;
        }
        if (document == null) {
          await cancelLoad();
          return;
        }
      }
      if (!isCurrentLoad()) {
        await disposePendingRuntime();
        return;
      }
      if (failedToLoad) {
        final transformCubit = TransformCubit(pixelRatio);
        final editorController = EditorController(
          settingsCubit,
          transformCubit,
          CameraViewport.unbaked(),
        );
        final bloc = DocumentBloc.error(
          fileSystem,
          editorController,
          windowCubit,
          AppLocalizations.of(context).errorWhileImportingContent,
        );
        setState(() {
          _runtime = _ProjectDocumentRuntime(
            bloc: bloc,
            transformCubit: transformCubit,
            editorController: editorController,
            importService: ImportService(context, bloc: bloc),
            exportService: ExportService(context, bloc),
            embedding: embedding,
          );
        });
        runtimeCommitted = true;
        return;
      }
      var documentOpened = document != null;
      if (!documentOpened && !absolute) {
        location = null;
      }
      if (!isCurrentLoad()) {
        await disposePendingRuntime();
        return;
      }
      if (document == null) {
        if (embedding != null) {
          document = defaultDocument;
        } else {
          NoteData? template;
          try {
            template = await fileSystem
                .buildTemplateSystem(remote)
                .getDefaultFile(defaultTemplate);
          } catch (_) {}
          template ??= await DocumentDefaults.createTemplate();
          document = template.createDocument(
            name: name,
            createdAt: DateTime.now(),
          );
          initialDirectory ??= template.getMetadata()?.directory;
        }
      }
      await GlobalToolPreferencesService.instance.ensureInitialized();
      if (embedding == null) {
        document = GlobalToolPreferencesService.instance.applyToDocument(
          document,
        );
      }
      await context.read<FontService>().loadFonts(document);
      if (!isCurrentLoad()) {
        await disposePendingRuntime();
        return;
      }
      location ??= embedding?.location;
      location ??= AssetLocation(
        path: embedding?.fileName ?? widget.location?.path ?? '',
        remote: remote?.identifier ?? '',
      );
      if (!absolute &&
          embedding == null &&
          !location.isEmpty &&
          (!documentOpened || !(location.fileType?.isNote() ?? false))) {
        initialDirectory = documentOpened ? location.parent : location.path;
        location = location.copyWith(path: '');
      }
      final persistDocumentState = embedding == null;
      final pathKey = persistDocumentState
          ? documentStatePathKeyOrNull(
              location,
              remoteStorage: remote is RemoteStorage,
            )
          : null;
      final contentHash = !persistDocumentState || loadedDocumentBytes == null
          ? null
          : documentStateContentHash(loadedDocumentBytes);
      final documentStateService = DocumentStateService(
        fileSystem.buildDocumentStateSystem(remote),
        settingsProvider: () => settingsCubit.state.documentStatePersistence,
      );
      final restoredSession = await documentStateService.load(
        contentHash: contentHash,
        pathKey: pathKey,
        allowContentHash: loadedDocumentBytes != null,
      );
      final fallbackPageName = document.getPages(true).firstOrNull;
      final restoredPageName = restoredSession?.pageName;
      final pageName =
          restoredPageName != null &&
              document.getPages(true).contains(restoredPageName)
          ? restoredPageName
          : fallbackPageName;
      final page =
          document.getPage(pageName ?? '') ?? DocumentDefaults.createPage();
      final initialSession = EditorSessionCubit.buildInitial(
        restored: restoredSession,
        document: document,
        page: page,
        fallbackPageName: pageName,
        fallbackLocks:
            settingsCubit.state.documentStatePersistence.defaultLocks,
        pathKey: pathKey,
        contentHash: contentHash,
        isCreating:
            ((widget.isNewDocument || !documentOpened) &&
            embedding == null &&
            !absolute),
      );
      final renderers = page.layers
          .expand(
            (layer) => layer.content.map(
              (element) => Renderer.fromInstance(element, layer.id),
            ),
          )
          .toList();
      final assetService = AssetService();
      final transformCubit = TransformCubit(pixelRatio);
      transformCubit.teleport(
        Offset(
          initialSession.camera.positionX,
          initialSession.camera.positionY,
        ),
        initialSession.camera.zoom,
        initialSession.camera.rotation,
      );
      final editorSessionCubit = EditorSessionCubit(
        service: documentStateService,
        transformCubit: transformCubit,
        initialState: initialSession,
        pathKey: pathKey,
        contentHash: contentHash,
      );
      pendingAssetService = assetService;
      pendingTransformCubit = transformCubit;
      pendingRenderers.addAll(renderers);
      await Future.wait(
        renderers.map(
          (e) async =>
              await e.setup(transformCubit, document!, assetService, page),
        ),
      );
      if (!isCurrentLoad()) {
        await disposePendingRuntime();
        return;
      }
      final backgrounds = page.backgrounds.map(Renderer.fromInstance).toList();
      pendingBackgrounds.addAll(backgrounds);
      await Future.wait(
        backgrounds.map(
          (e) async => e.setup(transformCubit, document!, assetService, page),
        ),
      );
      if (!isCurrentLoad()) {
        await disposePendingRuntime();
        return;
      }
      if (restoredSession == null) {
        transformCubit.teleportToWaypoint(page.getOriginWaypoint());
      }
      embedData?.viewState?.apply(transformCubit);
      final editorController = EditorController(
        settingsCubit,
        transformCubit,
        CameraViewport.unbaked(
          backgrounds: backgrounds,
          unbakedElements: renderers,
          visibleElements: renderers,
          visibleUnbakedElements: renderers,
        ),
        embedding: embedding,
        editorSessionCubit: editorSessionCubit,
        initialDirectory: initialDirectory,
        absolute: absolute && !(location.fileType?.isNote() ?? false),
      );
      final bloc = DocumentBloc(
        fileSystem,
        editorController,
        windowCubit,
        document,
        location,
        assetService,
        page,
        pageName,
        false,
        initialSession.layers.currentLayer.isEmpty
            ? null
            : initialSession.layers.currentLayer,
        initialSession.layers.currentCollection,
        initialSession.layers.invisibleLayers,
      );
      final isImportedDocument =
          documentOpened && !(location.fileType?.isNote() ?? false);
      if (!absolute && isImportedDocument) {
        editorController.saveCubit.setSaveState(saved: SaveState.unsaved);
      }
      setState(() {
        _runtime = _ProjectDocumentRuntime(
          bloc: bloc,
          transformCubit: transformCubit,
          editorSessionCubit: editorSessionCubit,
          editorController: editorController,
          importService: ImportService(context, bloc: bloc),
          exportService: ExportService(context, bloc),
          embedding: embedding,
        );
      });
      embedding?.handler?.register(context, bloc);
      runtimeCommitted = true;
      pendingAssetService = null;
      pendingTransformCubit = null;
      pendingRenderers.clear();
      pendingBackgrounds.clear();
    } catch (e, stackTrace) {
      if (kDebugMode) {
        print(e);
      }
      if (!isCurrentLoad()) {
        await disposePendingRuntime();
        return;
      }
      await disposePendingRuntime();
      final transformCubit = TransformCubit(pixelRatio);
      final editorController = EditorController(
        settingsCubit,
        transformCubit,
        CameraViewport.unbaked(),
      );
      final bloc = DocumentBloc.error(
        fileSystem,
        editorController,
        windowCubit,
        e.toString(),
        stackTrace,
      );
      setState(() {
        _runtime = _ProjectDocumentRuntime(
          bloc: bloc,
          transformCubit: transformCubit,
          editorSessionCubit: null,
          editorController: editorController,
          embedding: embedding,
        );
      });
      runtimeCommitted = true;
    }
    _refreshDisplayCalibration();
    WidgetsBinding.instance.scheduleFrameCallback((_) async {
      if (!isCurrentLoad()) return;
      _runtime?.bloc.load();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (isCurrentLoad()) {
          _runtime?.editorController.focusNode.requestFocus();
        }
      });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final exitKey = _exitKey;
    if (ProjectPage._exitChecks[exitKey] == _confirmExit) {
      ProjectPage._exitChecks.remove(exitKey);
    }
    _closeSubscription.dispose();
    unawaited(_disposeDocumentState());
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    context.select<SettingsCubit, bool>(
      (cubit) => cubit.state.hasFlag('calibratedZoom'),
    );
    final runtime = _runtime;
    if (runtime == null) {
      return const Material(child: Center(child: CircularProgressIndicator()));
    }
    final padding = MediaQuery.paddingOf(context);
    return MultiBlocProvider(
      providers: [
        BlocProvider.value(value: runtime.bloc),
        BlocProvider.value(value: runtime.transformCubit),
        if (runtime.editorSessionCubit != null)
          BlocProvider.value(value: runtime.editorSessionCubit!),
        BlocProvider.value(value: runtime.editorController.rendererCubit),
        BlocProvider.value(value: runtime.editorController.toolCubit),
        BlocProvider.value(value: runtime.editorController.inputCubit),
        BlocProvider.value(value: runtime.editorController.saveCubit),
        BlocProvider.value(value: runtime.editorController.viewCubit),
      ],
      child: BlocBuilder<DocumentBloc, DocumentState>(
        buildWhen: (previous, current) =>
            previous.runtimeType != current.runtimeType,
        builder: (context, state) {
          if (state is DocumentLoadFailure) {
            return ErrorPage(
              message: state.message,
              stackTrace: state.stackTrace,
            );
          }
          return MultiRepositoryProvider(
            providers: [
              RepositoryProvider.value(value: runtime.editorController),
              RepositoryProvider.value(value: runtime.importService!),
              RepositoryProvider.value(value: runtime.exportService!),
            ],
            child: GestureDetector(
              onTap: () {
                FocusScopeNode currentFocus = FocusScope.of(context);
                if (!currentFocus.hasPrimaryFocus &&
                    currentFocus.focusedChild != null) {
                  FocusManager.instance.primaryFocus?.unfocus();
                }
              },
              child: BlocSelector<WindowCubit, WindowState, bool>(
                selector: (state) => state.fullScreen,
                builder: (context, fullScreen) =>
                    BlocSelector<EditorInputCubit, EditorInputState, HideState>(
                      selector: (state) => state.hideUi,
                      builder: (context, hideUi) =>
                          BlocSelector<
                            DocumentSaveCubit,
                            DocumentSaveState,
                            ({bool editable, bool fullScreen, bool inView})
                          >(
                            selector: (state) => (
                              editable: state.embedding?.editable != false,
                              fullScreen: state.fullScreen,
                              inView: state.embedding?.isInternal ?? false,
                            ),
                            builder: (context, saveState) =>
                                BlocSelector<
                                  SettingsCubit,
                                  ButterflySettings,
                                  ({
                                    bool isInline,
                                    ToolbarSize toolbarSize,
                                    bool floatingEditor,
                                  })
                                >(
                                  selector: (state) => (
                                    isInline: state.isInline,
                                    toolbarSize: state.toolbarSize,
                                    floatingEditor: state.hasFlag(
                                      'floatingEditor',
                                    ),
                                  ),
                                  builder: (context, settings) {
                                    final actions = _buildActions(context);
                                    final floatingEditor =
                                        settings.floatingEditor &&
                                        MediaQuery.sizeOf(context).width >=
                                            LeapBreakpoints.expanded;
                                    final body = _MainBody(
                                      viewportKey: _viewportKey,
                                      searchController: _searchController,
                                    );

                                    return ListenableBuilder(
                                      listenable: keybinder,
                                      builder: (context, child) {
                                        return Actions(
                                          actions: actions,
                                          child: GlobalShortcuts(
                                            shortcuts: _buildShortcuts(
                                              runtime.editorController,
                                            ),
                                            child: child!,
                                          ),
                                        );
                                      },
                                      child: ClipRect(
                                        child: Focus(
                                          focusNode: runtime
                                              .editorController
                                              .focusNode,
                                          autofocus: true,
                                          skipTraversal: true,
                                          onFocusChange: (_) => false,
                                          child: Scaffold(
                                            extendBodyBehindAppBar:
                                                floatingEditor,
                                            appBar:
                                                fullScreen ||
                                                    saveState.fullScreen ||
                                                    hideUi != .visible
                                                ? null
                                                : PadAppBar(
                                                    viewportKey: _viewportKey,
                                                    size: settings.toolbarSize,
                                                    searchController:
                                                        _searchController,
                                                    padding: padding,
                                                    direction:
                                                        Directionality.of(
                                                          context,
                                                        ),
                                                    inView: saveState.inView,
                                                    showTools:
                                                        settings.isInline &&
                                                        saveState.editable,
                                                    floating: floatingEditor,
                                                  ),
                                            body: floatingEditor
                                                ? MenuTheme(
                                                    data:
                                                        kFloatingEditorMenuTheme,
                                                    child: PopupMenuTheme(
                                                      data:
                                                          PopupMenuTheme.of(
                                                            context,
                                                          ).copyWith(
                                                            shape:
                                                                kFloatingEditorMenuTheme
                                                                    .style!
                                                                    .shape!
                                                                    .resolve(
                                                                      {},
                                                                    ),
                                                          ),
                                                      child: body,
                                                    ),
                                                  )
                                                : body,
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                          ),
                    ),
              ),
            ),
          );
        },
      ),
    );
  }

  FutureOr<bool> _confirmExit() {
    if (_runtime == null) return true;
    final request = _preventClose();
    if (request == null) return true;
    return _exitConfirmation ??= confirmClose(
      context,
      request,
      onSaveFailed: (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error?.toString() ?? request.message)),
        );
      },
    ).whenComplete(() => _exitConfirmation = null);
  }

  CloseRequest? _preventClose() {
    final saveState = _runtime?.editorController.saveCubit.state;
    final sessionDirty = _runtime?.editorSessionCubit?.isDirty ?? false;
    return saveState?.saved == .saved && !sessionDirty
        ? null
        : CloseRequest(
            message: AppLocalizations.of(context).thereAreUnsavedChanges,
            onSave: _saveBeforeClose,
          );
  }

  Future<bool> _saveBeforeClose() async {
    final runtime = _runtime;
    final bloc = runtime?.bloc;
    if (bloc == null || bloc.isClosed) return false;
    if (bloc.editorController.saveCubit.state.saved != .saved) {
      await bloc.save(force: true);
    } else {
      await runtime?.editorSessionCubit?.saveNow();
    }
    return bloc.editorController.saveCubit.state.saved == .saved &&
        !(runtime?.editorSessionCubit?.isDirty ?? false);
  }

  Map<Type, Action<Intent>> _buildActions(BuildContext context) {
    return <Type, Action<Intent>>{
      UndoIntent: UndoAction(context),
      RedoIntent: RedoAction(context),
      if (widget.embedding == null) NewIntent: NewAction(context),
      ImageExportIntent: ImageExportAction(context),
      PdfExportIntent: PdfExportAction(context),
      SettingsIntent: SettingsAction(context),
      ColorPaletteIntent: ColorPaletteAction(context),
      BackgroundIntent: BackgroundAction(context),
      ChangePathIntent: ChangePathAction(context),
      SaveIntent: SaveAction(context),
      ChangeToolIntent: ChangeToolAction(context),
      PacksIntent: PacksAction(context),
      FullScreenIntent: FullScreenAction(context),
      HideUIIntent: HideUIAction(context),
      NextPageIntent: NextPageAction(context),
      PreviousPageIntent: PreviousPageAction(context),
      PasteIntent: PasteAction(context),
      SelectAllIntent: SelectAllAction(context),
      ZoomIntent: ZoomAction(context),
      RotateIntent: RotateAction(context),
      RotateDragIntent: CallbackAction<RotateDragIntent>(onInvoke: (_) => null),
      ContextMenuIntent: ContextMenuAction(
        () => _viewportKey.currentState?.openContextMenu(),
      ),
      SearchIntent: CallbackAction<SearchIntent>(
        onInvoke: (_) {
          if (_searchController.isOpen) {
            _searchController.closeView(null);
            return null;
          }
          _searchController.openView();
          return null;
        },
      ),
    };
  }

  Map<ShortcutActivator, Intent> _buildShortcuts(EditorController controller) {
    var shortcuts = keybinder.getShortcuts();
    if (widget.embedding != null) {
      shortcuts = Map.from(shortcuts)
        ..removeWhere((key, intent) {
          return intent is NewIntent ||
              intent is ImageExportIntent ||
              intent is PdfExportIntent ||
              intent is SettingsIntent ||
              intent is ChangePathIntent ||
              intent is SaveIntent ||
              intent is PacksIntent ||
              intent is ZoomIntent ||
              intent is RotateIntent ||
              intent is ChangeToolIntent;
        });
    }
    return {
      for (final entry in shortcuts.entries)
        if (entry.value is! PasteIntent || !isBrowserPasteShortcut(entry.key))
          _EditorShortcutActivator(
            entry.key,
            entry.value is UndoIntent || entry.value is RedoIntent
                ? () => controller.hasFocusedTextField
                : () => controller.isEditingText,
          ): entry.value,
    };
  }
}

/// Checks text input when a key arrives, without requiring a focus change or
/// a rebuild of the project's shortcuts.
class _EditorShortcutActivator extends ShortcutActivator {
  const _EditorShortcutActivator(this.activator, this.isBlocked);

  final ShortcutActivator activator;
  final bool Function() isBlocked;

  @override
  Iterable<LogicalKeyboardKey>? get triggers => activator.triggers;

  @override
  bool accepts(KeyEvent event, HardwareKeyboard state) =>
      activator.accepts(event, state) && !isBlocked();

  @override
  String debugDescribeKeys() => activator.debugDescribeKeys();
}

class _MainBody extends StatelessWidget {
  const _MainBody({
    required this.viewportKey,
    required this.searchController,
  });

  final GlobalKey<MainViewViewportState> viewportKey;
  final SearchController searchController;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<DocumentBloc, DocumentState>(
      buildWhen: (previous, current) =>
          (previous is DocumentLoadSuccess &&
              current is! DocumentLoadSuccess) ||
          (previous is! DocumentLoadSuccess && current is DocumentLoadSuccess),
      builder: (context, state) => BlocBuilder<ToolCubit, ToolRuntimeState>(
        buildWhen: (previous, current) =>
            previous.pinned != current.pinned ||
            previous.selection != current.selection,
        builder: (context, toolState) =>
            BlocBuilder<EditorInputCubit, EditorInputState>(
              buildWhen: (previous, current) =>
                  previous.hideUi != current.hideUi,
              builder: (context, inputState) =>
                  BlocBuilder<DocumentSaveCubit, DocumentSaveState>(
                    buildWhen: (previous, current) =>
                        previous.embedding != current.embedding ||
                        previous.fullScreen != current.fullScreen,
                    builder: (context, saveState) =>
                        BlocBuilder<WindowCubit, WindowState>(
                          builder: (context, windowState) =>
                              BlocBuilder<SettingsCubit, ButterflySettings>(
                                buildWhen: (previous, current) =>
                                    previous.toolbarPosition !=
                                        current.toolbarPosition ||
                                    previous.toolbarSize !=
                                        current.toolbarSize ||
                                    previous.toolbarRows !=
                                        current.toolbarRows ||
                                    previous.navigationRail !=
                                        current.navigationRail ||
                                    previous.navigatorPosition !=
                                        current.navigatorPosition ||
                                    previous.optionsPanelPosition !=
                                        current.optionsPanelPosition ||
                                    previous.zoomPosition !=
                                        current.zoomPosition ||
                                    previous.cameraControlsVisibility !=
                                        current.cameraControlsVisibility ||
                                    previous.zoomPanelControls !=
                                        current.zoomPanelControls ||
                                    previous.propertyPosition !=
                                        current.propertyPosition ||
                                    previous.notebookMode !=
                                        current.notebookMode ||
                                    previous.hasFlag('floatingEditor') !=
                                        current.hasFlag('floatingEditor'),
                                builder: (context, settings) {
                                  return LayoutBuilder(
                                    builder: (context, constraints) =>
                                        _buildLayout(
                                          context,
                                          constraints,
                                          state,
                                          toolState,
                                          inputState,
                                          saveState,
                                          windowState,
                                          settings,
                                        ),
                                  );
                                },
                              ),
                        ),
                  ),
            ),
      ),
    );
  }

  Widget _buildLayout(
    BuildContext context,
    BoxConstraints constraints,
    DocumentState state,
    ToolRuntimeState toolState,
    EditorInputState inputState,
    DocumentSaveState saveState,
    WindowState windowState,
    ButterflySettings settings,
  ) {
    // Use PlatformDispatcher as a workaround for MediaQuery.viewInsets not updating fast enough. See: https://stackoverflow.com/a/64473806
    final Iterable<FlutterView> windowViews = PlatformDispatcher.instance.views;
    final double bottomInset = windowViews.isEmpty
        ? 0
        : windowViews.first.viewInsets.bottom /
              windowViews.first.devicePixelRatio;
    final bool isMobile = constraints.maxWidth < MyNoteDesign.compactBreakpoint;
    final bool isLarge =
        constraints.maxWidth >= MyNoteDesign.compactBreakpoint &&
        (constraints.maxHeight + bottomInset) >= 400;
    final bool isOverlayNavigator =
        constraints.maxWidth >= MyNoteDesign.compactBreakpoint &&
        constraints.maxWidth < MyNoteDesign.expandedBreakpoint;

    final floatingEditor =
        settings.hasFlag('floatingEditor') &&
        MediaQuery.sizeOf(context).width >= LeapBreakpoints.expanded;
    final toolbar = EditToolbar(
      isMobile: isMobile,
      centered: true,
      direction: settings.toolbarPosition.axis,
      edgeAttached: floatingEditor,
      searchController: searchController,
      viewportKey: viewportKey,
    );
    final spacedToolbar = toolbar;
    final fullScreen = windowState.fullScreen || saveState.fullScreen;
    final navigatorEnabled = context.select<EditorViewCubit, bool>(
      (cubit) => cubit.state.navigatorEnabled,
    );
    final showNavigator =
        isLarge &&
        navigatorEnabled &&
        state is DocumentLoadSuccess &&
        inputState.hideUi == .visible;

    final isTopToolbar =
        (settings.toolbarPosition == .top ||
            settings.toolbarPosition == .inline) &&
        inputState.hideUi == .visible;

    return Stack(
      children: [
        MainViewViewport(
          key: viewportKey,
          reserveBottomSystemGestures: windowState.fullScreen,
        ),
        _buildSelectionListener(context, toolState),
        SafeArea(
          top: false,
          child: Column(
            children: [
              if (isTopToolbar) spacedToolbar,
              Expanded(
                child: Stack(
                  children: [
                    Row(
                      textDirection: .ltr,
                      children: [
                        if (showNavigator &&
                            !isOverlayNavigator &&
                            settings.navigatorPosition == .left)
                          NavigatorView(floating: floatingEditor),
                        if (settings.toolbarPosition == .left &&
                            !isMobile &&
                            inputState.hideUi == .visible)
                          spacedToolbar,
                        _buildCenterColumn(
                          context,
                          settings,
                          fullScreen,
                          inputState,
                          isMobile,
                          spacedToolbar,
                        ),
                        if (settings.toolbarPosition == .right &&
                            !isMobile &&
                            inputState.hideUi == .visible)
                          spacedToolbar,
                        if (showNavigator &&
                            !isOverlayNavigator &&
                            settings.navigatorPosition == .right)
                          NavigatorView(floating: floatingEditor),
                      ],
                    ),
                    if (showNavigator && isOverlayNavigator)
                      Align(
                        alignment: settings.navigatorPosition == .left
                            ? Alignment.centerLeft
                            : Alignment.centerRight,
                        child: NavigatorView(floating: true),
                      ),
                  ],
                ),
              ),
              if (settings.toolbarPosition == .bottom &&
                  inputState.hideUi == .visible)
                spacedToolbar,
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSelectionListener(
    BuildContext context,
    ToolRuntimeState toolState,
  ) {
    return Listener(
      behavior: toolState.pinned || toolState.selection == null
          ? HitTestBehavior.translucent
          : .opaque,
      onPointerUp: (details) {
        if (toolState.pinned) return;
        context.read<ToolCubit>().resetSelection();
      },
    );
  }

  Widget _buildCenterColumn(
    BuildContext context,
    ButterflySettings settings,
    bool fullScreen,
    EditorInputState inputState,
    bool isMobile,
    Widget toolbar,
  ) {
    final optPos = settings.optionsPanelPosition;
    final edgeAttached =
        settings.hasFlag('floatingEditor') &&
        MediaQuery.sizeOf(context).width >= LeapBreakpoints.expanded;

    return Expanded(
      child: Column(
        crossAxisAlignment: .center,
        children: [
          if (optPos == .top && inputState.hideUi == .visible)
            Padding(
              padding: const EdgeInsets.only(
                top: MyNoteDesign.floatingPillTopGap,
                left: 12,
                right: 12,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _FloatingUndoRedoPill(),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ToolbarView(edgeAttached: edgeAttached),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: Stack(
              children: [
                if (optPos != .top && inputState.hideUi == .visible)
                  const Positioned(
                    top: MyNoteDesign.floatingPillTopGap,
                    left: 12,
                    child: _FloatingUndoRedoPill(),
                  ),
                _buildZoomAndTools(
                  context,
                  settings,
                  isMobile,
                  inputState,
                ),
                _NotebookPageOverlay(
                  notebookMode: settings.notebookMode,
                  showControls: inputState.hideUi == .visible,
                ),
                const Positioned(
                  left: 16,
                  bottom: 16,
                  child: PenOnlyToggle(),
                ),
                Align(
                  alignment: switch (settings.propertyPosition) {
                    .topRight => Alignment.topRight,
                    .topLeft => Alignment.topLeft,
                    .bottomRight => Alignment.bottomRight,
                    .bottomLeft => Alignment.bottomLeft,
                  },
                  child: PropertyView(
                    position: settings.propertyPosition,
                    edgeAttached: edgeAttached,
                  ),
                ),
              ],
            ),
          ),
          if (optPos == .bottom && inputState.hideUi == .visible)
            Padding(
              padding: const EdgeInsets.only(
                bottom: MyNoteDesign.floatingPillTopGap,
                left: 12,
                right: 12,
              ),
              child: ToolbarView(edgeAttached: edgeAttached),
            ),
        ],
      ),
    );
  }

  Widget _buildZoomAndTools(
    BuildContext context,
    ButterflySettings settings,
    bool isMobile,
    EditorInputState inputState,
  ) {
    final edgeAttached =
        settings.hasFlag('floatingEditor') &&
        MediaQuery.sizeOf(context).width >= LeapBreakpoints.expanded;
    return Padding(
      padding: edgeAttached ? EdgeInsets.zero : const EdgeInsets.all(8.0),
      child: Align(
        alignment: switch (settings.zoomPosition) {
          .topRight => Alignment.topRight,
          .topLeft => Alignment.topLeft,
          .bottomRight => Alignment.bottomRight,
          .bottomLeft => Alignment.bottomLeft,
        },
        child: SizedBox(
          width: settings.zoomPanelControls.panelWidth(),
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: switch (settings.zoomPosition) {
              .topRight || .bottomRight => CrossAxisAlignment.end,
              .topLeft || .bottomLeft => CrossAxisAlignment.start,
            },
            children: [
              if (settings.cameraControlsVisibility !=
                  CameraControlsVisibility.hidden)
                ZoomView(isMobile: isMobile, edgeAttached: edgeAttached),
              if (inputState.hideUi == .touch)
                FloatingActionButton.small(
                  tooltip: AppLocalizations.of(context).exit,
                  child: const Icon(PhosphorIconsLight.door),
                  onPressed: () {
                    context.read<EditorInputCubit>().exitHideUI();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Keeps [EditorViewCubit.activeNotebookArea] in sync with the active page,
/// auto-fits the camera when opening/switching pages in Notebook Mode, and
/// displays subtle Previous / Next Page edge controls when multiple pages exist.
class _NotebookPageOverlay extends StatefulWidget {
  final bool notebookMode;
  final bool showControls;

  const _NotebookPageOverlay({
    required this.notebookMode,
    required this.showControls,
  });

  @override
  State<_NotebookPageOverlay> createState() => _NotebookPageOverlayState();
}

class _NotebookPageOverlayState extends State<_NotebookPageOverlay> {
  String? _lastFittedPageKey;

  void _syncAndMaybeFit(DocumentLoadSuccess state) {
    final controller = context.read<EditorController>();
    final area = findNotebookPageArea(state.page);
    controller.viewCubit.setNotebookArea(area);

    if (!widget.notebookMode || area == null) {
      _lastFittedPageKey = null;
      return;
    }

    final pageKey = '${state.pageName}:${area.width}x${area.height}';
    if (_lastFittedPageKey == pageKey) return;
    _lastFittedPageKey = pageKey;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final currentBlocState = context.read<DocumentBloc>().state;
      if (currentBlocState is! DocumentLoadSuccess) return;
      final currentArea = findNotebookPageArea(currentBlocState.page);
      if (currentArea == null) return;
      controller.transformCubit.fitToNotebookArea(
        area: currentArea,
        runtime: controller,
      );
      controller.rendererCubit.bake(controller, currentBlocState);
    });
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<DocumentBloc, DocumentState>(
      buildWhen: (previous, current) =>
          previous.runtimeType != current.runtimeType ||
          previous.pageName != current.pageName ||
          previous.page?.areas != current.page?.areas ||
          (previous is DocumentLoadSuccess &&
              current is DocumentLoadSuccess &&
              previous.data.getPages().length !=
                  current.data.getPages().length),
      builder: (context, state) {
        if (state is! DocumentLoadSuccess) return const SizedBox.shrink();
        _syncAndMaybeFit(state);

        if (!widget.notebookMode || !widget.showControls) {
          return const SizedBox.shrink();
        }

        final pages = state.data.getPagesWithNames();
        final currentIndex = pages.indexWhere((p) => p.$2 == state.pageName);
        if (pages.length <= 1 || currentIndex < 0) {
          return const SizedBox.shrink();
        }

        final hasPrev = currentIndex > 0;
        final hasNext = currentIndex < pages.length - 1;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final pillBg =
            (isDark ? MyNoteDesign.surfaceDark : MyNoteDesign.surfaceLight)
                .withValues(alpha: 0.92);
        final iconColor = isDark
            ? MyNoteDesign.onBlue
            : MyNoteDesign.textPrimary;

        Widget navButton({
          required bool enabled,
          required String tooltip,
          required PhosphorIconData icon,
          required VoidCallback onPressed,
        }) => Material(
          color: pillBg,
          shape: const CircleBorder(),
          elevation: 2,
          clipBehavior: Clip.antiAlias,
          child: IconButton(
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            tooltip: tooltip,
            icon: PhosphorIcon(icon, size: 20, color: iconColor),
            onPressed: enabled ? onPressed : null,
          ),
        );

        return Stack(
          children: [
            if (hasPrev)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: navButton(
                    enabled: true,
                    tooltip: 'Trang trước',
                    icon: PhosphorIconsLight.caretLeft,
                    onPressed: () => context.read<DocumentBloc>().add(
                      PageChanged(pages[currentIndex - 1].$2),
                    ),
                  ),
                ),
              ),
            if (hasNext)
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: navButton(
                    enabled: true,
                    tooltip: 'Trang sau',
                    icon: PhosphorIconsLight.caretRight,
                    onPressed: () => context.read<DocumentBloc>().add(
                      PageChanged(pages[currentIndex + 1].$2),
                    ),
                  ),
                ),
              ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: pillBg,
                      borderRadius: const BorderRadius.all(
                        Radius.circular(MyNoteDesign.pillRadius),
                      ),
                      boxShadow: MyNoteDesign.floatingPillShadow,
                    ),
                    child: Text(
                      '${currentIndex + 1} / ${pages.length}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: iconColor,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Standalone floating Undo/Redo pill (52dp, 999dp radius, 40% opacity when disabled — Mục 4.3).
class _FloatingUndoRedoPill extends StatelessWidget {
  const _FloatingUndoRedoPill();

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: BlocBuilder<DocumentBloc, DocumentState>(
        buildWhen: (previous, current) =>
            previous.runtimeType != current.runtimeType ||
            previous.page != current.page ||
            previous.data != current.data,
        builder: (context, state) {
        if (state is! DocumentLoadSuccess) return const SizedBox.shrink();
        final bloc = context.read<DocumentBloc>();
        final canUndo = bloc.canUndo;
        final canRedo = bloc.canRedo;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final bgColor = isDark
            ? MyNoteDesign.surfaceDark
            : MyNoteDesign.surfaceLight;
        final iconColor = isDark
            ? MyNoteDesign.onBlue
            : MyNoteDesign.textPrimary;

        Widget pillBtn({
          required String tooltip,
          required PhosphorIconData icon,
          required bool enabled,
          required VoidCallback onPressed,
        }) => Opacity(
          opacity: enabled ? 1.0 : 0.4,
          child: IconButton(
            constraints: const BoxConstraints(
              minWidth: MyNoteDesign.minTouchTarget,
              minHeight: MyNoteDesign.minTouchTarget,
            ),
            tooltip: tooltip,
            icon: PhosphorIcon(icon, size: 22, color: iconColor),
            onPressed: enabled ? onPressed : null,
          ),
        );

        return Container(
          height: MyNoteDesign.floatingPillHeight,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: const BorderRadius.all(
              Radius.circular(MyNoteDesign.pillRadius),
            ),
            boxShadow: MyNoteDesign.floatingPillShadow,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              pillBtn(
                tooltip: AppLocalizations.of(context).undo,
                icon: PhosphorIconsLight.arrowUUpLeft,
                enabled: canUndo,
                onPressed: () =>
                    Actions.maybeInvoke<UndoIntent>(context, UndoIntent()),
              ),
              pillBtn(
                tooltip: AppLocalizations.of(context).redo,
                icon: PhosphorIconsLight.arrowUUpRight,
                enabled: canRedo,
                onPressed: () =>
                    Actions.maybeInvoke<RedoIntent>(context, RedoIntent()),
              ),
            ],
          ),
        );
      },
      ),
    );
  }
}
