import 'dart:math' as math;

import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/helpers/notebook.dart';
import 'package:butterfly/services/tool_preferences.dart';
import 'package:butterfly/theme.dart';
import 'package:butterfly/visualizer/tool.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

const kToolbarSmall = Size.fromHeight(MyNoteDesign.floatingPillHeight);
const kToolbarLarge = Size.fromHeight(72.0);

enum _PenTipStyle { fountain, ballpoint, brush }

/// GoodNotes Floating Active Tool Sub-toolbar Pill
/// (`02-document-view-tabs-toolbar.png`, `07-active-tool-menu-pen.jpg`,
/// `13-android-galaxy-canvas-pen-menu.jpg`, `14-pen-color-picker.png`,
/// `15-pen-settings.webp`, `17-eraser-settings.jpg`, `18-eraser-advanced-settings.png`,
/// `22-highlighter.webp`, `26-text-styling.webp`).
class ToolbarView extends StatefulWidget {
  final bool edgeAttached;

  const ToolbarView({super.key, this.edgeAttached = false});

  @override
  State<ToolbarView> createState() => _ToolbarViewState();
}

class _ToolbarViewState extends State<ToolbarView> {
  bool get _eraserAutoDeselect =>
      GlobalToolPreferencesService.instance.eraserAutoDeselect;
  set _eraserAutoDeselect(bool value) =>
      GlobalToolPreferencesService.instance.setEraserAutoDeselect(value);
  int? _previousNonEraserToolIndex;
  int _lastElementCount = -1;

  _PenTipStyle _inferPenTipStyle(PenProperty prop) {
    if (prop.thinning <= 0.15) return _PenTipStyle.ballpoint;
    if (prop.thinning >= 0.72) return _PenTipStyle.brush;
    return _PenTipStyle.fountain;
  }

  PenProperty _applyPenTipStyle(PenProperty prop, _PenTipStyle style) =>
      switch (style) {
        _PenTipStyle.fountain => prop.copyWith(
          thinning: 0.55,
          smoothing: 0.5,
          streamline: 0.45,
        ),
        _PenTipStyle.ballpoint => prop.copyWith(
          thinning: 0.0,
          smoothing: 0.65,
          streamline: 0.5,
        ),
        _PenTipStyle.brush => prop.copyWith(
          thinning: 0.85,
          smoothing: 0.6,
          streamline: 0.6,
        ),
      };

  Future<void> _openGoodNotesColorPicker(
    BuildContext context, {
    required SRGBColor initialColor,
    required bool isHighlighter,
    required ValueChanged<SRGBColor> onSelected,
  }) async {
    final picked = await showDialog<SRGBColor>(
      context: context,
      builder: (dialogCtx) => _GoodNotesColorPickerDialog(
        initialColor: initialColor,
        isHighlighter: isHighlighter,
      ),
    );
    if (picked != null) {
      onSelected(picked);
    }
  }

