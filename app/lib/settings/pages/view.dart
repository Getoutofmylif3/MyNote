part of '../home.dart';

final _viewSettingsPage = SettingsLeapPage<ButterflySettings>(
  displayName: (context) => AppLocalizations.of(context).view,
  icon: PhosphorIconsLight.eye,
  appBarBuilder: _butterflyAppBar,
  onReset: (context, state) => _resetSettingsPage(
    context,
    (current, defaults) => current.copyWith(
      cameraControlsVisibility: defaults.cameraControlsVisibility,
      rotationDisplay: defaults.rotationDisplay,
      zoomPanelControls: defaults.zoomPanelControls,
      zoomPosition: defaults.zoomPosition,
      useCalibratedZoom: defaults.useCalibratedZoom,
      propertyPosition: defaults.propertyPosition,
      toolbarPosition: defaults.toolbarPosition,
      toolbarSize: defaults.toolbarSize,
      toolbarRows: defaults.toolbarRows,
      navigationRail: defaults.navigationRail,
      navigatorPosition: defaults.navigatorPosition,
      optionsPanelPosition: defaults.optionsPanelPosition,
      simpleToolbarVisibility: defaults.simpleToolbarVisibility,
      showNavigatorPreviews: defaults.showNavigatorPreviews,
      showThumbnails: defaults.showThumbnails,
      hideExtension: defaults.hideExtension,
      notebookMode: defaults.notebookMode,
      notebookPaperPreset: defaults.notebookPaperPreset,
      notebookLandscape: defaults.notebookLandscape,
      notebookPaperTemplate: defaults.notebookPaperTemplate,
      notebookCameraMargin: defaults.notebookCameraMargin,
      showNotebookFrameInCanvas: defaults.showNotebookFrameInCanvas,
    ),
  ),
  sections: {
    'interface': SettingsLeapSection(
      settings: [
        SettingsLeapCustomSetting(
          id: 'displayCalibration',
          enabled: (context, state) => state.hasFlag('calibratedZoom'),
          displayName: (context) =>
              AppLocalizations.of(context).calibrateDisplay,
          builder: (context, state) => const DisplayCalibrationSetting(),
        ),
        SettingsLeapEnumSetting(
          id: 'zoomControl',
          displayName: (context) => AppLocalizations.of(context).zoomControl,
          hintBuilder: (context) =>
              AppLocalizations.of(context).cameraControlsVisibilityDescription,
          icon: PhosphorIconsLight.magnifyingGlass,
          values: CameraControlsVisibility.values,
          read: (state) => state.cameraControlsVisibility,
          write: (context, value) => context
              .read<SettingsCubit>()
              .changeCameraControlsVisibility(value),
          valueLabel: (context, value) => value.getLocalizedName(context),
        ),
        SettingsLeapEnumSetting(
          id: 'zoomPosition',
          displayName: (context) => AppLocalizations.of(context).zoomPosition,
          icon: PhosphorIconsLight.arrowsOutCardinal,
          values: ZoomPosition.values,
          read: (state) => state.zoomPosition,
          write: (context, value) =>
              context.read<SettingsCubit>().changeZoomPosition(value),
          valueLabel: (context, value) => value.getLocalizedName(context),
        ),
        SettingsLeapMultiSelectSetting<ButterflySettings, ZoomPanelControls>(
          id: 'zoomPanelControls',
          displayName: (context) =>
              AppLocalizations.of(context).zoomPanelControls,
          hintBuilder: (context) =>
              AppLocalizations.of(context).zoomPanelControlsDescription,
          icon: PhosphorIconsLight.slidersHorizontal,
          options: [
            SettingsLeapOption(
              id: 'slider',
              value: ZoomPanelControls.slider,
              displayName: (context) =>
                  AppLocalizations.of(context).zoomPanelSlider,
            ),
            SettingsLeapOption(
              id: 'input',
              value: ZoomPanelControls.input,
              displayName: (context) =>
                  AppLocalizations.of(context).zoomPanelInput,
            ),
            SettingsLeapOption(
              id: 'buttons',
              value: ZoomPanelControls.buttons,
              displayName: (context) =>
                  AppLocalizations.of(context).zoomPanelButtons,
            ),
          ],
          read: (state) => {
            if (state.zoomPanelControls.showSlider) ZoomPanelControls.slider,
            if (state.zoomPanelControls.showInput) ZoomPanelControls.input,
            if (state.zoomPanelControls.showButtons) ZoomPanelControls.buttons,
          },
          write: (context, values) =>
              context.read<SettingsCubit>().changeZoomPanelControls(
                ZoomPanelControls.none.copyWith(
                  showSlider: values.contains(ZoomPanelControls.slider),
                  showInput: values.contains(ZoomPanelControls.input),
                  showButtons: values.contains(ZoomPanelControls.buttons),
                ),
              ),
          emptySelectionLabel: (context) =>
              AppLocalizations.of(context).zoomPanelResetOnly,
        ),
        SettingsLeapEnumSetting(
          id: 'rotationDisplay',
          displayName: (context) =>
              AppLocalizations.of(context).rotationDisplay,
          hintBuilder: (context) =>
              AppLocalizations.of(context).rotationDisplayDescription,
          icon: PhosphorIconsLight.arrowClockwise,
          values: RotationDisplay.values,
          read: (state) => state.rotationDisplay,
          write: (context, value) =>
              context.read<SettingsCubit>().changeRotationDisplay(value),
          valueLabel: (context, value) => value.getLocalizedName(context),
        ),
        SettingsLeapEnumSetting(
          displayName: (context) => AppLocalizations.of(context).properties,
          hintBuilder: (context) =>
              AppLocalizations.of(context).propertiesDescription,
          icon: PhosphorIconsLight.sliders,
          values: ZoomPosition.values,
          read: (state) => state.propertyPosition,
          write: (context, value) =>
              context.read<SettingsCubit>().changePropertyPosition(value),
          valueLabel: (context, value) => value.getLocalizedName(context),
        ),
        SettingsLeapEnumSetting(
          displayName: (context) =>
              AppLocalizations.of(context).toolbarPosition,
          icon: PhosphorIconsLight.toolbox,
          values: ToolbarPosition.values,
          read: (state) => state.toolbarPosition,
          write: (context, value) =>
              context.read<SettingsCubit>().changeToolbarPosition(value),
          valueLabel: (context, value) => value.getLocalizedName(context),
        ),
        SettingsLeapEnumSetting(
          displayName: (context) => AppLocalizations.of(context).toolbarSize,
          icon: PhosphorIconsLight.toolbox,
          values: ToolbarSize.values,
          read: (state) => state.toolbarSize,
          write: (context, value) =>
              context.read<SettingsCubit>().changeToolbarSize(value),
          valueLabel: (context, value) => value.getLocalizedName(context),
        ),
        SettingsLeapCustomSetting(
          displayName: (context) => AppLocalizations.of(context).toolbarRows,
          builder: _toolbarRowsSetting,
        ),
        SettingsLeapAdvancedSwitchSetting<ButterflySettings, NavigatorPosition>(
          id: 'navigationRail',
          displayName: (context) => AppLocalizations.of(context).navigationRail,
          hintBuilder: (context) =>
              AppLocalizations.of(context).navigationRailDescription,
          icon: PhosphorIconsLight.sidebar,
          options: [
            for (final value in NavigatorPosition.values)
              SettingsLeapOption(
                id: value.name,
                value: value,
                displayName: (context) =>
                    _navigatorPositionName(context, value),
              ),
          ],
          readEnabled: (state) => state.navigationRail,
          writeEnabled: (context, value) =>
              context.read<SettingsCubit>().changeNavigationRail(value),
          read: (state) => state.navigatorPosition,
          write: (context, value) =>
              context.read<SettingsCubit>().changeNavigatorPosition(value),
        ),
        SettingsLeapEnumSetting(
          displayName: (context) =>
              AppLocalizations.of(context).optionsPanelPosition,
          hintBuilder: (context) =>
              AppLocalizations.of(context).optionsPanelPositionDescription,
          icon: PhosphorIconsLight.archive,
          values: OptionsPanelPosition.values,
          read: (state) => state.optionsPanelPosition,
          write: (context, value) =>
              context.read<SettingsCubit>().changeOptionsPanelPosition(value),
          valueLabel: (context, value) => value.getLocalizedName(context),
        ),
        SettingsLeapEnumSetting(
          displayName: (context) =>
              AppLocalizations.of(context).simpleToolbarVisibility,
          hintBuilder: (context) =>
              AppLocalizations.of(context).simpleToolbarVisibilityDescription,
          icon: PhosphorIconsLight.cursorText,
          values: SimpleToolbarVisibility.values,
          read: (state) => state.simpleToolbarVisibility,
          write: (context, value) => context
              .read<SettingsCubit>()
              .changeSimpleToolbarVisibility(value),
          valueLabel: (context, value) => value.getLocalizedName(context),
        ),
        SettingsLeapBoolSetting(
          displayName: (context) =>
              AppLocalizations.of(context).showNavigatorPreviews,
          hintBuilder: (context) =>
              AppLocalizations.of(context).showNavigatorPreviewsDescription,
          icon: PhosphorIconsLight.imageSquare,
          read: (state) => state.showNavigatorPreviews,
          write: (context, value) =>
              context.read<SettingsCubit>().changeShowNavigatorPreviews(value),
        ),
      ],
    ),
    'home': SettingsLeapSection(
      displayName: (context) => AppLocalizations.of(context).home,
      settings: [
        SettingsLeapBoolSetting(
          displayName: (context) => AppLocalizations.of(context).showThumbnails,
          icon: PhosphorIconsLight.image,
          read: (state) => state.showThumbnails,
          write: (context, value) =>
              context.read<SettingsCubit>().changeShowThumbnails(value),
        ),
        SettingsLeapBoolSetting(
          displayName: (context) =>
              AppLocalizations.of(context).hideFileExtension,
          icon: PhosphorIconsLight.fileText,
          read: (state) => state.hideExtension,
          write: (context, value) =>
              context.read<SettingsCubit>().changeHideExtension(value),
        ),
      ],
    ),
    'notebook': SettingsLeapSection(
      displayName: (context) => 'Chế độ sổ',
      settings: [
        SettingsLeapBoolSetting(
          id: 'notebookMode',
          displayName: (context) => 'Mở tài liệu ở Chế độ sổ',
          hintBuilder: (context) =>
              'Hiển thị từng trang trong khung giấy cố định, khoá xoay và tự vừa khung trang.',
          icon: PhosphorIconsLight.bookOpen,
          read: (state) => state.notebookMode,
          write: (context, value) =>
              context.read<SettingsCubit>().changeNotebookMode(value),
        ),
        SettingsLeapEnumSetting<ButterflySettings, AreaSizePreset>(
          id: 'notebookPaperPreset',
          displayName: (context) => 'Khổ giấy mặc định',
          icon: PhosphorIconsLight.file,
          values: kNotebookPaperPresets,
          read: (state) => parseNotebookPaperPreset(state.notebookPaperPreset),
          write: (context, value) => context
              .read<SettingsCubit>()
              .changeNotebookPaperPreset(value.name),
          valueLabel: (context, value) => value.label,
        ),
        SettingsLeapBoolSetting(
          id: 'notebookLandscape',
          displayName: (context) => 'Hướng giấy ngang mặc định',
          icon: PhosphorIconsLight.rectangle,
          read: (state) => state.notebookLandscape,
          write: (context, value) =>
              context.read<SettingsCubit>().changeNotebookLandscape(value),
        ),
        SettingsLeapEnumSetting<ButterflySettings, PatternTemplate>(
          id: 'notebookPaperTemplate',
          displayName: (context) => 'Mẫu giấy mặc định',
          icon: PhosphorIconsLight.gridFour,
          values: kNotebookPaperTemplates,
          read: (state) =>
              parseNotebookPaperTemplate(state.notebookPaperTemplate),
          write: (context, value) => context
              .read<SettingsCubit>()
              .changeNotebookPaperTemplate(value.name),
          valueLabel: (context, value) => notebookPaperTemplateLabel(value),
        ),
        SettingsLeapCustomSetting(
          id: 'notebookCameraMargin',
          displayName: (context) => 'Khoảng lề quanh trang (dp)',
          builder: _notebookCameraMarginSetting,
        ),
        SettingsLeapBoolSetting(
          id: 'showNotebookFrameInCanvas',
          displayName: (context) => 'Hiện khung trang mờ trong Canvas',
          hintBuilder: (context) =>
              'Hiển thị viền nét đứt đánh dấu khổ trang sổ khi chuyển sang Canvas vô hạn.',
          icon: PhosphorIconsLight.frameCorners,
          read: (state) => state.showNotebookFrameInCanvas,
          write: (context, value) => context
              .read<SettingsCubit>()
              .changeShowNotebookFrameInCanvas(value),
        ),
      ],
    ),
  },
);

