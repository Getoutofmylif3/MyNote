import 'package:butterfly/actions/new.dart';
import 'package:butterfly/actions/settings.dart';
import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/dialogs/template.dart';
import 'package:butterfly/models/defaults.dart';
import 'package:butterfly/settings/home.dart';
import 'package:butterfly/theme.dart';
import 'package:butterfly/views/files/card.dart';
import 'package:butterfly/views/files/recent.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_leap/material_leap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../main.dart';
import '../files/view.dart';

part 'start.dart';

class HomePage extends StatefulWidget {
  final AssetLocation? selectedAsset;

  const HomePage({super.key, this.selectedAsset});

  @override
  State<HomePage> createState() => _HomePageState();
}

enum _MobileTab { home, files, settings }

enum _LibrarySection { files, favorites, recent, quickstart }

class _HomePageState extends State<HomePage> {
  final GlobalKey<FilesViewState> _filesViewKey = GlobalKey();
  ExternalStorage? _remote;
  _MobileTab _tab = _MobileTab.home;
  _LibrarySection _section = _LibrarySection.files;

  @override
  void initState() {
    super.initState();
    _remote = context.read<SettingsCubit>().state.getDefaultRemote();
  }

  void updateRemote(ExternalStorage? remote) {
    setState(() {
      _remote = remote;
    });
  }

  Widget _buildSidebar(BuildContext context, ButterflySettings settings) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = ColorScheme.of(context);
    final loc = AppLocalizations.of(context);

