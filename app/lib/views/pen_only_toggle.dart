import 'package:butterfly/bloc/document_bloc.dart';
import 'package:butterfly/cubits/editor_controller.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// A 48dp circular floating toggle button at bottom-left of canvas (Mục 4.1)
/// allowing the user to quickly toggle pen-only input mode.
class PenOnlyToggle extends StatelessWidget {
  const PenOnlyToggle({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocSelector<DocumentBloc, DocumentState, bool>(
      selector: (state) => state is DocumentLoadSuccess,
      builder: (context, loaded) =>
          BlocSelector<
            EditorInputCubit,
            EditorInputState,
            ({HideState hideUi, bool penDetected, bool? sessionPenOnlyInput})
          >(
            selector: (state) => (
              hideUi: state.hideUi,
              penDetected: state.penDetected,
              sessionPenOnlyInput: state.sessionPenOnlyInput,
            ),
            builder: (context, inputState) =>
                BlocSelector<
                  SettingsCubit,
                  ButterflySettings,
                  ({bool? penOnlyInput, bool showPenOnlyToggle})
                >(
                  selector: (state) => (
                    penOnlyInput: state.penOnlyInput,
                    showPenOnlyToggle: state.showPenOnlyToggle,
                  ),
                  builder: (context, settings) {
                    if (!inputState.penDetected ||
                        inputState.hideUi != .visible ||
                        !settings.showPenOnlyToggle ||
                        !loaded) {
                      return const SizedBox.shrink();
                    }

                    final penOnlyEnabled = context
                        .read<EditorInputCubit>()
                        .effectivePenOnlyInput;
                    final isAutoMode = settings.penOnlyInput == null;
                    final isDark =
                        Theme.of(context).brightness == Brightness.dark;
                    final bgColor = penOnlyEnabled
                        ? (isDark
                              ? MyNoteDesign.primaryBlueDarkMode
                              : MyNoteDesign.selectedChipBg)
                        : (isDark
                              ? MyNoteDesign.surfaceDark
                              : MyNoteDesign.surfaceLight);
                    final fgColor = penOnlyEnabled
                        ? (isDark
                              ? MyNoteDesign.onBlue
                              : MyNoteDesign.primaryBlue)
                        : (isDark
                              ? MyNoteDesign.onBlue
                              : MyNoteDesign.textPrimary);

                    return Tooltip(
                      message: AppLocalizations.of(context).penOnlyInput,
                      child: Container(
                        width: MyNoteDesign.minTouchTarget,
                        height: MyNoteDesign.minTouchTarget,
                        decoration: BoxDecoration(
                          color: bgColor,
                          shape: BoxShape.circle,
                          boxShadow: MyNoteDesign.floatingPillShadow,
                        ),
                        child: Material(
                          type: MaterialType.transparency,
                          shape: const CircleBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () {
                              if (isAutoMode) {
                                context
                                    .read<EditorInputCubit>()
                                    .setSessionPenOnlyInput(!penOnlyEnabled);
                              } else {
                                context
                                    .read<SettingsCubit>()
                                    .changePenOnlyInput(!penOnlyEnabled);
                              }
                            },
                            child: Center(
                              child: SizedBox(
                                width: 24,
                                height: 24,
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    PhosphorIcon(
                                      penOnlyEnabled
                                          ? PhosphorIconsFill.pencilSimple
                                          : PhosphorIconsLight.pencilSimple,
                                      size: 22,
                                      color: fgColor,
                                    ),
                                    if (penOnlyEnabled)
                                      Positioned(
                                        right: -4,
                                        bottom: -4,
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            color: bgColor,
                                            shape: BoxShape.circle,
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.all(2),
                                            child: PhosphorIcon(
                                              PhosphorIconsFill.lockSimple,
                                              size: 11,
                                              color: fgColor,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
          ),
    );
  }
}