Widget _notebookCameraMarginSetting(
  BuildContext context,
  ButterflySettings state,
) {
  return ExactSlider(
    header: const Text('Khoảng lề quanh trang (dp)'),
    leading: const PhosphorIcon(PhosphorIconsLight.arrowsOutLineHorizontal),
    value: state.notebookCameraMargin.clamp(
      kMinNotebookCameraMargin,
      kMaxNotebookCameraMargin,
    ),
    min: kMinNotebookCameraMargin,
    max: kMaxNotebookCameraMargin,
    sliderStep: 4,
    defaultValue: kDefaultNotebookCameraMargin,
    fractionDigits: 0,
    onChangeEnd: (value) =>
        context.read<SettingsCubit>().changeNotebookCameraMargin(value),
  );
}

Widget _imageScaleSetting(BuildContext context, ButterflySettings state) {
  return ExactSlider(
    header: Text(AppLocalizations.of(context).imageScale),
    leading: const PhosphorIcon(PhosphorIconsLight.frameCorners),
    value: state.imageScale * 100,
    min: 0,
    max: 100,
    sliderStep: 1,
    defaultValue: 50,
    fractionDigits: 0,
    onChangeEnd: (value) =>
        context.read<SettingsCubit>().changeImageScale(value / 100),
  );
}

void _openPersistenceSettings(BuildContext context) =>
    openSettingsPage(context, 'behaviors.persistence');

Widget _toolbarRowsSetting(BuildContext context, ButterflySettings state) {
  return ExactSlider(
    header: Text(AppLocalizations.of(context).toolbarRows),
    value: state.toolbarRows.toDouble(),
    leading: const PhosphorIcon(PhosphorIconsLight.rows),
    defaultValue: 1,
    min: 1,
    max: 4,
    sliderStep: 1,
    fractionDigits: 0,
    headerWidth: 250,
    divide: true,
    onChangeEnd: (value) =>
        context.read<SettingsCubit>().changeToolbarRows(value.round()),
  );
}

String _navigatorPositionName(BuildContext context, NavigatorPosition value) =>
    switch (value) {
      .left => AppLocalizations.of(context).left,
      .right => AppLocalizations.of(context).right,
    };
