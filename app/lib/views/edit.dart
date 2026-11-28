import 'package:butterfly/actions/full_screen.dart';
import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/dialogs/import/add.dart';
import 'package:butterfly/handlers/handler.dart';
import 'package:butterfly/helpers/color.dart';
import 'package:butterfly/helpers/notebook.dart';
import 'package:butterfly/services/import.dart';
import 'package:butterfly/services/tool_preferences.dart';
import 'package:butterfly/theme.dart';
import 'package:butterfly/visualizer/tool.dart';
import 'package:butterfly/widgets/search.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:material_leap/material_leap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import 'app_bar.dart';

/// Row 2 of the GoodNotes-inspired 2-row editor header (56dp, #2E5A9E / #1F3A63).
/// Respects ToolbarPosition (top/inline/bottom horizontal; left/right vertical).
class EditToolbar extends StatelessWidget {
  final bool isMobile;
  final bool? centered;
  final Axis direction;
  final bool edgeAttached;
  final SearchController? searchController;
  final GlobalKey? viewportKey;

  const EditToolbar({
    super.key,
    required this.isMobile,
    this.centered,
    this.direction = Axis.horizontal,
    this.edgeAttached = false,
    this.searchController,
    this.viewportKey,
  });

  Axis get _effectiveDirection => isMobile ? Axis.horizontal : direction;

  int _findToolIndex(List<Tool> tools, bool Function(Tool) predicate) {
    for (var i = 0; i < tools.length; i++) {
      if (predicate(tools[i])) return i;
    }
    return -1;
  }

  void _activateOrSelectTool(
    BuildContext context,
    DocumentBloc bloc,
    DocumentLoadSuccess state,
    EditorController cubit,
    ToolRuntimeState toolState, {
    required bool Function(Tool) matcher,
    required Tool Function() createDefault,
  }) {
    final existingIdx = _findToolIndex(state.info.tools, matcher);
    if (existingIdx >= 0) {
      final tool = state.info.tools[existingIdx];
      final isCurrent =
          toolState.index == existingIdx && toolState.temporaryHandler == null;
      if (isCurrent && !tool.isAction()) {
        cubit.toolCubit.changeSelection(tool, true);
      } else {
        cubit.toolCubit.resetSelection();
        cubit.toolCubit.changeTool(
          cubit,
          bloc,
          index: existingIdx,
          context: context,
        );
      }
      return;
    }

    final rawTool = createDefault();
    final background =
        state.page.backgrounds.firstOrNull?.defaultColor ?? SRGBColor.white;
    final created = GlobalToolPreferencesService.instance.applyToTool(
      updateToolDefaultColor(
        rawTool.copyWith(id: createUniqueId()),
        background,
      ),
    );
    if (created.isAction()) {
      Handler.fromTool(created).onSelected(context, false);
      return;
    }
    bloc.add(ToolCreated(created));
    cubit.toolCubit.resetSelection();
    cubit.toolCubit.changeTool(
      cubit,
      bloc,
      index: state.info.tools.length,
      context: context,
      handler: Handler.fromTool(created),
    );
  }