    Widget navItem({
      required String label,
      required PhosphorIconData icon,
      required PhosphorIconData selectedIcon,
      required bool selected,
      required VoidCallback onTap,
      Color? selectedIconColor,
    }) {
      final activeBg = isDark
          ? colorScheme.secondaryContainer
          : MyNoteDesign.sidebarSelectedBg;
      final fg = isDark ? colorScheme.onSurface : MyNoteDesign.textPrimary;

      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        child: Material(
          color: selected ? activeBg : Colors.transparent,
          borderRadius: const BorderRadius.all(Radius.circular(10)),
          child: InkWell(
            onTap: onTap,
            borderRadius: const BorderRadius.all(Radius.circular(10)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                child: Row(
                  children: [
                    PhosphorIcon(
                      selected ? selectedIcon : icon,
                      size: 21,
                      color: selected ? (selectedIconColor ?? MyNoteDesign.newButtonBlue) : fg,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: fg,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      width: 232,
      decoration: BoxDecoration(
        color: isDark ? colorScheme.surfaceContainerLow : MyNoteDesign.sidebarBg,
        border: Border(
          right: BorderSide(
            color: isDark ? colorScheme.outlineVariant : MyNoteDesign.dividerLight,
          ),
        ),
      ),
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 28, 16, 18),
              child: Text(
                shortApplicationName,
                style: TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  color: isDark ? MyNoteDesign.onBlue : MyNoteDesign.textPrimary,
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 2),
                children: [
                  navItem(
                    label: 'Tài liệu',
                    icon: PhosphorIconsLight.folder,
                    selectedIcon: PhosphorIconsFill.folder,
                    selectedIconColor: const Color(0xFF35A7E8),
                    selected:
                        _section == _LibrarySection.files && _remote == null,
                    onTap: () => setState(() {
                      _section = _LibrarySection.files;
                      _remote = null;
                    }),
                  ),
                  navItem(
                    label: 'Yêu thích',
                    icon: PhosphorIconsLight.bookmarkSimple,
                    selectedIcon: PhosphorIconsFill.bookmarkSimple,
                    selectedIconColor: const Color(0xFFF59E0B),
                    selected: _section == _LibrarySection.favorites,
                    onTap: () => setState(() {
                      _section = _LibrarySection.favorites;
                      _remote = null;
                    }),
                  ),
                  navItem(
                    label: loc.recentFiles,
                    icon: PhosphorIconsLight.clock,
                    selectedIcon: PhosphorIconsFill.clock,
                    selected: _section == _LibrarySection.recent,
                    onTap: () => setState(() {
                      _section = _LibrarySection.recent;
                    }),
                  ),
                  navItem(
                    label: loc.templates,
                    icon: PhosphorIconsLight.squaresFour,
                    selectedIcon: PhosphorIconsFill.squaresFour,
                    selected: _section == _LibrarySection.quickstart,
                    onTap: () => setState(() {
                      _section = _LibrarySection.quickstart;
                    }),
                  ),
                  if (settings.connections.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 16, 6),
                      child: Text(
                        loc.connections,
                        style: TextTheme.of(context).bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    for (final connection in settings.connections)
                      navItem(
                        label: connection.label,
                        icon: PhosphorIconsLight.cloud,
                        selectedIcon: PhosphorIconsFill.cloud,
                        selected:
                            _section == _LibrarySection.files &&
                            _remote?.identifier == connection.identifier,
                        onTap: () => setState(() {
                          _section = _LibrarySection.files;
                          _remote = connection;
                        }),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLibraryMainContent(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF121316) : MyNoteDesign.surfaceLight;

    return Container(
      color: bg,
      child: switch (_section) {
        _LibrarySection.files || _LibrarySection.favorites => SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
          child: FilesView(
            activeAsset: widget.selectedAsset,
            remote: _remote,
            isMobile: false,
            key: _filesViewKey,
            favoritesOnly: _section == _LibrarySection.favorites,
            onOpenSettings: () => openSettings(context),
            onRemoteChanged: (value) => updateRemote(value),
          ),
        ),
        _LibrarySection.recent => SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: loc.settings,
                    icon: const PhosphorIcon(PhosphorIconsLight.gearSix, size: 22),
                    onPressed: () => openSettings(context),
                  ),
                ],
              ),
              Text(
                loc.recentFiles,
                style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 20),
              const RecentFilesView(replace: false, asGrid: true),
            ],
          ),
        ),
        _LibrarySection.quickstart => SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: loc.settings,
                    icon: const PhosphorIcon(PhosphorIconsLight.gearSix, size: 22),
                    onPressed: () => openSettings(context),
                  ),
                ],
              ),
              _QuickstartHomeView(
                remote: _remote,
                isMobile: false,
                onReload: () => setState(
                  () => _filesViewKey.currentState?.reloadFileSystem(),
                ),
              ),
            ],
          ),
        ),
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final showSidebar = size.width >= MyNoteDesign.compactBreakpoint;
    final isMobileLandscape = !showSidebar && size.width > size.height;

    return BlocBuilder<SettingsCubit, ButterflySettings>(
      buildWhen: (previous, current) =>
          previous.connections != current.connections,
      builder: (context, settings) {
        if (showSidebar) {
          return Scaffold(
            body: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildSidebar(context, settings),
                Expanded(child: _buildLibraryMainContent(context)),
              ],
            ),
          );
        }

        final appBar = WindowTitleBar<SettingsCubit, ButterflySettings>(
          title: Text(shortApplicationName),
        );

        return Scaffold(
          bottomNavigationBar: !isMobileLandscape
              ? NavigationBar(
                  destinations: [
                    NavigationDestination(
                      icon: const Icon(PhosphorIconsLight.house),
                      selectedIcon: const Icon(PhosphorIconsFill.house),
                      label: AppLocalizations.of(context).home,
                    ),
                    NavigationDestination(
                      icon: const Icon(
                        PhosphorIconsLight.folder,
                        textDirection: .ltr,
                      ),
                      selectedIcon: const Icon(
                        PhosphorIconsFill.folder,
                        textDirection: .ltr,
                      ),
                      label: AppLocalizations.of(context).files,
                    ),
                    NavigationDestination(
                      icon: const Icon(PhosphorIconsLight.gear),
                      selectedIcon: const Icon(PhosphorIconsFill.gear),
                      label: AppLocalizations.of(context).settings,
                    ),
                  ],
                  onDestinationSelected: (index) {
                    setState(() {
                      _tab = _MobileTab.values[index];
                    });
                  },
                  selectedIndex: _tab.index,
                )
              : null,
          body: Row(
            children: [
              if (isMobileLandscape) ...[
                NavigationRail(
                  destinations: [
                    NavigationRailDestination(
                      icon: const Icon(PhosphorIconsLight.house),
                      selectedIcon: const Icon(PhosphorIconsFill.house),
                      label: Text(AppLocalizations.of(context).home),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(
                        PhosphorIconsLight.folder,
                        textDirection: .ltr,
                      ),
                      selectedIcon: const Icon(
                        PhosphorIconsFill.folder,
                        textDirection: .ltr,
                      ),
                      label: Text(AppLocalizations.of(context).files),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(PhosphorIconsLight.gear),
                      selectedIcon: const Icon(PhosphorIconsFill.gear),
                      label: Text(AppLocalizations.of(context).settings),
                    ),
                  ],
                  onDestinationSelected: (index) {
                    setState(() {
                      _tab = _MobileTab.values[index];
                    });
                  },
                  selectedIndex: _tab.index,
                  labelType: NavigationRailLabelType.selected,
                ),
                const VerticalDivider(width: 1),
              ],
              Expanded(
                child: DefaultTabController(
                  length: 1,
                  child: switch (_tab) {
                    _MobileTab.home => Scaffold(
                      appBar: appBar,
                      body: ListView(
                        padding: const EdgeInsets.all(
                          MyNoteDesign.screenPadding,
                        ),
                        children: [
                          _QuickstartHomeView(
                            remote: _remote,
                            isMobile: true,
                            onReload: () => setState(
                              () => _filesViewKey.currentState
                                  ?.reloadFileSystem(),
                            ),
                          ),
                          const SizedBox(height: 16),
                          const RecentFilesView(replace: false, asGrid: true),
                        ],
                      ),
                    ),
                    _MobileTab.files => FilesView(
                      activeAsset: widget.selectedAsset,
                      remote: _remote,
                      isMobile: true,
                      isPage: true,
                      key: _filesViewKey,
                      onRemoteChanged: (value) => updateRemote(value),
                    ),
                    _MobileTab.settings => SettingsPage(),
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
