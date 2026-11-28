import 'dart:ui';

import 'package:butterfly/actions/shortcuts.dart';
import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/dialogs/input.dart';
import 'package:butterfly/helpers/notebook.dart';
import 'package:butterfly/main.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:butterfly/services/document_state.dart';
import 'package:butterfly/settings/data.dart';
import 'package:butterfly/settings/display_calibration.dart';
import 'package:butterfly/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:keybinder/keybinder.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_leap/material_leap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:settings_leap/settings_leap.dart';

part 'pages/behaviors/home.dart';
part 'pages/behaviors/persistence.dart';
part 'pages/data.dart';
part 'pages/general.dart';
part 'pages/inputs.dart';
part 'pages/personalization.dart';
part 'pages/view.dart';

final settingsTree = SettingsLeapTree<ButterflySettings>({
  'general': _generalSettingsPage,
  'view': _viewSettingsPage,
  'personalization': _personalizationSettingsPage,
  'inputs': _inputsSettingsPage,
  'behaviors': _behaviorsSettingsPage,
  'data': _dataSettingsPage,
});

void _resetSettingsPage(
  BuildContext context,
  ButterflySettings Function(
    ButterflySettings current,
    ButterflySettings defaults,
  )
  reset,
) {
  context.read<SettingsCubit>().resetSettings(reset);
}

void openSettingsPage(BuildContext context, String id) {
  if (!SettingsLeapDialogNavigator.maybePush(
    context,
    SettingsDetailsPage(id: id, inView: true),
  )) {
    context.push('/settings/${id.replaceAll('.', '/')}');
  }
}

class SettingsPage extends StatelessWidget {
  final bool inView;
  const SettingsPage({super.key, this.inView = false});

  @override
  Widget build(BuildContext context) {
    final child = BlocBuilder<SettingsCubit, ButterflySettings>(
      builder: (context, state) => SettingsLeapView<ButterflySettings>(
        tree: settingsTree,
        state: state,
        title: (context) => AppLocalizations.of(context).settings,
        searchHint: (context) => AppLocalizations.of(context).search,
        isDialog: inView,
        compactWidth: inView ? 800 : LeapBreakpoints.compact,
        onOpenPage: inView
            ? null
            : (context, id, page, focusedId) {
                context.go(
                  '/settings/${id.replaceAll('.', '/')}',
                  extra: focusedId,
                );
              },
        closeButton: IconButton.outlined(
          icon: const PhosphorIcon(PhosphorIconsLight.x),
          onPressed: () {
            final navigator = Navigator.of(context, rootNavigator: inView);
            if (inView) {
              navigator.pop();
            } else {
              navigator.maybePop();
            }
          },
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        ),
      ),
    );

    if (inView) return child;

    return Scaffold(
      appBar: WindowTitleBar<SettingsCubit, ButterflySettings>(
        title: Text(AppLocalizations.of(context).settings),
        inView: inView,
      ),
      body: child,
    );
  }
}

class SettingsDetailsPage extends StatelessWidget {
  final String id;
  final String? focusedId;
  final bool inView;

  const SettingsDetailsPage({
    super.key,
    required this.id,
    this.focusedId,
    this.inView = false,
  });

  @override
  Widget build(BuildContext context) {
    // Search whole tree for page with id
    SettingsLeapPage<ButterflySettings>? findPage(
      Map<String, SettingsLeapPage<ButterflySettings>> tree,
      String id,
    ) {
      for (final entry in tree.entries) {
        if (entry.key == id) return entry.value;
        final page = findPage(entry.value.children, id);
        if (page != null) return page;
      }
      return null;
    }

    final page = settingsTree.pageById(id) ?? findPage(settingsTree.pages, id);
    if (page == null) {
      return Scaffold(
        appBar: inView
            ? AppBar(title: Text(AppLocalizations.of(context).settings))
            : WindowTitleBar<SettingsCubit, ButterflySettings>(
                title: Text(AppLocalizations.of(context).settings),
              ),
        body: Center(child: Text(AppLocalizations.of(context).error)),
      );
    }
    return BlocBuilder<SettingsCubit, ButterflySettings>(
      builder: (context, state) => SettingsLeapGeneratedPage<ButterflySettings>(
        page: page,
        pageId: id,
        focusedId: focusedId,
        state: state,
        inView: inView,
        cardMargin: settingsCardMargin,
        cardPadding: settingsCardPadding,
        sectionTitlePadding: settingsCardTitlePadding,
      ),
    );
  }
}

PreferredSizeWidget _butterflyAppBar(
  BuildContext context,
  ButterflySettings state,
  bool inView,
  Widget title,
  List<Widget>? actions,
) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final barColor = isDark
      ? MyNoteDesign.primaryBlueDarkMode
      : MyNoteDesign.primaryBlue;
  return inView
      ? AppBar(
          title: title,
          backgroundColor: barColor,
          foregroundColor: MyNoteDesign.onBlue,
          iconTheme: const IconThemeData(color: MyNoteDesign.onBlue),
          actions: actions ?? const [],
        )
      : WindowTitleBar<SettingsCubit, ButterflySettings>(
          title: title,
          actions: actions ?? const [],
        );
}
