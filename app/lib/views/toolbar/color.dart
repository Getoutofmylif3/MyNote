import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/dialogs/packs/select.dart';
import 'package:butterfly/theme.dart';
import 'package:butterfly/views/toolbar/view.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:material_leap/material_leap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:collection/collection.dart';

import '../../bloc/document_bloc.dart';

enum ColorPickerToolbarAction { delete, pin, eyeDropper }

class ColorToolbarView extends StatefulWidget implements PreferredSizeWidget {
  final SRGBColor color;
  final List<Widget> actions;
  final ValueChanged<SRGBColor> onChanged;
  final void Function(BuildContext)? onEyeDropper;
  final double? strokeWidth;
  final void Function(double)? onStrokeWidthChanged;

  const ColorToolbarView({
    super.key,
    required this.color,
    required this.onChanged,
    this.onEyeDropper,
    this.actions = const [],
    this.strokeWidth,
    this.onStrokeWidthChanged,
  });

  @override
  State<ColorToolbarView> createState() => _ColorToolbarViewState();

  @override
  Size get preferredSize => kToolbarSmall;
}

class _ColorToolbarViewState extends State<ColorToolbarView> {
  late final ButterflyFileSystem _fileSystem;
  final ScrollController _scrollController = .new();
  Future<PackItem<ColorPalette>?>? _colorPalette;

  @override
  void initState() {
    super.initState();
    _fileSystem = context.read<ButterflyFileSystem>();
    _colorPalette = _loadPalette();
  }

  Future<PackItem<ColorPalette>?> _loadPalette() async {
    final settings = context.read<SettingsCubit>().state;
    final location = settings.selectedPalette;
    if (location != null) {
      final packs = await _fileSystem.getCoreAndUserPacks();
      final pack = packs
          .firstWhereOrNull((pack) => pack.$1 == location.namespace)
          ?.$2;
      final palette = pack?.getNamedPalettes().firstWhereOrNull(
        (e) => e.name == location.key,
      );
      if (pack != null && palette != null) {
        return palette.toPack(pack, location.namespace);
      }
    }
    return _fileSystem.findDefaultPalette();
  }