  Future<void> _openPenSettingsPopover(
    BuildContext context,
    DocumentBloc bloc,
    PenTool penTool,
  ) async {
    final isHighlighter = isHighlighterTool(penTool);
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => _GoodNotesPenSettingsDialog(
        initialTool: penTool,
        isHighlighter: isHighlighter,
        onChanged: (updated) {
          GlobalToolPreferencesService.instance.saveSingleTool(updated);
          bloc.add(ToolsChanged([updated]));
        },
      ),
    );
  }

  Future<void> _openEraserSettingsPopover(
    BuildContext context,
    DocumentBloc bloc,
    DocumentLoadSuccess state,
    EraserTool eraserTool,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => _GoodNotesEraserSettingsDialog(
        initialTool: eraserTool,
        autoDeselect: _eraserAutoDeselect,
        onAutoDeselectChanged: (v) => setState(() => _eraserAutoDeselect = v),
        onChanged: (updated) {
          GlobalToolPreferencesService.instance.saveSingleTool(updated);
          bloc.add(ToolsChanged([updated]));
        },
        onClearPage: () {
          final ids = state.page.content.map((e) => e.id).nonNulls.toList();
          if (ids.isEmpty) return;
          bloc.add(ElementsRemoved(ids, pageName: state.pageName));
          bloc.delayedBake();
        },
      ),
    );
  }

  Future<void> _openStrokeWidthPopover(
    BuildContext context, {
    required PenTool penTool,
    required bool isHighlighter,
    required void Function(PenTool) updatePen,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => _StrokeWidthFineTuneDialog(
        penTool: penTool,
        isHighlighter: isHighlighter,
        onChanged: updatePen,
      ),
    );
  }

  Widget _buildStrokeWidthSlider({
    required BuildContext context,
    required PenTool penTool,
    required bool isHighlighter,
    required bool isDark,
    required Color fgColor,
    required void Function(PenTool) updatePen,
  }) {
    final minW = isHighlighter ? 4.0 : 0.5;
    final maxW = isHighlighter ? 60.0 : 30.0;
    final currentWidth = penTool.property.strokeWidth.clamp(minW, maxW);
    final displayVal = currentWidth % 1 == 0
        ? currentWidth.toInt().toString()
        : currentWidth.toStringAsFixed(1);
    final previewColor = penTool.property.paint.previewColor;
    final dotColor = isHighlighter
        ? Color(0xFF000000 | (previewColor.value & 0x00FFFFFF))
        : Color(previewColor.value);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Live stroke dot preview
        Tooltip(
          message: 'Kích thước: $displayVal pt (Chạm để tinh chỉnh)',
          child: InkWell(
            borderRadius: BorderRadius.circular(99),
            onTap: () => _openStrokeWidthPopover(
              context,
              penTool: penTool,
              isHighlighter: isHighlighter,
              updatePen: updatePen,
            ),
            child: SizedBox(
              width: 26,
              height: 26,
              child: Center(
                child: Container(
                  width: (currentWidth * (isHighlighter ? 0.35 : 0.75))
                      .clamp(3.0, 22.0),
                  height: (currentWidth * (isHighlighter ? 0.35 : 0.75))
                      .clamp(3.0, 22.0),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: dotColor,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 2,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 2),
        // Thanh kéo trượt kích thước (Slider)
        Tooltip(
          message: 'Kéo để chỉnh size nét bút ($displayVal pt)',
          child: SizedBox(
            width: 120,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3.5,
                thumbShape:
                    const RoundSliderThumbShape(enabledThumbRadius: 7.0),
                overlayShape:
                    const RoundSliderOverlayShape(overlayRadius: 14.0),
                activeTrackColor: MyNoteDesign.selectionBlue,
                inactiveTrackColor: isDark
                    ? const Color(0xFF3F424A)
                    : const Color(0xFFD1D5DB),
                thumbColor: MyNoteDesign.selectionBlue,
              ),
              child: Slider(
                value: currentWidth,
                min: minW,
                max: maxW,
                onChanged: (val) {
                  final rounded = (val * 10).round() / 10.0;
                  updatePen(
                    penTool.copyWith(
                      property:
                          penTool.property.copyWith(strokeWidth: rounded),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(width: 2),
        // Nhãn số pt (chạm để mở popover)
        Tooltip(
          message: 'Chạm để nhập số đo chính xác',
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => _openStrokeWidthPopover(
              context,
              penTool: penTool,
              isHighlighter: isHighlighter,
              updatePen: updatePen,
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF2C2E33)
                    : const Color(0xFFEFF1F5),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF404249)
                      : const Color(0xFFE2E4E9),
                  width: 0.8,
                ),
              ),
              child: Text(
                '$displayVal pt',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: isDark ? MyNoteDesign.onBlue : MyNoteDesign.ink,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEraserWidthSlider({
    required BuildContext context,
    required EraserTool eraserTool,
    required bool isDark,
    required Color fgColor,
    required ValueChanged<EraserTool> onChanged,
  }) {
    final currentWidth = eraserTool.strokeWidth.clamp(4.0, 60.0);
    final displayVal = currentWidth % 1 == 0
        ? currentWidth.toInt().toString()
        : currentWidth.toStringAsFixed(1);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: 'Kích thước tẩy: $displayVal px',
          child: Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            child: Container(
              width: (currentWidth * 0.35).clamp(4.0, 20.0),
              height: (currentWidth * 0.35).clamp(4.0, 20.0),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isDark
                    ? Colors.white.withValues(alpha: 0.25)
                    : const Color(0xFFD1D5DB),
                border: Border.all(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.6)
                      : Colors.grey.shade600,
                  width: 1.2,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 2),
        SizedBox(
          width: 90,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3.5,
              thumbShape:
                  const RoundSliderThumbShape(enabledThumbRadius: 6.5),
              overlayShape:
                  const RoundSliderOverlayShape(overlayRadius: 13.0),
              activeTrackColor: MyNoteDesign.selectionBlue,
              inactiveTrackColor: isDark
                  ? const Color(0xFF3F424A)
                  : const Color(0xFFD1D5DB),
              thumbColor: MyNoteDesign.selectionBlue,
            ),
            child: Slider(
              value: currentWidth,
              min: 4.0,
              max: 60.0,
              onChanged: (val) {
                final rounded = (val * 10).round() / 10.0;
                onChanged(eraserTool.copyWith(strokeWidth: rounded));
              },
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          decoration: BoxDecoration(
            color: isDark
                ? const Color(0xFF2C2E33)
                : const Color(0xFFEFF1F5),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            '$displayVal px',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: isDark ? MyNoteDesign.onBlue : MyNoteDesign.ink,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPenPill(
    BuildContext context,
    DocumentBloc bloc,
    PenTool penTool,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final chipBg = isDark
        ? MyNoteDesign.primaryBlueDarkMode
        : MyNoteDesign.selectedChipBg;
    final fgColor = isDark ? MyNoteDesign.onBlue : MyNoteDesign.ink;
    final isHighlighter = isHighlighterTool(penTool);
    final currentTip = _inferPenTipStyle(penTool.property);
    final currentColor = penTool.property.paint.previewColor;
    final widths = isHighlighter ? const [12.0, 20.0, 32.0] : const [2.0, 5.0, 10.0];

    void updatePen(PenTool updated) {
      GlobalToolPreferencesService.instance.saveSingleTool(updated);
      bloc.add(ToolsChanged([updated]));
    }

    Widget tipButton({
      required _PenTipStyle style,
      required String tooltip,
      required PhosphorIconData icon,
    }) {
      final selected = currentTip == style;
      return Tooltip(
        message: tooltip,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Material(
            color: selected ? chipBg : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () {
                if (selected) {
                  _openPenSettingsPopover(context, bloc, penTool);
                } else {
                  updatePen(
                    penTool.copyWith(
                      property: _applyPenTipStyle(penTool.property, style),
                    ),
                  );
                }
              },
              child: SizedBox(
                width: 40,
                height: 40,
                child: Center(
                  child: PhosphorIcon(
                    icon,
                    size: 20,
                    color: selected ? MyNoteDesign.primaryBlue : fgColor,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!isHighlighter) ...[
            tipButton(
              style: _PenTipStyle.fountain,
              tooltip: 'Bút máy (Fountain Pen)',
              icon: PhosphorIconsLight.penNib,
            ),
            tipButton(
              style: _PenTipStyle.ballpoint,
              tooltip: 'Bút bi (Ballpoint Pen)',
              icon: PhosphorIconsLight.pencilSimple,
            ),
            tipButton(
              style: _PenTipStyle.brush,
              tooltip: 'Bút lông (Brush Pen)',
              icon: PhosphorIconsLight.paintBrush,
            ),
            const SizedBox(height: 24, child: VerticalDivider(width: 12)),
          ] else ...[
            Tooltip(
              message: 'Cài đặt Bút nhớ dòng',
              child: Material(
                color: chipBg,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _openPenSettingsPopover(context, bloc, penTool),
                  child: const SizedBox(
                    width: 40,
                    height: 40,
                    child: Center(
                      child: PhosphorIcon(
                        PhosphorIconsFill.highlighter,
                        size: 20,
                        color: MyNoteDesign.primaryBlue,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24, child: VerticalDivider(width: 12)),
          ],
          // 3 stroke width presets (`02-document-view-tabs-toolbar.png`)
          for (var i = 0; i < widths.length; i++)
            Builder(
              builder: (context) {
                final w = widths[i];
                final selected =
                    (penTool.property.strokeWidth - w).abs() <
                    (isHighlighter ? 3.5 : 1.5);
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Material(
                    color: selected
                        ? (isDark
                              ? MyNoteDesign.primaryBlueDarkMode
                              : const Color(0xFFE5E7EB))
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        if (selected) {
                          _openStrokeWidthPopover(
                            context,
                            penTool: penTool,
                            isHighlighter: isHighlighter,
                            updatePen: updatePen,
                          );
                        } else {
                          updatePen(
                            penTool.copyWith(
                              property:
                                  penTool.property.copyWith(strokeWidth: w),
                            ),
                          );
                        }
                      },
                      child: SizedBox(
                        width: 38,
                        height: 38,
                        child: Center(
                          child: Container(
                            width: 18,
                            height: (i + 1) * (isHighlighter ? 3.0 : 2.0),
                            decoration: BoxDecoration(
                              color: fgColor,
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          const SizedBox(height: 24, child: VerticalDivider(width: 12)),
          // Thanh kéo chỉnh size nét bút trực tiếp
          _buildStrokeWidthSlider(
            context: context,
            penTool: penTool,
            isHighlighter: isHighlighter,
            isDark: isDark,
            fgColor: fgColor,
            updatePen: updatePen,
          ),
          const SizedBox(height: 24, child: VerticalDivider(width: 12)),
          // Quick round swatches from active palette + Color Wheel button
          ListenableBuilder(
            listenable: GlobalToolPreferencesService.instance,
            builder: (context, _) {
              final quickColors = GlobalToolPreferencesService.instance
                  .quickColorsFor(isHighlighter: isHighlighter);
              final activePaletteColor = Color(
                isHighlighter
                    ? (0xFF000000 | (currentColor.value & 0x00FFFFFF))
                    : currentColor.value,
              );
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final swatch in quickColors)
                    Builder(
                      builder: (context) {
                        final isSelected =
                            (currentColor.r == swatch.r &&
                            currentColor.g == swatch.g &&
                            currentColor.b == swatch.b);
                        final flutterCol = Color(
                          isHighlighter
                              ? (0xFF000000 | (swatch.value & 0x00FFFFFF))
                              : swatch.value,
                        );
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: GestureDetector(
                            onTap: () {
                              if (isSelected) {
                                _openGoodNotesColorPicker(
                                  context,
                                  initialColor: currentColor,
                                  isHighlighter: isHighlighter,
                                  onSelected: (picked) => updatePen(
                                    penTool.copyWith(
                                      property: penTool.property.copyWith(
                                        paint: ElementPaint.solid(
                                          color: picked,
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              } else {
                                updatePen(
                                  penTool.copyWith(
                                    property: penTool.property.copyWith(
                                      paint: ElementPaint.solid(color: swatch),
                                    ),
                                  ),
                                );
                              }
                            },
                            child: Container(
                              width: 32,
                              height: 32,
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isSelected
                                    ? (isDark
                                          ? Colors.white.withValues(alpha: 0.18)
                                          : const Color(0xFFE5E7EB))
                                    : Colors.transparent,
                              ),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: flutterCol,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.black.withValues(alpha: 0.14),
                                    width: 0.8,
                                  ),
                                ),
                                child: isSelected
                                    ? Center(
                                        child: PhosphorIcon(
                                          PhosphorIconsBold.caretDown,
                                          size: 11,
                                          color:
                                              ThemeData.estimateBrightnessForColor(
                                                    flutterCol,
                                                  ) ==
                                                  Brightness.dark
                                              ? Colors.white
                                              : Colors.black87,
                                        ),
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  // Exposed Color Wheel & Custom Palettes button
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Tooltip(
                      message: 'Bánh xe màu & Bảng màu riêng',
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => _openGoodNotesColorPicker(
                          context,
                          initialColor: currentColor,
                          isHighlighter: isHighlighter,
                          onSelected: (picked) => updatePen(
                            penTool.copyWith(
                              property: penTool.property.copyWith(
                                paint: ElementPaint.solid(color: picked),
                              ),
                            ),
                          ),
                        ),
                        child: Container(
                          width: 32,
                          height: 32,
                          padding: const EdgeInsets.all(3),
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: SweepGradient(
                              colors: [
                                Color(0xFFFF3B30),
                                Color(0xFFFF9500),
                                Color(0xFFFFCC00),
                                Color(0xFF34C759),
                                Color(0xFF00C7BE),
                                Color(0xFF007AFF),
                                Color(0xFFAF52DE),
                                Color(0xFFFF3B30),
                              ],
                            ),
                          ),
                          child: Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isDark
                                  ? const Color(0xFF1F2126)
                                  : Colors.white,
                            ),
                            padding: const EdgeInsets.all(3),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: activePaletteColor,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 24, child: VerticalDivider(width: 12)),
          Tooltip(
            message: 'Cài đặt ngòi bút & lực nhấn',
            child: IconButton(
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              icon: PhosphorIcon(
                PhosphorIconsLight.slidersHorizontal,
                size: 20,
                color: fgColor,
              ),
              onPressed: () => _openPenSettingsPopover(context, bloc, penTool),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEraserPill(
    BuildContext context,
    DocumentBloc bloc,
    DocumentLoadSuccess state,
    EraserTool eraserTool,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fgColor = isDark ? MyNoteDesign.onBlue : MyNoteDesign.textPrimary;
    const sizes = [8.0, 18.0, 36.0];
    final modeLabel = eraserTool.mode == EraserMode.stroke
        ? 'Tẩy toàn nét'
        : 'Tẩy chính xác';

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Mode dropdown trigger (`18-eraser-advanced-settings.png`)
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () =>
                _openEraserSettingsPopover(context, bloc, state, eraserTool),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PhosphorIcon(
                    PhosphorIconsLight.eraser,
                    size: 19,
                    color: fgColor,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    modeLabel,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: fgColor,
                    ),
                  ),
                  const SizedBox(width: 4),
                  PhosphorIcon(
                    PhosphorIconsLight.caretDown,
                    size: 13,
                    color: fgColor.withValues(alpha: 0.7),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24, child: VerticalDivider(width: 12)),
          // 3 Circular eraser sizes (`17-eraser-settings.jpg`, `18-eraser-advanced-settings.png`)
          for (var i = 0; i < sizes.length; i++)
            Builder(
              builder: (context) {
                final w = sizes[i];
                final diameter = 16.0 + i * 7.0;
                final selected = (eraserTool.strokeWidth - w).abs() < 4.5;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () {
                      final updated = eraserTool.copyWith(strokeWidth: w);
                      GlobalToolPreferencesService.instance.saveSingleTool(
                        updated,
                      );
                      bloc.add(ToolsChanged([updated]));
                    },
                    child: SizedBox(
                      width: 36,
                      height: 36,
                      child: Center(
                        child: Container(
                          width: diameter,
                          height: diameter,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.14)
                                : const Color(0xFFF3F4F6),
                            border: Border.all(
                              color: selected
                                  ? MyNoteDesign.selectionBlue
                                  : Colors.grey.withValues(alpha: 0.55),
                              width: selected ? 2.5 : 1.4,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          const SizedBox(height: 24, child: VerticalDivider(width: 12)),
          // Thanh kéo chỉnh kích thước tẩy
          _buildEraserWidthSlider(
            context: context,
            eraserTool: eraserTool,
            isDark: isDark,
            fgColor: fgColor,
            onChanged: (updated) {
              GlobalToolPreferencesService.instance.saveSingleTool(updated);
              bloc.add(ToolsChanged([updated]));
            },
          ),
          const SizedBox(height: 24, child: VerticalDivider(width: 12)),
          Tooltip(
            message: 'Cài đặt tẩy nâng cao',
            child: IconButton(
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              icon: PhosphorIcon(
                PhosphorIconsLight.slidersHorizontal,
                size: 20,
                color: fgColor,
              ),
              onPressed: () =>
                  _openEraserSettingsPopover(context, bloc, state, eraserTool),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLabelPill(
    BuildContext context,
    DocumentBloc bloc,
    EditorController cubit,
    LabelTool labelTool,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fgColor = isDark ? MyNoteDesign.onBlue : MyNoteDesign.textPrimary;
    final currentColor = labelTool.foreground;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            tooltip: 'Giảm cỡ chữ',
            icon: PhosphorIcon(PhosphorIconsLight.minus, size: 16, color: fgColor),
            onPressed: () {
              final updated = labelTool.copyWith(
                scale: (labelTool.scale - 0.3).clamp(0.6, 8.0),
              );
              GlobalToolPreferencesService.instance.saveSingleTool(updated);
              bloc.add(ToolsChanged([updated]));
            },
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.1)
                  : const Color(0xFFF3F4F6),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '${(labelTool.scale * 12).round()} pt',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: fgColor,
              ),
            ),
          ),
          IconButton(
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            tooltip: 'Tăng cỡ chữ',
            icon: PhosphorIcon(PhosphorIconsLight.plus, size: 16, color: fgColor),
            onPressed: () {
              final updated = labelTool.copyWith(
                scale: (labelTool.scale + 0.3).clamp(0.6, 8.0),
              );
              GlobalToolPreferencesService.instance.saveSingleTool(updated);
              bloc.add(ToolsChanged([updated]));
            },
          ),
          const SizedBox(height: 24, child: VerticalDivider(width: 10)),
          for (final swatch in GlobalToolPreferencesService.instance
              .quickColorsFor(isHighlighter: false)
              .take(4))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: GestureDetector(
                onTap: () {
                  final updated = labelTool.copyWith(foreground: swatch);
                  GlobalToolPreferencesService.instance.saveSingleTool(updated);
                  bloc.add(ToolsChanged([updated]));
                },
                child: Container(
                  width: 26,
                  height: 26,
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: currentColor == swatch
                          ? MyNoteDesign.selectionBlue
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color(swatch.value),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 24, child: VerticalDivider(width: 10)),
          IconButton(
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            tooltip: AppLocalizations.of(context).properties,
            icon: PhosphorIcon(
              PhosphorIconsLight.slidersHorizontal,
              size: 20,
              color: fgColor,
            ),
            onPressed: () => cubit.toolCubit.changeSelection(labelTool, true),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pillBg = isDark
        ? MyNoteDesign.surfaceDark
        : MyNoteDesign.surfaceLight;

    return RepaintBoundary(
      child: BlocBuilder<SettingsCubit, ButterflySettings>(
        buildWhen: (previous, current) =>
            previous.toolbarPosition != current.toolbarPosition,
        builder: (context, settings) {
          return BlocBuilder<DocumentBloc, DocumentState>(
            buildWhen: (previous, current) {
              if (previous.runtimeType != current.runtimeType) return true;
              if (previous is DocumentLoadSuccess &&
                  current is DocumentLoadSuccess) {
                return previous.info.tools != current.info.tools ||
                    previous.page.content.length != current.page.content.length;
              }
              return false;
            },
            builder: (context, docState) {
              if (docState is! DocumentLoadSuccess) {
                return const SizedBox.shrink();
              }
              final bloc = context.read<DocumentBloc>();
              final cubit = context.read<EditorController>();
              return BlocBuilder<ToolCubit, ToolRuntimeState>(
                buildWhen: (previous, current) =>
                    previous.temporaryToolbar != current.temporaryToolbar ||
                    previous.toolbar != current.toolbar ||
                    previous.index != current.index,
                builder: (context, toolState) {
                  final toolIdx = toolState.index;
                  final activeTool =
                      toolIdx != null &&
                          toolIdx >= 0 &&
                          toolIdx < docState.info.tools.length
                      ? docState.info.tools[toolIdx]
                      : null;

                  // Track last non-eraser tool + handle Eraser Auto-Deselect (`17-eraser-settings.jpg`)
                  final currentCount = docState.page.content.length;
                  if (activeTool != null && activeTool is! EraserTool) {
                    _previousNonEraserToolIndex = toolIdx;
                  } else if (_eraserAutoDeselect &&
                      activeTool is EraserTool &&
                      _lastElementCount >= 0 &&
                      currentCount < _lastElementCount &&
                      _previousNonEraserToolIndex != null &&
                      _previousNonEraserToolIndex! < docState.info.tools.length) {
                    final targetIdx = _previousNonEraserToolIndex!;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted) return;
                      cubit.toolCubit.changeTool(
                        cubit,
                        bloc,
                        index: targetIdx,
                        context: context,
                      );
                    });
                  }
                  _lastElementCount = currentCount;

                  Widget? customPill;
                  if (toolState.temporaryToolbar == null) {
                    if (activeTool is PenTool) {
                      customPill = _buildPenPill(context, bloc, activeTool);
                    } else if (activeTool is EraserTool) {
                      customPill = _buildEraserPill(
                        context,
                        bloc,
                        docState,
                        activeTool,
                      );
                    } else if (activeTool is LabelTool) {
                      customPill = _buildLabelPill(
                        context,
                        bloc,
                        cubit,
                        activeTool,
                      );
                    }
                  }

                  final toolbar =
                      toolState.temporaryToolbar ?? toolState.toolbar;
                  if (customPill == null && toolbar == null) {
                    return const SizedBox.shrink();
                  }

                  final height = customPill != null
                      ? MyNoteDesign.floatingPillHeight
                      : toolbar!.preferredSize.height.clamp(
                          MyNoteDesign.floatingPillHeight,
                          80.0,
                        );

                  return Container(
                    height: height,
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width - 140,
                    ),
                    decoration: BoxDecoration(
                      color: pillBg,
                      borderRadius: const BorderRadius.all(
                        Radius.circular(MyNoteDesign.pillRadius),
                      ),
                      boxShadow: MyNoteDesign.floatingPillShadow,
                    ),
                    clipBehavior: Clip.antiAlias,
                    child:
                        customPill ??
                        Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(child: toolbar!),
                              if (activeTool != null &&
                                  !activeTool.isAction()) ...[
                                const SizedBox(
                                  height: 24,
                                  child: VerticalDivider(width: 8),
                                ),
                                IconButton(
                                  constraints: const BoxConstraints(
                                    minWidth: 44,
                                    minHeight: 44,
                                  ),
                                  tooltip: AppLocalizations.of(
                                    context,
                                  ).properties,
                                  icon: const PhosphorIcon(
                                    PhosphorIconsLight.slidersHorizontal,
                                    size: 20,
                                  ),
                                  onPressed: () => cubit.toolCubit
                                      .changeSelection(activeTool, true),
                                ),
                                const SizedBox(width: 4),
                              ],
                            ],
                          ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

/// GoodNotes Pen Settings Popover (`15-pen-settings.webp`, `13-android-galaxy-canvas-pen-menu.jpg`)
/// featuring live S-curve stroke preview, Fountain/Ballpoint/Brush styles, pressure & smoothness sliders.
class _GoodNotesPenSettingsDialog extends StatefulWidget {
  final PenTool initialTool;
  final bool isHighlighter;
  final ValueChanged<PenTool> onChanged;

  const _GoodNotesPenSettingsDialog({
    required this.initialTool,
    required this.isHighlighter,
    required this.onChanged,
  });

  @override
  State<_GoodNotesPenSettingsDialog> createState() =>
      _GoodNotesPenSettingsDialogState();
}

class _GoodNotesPenSettingsDialogState
    extends State<_GoodNotesPenSettingsDialog> {
  late PenTool _tool = widget.initialTool;

  void _update(PenTool next) {
    setState(() => _tool = next);
    widget.onChanged(next);
  }

  _PenTipStyle get _style {
    if (_tool.property.thinning <= 0.15) return _PenTipStyle.ballpoint;
    if (_tool.property.thinning >= 0.72) return _PenTipStyle.brush;
    return _PenTipStyle.fountain;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textTheme = TextTheme.of(context);
    final secondary = isDark
        ? ColorScheme.of(context).onSurfaceVariant
        : MyNoteDesign.textSecondary;
    final title = widget.isHighlighter
        ? 'Bút nhớ dòng'
        : switch (_style) {
            _PenTipStyle.fountain => 'Bút máy (Fountain Pen)',
            _PenTipStyle.ballpoint => 'Bút bi (Ballpoint Pen)',
            _PenTipStyle.brush => 'Bút lông (Brush Pen)',
          };

    Widget styleTile(
      _PenTipStyle style,
      String label,
      PhosphorIconData icon,
      double thinning,
      double smoothing,
      double streamline,
    ) {
      final selected = _style == style;
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _update(
            _tool.copyWith(
              property: _tool.property.copyWith(
                thinning: thinning,
                smoothing: smoothing,
                streamline: streamline,
              ),
            ),
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            decoration: BoxDecoration(
              color: selected
                  ? (isDark
                        ? MyNoteDesign.primaryBlueDarkMode
                        : MyNoteDesign.selectedChipBg)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                PhosphorIcon(
                  icon,
                  size: 22,
                  color: selected ? MyNoteDesign.primaryBlue : null,
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? MyNoteDesign.primaryBlue : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MyNoteDesign.popoverRadius),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                    icon: const PhosphorIcon(PhosphorIconsLight.x, size: 18),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // Live S-Curve stroke preview (`15-pen-settings.webp`)
              Container(
                height: 86,
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF25262B)
                      : MyNoteDesign.surfaceVariantLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: CustomPaint(
                  painter: _PenStrokePreviewPainter(
                    color: Color(_tool.property.paint.previewColor.value),
                    strokeWidth: _tool.property.strokeWidth,
                    thinning: _tool.property.thinning,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    widget.isHighlighter
                        ? 'ĐỘ DÀY NÉT NHỚ DÒNG'
                        : 'KÍCH THƯỚC NÉT BÚT',
                    style: textTheme.labelSmall?.copyWith(
                      letterSpacing: 0.6,
                      fontWeight: FontWeight.w700,
                      color: secondary,
                    ),
                  ),
                  Text(
                    '${_tool.property.strokeWidth.toStringAsFixed(_tool.property.strokeWidth % 1 == 0 ? 0 : 1)} pt',
                    style: textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: MyNoteDesign.selectionBlue,
                    ),
                  ),
                ],
              ),
              Slider(
                value: _tool.property.strokeWidth.clamp(
                  widget.isHighlighter ? 4.0 : 0.5,
                  widget.isHighlighter ? 60.0 : 30.0,
                ),
                min: widget.isHighlighter ? 4.0 : 0.5,
                max: widget.isHighlighter ? 60.0 : 30.0,
                activeColor: MyNoteDesign.selectionBlue,
                onChanged: (v) {
                  final rounded = (v * 10).round() / 10.0;
                  _update(
                    _tool.copyWith(
                      property: _tool.property.copyWith(strokeWidth: rounded),
                    ),
                  );
                },
              ),
              if (!widget.isHighlighter) ...[
                const SizedBox(height: 14),
                Text(
                  'KIỂU NGÒI BÚT',
                  style: textTheme.labelSmall?.copyWith(
                    letterSpacing: 0.7,
                    fontWeight: FontWeight.w700,
                    color: secondary,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    styleTile(
                      _PenTipStyle.fountain,
                      'Bút máy',
                      PhosphorIconsLight.penNib,
                      0.55,
                      0.5,
                      0.45,
                    ),
                    const SizedBox(width: 6),
                    styleTile(
                      _PenTipStyle.ballpoint,
                      'Bút bi',
                      PhosphorIconsLight.pencilSimple,
                      0.0,
                      0.65,
                      0.5,
                    ),
                    const SizedBox(width: 6),
                    styleTile(
                      _PenTipStyle.brush,
                      'Bút lông',
                      PhosphorIconsLight.paintBrush,
                      0.85,
                      0.6,
                      0.6,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'ĐỘ NHẠY LỰC NHẤN',
                      style: textTheme.labelSmall?.copyWith(
                        letterSpacing: 0.6,
                        color: secondary,
                      ),
                    ),
                    Text(
                      '${(_tool.property.thinning * 100).round()}%',
                      style: textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _tool.property.thinning.clamp(0.0, 1.0),
                  min: 0.0,
                  max: 1.0,
                  activeColor: MyNoteDesign.selectionBlue,
                  onChanged: (v) => _update(
                    _tool.copyWith(
                      property: _tool.property.copyWith(thinning: v),
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'ĐỘ MƯỢT ĐẦU BÚT',
                      style: textTheme.labelSmall?.copyWith(
                        letterSpacing: 0.6,
                        color: secondary,
                      ),
                    ),
                    Text(
                      '${(_tool.property.smoothing * 100).round()}%',
                      style: textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _tool.property.smoothing.clamp(0.0, 1.0),
                  min: 0.0,
                  max: 1.0,
                  activeColor: MyNoteDesign.selectionBlue,
                  onChanged: (v) => _update(
                    _tool.copyWith(
                      property: _tool.property.copyWith(smoothing: v),
                    ),
                  ),
                ),
              ],
              const Divider(height: 18),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  widget.isHighlighter
                      ? 'Vẽ đường thẳng / Giữ để căn thẳng'
                      : 'Giữ nét để tạo hình chuẩn (Draw & Hold)',
                  style: textTheme.bodyMedium,
                ),
                value: _tool.shapeDetectionEnabled,
                onChanged: (v) =>
                    _update(_tool.copyWith(shapeDetectionEnabled: v)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PenStrokePreviewPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;
  final double thinning;

  const _PenStrokePreviewPainter({
    required this.color,
    required this.strokeWidth,
    required this.thinning,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    const steps = 40;
    final baseW = strokeWidth.clamp(2.0, 20.0);
    Offset? prev;
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final x = size.width * (0.14 + 0.72 * t);
      final y = size.height * (0.52 + 0.24 * math.sin(t * math.pi * 2));
      final pt = Offset(x, y);
      if (prev != null) {
        final pressure = math.sin(t * math.pi);
        final w = (baseW * (1 - thinning * 0.65 + thinning * 0.65 * pressure))
            .clamp(1.2, 22.0);
        paint.strokeWidth = w;
        canvas.drawLine(prev, pt, paint);
      }
      prev = pt;
    }
  }

  @override
  bool shouldRepaint(covariant _PenStrokePreviewPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.thinning != thinning;
}

/// Interactive HSV Color Wheel + Custom Saved Palettes Dialog.
class _GoodNotesColorPickerDialog extends StatefulWidget {
  final SRGBColor initialColor;
  final bool isHighlighter;

  const _GoodNotesColorPickerDialog({
    required this.initialColor,
    required this.isHighlighter,
  });

  @override
  State<_GoodNotesColorPickerDialog> createState() =>
      _GoodNotesColorPickerDialogState();
}

class _GoodNotesColorPickerDialogState
    extends State<_GoodNotesColorPickerDialog> {
  late Color _selectedColor = Color(
    0xFF000000 | (widget.initialColor.value & 0x00FFFFFF),
  );
  late HSVColor _hsv = HSVColor.fromColor(_selectedColor);
  late final TextEditingController _hexController = TextEditingController(
    text: _toHex(_selectedColor),
  );

  String _toHex(Color c) =>
      (c.toARGB32() & 0x00FFFFFF).toRadixString(16).toUpperCase().padLeft(6, '0');

  @override
  void dispose() {
    _hexController.dispose();
    super.dispose();
  }

  void _updateFromHsv(HSVColor next) {
    final c = next.toColor();
    setState(() {
      _hsv = next;
      _selectedColor = c;
      _hexController.text = _toHex(c);
    });
  }

  void _selectColor(Color c, {bool updateHex = true}) {
    final opaque = Color(0xFF000000 | (c.toARGB32() & 0x00FFFFFF));
    setState(() {
      _selectedColor = opaque;
      _hsv = HSVColor.fromColor(opaque);
      if (updateHex) {
        _hexController.text = _toHex(opaque);
      }
    });
  }

  SRGBColor _toResult() {
    final rgb = _selectedColor.toARGB32() & 0x00FFFFFF;
    final alpha = widget.isHighlighter ? 0x78000000 : 0xFF000000;
    return SRGBColor(alpha | rgb);
  }

  Future<void> _promptCreatePalette() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tạo bảng màu mới'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Ví dụ: Ghi chú Toán, Highlight dịu...',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Huỷ'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('Tạo'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty) return;
    await GlobalToolPreferencesService.instance.createPalette(
      name,
      isHighlighter: widget.isHighlighter,
      initialColors: [_toResult().value],
    );
  }

  Future<void> _promptRenamePalette(UserColorPalette palette) async {
    final controller = TextEditingController(text: palette.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Đổi tên bảng màu'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(border: OutlineInputBorder()),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Huỷ'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty) return;
    await GlobalToolPreferencesService.instance.renamePalette(
      palette.id,
      name,
      isHighlighter: widget.isHighlighter,
    );
  }

  @override
  Widget build(BuildContext context) {
    final prefs = GlobalToolPreferencesService.instance;
    final pureHueColor = HSVColor.fromAHSV(1, _hsv.hue, _hsv.saturation, 1).toColor();

    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MyNoteDesign.popoverRadius),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.isHighlighter
                          ? 'Bánh xe màu bút nhớ dòng'
                          : 'Bánh xe màu nét bút',
                      textAlign: TextAlign.center,
                      style: TextTheme.of(context).titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                    icon: const PhosphorIcon(PhosphorIconsLight.x, size: 18),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Center(
                child: _HsvColorWheel(
                  hsv: _hsv,
                  size: 184,
                  onChanged: _updateFromHsv,
                ),
              ),
              const SizedBox(height: 10),
              // Brightness / Value slider
              Row(
                children: [
                  const Text(
                    'Độ sáng',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      height: 24,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        gradient: LinearGradient(
                          colors: [Colors.black, pureHueColor],
                        ),
                      ),
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 4,
                          activeTrackColor: Colors.transparent,
                          inactiveTrackColor: Colors.transparent,
                          thumbColor: Colors.white,
                          overlayColor: Colors.white24,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 9,
                          ),
                        ),
                        child: Slider(
                          value: _hsv.value.clamp(0.0, 1.0),
                          min: 0.0,
                          max: 1.0,
                          onChanged: (v) =>
                              _updateFromHsv(_hsv.withValue(v)),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // Selected Color + HEX + Save into active palette
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: _selectedColor,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.black.withValues(alpha: 0.2),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _hexController,
                      maxLength: 6,
                      decoration: const InputDecoration(
                        prefixText: 'HEX #',
                        counterText: '',
                        isDense: true,
                        filled: true,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                      ),
                      onChanged: (val) {
                        final cleaned = val.trim().replaceAll('#', '');
                        if (cleaned.length == 6) {
                          final parsed = int.tryParse(cleaned, radix: 16);
                          if (parsed != null) {
                            _selectColor(
                              Color(0xFF000000 | parsed),
                              updateHex: false,
                            );
                          }
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () {
                      final active = prefs.activePalette(
                        isHighlighter: widget.isHighlighter,
                      );
                      prefs.addColorToPalette(
                        active.id,
                        _toResult(),
                        isHighlighter: widget.isHighlighter,
                      );
                    },
                    icon: const PhosphorIcon(
                      PhosphorIconsLight.bookmarkSimple,
                      size: 16,
                    ),
                    label: const Text('Lưu màu'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 10),
              // User Saved Custom Palettes
              ListenableBuilder(
                listenable: prefs,
                builder: (context, _) {
                  final palettes = prefs.palettesFor(
                    isHighlighter: widget.isHighlighter,
                  );
                  final active = prefs.activePalette(
                    isHighlighter: widget.isHighlighter,
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Bảng màu riêng',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (!active.isDefault) ...[
                            IconButton(
                              tooltip: 'Đổi tên bảng màu',
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              padding: EdgeInsets.zero,
                              icon: const PhosphorIcon(
                                PhosphorIconsLight.pencilSimple,
                                size: 16,
                              ),
                              onPressed: () => _promptRenamePalette(active),
                            ),
                            IconButton(
                              tooltip: 'Xoá bảng màu',
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              padding: EdgeInsets.zero,
                              icon: const PhosphorIcon(
                                PhosphorIconsLight.trash,
                                size: 16,
                                color: Colors.redAccent,
                              ),
                              onPressed: () => prefs.deletePalette(
                                active.id,
                                isHighlighter: widget.isHighlighter,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final p in palettes)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: ChoiceChip(
                                  label: Text(p.name),
                                  selected: p.id == active.id,
                                  onSelected: (_) => prefs.setActivePalette(
                                    p.id,
                                    isHighlighter: widget.isHighlighter,
                                  ),
                                ),
                              ),
                            ActionChip(
                              avatar: const PhosphorIcon(
                                PhosphorIconsLight.plus,
                                size: 14,
                              ),
                              label: const Text('Tạo bảng mới'),
                              onPressed: _promptCreatePalette,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final rawColor in active.colors)
                            Builder(
                              builder: (context) {
                                final col = Color(0xFF000000 | (rawColor & 0x00FFFFFF));
                                final selected =
                                    (col.toARGB32() & 0x00FFFFFF) ==
                                    (_selectedColor.toARGB32() & 0x00FFFFFF);
                                return GestureDetector(
                                  onTap: () => _selectColor(col),
                                  onLongPress: () =>
                                      prefs.removeColorFromPalette(
                                        active.id,
                                        rawColor,
                                        isHighlighter: widget.isHighlighter,
                                      ),
                                  child: Container(
                                    width: 30,
                                    height: 30,
                                    decoration: BoxDecoration(
                                      color: col,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: selected
                                            ? MyNoteDesign.selectionBlue
                                            : Colors.black.withValues(
                                                alpha: 0.18,
                                              ),
                                        width: selected ? 2.5 : 1.0,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          Tooltip(
                            message: 'Thêm màu đang chọn vào bảng này',
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => prefs.addColorToPalette(
                                active.id,
                                _toResult(),
                                isHighlighter: widget.isHighlighter,
                              ),
                              child: Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.grey.withValues(alpha: 0.6),
                                  ),
                                ),
                                child: const Center(
                                  child: PhosphorIcon(
                                    PhosphorIconsLight.plus,
                                    size: 14,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Chạm màu để chọn · Nhấn giữ lâu vào màu để xoá khỏi bảng',
                        style: TextTheme.of(context).bodySmall?.copyWith(
                          fontSize: 11,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Huỷ'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: MyNoteDesign.selectionBlue,
                    ),
                    onPressed: () => Navigator.of(context).pop(_toResult()),
                    child: const Text('Áp dụng màu'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HsvColorWheel extends StatelessWidget {
  final HSVColor hsv;
  final double size;
  final ValueChanged<HSVColor> onChanged;

  const _HsvColorWheel({
    required this.hsv,
    required this.size,
    required this.onChanged,
  });

  void _handleLocalPosition(Offset localPosition) {
    final radius = size / 2;
    final dx = localPosition.dx - radius;
    final dy = localPosition.dy - radius;
    final dist = math.sqrt(dx * dx + dy * dy);
    final sat = (dist / radius).clamp(0.0, 1.0);
    final angle = (math.atan2(dy, dx) * 180 / math.pi + 360) % 360;
    onChanged(hsv.withHue(angle).withSaturation(sat));
  }

  @override
  Widget build(BuildContext context) {
    final radius = size / 2;
    final rad = hsv.hue * math.pi / 180;
    final thumbR = hsv.saturation * radius;
    final thumbOffset = Offset(
      radius + math.cos(rad) * thumbR,
      radius + math.sin(rad) * thumbR,
    );

    return GestureDetector(
      onPanDown: (details) => _handleLocalPosition(details.localPosition),
      onPanUpdate: (details) => _handleLocalPosition(details.localPosition),
      onTapDown: (details) => _handleLocalPosition(details.localPosition),
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _ColorWheelPainter(
            value: hsv.value,
            thumbPosition: thumbOffset,
            selectedColor: hsv.toColor(),
          ),
        ),
      ),
    );
  }
}

class _ColorWheelPainter extends CustomPainter {
  final double value;
  final Offset thumbPosition;
  final Color selectedColor;

  const _ColorWheelPainter({
    required this.value,
    required this.thumbPosition,
    required this.selectedColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.save();
    canvas.clipPath(Path()..addOval(rect));

    // Hue sweep gradient around the wheel
    const hueColors = [
      Color(0xFFFF0000),
      Color(0xFFFFFF00),
      Color(0xFF00FF00),
      Color(0xFF00FFFF),
      Color(0xFF0000FF),
      Color(0xFFFF00FF),
      Color(0xFFFF0000),
    ];
    canvas.drawCircle(
      center,
      radius,
      Paint()..shader = const SweepGradient(colors: hueColors).createShader(rect),
    );

    // Radial white fade to center for saturation
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [Colors.white, Colors.white.withValues(alpha: 0)],
        ).createShader(rect),
    );

    // Apply brightness (value) dimming
    if (value < 1.0) {
      canvas.drawCircle(
        center,
        radius,
        Paint()..color = Colors.black.withValues(alpha: 1.0 - value),
      );
    }
    canvas.restore();

    // Subtle wheel rim
    canvas.drawCircle(
      center,
      radius - 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.black.withValues(alpha: 0.12),
    );

    // Selected color thumb
    canvas.drawCircle(
      thumbPosition,
      10,
      Paint()..color = selectedColor,
    );
    canvas.drawCircle(
      thumbPosition,
      10,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = Colors.white,
    );
    canvas.drawCircle(
      thumbPosition,
      11.2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.black.withValues(alpha: 0.35),
    );
  }

  @override
  bool shouldRepaint(covariant _ColorWheelPainter oldDelegate) =>
      oldDelegate.value != value ||
      oldDelegate.thumbPosition != thumbPosition ||
      oldDelegate.selectedColor != selectedColor;
}

/// GoodNotes Eraser Settings Popover (`17-eraser-settings.jpg`, `18-eraser-advanced-settings.png`).
class _GoodNotesEraserSettingsDialog extends StatefulWidget {
  final EraserTool initialTool;
  final bool autoDeselect;
  final ValueChanged<bool> onAutoDeselectChanged;
  final ValueChanged<EraserTool> onChanged;
  final VoidCallback onClearPage;

  const _GoodNotesEraserSettingsDialog({
    required this.initialTool,
    required this.autoDeselect,
    required this.onAutoDeselectChanged,
    required this.onChanged,
    required this.onClearPage,
  });

  @override
  State<_GoodNotesEraserSettingsDialog> createState() =>
      _GoodNotesEraserSettingsDialogState();
}

class _GoodNotesEraserSettingsDialogState
    extends State<_GoodNotesEraserSettingsDialog> {
  late EraserTool _tool = widget.initialTool;
  late bool _autoDeselect = widget.autoDeselect;

  void _update(EraserTool next) {
    setState(() => _tool = next);
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textTheme = TextTheme.of(context);
    final secondary = isDark
        ? ColorScheme.of(context).onSurfaceVariant
        : MyNoteDesign.textSecondary;

    Widget modeCard(EraserMode mode, String title, PhosphorIconData icon) {
      final selected = _tool.mode == mode;
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _update(_tool.copyWith(mode: mode)),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
            decoration: BoxDecoration(
              color: selected
                  ? (isDark
                        ? MyNoteDesign.primaryBlueDarkMode
                        : MyNoteDesign.selectedChipBg)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selected
                    ? MyNoteDesign.selectionBlue
                    : Colors.transparent,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                PhosphorIcon(
                  icon,
                  size: 22,
                  color: selected ? MyNoteDesign.primaryBlue : null,
                ),
                const SizedBox(height: 6),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? MyNoteDesign.primaryBlue : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MyNoteDesign.popoverRadius),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _tool.mode == EraserMode.stroke
                          ? 'Tẩy toàn bộ nét'
                          : 'Tẩy chính xác',
                      textAlign: TextAlign.center,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                    icon: const PhosphorIcon(PhosphorIconsLight.x, size: 18),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'CHẾ ĐỘ TẨY',
                style: textTheme.labelSmall?.copyWith(
                  letterSpacing: 0.7,
                  fontWeight: FontWeight.w700,
                  color: secondary,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  modeCard(
                    EraserMode.path,
                    'Tẩy chính xác',
                    PhosphorIconsLight.eraser,
                  ),
                  const SizedBox(width: 8),
                  modeCard(
                    EraserMode.stroke,
                    'Tẩy toàn bộ nét',
                    PhosphorIconsFill.eraser,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Xoá cả đối tượng khác (Ảnh, Chữ)'),
                value: _tool.eraseElements,
                onChanged: (v) => _update(_tool.copyWith(eraseElements: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Tự động quay về bút sau khi tẩy'),
                value: _autoDeselect,
                onChanged: (v) {
                  setState(() => _autoDeselect = v);
                  widget.onAutoDeselectChanged(v);
                },
              ),
              const Divider(height: 16),
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: MyNoteDesign.danger,
                  alignment: Alignment.centerLeft,
                ),
                icon: const PhosphorIcon(
                  PhosphorIconsLight.trash,
                  color: MyNoteDesign.danger,
                  size: 18,
                ),
                label: const Text('Xoá toàn bộ nội dung trang này'),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (confirmCtx) => AlertDialog(
                      title: const Text('Xoá toàn bộ trang?'),
                      content: const Text(
                        'Mọi nét viết và đối tượng trên trang hiện tại sẽ bị xoá (có thể hoàn tác bằng Undo).',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(confirmCtx).pop(false),
                          child: const Text('Huỷ'),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: MyNoteDesign.danger,
                          ),
                          onPressed: () => Navigator.of(confirmCtx).pop(true),
                          child: const Text('Xoá trang'),
                        ),
                      ],
                    ),
                  );
                  if (ok == true) {
                    widget.onClearPage();
                    if (context.mounted) Navigator.of(context).pop();
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StrokeWidthFineTuneDialog extends StatefulWidget {
  final PenTool penTool;
  final bool isHighlighter;
  final ValueChanged<PenTool> onChanged;

  const _StrokeWidthFineTuneDialog({
    required this.penTool,
    required this.isHighlighter,
    required this.onChanged,
  });

  @override
  State<_StrokeWidthFineTuneDialog> createState() =>
      _StrokeWidthFineTuneDialogState();
}

class _StrokeWidthFineTuneDialogState
    extends State<_StrokeWidthFineTuneDialog> {
  late double _strokeWidth;

  @override
  void initState() {
    super.initState();
    _strokeWidth = widget.penTool.property.strokeWidth;
  }

  void _update(double w) {
    final minW = widget.isHighlighter ? 4.0 : 0.5;
    final maxW = widget.isHighlighter ? 60.0 : 30.0;
    final clamped = (w.clamp(minW, maxW) * 10).round() / 10.0;
    setState(() => _strokeWidth = clamped);
    widget.onChanged(
      widget.penTool.copyWith(
        property: widget.penTool.property.copyWith(strokeWidth: clamped),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textTheme = TextTheme.of(context);
    final minW = widget.isHighlighter ? 4.0 : 0.5;
    final maxW = widget.isHighlighter ? 60.0 : 30.0;
    final quickPresets = widget.isHighlighter
        ? const [8.0, 12.0, 16.0, 24.0, 32.0, 48.0]
        : const [1.0, 2.0, 3.5, 5.0, 8.0, 12.0];

    final previewColor = widget.penTool.property.paint.previewColor;
    final strokeColor = widget.isHighlighter
        ? Color(0xFF000000 | (previewColor.value & 0x00FFFFFF))
        : Color(previewColor.value);

    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MyNoteDesign.popoverRadius),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.isHighlighter
                          ? 'Kích thước Bút nhớ dòng'
                          : 'Kích thước Nét bút',
                      textAlign: TextAlign.center,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                    icon: const PhosphorIcon(PhosphorIconsLight.x, size: 18),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // Live Stroke Preview Box
              Container(
                height: 64,
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF25262B)
                      : MyNoteDesign.surfaceVariantLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: Container(
                    width: 140,
                    height: _strokeWidth.clamp(1.5, 48.0),
                    decoration: BoxDecoration(
                      color: strokeColor,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              // Stepper Row (- / value / +)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton.filledTonal(
                    icon:
                        const PhosphorIcon(PhosphorIconsLight.minus, size: 16),
                    onPressed: _strokeWidth > minW
                        ? () => _update(_strokeWidth - 0.5)
                        : null,
                  ),
                  const SizedBox(width: 16),
                  Text(
                    '${_strokeWidth.toStringAsFixed(_strokeWidth % 1 == 0 ? 0 : 1)} pt',
                    style: textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: MyNoteDesign.selectionBlue,
                    ),
                  ),
                  const SizedBox(width: 16),
                  IconButton.filledTonal(
                    icon:
                        const PhosphorIcon(PhosphorIconsLight.plus, size: 16),
                    onPressed: _strokeWidth < maxW
                        ? () => _update(_strokeWidth + 0.5)
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // Main Slider
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 4.0,
                  activeTrackColor: MyNoteDesign.selectionBlue,
                  thumbColor: MyNoteDesign.selectionBlue,
                ),
                child: Slider(
                  value: _strokeWidth.clamp(minW, maxW),
                  min: minW,
                  max: maxW,
                  onChanged: (v) => _update(v),
                ),
              ),
              const SizedBox(height: 10),
              // Preset chips
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  for (final p in quickPresets)
                    ActionChip(
                      label: Text('${p.toInt()} pt'),
                      labelStyle: TextStyle(
                        fontSize: 11.5,
                        fontWeight: (_strokeWidth - p).abs() < 0.25
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: (_strokeWidth - p).abs() < 0.25
                            ? Colors.white
                            : null,
                      ),
                      backgroundColor: (_strokeWidth - p).abs() < 0.25
                          ? MyNoteDesign.selectionBlue
                          : null,
                      onPressed: () => _update(p),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: MyNoteDesign.selectionBlue,
                ),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Xong'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
