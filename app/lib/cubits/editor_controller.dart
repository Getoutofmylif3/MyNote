import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_session.dart';
import 'package:butterfly/cubits/editor_runtime.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/visualizer/tool.dart';
import 'package:flutter/widgets.dart';

import '../embed/embedding.dart';
import '../handlers/handler.dart';
import '../models/viewport.dart';

export 'editor_runtime.dart'
    show
        DocumentSaveCubit,
        DocumentSaveState,
        DocumentSaveStateProperties,
        EditorInputCubit,
        EditorInputState,
        EditorRuntimeContext,
        EditorViewCubit,
        EditorViewState,
        HideState,
        RendererCubit,
        RendererRuntimeState,
        RendererState,
        SaveState,
        TemporaryState,
        ToolCubit,
        ToolRuntimeState;

class EditorController(
  @override final SettingsCubit settingsCubit,
  final TransformCubit transformCubit,
  CameraViewport viewport, {
  Embedding? embedding,
  final EditorSessionCubit? editorSessionCubit,
  String? initialDirectory,
  bool absolute = false,
}) implements EditorRuntimeContext {
  final FocusNode focusNode = .new();
  @override
  final RendererCubit rendererCubit = .new(
    settingsCubit,
    RendererRuntimeState(cameraViewport: viewport),
  );
  final ToolCubit toolCubit = .new(
    ToolRuntimeState(
      index: editorSessionCubit?.state.selectedTool.toolIndex,
      handler: HandHandler(),
    ),
  );
  @override
  final EditorInputCubit inputCubit = .new(settingsCubit);
  final DocumentSaveCubit saveCubit = .new(
    settingsCubit,
    initialDirectory: initialDirectory,
    initial: DocumentSaveState(
      embedding: embedding,
      fullScreen: embedding?.fullScreen.initialLayout ?? false,
      saved: absolute ? .absoluteRead : .saved,
    ),
  );
  @override
  final EditorViewCubit viewCubit = .new(
    editorSessionCubit: editorSessionCubit,
    initial: EditorViewState(
      locks: editorSessionCubit?.state.locks ?? const PersistentLockState(),
      navigatorEnabled: editorSessionCubit?.state.navigator.enabled ?? false,
      navigatorPage: editorSessionCubit?.navigatorPage ?? .pages,
      areaNavigatorCreate:
          editorSessionCubit?.state.areaNavigator.create ?? true,
      areaNavigatorExact: editorSessionCubit?.state.areaNavigator.exact ?? true,
      areaNavigatorAsk: editorSessionCubit?.state.areaNavigator.ask ?? false,
    ),
  );

  this {
    rendererCubit.bindController(this);
    toolCubit.bindController(this);
    inputCubit.bindToolCubit(toolCubit);
    viewCubit.bindToolCubit(toolCubit);
  }

  WeakReference<DocumentBloc>? _documentBloc;
  var _closed = false;

  bool get isClosed => _closed;

  bool get hasFocusedTextField {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    return focusContext?.widget is EditableText ||
        focusContext?.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  /// Whether a focused widget or canvas handler owns text input.
  bool get isEditingText =>
      hasFocusedTextField ||
      (focusNode.hasFocus && toolCubit.getHandler().isEditingText);

  DocumentBloc? get activeDocumentBloc {
    final bloc = _documentBloc?.target;
    if (bloc == null || bloc.isClosed) return null;
    return bloc;
  }

  DocumentLoaded? get activeDocumentState {
    final state = activeDocumentBloc?.state;
    return state is DocumentLoaded ? state : null;
  }

  Future<void> reload(DocumentBloc bloc, [DocumentLoaded? blocState]) =>
      reloadRuntime(bloc, blocState);

  Future<void> init(DocumentBloc bloc) async {
    _documentBloc = WeakReference(bloc);
    final blocState = bloc.state;
    final index = blocState is DocumentLoadSuccess
        ? editorSessionCubit?.resolveToolIndex(blocState.info)
        : toolCubit.state.index;
    await toolCubit.changeTool(this, bloc, index: index ?? 0, allowBake: false);
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final bloc = activeDocumentBloc;
    if (bloc != null) {
      await toolCubit.disposeRuntime(bloc);
    }
    _documentBloc = null;
    await rendererCubit.disposeRuntime();
    await rendererCubit.close();
    await toolCubit.close();
    await inputCubit.close();
    await saveCubit.close();
    await viewCubit.close();
    focusNode.dispose();
  }

  /// If addedElements is null, the viewport gets unbaked
  Future<void> stateChanged(
    DocumentLoadSuccess current,
    DocumentBloc bloc, {
    DocumentLoadSuccess? oldState,
    List<Renderer<PadElement>> addedElements = const [],
    List<Renderer<PadElement>>? replacedElements,
    Map<Renderer<PadElement>, List<Renderer<PadElement>>>? rendererReplacements,
    List<Renderer<Background>>? backgrounds,
    bool reset = false,
    bool unbake = false,
    bool resetAllLayers = false,
    bool Function()? shouldRefresh,
    bool updateIndex = false,
    bool documentChanged = true,
  }) async {
    rendererCubit.cancelDelayedBake();
    for (var renderer in {
      ...?backgrounds,
      if (rendererReplacements != null)
        ...rendererReplacements.values.expand((renderers) => renderers)
      else
        ...?replacedElements,
      ...addedElements,
    }) {
      await renderer.setup(
        transformCubit,
        current.data,
        current.assetService,
        current.page,
      );
    }
    final blocState = bloc.state;
    if (blocState is! DocumentLoadSuccess) return;
    toolCubit.state.handler.onDocumentUpdated(blocState, oldState);
    toolCubit.state.temporaryHandler?.onDocumentUpdated(blocState, oldState);

    final addsCombinedHighlight = addedElements.any(
      (renderer) =>
          renderer is PenRenderer && renderer.element.combineId != null,
    );
    final keptCache =
        rendererReplacements != null &&
        await rendererCubit.replaceInViewport(
          this,
          blocState,
          rendererReplacements,
        );
    final replacements = rendererReplacements != null && !keptCache
        ? orderRenderersByPage(
            blocState.page,
            rendererCubit.renderers.expand(
              (renderer) => rendererReplacements[renderer] ?? [renderer],
            ),
          )
        : replacedElements;
    if (replacements != null) {
      await rendererCubit.replaceUnbaked(this, blocState, [
        ...replacements,
        ...addedElements,
      ], backgrounds: backgrounds);
    } else if (addsCombinedHighlight) {
      await rendererCubit.unbake(
        this,
        blocState,
        unbakedElements: [...rendererCubit.renderers, ...addedElements],
      );
    } else if (unbake) {
      await rendererCubit.unbake(this, blocState, backgrounds: backgrounds);
    } else if (backgrounds != null) {
      await rendererCubit.unbake(this, blocState, backgrounds: backgrounds);
    } else if (!reset && !keptCache) {
      // Reload replaces the viewport below; avoid loading outgoing renderers.
      await rendererCubit.addUnbaked(this, blocState, addedElements);
    }

    if (rendererReplacements != null) {
      rendererCubit.invalidateRenderers(rendererReplacements.keys);
      for (final renderer in rendererReplacements.keys) {
        renderer.dispose();
      }
    }
    if (documentChanged) {
      saveCubit.setSaveState(saved: SaveState.unsaved);
    }
    final refreshRequested = shouldRefresh?.call() == true;
    final embedded = saveCubit.state.embedding != null;
    if (reset) {
      await reload(bloc, current);
    } else {
      if (refreshRequested) {
        // Replacements that discard the cache already trigger a bake below.
        await toolCubit.refresh(
          this,
          current,
          allowBake: embedded ? keptCache : replacements == null,
        );
      }
      if (replacements != null) {
        await rendererCubit.bake(
          this,
          blocState,
          reset: true,
          resetAllLayers: resetAllLayers,
        );
      }
    }
    if (embedded) return;
    if (updateIndex) {
      await toolCubit.updateIndex(this, bloc);
    }
    if (documentChanged) _scheduleAutosave(bloc);
  }

  void markDocumentChanged(DocumentBloc bloc) {
    if (isClosed) return;
    saveCubit.setSaveState(saved: SaveState.unsaved);
    _scheduleAutosave(bloc);
  }

  void _scheduleAutosave(DocumentBloc bloc) {
    if (saveCubit.hasAutosave()) {
      saveCubit.save(
        bloc,
        isAutosave: true,
        editorSessionCubit: editorSessionCubit,
      );
    }
  }

  Future<void> reloadTool(
    DocumentBloc bloc, [
    DocumentLoaded? blocState,
  ]) async {
    final current = blocState ?? bloc.state;
    if (current is! DocumentLoaded) return;
    final tools = current.info.tools;
    final toolIndex = toolCubit.state.index ?? 0;
    final newTool = tools.elementAtOrNull(toolIndex);
    if (newTool?.isAction() ?? true) {
      await toolCubit.changeTool(this, bloc, index: 0, allowBake: false);
    } else if (newTool != toolCubit.state.handler.data) {
      await toolCubit.changeTool(
        this,
        bloc,
        index: toolIndex,
        allowBake: false,
      );
    }
  }

  Future<void> reloadRuntime(
    DocumentBloc bloc, [
    DocumentLoaded? blocState,
  ]) async {
    final current = blocState ?? bloc.state;
    if (current is! DocumentLoaded) return;
    await reloadTool(bloc, current);
    await rendererCubit.loadElements(this, current);
    toolCubit.state.handler.onRenderersReloaded(
      current.page,
      rendererCubit.renderers,
    );
    await toolCubit.refresh(this, current, allowBake: false);
    await rendererCubit.delayedBake(this, current);
  }
}
