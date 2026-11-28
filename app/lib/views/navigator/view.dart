import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/theme.dart';
import 'package:butterfly/views/navigator/files.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import 'constants.dart';
import 'layers.dart';
import 'pages.dart';

enum NavigatorPage {
  pages,
  layers,
  files;

  String getLocalizedName(BuildContext context) => switch (this) {
    .layers => AppLocalizations.of(context).layers,
    .pages => AppLocalizations.of(context).pages,
    .files => AppLocalizations.of(context).files,
  };

  (List<String>, String?) getHelp() => switch (this) {
    .layers => (['layers'], null),
    .pages => (['pages'], null),
    .files => (['storage'], null),
  };

  PhosphorIconData icon({bool filled = false}) => switch (this) {
    .layers => filled ? PhosphorIconsFill.stack : PhosphorIconsLight.stack,
    .pages => filled ? PhosphorIconsFill.bookOpen : PhosphorIconsLight.bookOpen,
    .files => filled ? PhosphorIconsFill.folder : PhosphorIconsLight.folder,
  };
}

class NavigatorView extends StatefulWidget {
  final bool floating;

  const NavigatorView({super.key, this.floating = false});

  @override
  State<NavigatorView> createState() => _NavigatorViewState();
}

class _NavigatorViewState extends State<NavigatorView> {
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = ColorScheme.of(context);
    final bgColor = isDark
        ? MyNoteDesign.surfaceDark
        : MyNoteDesign.surfaceLight;
    final borderColor = isDark
        ? colorScheme.outlineVariant
        : MyNoteDesign.dividerLight;

    return BlocBuilder<SettingsCubit, ButterflySettings>(
      buildWhen: (previous, current) =>
          previous.navigatorPosition != current.navigatorPosition,
      builder: (context, settings) {
        final isLeft = settings.navigatorPosition == .left;
        return Container(
          width: kNavigatorDrawerWidth,
          decoration: BoxDecoration(
            color: bgColor,
            border: widget.floating
                ? Border.all(color: borderColor)
                : Border(
                    right: isLeft
                        ? BorderSide(color: borderColor)
                        : BorderSide.none,
                    left: !isLeft
                        ? BorderSide(color: borderColor)
                        : BorderSide.none,
                  ),
            borderRadius: widget.floating
                ? const BorderRadius.all(
                    Radius.circular(MyNoteDesign.cardRadius),
                  )
                : null,
            boxShadow: widget.floating ? MyNoteDesign.floatingPillShadow : null,
          ),
          margin: widget.floating ? const EdgeInsets.all(8) : EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: const DocumentNavigator(asDialog: false),
        );
      },
    );
  }
}

class DocumentNavigator extends StatefulWidget {
  final bool asDialog;

  const DocumentNavigator({super.key, this.asDialog = false});

  @override
  State<DocumentNavigator> createState() => _DocumentNavigatorState();
}

class _DocumentNavigatorState extends State<DocumentNavigator> {
  @override
  Widget build(BuildContext context) {
    final embedded = context.select<DocumentSaveCubit, bool>(
      (cubit) => cubit.state.embedding != null,
    );
    final tabs = NavigatorPage.values
        .where((page) => !embedded || page != .files)
        .toList();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = ColorScheme.of(context);

    return BlocBuilder<EditorViewCubit, EditorViewState>(
      buildWhen: (previous, current) =>
          previous.navigatorPage != current.navigatorPage,
      builder: (context, viewState) {
        final page = embedded && viewState.navigatorPage == .files
            ? NavigatorPage.pages
            : viewState.navigatorPage;
        final body = switch (page) {
          .layers => const LayersView(),
          .pages => const PagesView(),
          .files => const FilesNavigatorPage(),
        };

        final content = Scaffold(
          key: ValueKey(('navigator', page)),
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            centerTitle: false,
            backgroundColor: Colors.transparent,
            toolbarHeight: 48,
            leading: widget.asDialog
                ? IconButton(
                    icon: const PhosphorIcon(PhosphorIconsLight.x),
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).closeButtonTooltip,
                  )
                : null,
            automaticallyImplyLeading: false,
            title: Text(
              page.getLocalizedName(context),
              style: TextTheme.of(context).titleMedium,
            ),
            actions: [
              if (!widget.asDialog)
                IconButton(
                  icon: const PhosphorIcon(PhosphorIconsLight.x, size: 18),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: () => context.read<EditorViewCubit>().setNavigator(
                    enabled: false,
                  ),
                ),
            ],
          ),
          body: Column(
            children: [
              Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: isDark
                          ? colorScheme.outlineVariant
                          : MyNoteDesign.dividerLight,
                    ),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final tab in tabs)
                      Tooltip(
                        message: tab.getLocalizedName(context),
                        child: Material(
                          color: tab == page
                              ? (isDark
                                    ? MyNoteDesign.primaryBlueDarkMode
                                    : MyNoteDesign.selectedChipBg)
                              : Colors.transparent,
                          borderRadius: const BorderRadius.all(
                            Radius.circular(MyNoteDesign.selectedToolRadius),
                          ),
                          child: InkWell(
                            borderRadius: const BorderRadius.all(
                              Radius.circular(MyNoteDesign.selectedToolRadius),
                            ),
                            onTap: () => context
                                .read<EditorViewCubit>()
                                .setNavigator(page: tab, enabled: true),
                            child: SizedBox(
                              width: 40,
                              height: 40,
                              child: Center(
                                child: PhosphorIcon(
                                  tab.icon(filled: tab == page),
                                  size: 20,
                                  color: tab == page
                                      ? (isDark
                                            ? MyNoteDesign.onBlue
                                            : MyNoteDesign.primaryBlue)
                                      : (isDark
                                            ? colorScheme.onSurfaceVariant
                                            : MyNoteDesign.textSecondary),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: body,
                  ),
                ),
              ),
            ],
          ),
        );
        if (widget.asDialog) {
          return Dialog.fullscreen(child: content);
        }
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: content,
        );
      },
    );
  }
}
