import 'package:butterfly/actions/full_screen.dart';
import 'package:butterfly/actions/background.dart';
import 'package:butterfly/actions/change_path.dart';
import 'package:butterfly/actions/settings.dart';
import 'package:butterfly/api/open.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/cubits/transform.dart';
import 'package:butterfly/helpers/notebook.dart';
import 'package:butterfly/helpers/open_tabs.dart';
import 'package:butterfly/services/import.dart';
import 'package:butterfly/theme.dart';
import 'package:butterfly/visualizer/asset.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:material_leap/material_leap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:synchronized/synchronized.dart';

import '../actions/image_export.dart';
import '../actions/new.dart';
import '../actions/packs.dart';
import '../actions/pdf_export.dart';
import '../actions/save.dart';
import '../bloc/document_bloc.dart';
import '../cubits/settings.dart';
import '../embed/action.dart';
import '../embed/embedding.dart';
import 'navigator/view.dart';

import 'package:lw_file_system/lw_file_system.dart';

const kFloatingEditorMenuTheme = MenuThemeData(
  style: MenuStyle(
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.all(
          Radius.circular(MyNoteDesign.popoverRadius),
        ),
      ),
    ),
  ),
);

/// Row 1 of the GoodNotes-inspired 2-row editor header (48dp, #24497F / #1F3A63).
/// Left: Home button. Center-Left: Document title + dropdown arrow. Right: Close button.
class PadAppBar extends StatelessWidget implements PreferredSizeWidget {
  final GlobalKey viewportKey;
  final ToolbarSize size;
  final bool showTools;
  final SearchController searchController;
  final EdgeInsets? padding;
  final bool inView;
  final TextDirection direction;
  final bool floating;

  const PadAppBar({
    super.key,
    required this.viewportKey,
    required this.size,
    required this.searchController,
    required this.direction,
    this.showTools = true,
    this.inView = false,
    this.padding,
    this.floating = false,
  });

  @override
  Size get preferredSize => const Size.fromHeight(MyNoteDesign.row1Height);