  void _addPage(
    BuildContext context,
    DocumentLoadSuccess state, {
    int? insertIndex,
    PatternTemplate? template,
  }) {
    final settings = context.read<SettingsCubit>().state;
    final currentArea = state.currentArea;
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
      index: insertIndex,
      name: AppLocalizations.of(
        context,
      ).pageIndex(state.data.getPages().length + 1),
      initialArea: initialArea,
    );
    context.read<DocumentBloc>().add(
      PagesAdded([
        details.copyWith(page: details.resolvePage(backgrounds)),
      ]),
    );
  }

  Widget _buildAccessoriesMenu(
    BuildContext context, {
    required DocumentBloc bloc,
    required DocumentLoadSuccess state,
    required EditorController cubit,
    required ToolRuntimeState toolState,
    required Tool? activeTool,
  }) {
    final loc = AppLocalizations.of(context);
    return MenuAnchor(
      alignmentOffset: const Offset(0, 8),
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
        MenuItemButton(
          leadingIcon: const PhosphorIcon(PhosphorIconsLight.ruler),
          child: Text(loc.ruler),
          onPressed: () => _activateOrSelectTool(
            context,
            bloc,
            state,
            cubit,
            toolState,
            matcher: (t) => t is RulerTool,
            createDefault: () => Tool.ruler(),
          ),
        ),
        MenuItemButton(
          leadingIcon: const PhosphorIcon(PhosphorIconsLight.gridFour),
          child: Text(loc.grid),
          onPressed: () => _activateOrSelectTool(
            context,
            bloc,
            state,
            cubit,
            toolState,
            matcher: (t) => t is GridTool,
            createDefault: () => Tool.grid(),
          ),
        ),
        MenuItemButton(
          leadingIcon: const PhosphorIcon(
            PhosphorIconsLight.arrowsOutLineVertical,
          ),
          child: Text(loc.spacer),
          onPressed: () => _activateOrSelectTool(
            context,
            bloc,
            state,
            cubit,
            toolState,
            matcher: (t) => t is SpacerTool,
            createDefault: () => Tool.spacer(),
          ),
        ),
        const Divider(height: 1),
        MenuItemButton(
          leadingIcon: const PhosphorIcon(PhosphorIconsLight.cornersOut),
          child: const Text('Toàn màn hình'),
          onPressed: () => Actions.maybeInvoke<FullScreenIntent>(
            context,
            const FullScreenIntent(),
          ),
        ),
      ],
      builder: (context, controller, child) => Tooltip(
        message: 'Phụ kiện (Thước, Lưới, Giãn dòng)',
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
          child: Material(
            color: controller.isOpen || activeTool is RulerTool
                ? MyNoteDesign.onBlue
                : Colors.white.withValues(alpha: 0.12),
            borderRadius: const BorderRadius.all(
              Radius.circular(MyNoteDesign.selectedToolRadius),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () =>
                  controller.isOpen ? controller.close() : controller.open(),
              child: SizedBox(
                height: MyNoteDesign.minTouchTarget,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PhosphorIcon(
                        PhosphorIconsLight.ruler,
                        size: 22,
                        color: controller.isOpen || activeTool is RulerTool
                            ? MyNoteDesign.primaryBlue
                            : MyNoteDesign.onBlue,
                      ),
                      const SizedBox(width: 2),
                      PhosphorIcon(
                        PhosphorIconsLight.caretDown,
                        size: 14,
                        color: controller.isOpen || activeTool is RulerTool
                            ? MyNoteDesign.primaryBlue
                            : MyNoteDesign.onBlue,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQuickAddPageMenu(
    BuildContext context,
    DocumentBloc bloc,
    DocumentLoadSuccess state,
  ) {
    final loc = AppLocalizations.of(context);
    final currentIndex = state.data.getPageIndex(state.pageName);
    final nextIndex = currentIndex != null ? currentIndex + 1 : null;

    return MenuAnchor(
      alignmentOffset: const Offset(0, 8),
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
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Text(
            'Thêm trang mới',
            style: TextTheme.of(
              context,
            ).titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        const Divider(height: 1),
        MenuItemButton(
          leadingIcon: const PhosphorIcon(PhosphorIconsLight.copySimple),
          child: const Text('Mẫu hiện tại (sau trang này)'),
          onPressed: () => _addPage(context, state, insertIndex: nextIndex),
        ),
        MenuItemButton(
          leadingIcon: const PhosphorIcon(PhosphorIconsLight.file),
          child: const Text('Giấy trắng'),
          onPressed: () => _addPage(
            context,
            state,
            insertIndex: nextIndex,
            template: PatternTemplate.plain,
          ),
        ),
        MenuItemButton(
          leadingIcon: const PhosphorIcon(PhosphorIconsLight.textAlignLeft),
          child: const Text('Giấy kẻ dòng'),
          onPressed: () => _addPage(
            context,
            state,
            insertIndex: nextIndex,
            template: PatternTemplate.ruled,
          ),
        ),
        MenuItemButton(
          leadingIcon: const PhosphorIcon(PhosphorIconsLight.gridFour),
          child: const Text('Giấy ô ly'),
          onPressed: () => _addPage(
            context,
            state,
            insertIndex: nextIndex,
            template: PatternTemplate.quad,
          ),
        ),
        MenuItemButton(
          leadingIcon: const PhosphorIcon(PhosphorIconsLight.dotsNine),
          child: const Text('Giấy chấm bi'),
          onPressed: () => _addPage(
            context,
            state,
            insertIndex: nextIndex,
            template: PatternTemplate.dotted,
          ),
        ),
        const Divider(height: 1),
        MenuItemButton(
          leadingIcon: const PhosphorIcon(PhosphorIconsLight.imageSquare),
          child: Text('${loc.import} Ảnh / PDF...'),
          onPressed: () {
            final importService = context.read<ImportService>();
            showImportAssetWizard(
              ImportType.file,
              context,
              bloc,
              importService,
            );
          },
        ),
      ],
      builder: (context, controller, child) => _buildToolButton(
        context,
        tooltip: '${loc.add} ${loc.page}',
        icon: PhosphorIconsLight.filePlus,
        selected: controller.isOpen,
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }

  void _openAddDialog(
    BuildContext context,
    DocumentBloc bloc,
    EditorController cubit,
  ) {
    final importService = context.read<ImportService>();
    showGeneralDialog(
      context: context,
      pageBuilder: (ctx, _, _) => MultiBlocProvider(
        providers: [BlocProvider.value(value: bloc)],
        child: MultiRepositoryProvider(
          providers: [
            RepositoryProvider.value(value: cubit),
            RepositoryProvider.value(value: importService),
          ],
          child: const AddDialog(),
        ),
      ),
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      transitionDuration: const Duration(milliseconds: 200),
    );
  }

  Widget _buildDivider(Axis axis) {
    final color = MyNoteDesign.onBlue.withValues(alpha: 0.24);
    return axis == Axis.horizontal
        ? Container(
            width: 1,
            height: 24,
            margin: const EdgeInsets.symmetric(horizontal: 6),
            color: color,
          )
        : Container(
            height: 1,
            width: 24,
            margin: const EdgeInsets.symmetric(vertical: 6),
            color: color,
          );
  }

  Widget _buildToolButton(
    BuildContext context, {
    required String tooltip,
    required PhosphorIconData icon,
    PhosphorIconData? selectedIcon,
    required bool selected,
    required VoidCallback onPressed,
    VoidCallback? onLongPress,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeIconColor = isDark
        ? MyNoteDesign.primaryBlueDarkMode
        : MyNoteDesign.primaryBlue;

    return Tooltip(
      message: tooltip,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
        child: Material(
          color: selected ? MyNoteDesign.onBlue : Colors.transparent,
          borderRadius: const BorderRadius.all(
            Radius.circular(MyNoteDesign.selectedToolRadius),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            onLongPress: onLongPress,
            borderRadius: const BorderRadius.all(
              Radius.circular(MyNoteDesign.selectedToolRadius),
            ),
            child: SizedBox(
              width: MyNoteDesign.minTouchTarget,
              height: MyNoteDesign.minTouchTarget,
              child: Center(
                child: PhosphorIcon(
                  selected ? (selectedIcon ?? icon) : icon,
                  size: 24,
                  color: selected ? activeIconColor : MyNoteDesign.onBlue,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOverflowMenu(
    BuildContext context, {
    required DocumentBloc bloc,
    required DocumentLoadSuccess state,
    required EditorController cubit,
    required ToolRuntimeState toolState,
    required DocumentSaveState saveState,
    required bool includeCompactTools,
  }) {
    final loc = AppLocalizations.of(context);
    final toolIdx = toolState.index;
    final activeTool =
        toolIdx != null && toolIdx >= 0 && toolIdx < state.info.tools.length
        ? state.info.tools[toolIdx]
        : null;

    Widget overflowToolItem({
      required String label,
      required PhosphorIconData icon,
      required bool selected,
      required bool Function(Tool) matcher,
      required Tool Function() createDefault,
    }) {
      return MenuItemButton(
        leadingIcon: PhosphorIcon(
          icon,
          color: selected ? MyNoteDesign.primaryBlue : null,
        ),
        onPressed: () => _activateOrSelectTool(
          context,
          bloc,
          state,
          cubit,
          toolState,
          matcher: matcher,
          createDefault: createDefault,
        ),
        child: Text(
          label,
          style: selected
              ? const TextStyle(
                  color: MyNoteDesign.primaryBlue,
                  fontWeight: FontWeight.w600,
                )
              : null,
        ),
      );
    }

    final hasOverflowToolActive =
        activeTool is CollectionTool ||
        activeTool is TableTool ||
        activeTool is AssetTool ||
        (includeCompactTools &&
            (activeTool is RulerTool || activeTool is HandTool));

    return MenuAnchor(
      alignmentOffset: const Offset(0, 8),
      style: const MenuStyle(
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(MyNoteDesign.popoverRadius),
            ),
          ),
        ),
        maximumSize: WidgetStatePropertyAll(Size(260, 480)),
      ),
      menuChildren: [
        if (includeCompactTools) ...[
          overflowToolItem(
            label: loc.ruler,
            icon: PhosphorIconsLight.ruler,
            selected: activeTool is RulerTool,
            matcher: (t) => t is RulerTool,
            createDefault: () => Tool.ruler(),
          ),
          overflowToolItem(
            label: loc.hand,
            icon: PhosphorIconsLight.hand,
            selected: activeTool is HandTool,
            matcher: (t) => t is HandTool,
            createDefault: () => Tool.hand(),
          ),
          const Divider(),
        ],
        overflowToolItem(
          label: loc.collection,
          icon: PhosphorIconsLight.stack,
          selected: activeTool is CollectionTool,
          matcher: (t) => t is CollectionTool,
          createDefault: () => Tool.collection(),
        ),
        overflowToolItem(
          label: loc.table,
          icon: PhosphorIconsLight.table,
          selected: activeTool is TableTool,
          matcher: (t) => t is TableTool,
          createDefault: () => Tool.table(),
        ),
        overflowToolItem(
          label: loc.import,
          icon: PhosphorIconsLight.package,
          selected: activeTool is AssetTool,
          matcher: (t) => t is AssetTool,
          createDefault: () => Tool.asset(),
        ),
        overflowToolItem(
          label: loc.fullScreenShortcut,
          icon: PhosphorIconsLight.arrowsOut,
          selected: false,
          matcher: (t) => t is FullScreenTool,
          createDefault: () => Tool.fullScreen(),
        ),
        const Divider(),
        BlocBuilder<EditorViewCubit, EditorViewState>(
          builder: (context, viewState) {
            final locks = viewState.locks;
            return SubmenuButton(
              leadingIcon: const PhosphorIcon(PhosphorIconsLight.lockKey),
              menuChildren: [
                CheckboxMenuButton(
                  value: locks.lockCollection,
                  onChanged: (_) => context.read<EditorViewCubit>().updateLocks(
                    locks: locks.copyWith(
                      lockCollection: !locks.lockCollection,
                    ),
                  ),
                  child: Text(loc.collection),
                ),
                CheckboxMenuButton(
                  value: locks.lockLayer,
                  onChanged: (_) => context.read<EditorViewCubit>().updateLocks(
                    locks: locks.copyWith(lockLayer: !locks.lockLayer),
                  ),
                  child: Text(loc.layer),
                ),
                CheckboxMenuButton(
                  value: locks.lockZoom,
                  onChanged: (_) => context.read<EditorViewCubit>().updateLocks(
                    locks: locks.copyWith(lockZoom: !locks.lockZoom),
                  ),
                  child: Text(loc.zoom),
                ),
                CheckboxMenuButton(
                  value: locks.lockRotation,
                  onChanged: (_) => context.read<EditorViewCubit>().updateLocks(
                    locks: locks.copyWith(lockRotation: !locks.lockRotation),
                  ),
                  child: Text(loc.rotation),
                ),
                CheckboxMenuButton(
                  value: locks.lockHorizontal,
                  onChanged: (_) => context.read<EditorViewCubit>().updateLocks(
                    locks: locks.copyWith(
                      lockHorizontal: !locks.lockHorizontal,
                    ),
                  ),
                  child: Text(loc.horizontal),
                ),
                CheckboxMenuButton(
                  value: locks.lockVertical,
                  onChanged: (_) => context.read<EditorViewCubit>().updateLocks(
                    locks: locks.copyWith(lockVertical: !locks.lockVertical),
                  ),
                  child: Text(loc.vertical),
                ),
              ],
              child: Text(loc.lock),
            );
          },
        ),
        MenuItemButton(
          leadingIcon: const PhosphorIcon(PhosphorIconsLight.plus),
          onPressed: () => _openAddDialog(context, bloc, cubit),
          child: Text(loc.addTool),
        ),
      ],
      builder: (context, controller, child) => _buildToolButton(
        context,
        tooltip: loc.more,
        icon: PhosphorIconsLight.caretDown,
        selectedIcon: PhosphorIconsFill.caretDown,
        selected: controller.isOpen || hasOverflowToolActive,
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final bgColor = MyNoteDesign.topBarRow2Color(brightness);
    final axis = _effectiveDirection;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isMediumWidth =
        screenWidth >= MyNoteDesign.compactBreakpoint &&
        screenWidth < MyNoteDesign.expandedBreakpoint;
    final isNarrowWidth = screenWidth < MyNoteDesign.compactBreakpoint;

    return RepaintBoundary(
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: BlocBuilder<DocumentBloc, DocumentState>(
          buildWhen: (previous, current) {
            if (previous.runtimeType != current.runtimeType) return true;
            if (previous is DocumentLoadSuccess &&
                current is DocumentLoadSuccess) {
              return previous.info.tools != current.info.tools ||
                  previous.pageName != current.pageName;
            }
            return false;
          },
          builder: (context, state) {
          if (state is! DocumentLoadSuccess) return const SizedBox.shrink();
          final bloc = context.read<DocumentBloc>();
          final cubit = context.read<EditorController>();
          final loc = AppLocalizations.of(context);

          return BlocBuilder<ToolCubit, ToolRuntimeState>(
            buildWhen: (previous, current) {
              if (previous.index != current.index ||
                  previous.handler != current.handler ||
                  previous.toggleableHandlers != current.toggleableHandlers) {
                return true;
              }
              final prevTransientPan =
                  previous.temporaryHandler == null ||
                  previous.temporaryHandler is HandHandler;
              final currTransientPan =
                  current.temporaryHandler == null ||
                  current.temporaryHandler is HandHandler;
              if (prevTransientPan && currTransientPan) return false;
              return previous.temporaryHandler != current.temporaryHandler;
            },
            builder: (context, toolState) =>
                BlocBuilder<DocumentSaveCubit, DocumentSaveState>(
                  buildWhen: (previous, current) =>
                      previous.embedding != current.embedding ||
                      previous.fullScreen != current.fullScreen,
                  builder: (context, saveState) {
                    final editable = saveState.embedding?.editable != false;
                    final tools = state.info.tools;
                    final toolIdx = toolState.index;
                    final activeTool =
                        toolIdx != null &&
                            toolIdx >= 0 &&
                            toolIdx < tools.length &&
                            (toolState.temporaryHandler == null ||
                                toolState.temporaryHandler is HandHandler)
                        ? tools[toolIdx]
                        : null;

                    final leftCluster = <Widget>[
                      BlocSelector<EditorViewCubit, EditorViewState, bool>(
                        selector: (s) => s.navigatorEnabled,
                        builder: (context, navEnabled) => _buildToolButton(
                          context,
                          tooltip: loc.navigator,
                          icon: PhosphorIconsLight.sidebarSimple,
                          selectedIcon: PhosphorIconsFill.sidebarSimple,
                          selected: navEnabled && !isNarrowWidth,
                          onPressed: () {
                            if (isNarrowWidth) {
                              openNavigatorDialog(context);
                            } else {
                              context.read<EditorViewCubit>().setNavigator(
                                enabled: !navEnabled,
                              );
                            }
                          },
                        ),
                      ),
                      if (searchController != null)
                        Theme(
                          data: Theme.of(context).copyWith(
                            iconTheme: const IconThemeData(
                              color: MyNoteDesign.onBlue,
                              size: 24,
                            ),
                            iconButtonTheme: IconButtonThemeData(
                              style: IconButton.styleFrom(
                                foregroundColor: MyNoteDesign.onBlue,
                                minimumSize: const Size(
                                  MyNoteDesign.minTouchTarget,
                                  MyNoteDesign.minTouchTarget,
                                ),
                              ),
                            ),
                          ),
                          child: SearchButton(controller: searchController!),
                        ),
                      if (!isMediumWidth)
                        _buildToolButton(
                          context,
                          tooltip: '${loc.hand} (Chỉ đọc / Di chuyển)',
                          icon: PhosphorIconsLight.bookOpenText,
                          selectedIcon: PhosphorIconsFill.bookOpenText,
                          selected: activeTool is HandTool,
                          onPressed: () => _activateOrSelectTool(
                            context,
                            bloc,
                            state,
                            cubit,
                            toolState,
                            matcher: (t) => t is HandTool,
                            createDefault: () => Tool.hand(),
                          ),
                        ),
                    ];

                    final mainToolsCluster = <Widget>[
                      if (editable) ...[
                        // 1. Select (Lasso)
                        _buildToolButton(
                          context,
                          tooltip: '${loc.select} (Lasso)',
                          icon: PhosphorIconsLight.lasso,
                          selectedIcon: PhosphorIconsFill.lasso,
                          selected: activeTool is SelectTool,
                          onPressed: () => _activateOrSelectTool(
                            context,
                            bloc,
                            state,
                            cubit,
                            toolState,
                            matcher: (t) => t is SelectTool,
                            createDefault: () =>
                                Tool.select(mode: SelectMode.lasso),
                          ),
                        ),
                        // 2. Pen (opaque)
                        _buildToolButton(
                          context,
                          tooltip: loc.pen,
                          icon: PhosphorIconsLight.penNib,
                          selectedIcon: PhosphorIconsFill.penNib,
                          selected:
                              activeTool is PenTool &&
                              !isHighlighterTool(activeTool),
                          onPressed: () => _activateOrSelectTool(
                            context,
                            bloc,
                            state,
                            cubit,
                            toolState,
                            matcher: (t) =>
                                t is PenTool && !isHighlighterTool(t),
                            createDefault: () => Tool.pen(),
                          ),
                        ),
                        // 3. Eraser
                        _buildToolButton(
                          context,
                          tooltip: loc.eraser,
                          icon: PhosphorIconsLight.eraser,
                          selectedIcon: PhosphorIconsFill.eraser,
                          selected: activeTool is EraserTool,
                          onPressed: () => _activateOrSelectTool(
                            context,
                            bloc,
                            state,
                            cubit,
                            toolState,
                            matcher: (t) => t is EraserTool,
                            createDefault: () =>
                                Tool.eraser(mode: EraserMode.path),
                          ),
                        ),
                        // 4. Highlighter (semi-transparent PenTool preset)
                        _buildToolButton(
                          context,
                          tooltip: 'Bút nhớ dòng',
                          icon: PhosphorIconsLight.highlighter,
                          selectedIcon: PhosphorIconsFill.highlighter,
                          selected:
                              activeTool != null &&
                              isHighlighterTool(activeTool),
                          onPressed: () => _activateOrSelectTool(
                            context,
                            bloc,
                            state,
                            cubit,
                            toolState,
                            matcher: isHighlighterTool,
                            createDefault: createDefaultHighlighterTool,
                          ),
                        ),
                        // 5. Shape
                        _buildToolButton(
                          context,
                          tooltip: loc.shape,
                          icon: PhosphorIconsLight.shapes,
                          selectedIcon: PhosphorIconsFill.shapes,
                          selected: activeTool is ShapeTool,
                          onPressed: () => _activateOrSelectTool(
                            context,
                            bloc,
                            state,
                            cubit,
                            toolState,
                            matcher: (t) => t is ShapeTool,
                            createDefault: () => Tool.shape(),
                          ),
                        ),
                        // 6. Label (Text Box)
                        _buildToolButton(
                          context,
                          tooltip: loc.label,
                          icon: PhosphorIconsLight.textbox,
                          selectedIcon: PhosphorIconsFill.textbox,
                          selected: activeTool is LabelTool,
                          onPressed: () => _activateOrSelectTool(
                            context,
                            bloc,
                            state,
                            cubit,
                            toolState,
                            matcher: (t) => t is LabelTool,
                            createDefault: () => Tool.label(),
                          ),
                        ),
                        // 7. Import (Image / PDF / SVG)
                        _buildToolButton(
                          context,
                          tooltip: loc.import,
                          icon: PhosphorIconsLight.imageSquare,
                          selectedIcon: PhosphorIconsFill.imageSquare,
                          selected: activeTool is ImportTool,
                          onPressed: () {
                            final importService = context.read<ImportService>();
                            showImportAssetWizard(
                              ImportType.file,
                              context,
                              bloc,
                              importService,
                            );
                          },
                        ),
                      ],
                    ];

                    final rightToolsCluster = <Widget>[
                      if (editable) ...[
                        // Overflow menu "Công cụ khác" (`05-tools-overflow-menu.jpg`)
                        _buildOverflowMenu(
                          context,
                          bloc: bloc,
                          state: state,
                          cubit: cubit,
                          toolState: toolState,
                          saveState: saveState,
                          includeCompactTools: isMediumWidth,
                        ),
                        // Accessories menu (`06-accessories-menu.jpg`)
                        _buildAccessoriesMenu(
                          context,
                          bloc: bloc,
                          state: state,
                          cubit: cubit,
                          toolState: toolState,
                          activeTool: activeTool,
                        ),
                      ],
                    ];

                    final docKey =
                        cubit.saveCubit.state.location.path.isNotEmpty
                        ? cubit.saveCubit.state.location.path
                        : state.metadata.name;
                    PageBookmarkStore.instance.ensureLoaded();

                    final docActionsCluster = <Widget>[
                      BlocSelector<
                        SettingsCubit,
                        ButterflySettings,
                        CameraControlsVisibility
                      >(
                        selector: (s) => s.cameraControlsVisibility,
                        builder: (context, visibility) {
                          final visible = visibility != .hidden;
                          return _buildToolButton(
                            context,
                            tooltip: visible
                                ? 'Ẩn thanh thu phóng'
                                : 'Hiện thanh thu phóng',
                            icon: PhosphorIconsLight.magnifyingGlassPlus,
                            selectedIcon: PhosphorIconsFill.magnifyingGlassPlus,
                            selected: visible,
                            onPressed: () => context
                                .read<SettingsCubit>()
                                .toggleZoomControlsVisibility(),
                          );
                        },
                      ),
                      ListenableBuilder(
                        listenable: PageBookmarkStore.instance,
                        builder: (context, _) {
                          final bookmarked = PageBookmarkStore.instance
                              .isBookmarked(docKey, state.pageName);
                          return _buildToolButton(
                            context,
                            tooltip: bookmarked
                                ? 'Bỏ đánh dấu trang'
                                : 'Đánh dấu trang này',
                            icon: PhosphorIconsLight.bookmarkSimple,
                            selectedIcon: PhosphorIconsFill.bookmarkSimple,
                            selected: bookmarked,
                            onPressed: () => PageBookmarkStore.instance.toggle(
                              docKey,
                              state.pageName,
                            ),
                          );
                        },
                      ),
                      if (editable)
                        _buildQuickAddPageMenu(context, bloc, state),
                      MenuAnchor(
                        alignmentOffset: const Offset(0, 8),
                        style: const MenuStyle(
                          shape: WidgetStatePropertyAll(
                            RoundedRectangleBorder(
                              borderRadius: BorderRadius.all(
                                Radius.circular(MyNoteDesign.popoverRadius),
                              ),
                            ),
                          ),
                        ),
                        menuChildren: buildExportMenuChildren(context),
                        builder: (context, controller, child) =>
                            _buildToolButton(
                              context,
                              tooltip: loc.export,
                              icon: PhosphorIconsLight.export,
                              selected: controller.isOpen,
                              onPressed: () => controller.isOpen
                                  ? controller.close()
                                  : controller.open(),
                            ),
                      ),
                      MainPopupMenu(
                        viewportKey: viewportKey ?? GlobalKey(),
                        isLarge: !isNarrowWidth,
                        icon: PhosphorIconsLight.dotsThreeCircle,
                        iconColor: MyNoteDesign.onBlue,
                      ),
                    ];

                    final allChildren = <Widget>[
                      ...leftCluster,
                      _buildDivider(axis),
                      ...mainToolsCluster,
                      if (mainToolsCluster.isNotEmpty) _buildDivider(axis),
                      ...rightToolsCluster,
                      _buildDivider(axis),
                      ...docActionsCluster,
                    ];

                    if (axis == Axis.vertical) {
                      return Material(
                        color: bgColor,
                        child: SizedBox(
                          width: MyNoteDesign.row2Height,
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: allChildren,
                            ),
                          ),
                        ),
                      );
                    }

                    return Material(
                      color: bgColor,
                      child: SizedBox(
                        height: MyNoteDesign.row2Height,
                        width: double.infinity,
                        child: isNarrowWidth
                            ? SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: allChildren,
                                ),
                              )
                            : Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    ...leftCluster,
                                    _buildDivider(Axis.horizontal),
                                    Expanded(
                                      child: SingleChildScrollView(
                                        scrollDirection: Axis.horizontal,
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            ...mainToolsCluster,
                                            if (mainToolsCluster.isNotEmpty)
                                              _buildDivider(Axis.horizontal),
                                            ...rightToolsCluster,
                                          ],
                                        ),
                                      ),
                                    ),
                                    _buildDivider(Axis.horizontal),
                                    ...docActionsCluster,
                                  ],
                                ),
                              ),
                      ),
                    );
                  },
                ),
          );
        },
      ),
      ),
    );
  }
}