  @override
  void didUpdateWidget(covariant ColorToolbarView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.color != widget.color ||
        oldWidget.onEyeDropper != widget.onEyeDropper ||
        oldWidget.actions != widget.actions) {
      setState(() {});
    }
  }

  Future<void> _updatePalette(
    PackItem<ColorPalette> selected,
    ColorPalette palette,
  ) async {
    var location = selected.location;
    var newPack = selected.pack.setPalette(selected.key, palette);
    await _fileSystem.updatePack(location, newPack);
    setState(() {
      _colorPalette = Future.value(PackItem(location, newPack, palette));
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _addColor(PackItem<ColorPalette>? selected) async {
    final settingsCubit = context.read<SettingsCubit>();
    final response =
        await showDialog<ColorPickerResponse<ColorPickerToolbarAction>>(
          context: context,
          builder: (context) => ColorPicker<ColorPickerToolbarAction>(
            value: widget.color,
            suggested: settingsCubit.state.recentColors,
            secondaryActions: widget.onEyeDropper == null
                ? null
                : (close) => [
                    OutlinedButton(
                      onPressed: () =>
                          close(ColorPickerToolbarAction.eyeDropper),
                      child: Text(AppLocalizations.of(context).eyeDropper),
                    ),
                  ],
            primaryActions: _colorPalette == null
                ? null
                : (close) => [
                    OutlinedButton(
                      onPressed: () => close(ColorPickerToolbarAction.pin),
                      child: Text(AppLocalizations.of(context).pin),
                    ),
                  ],
          ),
        );
    if (response == null) return;
    final srgb = response.toSRGB();
    if (response.action == .eyeDropper) {
      widget.onEyeDropper?.call(context);
      return;
    }
    widget.onChanged(srgb);
    if (response.action != .pin) {
      settingsCubit.addRecentColors(srgb);
      return;
    }
    if (selected != null) {
      _updatePalette(
        selected,
        selected.item.copyWith(
          colors: List<SRGBColor>.from(selected.item.colors)..add(srgb),
        ),
      );
    }
  }

  void _changeColor(
    PackItem<ColorPalette> palette,
    int index,
    SRGBColor value,
  ) async {
    final settingsCubit = context.read<SettingsCubit>();
    final response =
        await showDialog<ColorPickerResponse<ColorPickerToolbarAction>>(
          context: context,
          builder: (context) => ColorPicker<ColorPickerToolbarAction>(
            value: value,
            suggested: settingsCubit.state.recentColors,
            secondaryActions: (close) => [
              OutlinedButton(
                onPressed: () => close(ColorPickerToolbarAction.delete),
                child: Text(AppLocalizations.of(context).delete),
              ),
            ],
          ),
        );
    if (response == null) return;
    if (response.action == .delete) {
      _updatePalette(
        palette,
        palette.item.copyWith(
          colors: List<SRGBColor>.from(palette.item.colors)..removeAt(index),
        ),
      );
    } else {
      _updatePalette(
        palette,
        palette.item.copyWith(
          colors: List<SRGBColor>.from(palette.item.colors)
            ..[index] = response.toSRGB(),
        ),
      );
    }
    widget.onChanged(response.toSRGB());
  }

  @override
  Widget build(BuildContext context) {
    final state = context.read<DocumentBloc>().state;
    if (state is! DocumentLoadSuccess) return const SizedBox.shrink();
    SRGBColor color = widget.color.withValues(a: 255);

    return FutureBuilder<PackItem<ColorPalette>?>(
      future: _colorPalette,
      builder: (context, snapshot) {
        if (snapshot.connectionState == .waiting) {
          return const SizedBox.shrink();
        }
        final selected = snapshot.data;
        final palette = selected?.item ?? ColorPalette();
        return Scrollbar(
          controller: _scrollController,
          child: Directionality(
            textDirection: .ltr,
            child: ListView(
              shrinkWrap: true,
              scrollDirection: .horizontal,
              controller: _scrollController,
              children: [
                if (widget.actions.isNotEmpty) ...[
                  ...widget.actions,
                  const VerticalDivider(),
                ],
                if (widget.strokeWidth != null &&
                    widget.onStrokeWidthChanged != null) ...[
                  ..._buildThicknessPresets(
                    context,
                    widget.strokeWidth!,
                    widget.onStrokeWidthChanged!,
                  ),
                  const SizedBox(height: 24, child: VerticalDivider(width: 12)),
                ],
                if (!palette.colors.contains(color)) ...[
                  _buildSwatch(
                    context,
                    value: widget.color,
                    selected: true,
                    onTap: () => _addColor(selected),
                  ),
                  const SizedBox(height: 24, child: VerticalDivider(width: 12)),
                ],
                if (selected != null) ...[
                  ...List.generate(palette.colors.length, (index) {
                    final value = palette.colors[index];

                    return _buildSwatch(
                      context,
                      value: value,
                      selected: value == color,
                      onTap: () => widget.onChanged(value),
                      onLongPress: () => _changeColor(selected, index, value),
                    );
                  }),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: IconButton(
                      constraints: const BoxConstraints(
                        minWidth: 36,
                        minHeight: 36,
                      ),
                      tooltip: AppLocalizations.of(context).add,
                      onPressed: () => _addColor(selected),
                      icon: const PhosphorIcon(
                        PhosphorIconsLight.plus,
                        size: 20,
                      ),
                    ),
                  ),
                ],
                AspectRatio(
                  aspectRatio: 1,
                  child: IconButton(
                    onPressed: () async {
                      final result = await showDialog<PackItem<ColorPalette>>(
                        context: context,
                        builder: (context) => SelectPackAssetDialog(
                          selected: selected?.location,
                          getItems: (pack) => pack.getNamedPalettes(),
                        ),
                      );

                      if (result == null) return;
                      context.read<SettingsCubit>().changeSelectedPalette(
                        result.location,
                      );
                      setState(() {
                        _colorPalette = Future.value(result);
                      });
                    },
                    icon: const PhosphorIcon(
                      PhosphorIconsLight.package,
                      size: 20,
                    ),
                    tooltip: AppLocalizations.of(context).selectAsset,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  List<Widget> _buildThicknessPresets(
    BuildContext context,
    double currentWidth,
    void Function(double) onChanged,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final chipBg = isDark
        ? MyNoteDesign.primaryBlueDarkMode
        : MyNoteDesign.selectedChipBg;
    final lineColor = isDark ? MyNoteDesign.onBlue : MyNoteDesign.ink;
    const presets = [2.0, 5.0, 10.0];

    return [
      for (var i = 0; i < presets.length; i++)
        Builder(
          builder: (context) {
            final preset = presets[i];
            final selected = (currentWidth - preset).abs() < 1.2;
            return Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Material(
                  color: selected ? chipBg : Colors.transparent,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(MyNoteDesign.selectedToolRadius),
                  ),
                  child: InkWell(
                    borderRadius: const BorderRadius.all(
                      Radius.circular(MyNoteDesign.selectedToolRadius),
                    ),
                    onTap: () => onChanged(preset),
                    child: SizedBox(
                      width: 36,
                      height: 36,
                      child: Center(
                        child: Container(
                          width: 18,
                          height: (i + 1) * 2.0,
                          decoration: BoxDecoration(
                            color: selected
                                ? MyNoteDesign.primaryBlue
                                : lineColor,
                            borderRadius: const BorderRadius.all(
                              Radius.circular(MyNoteDesign.pillRadius),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
    ];
  }

  Widget _buildSwatch(
    BuildContext context, {
    required SRGBColor value,
    required bool selected,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
  }) {
    final flutterColor = Color(value.value);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: GestureDetector(
          onSecondaryTap: onLongPress,
          onLongPress: onLongPress,
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: Container(
              width: 28,
              height: 28,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected
                      ? MyNoteDesign.selectionBlue
                      : MyNoteDesign.dividerLight,
                  width: selected ? 2.5 : 1,
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: flutterColor,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