  Future<void> _goHome(BuildContext context) async {
    final router = GoRouter.of(context);
    final bloc = context.read<DocumentBloc>();
    await bloc.save();
    if (!context.mounted) return;
    if (router.canPop()) {
      router.pop();
    } else {
      router.go('/');
    }
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final bgColor = MyNoteDesign.topBarRow1Color(brightness);
    final nativeTitleBar = context.select<SettingsCubit, bool>(
      (cubit) => cubit.state.nativeTitleBar,
    );
    final saveState = context.select<
      DocumentSaveCubit,
      ({Embedding? embedding, SaveState saved, bool isSaveDelayed})
    >(
      (cubit) => (
        embedding: cubit.state.embedding,
        saved: cubit.state.saved,
        isSaveDelayed: cubit.state.isSaveDelayed,
      ),
    );

    return RepaintBoundary(
      child: Material(
        color: bgColor,
        child: SafeArea(
          bottom: false,
          child: SizedBox(
            height: MyNoteDesign.row1Height,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (saveState.embedding == null)
                    Container(
                      height: MyNoteDesign.row1Height,
                      color: brightness == Brightness.dark
                          ? MyNoteDesign.primaryBlueDarkMode
                          : MyNoteDesign.homeButtonBg,
                      child: IconButton(
                        constraints: const BoxConstraints(
                          minWidth: MyNoteDesign.minTouchTarget,
                          minHeight: MyNoteDesign.row1Height,
                        ),
                        icon: const PhosphorIcon(
                          PhosphorIconsLight.house,
                          color: MyNoteDesign.onBlue,
                          size: 22,
                        ),
                        tooltip: AppLocalizations.of(context).home,
                        onPressed: () => _goHome(context),
                      ),
                    ),
                  Expanded(
                    child: Stack(
                      alignment: Alignment.bottomLeft,
                      children: [
                        const Positioned.fill(
                          child: WindowFreeSpace<
                            SettingsCubit,
                            ButterflySettings
                          >(),
                        ),
                        _GoodNotesTabsStrip(
                          viewportKey: viewportKey,
                          padding: padding,
                          onGoHome: () => _goHome(context),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  const _NotebookModeTogglePill(),
                  const SizedBox(width: 8),
                  if (isWindow && !inView && !nativeTitleBar)
                    const WindowButtons<SettingsCubit, ButterflySettings>(
                      height: MyNoteDesign.row1Height,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// GoodNotes Row 1 Multi-Document Tabs Bar (`02-document-view-tabs-toolbar.png`,
/// `03-tabs-bar-closeup.png`): Active tab seamlessly joins Row 2 (#2E5A9E),
/// inactive tabs sit on Row 1 (#24497F) for 1-tap switching.
class _GoodNotesTabsStrip extends StatelessWidget {
  final GlobalKey viewportKey;
  final EdgeInsets? padding;
  final Future<void> Function() onGoHome;

  const _GoodNotesTabsStrip({
    required this.viewportKey,
    this.padding,
    required this.onGoHome,
  });

  Future<void> _switchToTab(BuildContext context, OpenDocumentTab tab) async {
    final bloc = context.read<DocumentBloc>();
    await bloc.save();
    if (!context.mounted) return;
    openFile(context, true, tab.location);
  }

  Future<void> _closeTab(
    BuildContext context,
    OpenDocumentTab tab, {
    required bool isActive,
  }) async {
    final nextTab = OpenTabsController.instance.closeTab(tab.location);
    if (!isActive) return;
    if (nextTab == null) {
      await onGoHome();
      return;
    }
    await _switchToTab(context, nextTab);
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final activeTabBg = MyNoteDesign.topBarRow2Color(brightness);
    final saveLocation = context.select<DocumentSaveCubit, AssetLocation>(
      (cubit) => cubit.state.location,
    );
    final docTitle = context.select<DocumentBloc, String>((bloc) {
      final state = bloc.state;
      if (state is DocumentLoadSuccess) {
        return state.metadata.name;
      }
      return '';
    });

    if (saveLocation.path.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        OpenTabsController.instance.registerOrUpdate(saveLocation, docTitle);
      });
    }

    return ValueListenableBuilder<List<OpenDocumentTab>>(
      valueListenable: OpenTabsController.instance,
      builder: (context, tabs, _) {
        final activeTabWidget = Container(
          height: MyNoteDesign.row1Height - 4,
          constraints: const BoxConstraints(minWidth: 180, maxWidth: 340),
          padding: const EdgeInsets.only(left: 12, right: 4),
          decoration: BoxDecoration(
            color: activeTabBg,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(10),
              topRight: Radius.circular(10),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: _Row1DocumentTitle(
                  viewportKey: viewportKey,
                  padding: padding,
                ),
              ),
              IconButton(
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
                icon: Icon(
                  PhosphorIconsLight.x,
                  size: 16,
                  color: MyNoteDesign.onBlue.withValues(alpha: 0.8),
                ),
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: () {
                  if (saveLocation.path.isNotEmpty) {
                    _closeTab(
                      context,
                      OpenDocumentTab(location: saveLocation, title: docTitle),
                      isActive: true,
                    );
                  } else {
                    onGoHome();
                  }
                },
              ),
            ],
          ),
        );

        final otherTabs = tabs
            .where((t) => t.location != saveLocation)
            .toList(growable: false);

        if (otherTabs.isEmpty) {
          return Align(
            alignment: Alignment.bottomLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: 4),
              child: activeTabWidget,
            ),
          );
        }

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(left: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              activeTabWidget,
              for (final tab in otherTabs)
                Padding(
                  padding: const EdgeInsets.only(left: 2),
                  child: Material(
                    color: Colors.transparent,
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(10),
                      topRight: Radius.circular(10),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _switchToTab(context, tab),
                      child: Container(
                        height: MyNoteDesign.row1Height - 4,
                        constraints: const BoxConstraints(
                          minWidth: 120,
                          maxWidth: 220,
                        ),
                        padding: const EdgeInsets.only(left: 12, right: 4),
                        decoration: BoxDecoration(
                          border: Border(
                            right: BorderSide(
                              color: Colors.white.withValues(alpha: 0.14),
                              width: 1,
                            ),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                tab.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: MyNoteDesign.onBlue.withValues(
                                    alpha: 0.78,
                                  ),
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              padding: EdgeInsets.zero,
                              icon: Icon(
                                PhosphorIconsLight.x,
                                size: 15,
                                color: MyNoteDesign.onBlue.withValues(
                                  alpha: 0.65,
                                ),
                              ),
                              onPressed: () =>
                                  _closeTab(context, tab, isActive: false),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _NotebookModeTogglePill extends StatelessWidget {
  const _NotebookModeTogglePill();

  Future<void> _toggleMode(BuildContext context) async {
    final settingsCubit = context.read<SettingsCubit>();
    final bloc = context.read<DocumentBloc>();
    final nextMode = !settingsCubit.state.notebookMode;
    if (nextMode) {
      final ready = await ensureDocumentNotebookAreas(
        context,
        bloc,
        settings: settingsCubit.state,
        askConfirmation: true,
      );
      if (!ready || !context.mounted) return;
      await settingsCubit.changeNotebookMode(true);
      if (!context.mounted) return;
      final state = bloc.state;
      if (state is DocumentLoadSuccess) {
        final area = findNotebookPageArea(state.page);
        if (area != null) {
          final controller = context.read<EditorController>();
          controller.transformCubit.fitToNotebookArea(
            area: area,
            runtime: controller,
          );
          controller.rendererCubit.bake(controller, state);
        }
      }
    } else {
      await settingsCubit.changeNotebookMode(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final notebookMode = context.select<SettingsCubit, bool>(
      (cubit) => cubit.state.notebookMode,
    );
    final loaded = context.select<DocumentBloc, bool>(
      (bloc) => bloc.state is DocumentLoadSuccess,
    );
    if (!loaded) return const SizedBox.shrink();

    return Tooltip(
      message: notebookMode
          ? 'Đang ở Chế độ sổ — bấm để chuyển sang Canvas vô hạn'
          : 'Đang ở Canvas vô hạn — bấm để chuyển sang Chế độ sổ',
      child: Material(
        color: notebookMode
            ? Colors.white.withValues(alpha: 0.18)
            : Colors.white.withValues(alpha: 0.08),
        shape: StadiumBorder(
          side: BorderSide(
            color: Colors.white.withValues(alpha: notebookMode ? 0.42 : 0.22),
            width: 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _toggleMode(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                PhosphorIcon(
                  notebookMode
                      ? PhosphorIconsLight.bookOpen
                      : PhosphorIconsLight.infinity,
                  size: 16,
                  color: MyNoteDesign.onBlue,
                ),
                const SizedBox(width: 5),
                Text(
                  notebookMode ? 'Sổ' : 'Canvas',
                  style: const TextStyle(
                    color: MyNoteDesign.onBlue,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Row1DocumentTitle extends StatefulWidget {
  final GlobalKey viewportKey;
  final EdgeInsets? padding;

  const _Row1DocumentTitle({required this.viewportKey, this.padding});

  @override
  State<_Row1DocumentTitle> createState() => _Row1DocumentTitleState();
}

class _Row1DocumentTitleState extends State<_Row1DocumentTitle> {
  final _nameSubmitLock = Lock();
  final TextEditingController _nameController = .new(),
      _areaController = TextEditingController();
  final FocusNode _nameFocusNode = .new(), _areaFocusNode = FocusNode();
  bool _editingTitle = false;

  @override
  void dispose() {
    _nameController.dispose();
    _areaController.dispose();
    _nameFocusNode.dispose();
    _areaFocusNode.dispose();
    super.dispose();
  }

  String _titleFilePath(
    DocumentState state,
    EditorController controller,
    String name,
  ) {
    if (state is! DocumentLoaded) return name;
    final location = controller.saveCubit.state.location;
    return state.fileSystem
        .buildDocumentSystem(
          controller.settingsCubit.getRemote(location.remote),
        )
        .convertNameToFileSystem(
          name: name,
          suffix: location.fileType == .textNote ? '.tbfly' : '.bfly',
          directory: location.parent,
        );
  }

  Future<void> _submitTitle(
    DocumentBloc bloc,
    String? value, {
    Area? area,
    String? areaName,
  }) => _nameSubmitLock.synchronized(() async {
    final submitted =
        value ?? (area == null ? _nameController.text : _areaController.text);
    final currentState = bloc.state;
    if (currentState is! DocumentLoadSuccess) return;
    if (area != null && areaName != null) {
      bloc.add(
        AreaChanged(
          areaName,
          area.copyWith(name: submitted),
          false,
          currentState.pageName,
        ),
      );
      return;
    }
    if (submitted == currentState.metadata.name) return;
    final controller = bloc.editorController;
    final saveState = controller.saveCubit.state;
    if (saveState.embedding != null) {
      bloc.add(DocumentDescriptionChanged(name: submitted));
      return;
    }
    final location = saveState.location;
    if (saveState.isCreating && (location.fileType?.isNote() ?? false)) {
      final savedLocation = await controller.saveCubit.save(
        bloc,
        location: location.copyWith(
          path: _titleFilePath(currentState, controller, submitted),
        ),
        name: submitted,
        force: true,
        editorSessionCubit: controller.editorSessionCubit,
      );
      if (!location.isEmpty &&
          !savedLocation.isEmpty &&
          (location.path != savedLocation.path ||
              location.remote != savedLocation.remote)) {
        final documentSystem = currentState.fileSystem.buildDocumentSystem(
          controller.settingsCubit.getRemote(location.remote),
        );
        await documentSystem.deleteAsset(location.path);
        await controller.settingsCubit.moveAssetReferences(
          location,
          savedLocation,
        );
      }
    }
    bloc.add(DocumentDescriptionChanged(name: submitted));
  });

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<DocumentBloc>();
    final cubit = context.read<EditorController>();
    return BlocBuilder<DocumentSaveCubit, DocumentSaveState>(
      buildWhen: (previous, current) =>
          previous.location != current.location ||
          previous.absolute != current.absolute ||
          previous.saved != current.saved ||
          previous.isCreating != current.isCreating ||
          previous.isSaveDelayed != current.isSaveDelayed ||
          previous.embedding?.save != current.embedding?.save ||
          previous.embedding?.editable != current.embedding?.editable,
      builder: (context, saveState) => BlocBuilder<DocumentBloc, DocumentState>(
        buildWhen: (previous, current) {
          if (previous is! DocumentLoadSuccess ||
              current is! DocumentLoadSuccess) {
            return true;
          }
          return previous.currentAreaName != current.currentAreaName ||
              previous.metadata != current.metadata;
        },
        builder: (context, state) {
          final area = state is DocumentLoadSuccess ? state.currentArea : null;
          final areaName = state is DocumentLoadSuccess
              ? state.currentAreaName
              : null;
          final displayedName = state is DocumentLoaded
              ? state.metadata.name
              : '';
          if (!_nameFocusNode.hasFocus &&
              displayedName != _nameController.text) {
            _nameController.text = displayedName;
          }
          if (!_areaFocusNode.hasFocus &&
              _areaController.text != (area?.name ?? '')) {
            _areaController.text = area?.name ?? '';
          }
          final titleText = (area?.name.isNotEmpty == true)
              ? area!.name
              : (displayedName.isNotEmpty
                    ? displayedName
                    : AppLocalizations.of(context).untitled);
          final canEdit = saveState.embedding?.editable != false;

          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_editingTitle && canEdit)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 280),
                  child: Focus(
                    onFocusChange: (hasFocus) {
                      if (!hasFocus) {
                        _submitTitle(
                          bloc,
                          null,
                          area: area,
                          areaName: areaName,
                        );
                        setState(() => _editingTitle = false);
                      }
                    },
                    child: TextFormField(
                      controller: area == null
                          ? _nameController
                          : _areaController,
                      focusNode: area == null
                          ? _nameFocusNode
                          : _areaFocusNode,
                      autofocus: true,
                      style: const TextStyle(
                        color: MyNoteDesign.onBlue,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                      cursorColor: MyNoteDesign.onBlue,
                      onFieldSubmitted: (value) {
                        _submitTitle(
                          bloc,
                          value,
                          area: area,
                          areaName: areaName,
                        );
                        setState(() => _editingTitle = false);
                      },
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.14),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        border: const OutlineInputBorder(
                          borderRadius: BorderRadius.all(
                            Radius.circular(MyNoteDesign.thumbnailRadius),
                          ),
                          borderSide: BorderSide.none,
                        ),
                        hintText: AppLocalizations.of(context).untitled,
                        hintStyle: TextStyle(
                          color: Colors.white.withValues(alpha: 0.6),
                        ),
                      ),
                    ),
                  ),
                )
              else
                MenuAnchor(
                  style: const MenuStyle(
                    shape: WidgetStatePropertyAll(
                      RoundedRectangleBorder(
                        borderRadius: BorderRadius.all(
                          Radius.circular(MyNoteDesign.popoverRadius),
                        ),
                      ),
                    ),
                  ),
                  menuChildren: [
                    if (canEdit)
                      MenuItemButton(
                        leadingIcon: const PhosphorIcon(
                          PhosphorIconsLight.pencil,
                        ),
                        onPressed: () => setState(() => _editingTitle = true),
                        child: Text(AppLocalizations.of(context).rename),
                      ),
                    if (saveState.location.path != '' &&
                        saveState.embedding == null)
                      MenuItemButton(
                        leadingIcon: const PhosphorIcon(
                          PhosphorIconsLight.folder,
                        ),
                        onPressed: () => Actions.maybeInvoke<ChangePathIntent>(
                          context,
                          ChangePathIntent(),
                        ),
                        child: Text(
                          AppLocalizations.of(context).changeDocumentPath,
                        ),
                      ),
                    MenuItemButton(
                      leadingIcon: const PhosphorIcon(PhosphorIconsLight.image),
                      onPressed: () => Actions.maybeInvoke<BackgroundIntent>(
                        context,
                        BackgroundIntent(),
                      ),
                      child: Text(AppLocalizations.of(context).background),
                    ),
                    MenuItemButton(
                      leadingIcon: const PhosphorIcon(
                        PhosphorIconsLight.wrench,
                      ),
                      onPressed: () => cubit.toolCubit.changeSelection(cubit),
                      child: Text(AppLocalizations.of(context).document),
                    ),
                    if (state is DocumentLoadSuccess &&
                        state.currentAreaName.isNotEmpty)
                      MenuItemButton(
                        leadingIcon: const PhosphorIcon(
                          PhosphorIconsLight.signOut,
                        ),
                        onPressed: () => context.read<DocumentBloc>().add(
                          CurrentAreaChanged('', pageName: state.pageName),
                        ),
                        child: Text(AppLocalizations.of(context).exitArea),
                      ),
                  ],
                  builder: (context, controller, child) => InkWell(
                    borderRadius: const BorderRadius.all(
                      Radius.circular(MyNoteDesign.thumbnailRadius),
                    ),
                    onTap: () =>
                        controller.isOpen ? controller.close() : controller.open(),
                    onDoubleTap: canEdit
                        ? () => setState(() => _editingTitle = true)
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 260),
                            child: Text(
                              titleText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: MyNoteDesign.onBlue,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          const PhosphorIcon(
                            PhosphorIconsLight.caretDown,
                            color: MyNoteDesign.onBlue,
                            size: 16,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (state is DocumentLoadSuccess) ...[
                if (saveState.embedding?.save != false &&
                    (saveState.saved == .unsaved ||
                        saveState.saved == .saving ||
                        saveState.isSaveDelayed))
                  IconButton(
                    icon: PhosphorIcon(
                      switch (saveState.saved) {
                        .saving => PhosphorIconsLight.download,
                        _ when saveState.isSaveDelayed =>
                          PhosphorIconsLight.clock,
                        _ => PhosphorIconsLight.floppyDisk,
                      },
                      color: MyNoteDesign.onBlue,
                      size: 18,
                    ),
                    tooltip: switch (saveState.saved) {
                      .saving => AppLocalizations.of(context).saving,
                      _ when saveState.isSaveDelayed => AppLocalizations.of(
                        context,
                      ).saveDelayed,
                      _ => AppLocalizations.of(context).unsaved,
                    },
                    onPressed:
                        saveState.saved == .unsaved || saveState.isSaveDelayed
                        ? () =>
                              Actions.maybeInvoke<SaveIntent>(context, SaveIntent())
                        : null,
                  ),
                if (state.absolute)
                  IconButton(
                    icon: PhosphorIcon(
                      saveState.location.fileType.icon(),
                      color: MyNoteDesign.onBlue,
                      size: 18,
                    ),
                    tooltip: AppLocalizations.of(context).export,
                    onPressed: () => context.read<ImportService>().export(),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Document "..." menu retaining every existing Butterfly document action.
class MainPopupMenu extends StatelessWidget {
  final GlobalKey viewportKey;
  final bool isLarge;
  final EdgeInsets? padding;
  final bool floating;
  final Color? iconColor;
  final PhosphorIconData? icon;

  const MainPopupMenu({
    super.key,
    required this.viewportKey,
    required this.isLarge,
    this.padding,
    this.floating = false,
    this.iconColor,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<EditorController>();
    final windowCubit = context.read<WindowCubit>();
    return BlocSelector<
      SettingsCubit,
      ButterflySettings,
      ({List<AssetLocation> history, bool navigationRail})
    >(
      selector: (state) => (
        history: state.history,
        navigationRail: state.navigationRail,
      ),
      builder: (context, settings) {
        return BlocSelector<WindowCubit, WindowState, bool>(
          selector: (state) => state.fullScreen,
          builder: (context, fullScreen) {
            return BlocSelector<
              DocumentSaveCubit,
              DocumentSaveState,
              ({Embedding? embedding, bool fullScreen, SaveState saved})
            >(
              selector: (state) => (
                embedding: state.embedding,
                fullScreen: state.fullScreen,
                saved: state.saved,
              ),
              builder: (context, saveState) {
                return BlocSelector<
                  EditorInputCubit,
                  EditorInputState,
                  HideState
                >(
                  selector: (state) => state.hideUi,
                  builder: (context, hideUi) {
                    final size = MediaQuery.sizeOf(context);
                    final navigatorRailEnabled =
                        settings.navigationRail || saveState.embedding != null;
                    final effectiveFullScreen =
                        fullScreen || saveState.fullScreen;
                    final openNavigatorAsSidebar =
                        effectiveFullScreen ||
                        (!navigatorRailEnabled &&
                            size.width >= LeapBreakpoints.expanded);
                    final showNavigatorDialog =
                        MediaQuery.sizeOf(context).width <
                            LeapBreakpoints.expanded ||
                        !navigatorRailEnabled ||
                        effectiveFullScreen ||
                        hideUi != .visible;
                    return MenuAnchor(
                      alignmentOffset: const Offset(0, 8),
                      menuChildren: [
                        if (saveState.embedding == null)
                          MenuItemButton(
                            leadingIcon: const PhosphorIcon(
                              PhosphorIconsLight.house,
                            ),
                            child: Text(AppLocalizations.of(context).home),
                            onPressed: () async {
                              final router = GoRouter.of(context);
                              final bloc = context.read<DocumentBloc>();
                              await bloc.save();
                              if (router.canPop()) {
                                router.pop();
                              } else {
                                router.go('/');
                              }
                            },
                          ),
                        MenuItemButton(
                          leadingIcon: const PhosphorIcon(
                            PhosphorIconsLight.image,
                          ),
                          shortcut: const SingleActivator(
                            LogicalKeyboardKey.keyB,
                            control: true,
                          ),
                          onPressed: () => Actions.maybeInvoke<BackgroundIntent>(
                            context,
                            BackgroundIntent(),
                          ),
                          child: Text(AppLocalizations.of(context).background),
                        ),
                        MenuItemButton(
                          leadingIcon: const PhosphorIcon(
                            PhosphorIconsLight.wrench,
                          ),
                          onPressed: () =>
                              cubit.toolCubit.changeSelection(cubit),
                          child: Text(AppLocalizations.of(context).document),
                        ),
                        SubmenuButton(
                          menuChildren: buildExportMenuChildren(context),
                          leadingIcon: const PhosphorIcon(
                            PhosphorIconsLight.export,
                          ),
                          child: Text(AppLocalizations.of(context).export),
                        ),
                        MenuItemButton(
                          leadingIcon: const PhosphorIcon(
                            PhosphorIconsLight.package,
                          ),
                          shortcut: const SingleActivator(
                            LogicalKeyboardKey.keyP,
                            control: true,
                            alt: true,
                          ),
                          onPressed: () => Actions.maybeInvoke<PacksIntent>(
                            context,
                            PacksIntent(),
                          ),
                          child: Text(AppLocalizations.of(context).packs),
                        ),
                        const Divider(),
                        if (showNavigatorDialog) ...[
                          ...NavigatorPage.values
                              .where(
                                (page) =>
                                    saveState.embedding == null ||
                                    page != .files,
                              )
                              .map(
                                (e) => MenuItemButton(
                                  leadingIcon: PhosphorIcon(e.icon()),
                                  child: Text(e.getLocalizedName(context)),
                                  onPressed: () {
                                    final viewCubit = context
                                        .read<EditorViewCubit>();
                                    viewCubit.setNavigator(
                                      page: e,
                                      enabled: openNavigatorAsSidebar
                                          ? true
                                          : null,
                                    );
                                    if (openNavigatorAsSidebar) return;
                                    openNavigatorDialog(context);
                                  },
                                ),
                              ),
                          const Divider(),
                        ],
                        if (saveState.embedding == null) ...[
                          MenuItemButton(
                            leadingIcon: const PhosphorIcon(
                              PhosphorIconsLight.filePlus,
                              textDirection: .ltr,
                            ),
                            shortcut: const SingleActivator(
                              LogicalKeyboardKey.keyN,
                              control: true,
                            ),
                            onPressed: () => Actions.maybeInvoke<NewIntent>(
                              context,
                              NewIntent(),
                            ),
                            child: Text(
                              AppLocalizations.of(context).newContent,
                            ),
                          ),
                          MenuItemButton(
                            leadingIcon: const PhosphorIcon(
                              PhosphorIconsLight.file,
                              textDirection: .ltr,
                            ),
                            shortcut: const SingleActivator(
                              LogicalKeyboardKey.keyN,
                              shift: true,
                              control: true,
                            ),
                            onPressed: () => Actions.maybeInvoke<NewIntent>(
                              context,
                              NewIntent(fromTemplate: true),
                            ),
                            child: Text(AppLocalizations.of(context).templates),
                          ),
                          SubmenuButton(
                            menuChildren: settings.history
                                .map(
                                  (e) => MenuItemButton(
                                    child: Text(e.identifier),
                                    onPressed: () => openFile(context, true, e),
                                  ),
                                )
                                .toList(),
                            leadingIcon: const PhosphorIcon(
                              PhosphorIconsLight.clock,
                            ),
                            child: Text(
                              AppLocalizations.of(context).recentFiles,
                            ),
                          ),
                          MenuItemButton(
                            leadingIcon: const PhosphorIcon(
                              PhosphorIconsLight.gear,
                            ),
                            shortcut: const SingleActivator(
                              LogicalKeyboardKey.keyS,
                              alt: true,
                              control: true,
                            ),
                            onPressed: () => openSettings(context),
                            child: Text(AppLocalizations.of(context).settings),
                          ),
                          MenuItemButton(
                            leadingIcon: const PhosphorIcon(
                              PhosphorIconsLight.eyeSlash,
                            ),
                            shortcut: const SingleActivator(
                              LogicalKeyboardKey.f12,
                            ),
                            onPressed: () => context
                                .read<EditorInputCubit>()
                                .enterTouchHideUI(),
                            child: Text(AppLocalizations.of(context).hideUI),
                          ),
                        ],
                        if (saveState.embedding?.fullScreen.canToggle != false)
                          BlocBuilder<WindowCubit, WindowState>(
                            buildWhen: (previous, current) =>
                                previous.fullScreen != current.fullScreen,
                            builder: (context, windowState) {
                              final isFullScreen = saveState.embedding != null
                                  ? saveState.fullScreen
                                  : windowState.fullScreen;
                              return MenuItemButton(
                                leadingIcon: isFullScreen
                                    ? const PhosphorIcon(
                                        PhosphorIconsLight.arrowsIn,
                                      )
                                    : const PhosphorIcon(
                                        PhosphorIconsLight.arrowsOut,
                                      ),
                                shortcut: const SingleActivator(
                                  LogicalKeyboardKey.f11,
                                ),
                                onPressed: () async =>
                                    await toggleFullScreen(cubit, windowCubit),
                                child: Text(
                                  LeapLocalizations.of(context).fullScreen,
                                ),
                              );
                            },
                          ),
                        if (saveState.embedding?.onOpen != null)
                          MenuItemButton(
                            leadingIcon: const PhosphorIcon(
                              PhosphorIconsLight.folder,
                            ),
                            onPressed: saveState.embedding?.onOpen,
                            child: Text(AppLocalizations.of(context).open),
                          ),
                        if (saveState.embedding != null)
                          MenuItemButton(
                            leadingIcon: const PhosphorIcon(
                              PhosphorIconsLight.door,
                            ),
                            child: Text(AppLocalizations.of(context).exit),
                            onPressed: () async {
                              final embedding = saveState.embedding!;
                              if (embedding.isInternal) {
                                embedding.onExit?.call();
                                return;
                              }
                              final bloc = context.read<DocumentBloc>();
                              final documentState = bloc.state;
                              if (documentState is! DocumentLoaded) return;
                              sendEmbedMessage(
                                'exit',
                                await documentState.saveBytes(),
                              );
                            },
                          ),
                      ],
                      style: MenuStyle(
                        shape: WidgetStateProperty.all(
                          const RoundedRectangleBorder(
                            borderRadius: BorderRadius.all(
                              Radius.circular(MyNoteDesign.popoverRadius),
                            ),
                          ),
                        ),
                        maximumSize: WidgetStateProperty.all(
                          Size(
                            (size.width - 32).clamp(100.0, 300.0),
                            (size.height - 70 - (padding?.bottom ?? 0) * 1.5)
                                .clamp(100.0, double.infinity),
                          ),
                        ),
                      ),
                      builder: (context, controller, child) => IconButton(
                        constraints: const BoxConstraints(
                          minWidth: MyNoteDesign.minTouchTarget,
                          minHeight: MyNoteDesign.minTouchTarget,
                        ),
                        icon: PhosphorIcon(
                          icon ?? PhosphorIconsLight.dotsThreeCircle,
                          color: iconColor ?? MyNoteDesign.onBlue,
                          size: 24,
                        ),
                        tooltip: AppLocalizations.of(context).actions,
                        onPressed: controller.toggle,
                      ),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}

/// Shared Export menu items styled like GoodNotes Share & Export popover (`33-export-menu.webp`, `34-share-menu.jpg`).
List<Widget> buildExportMenuChildren(BuildContext context) {
  final textTheme = TextTheme.of(context);
  final secondaryColor = Theme.of(context).brightness == Brightness.dark
      ? ColorScheme.of(context).onSurfaceVariant
      : MyNoteDesign.textSecondary;

  return [
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Text(
        'Chia sẻ & Xuất tệp',
        style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      ),
    ),
    const Divider(height: 1),
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Text(
        'XUẤT TỆP',
        style: textTheme.labelSmall?.copyWith(
          letterSpacing: 0.7,
          fontWeight: FontWeight.w700,
          color: secondaryColor,
        ),
      ),
    ),
    MenuItemButton(
      leadingIcon: const PhosphorIcon(
        PhosphorIconsLight.filePdf,
        textDirection: .ltr,
      ),
      shortcut: const SingleActivator(
        LogicalKeyboardKey.keyP,
        shift: true,
        control: true,
      ),
      onPressed: () =>
          Actions.maybeInvoke<PdfExportIntent>(context, PdfExportIntent()),
      child: Text('Xuất toàn bộ (${AppLocalizations.of(context).pdf})'),
    ),
    MenuItemButton(
      leadingIcon: const PhosphorIcon(
        PhosphorIconsLight.fileImage,
        textDirection: .ltr,
      ),
      shortcut: const SingleActivator(
        LogicalKeyboardKey.keyE,
        alt: true,
        control: true,
        shift: true,
      ),
      onPressed: () =>
          Actions.maybeInvoke<ImageExportIntent>(context, ImageExportIntent()),
      child: Text('Xuất trang này (${AppLocalizations.of(context).image})'),
    ),
    const Divider(height: 1),
    MenuItemButton(
      leadingIcon: const PhosphorIcon(PhosphorIconsLight.arrowsOut),
      onPressed: () => Actions.maybeInvoke<FullScreenIntent>(
        context,
        const FullScreenIntent(),
      ),
      child: const Text('Toàn màn hình'),
    ),
  ];
}

/// Opens the fullscreen Navigator dialog on narrow screens.
void openNavigatorDialog(BuildContext context) {
  final cubit = context.read<EditorController>();
  final bloc = context.read<DocumentBloc>();
  final transformCubit = context.read<TransformCubit>();
  showDialog(
    context: context,
    builder: (context) => MultiBlocProvider(
      providers: [
        BlocProvider.value(value: bloc),
        BlocProvider.value(value: transformCubit),
        if (cubit.editorSessionCubit != null)
          BlocProvider.value(value: cubit.editorSessionCubit!),
        BlocProvider.value(value: cubit.rendererCubit),
        BlocProvider.value(value: cubit.toolCubit),
        BlocProvider.value(value: cubit.inputCubit),
        BlocProvider.value(value: cubit.saveCubit),
        BlocProvider.value(value: cubit.viewCubit),
      ],
      child: RepositoryProvider.value(
        value: cubit,
        child: const DocumentNavigator(asDialog: true),
      ),
    ),
  );
}
