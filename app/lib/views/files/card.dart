import 'dart:typed_data';

import 'package:butterfly/theme.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

Offset _positionTooltipOutsideCard(TooltipPositionContext context) =>
    positionDependentBox(
      size: context.overlaySize,
      childSize: context.tooltipSize,
      target: context.target,
      verticalOffset: context.targetSize.height / 2 + 8,
      preferBelow: context.preferBelow,
    );

class AssetCard extends StatelessWidget {
  const AssetCard({
    super.key,
    required this.metadata,
    required this.thumbnail,
    required this.onTap,
    this.name,
    this.tooltip,
    this.height = 160,
  });
  final String? name;
  final String? tooltip;
  final FileMetadata? metadata;
  final Uint8List? thumbnail;
  final VoidCallback onTap;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final displayTitle = (metadata?.name.isNotEmpty ?? false)
        ? metadata!.name
        : (name ?? '');
    final titleColor = isDark
        ? MyNoteDesign.selectionBlue
        : MyNoteDesign.primaryBlue;

    return Tooltip(
      message: tooltip ?? name ?? metadata?.name ?? '',
      waitDuration: const Duration(seconds: 1),
      positionDelegate: _positionTooltipOutsideCard,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: height, maxWidth: 160),
        child: InkWell(
          onTap: onTap,
          borderRadius: const BorderRadius.all(
            Radius.circular(MyNoteDesign.buttonRadius),
          ),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Flexible(
                  child: AspectRatio(
                    aspectRatio: 3 / 4,
                    child: Container(
                      decoration: BoxDecoration(
                        color: MyNoteDesign.paperBg,
                        borderRadius: const BorderRadius.all(
                          Radius.circular(MyNoteDesign.thumbnailRadius),
                        ),
                        border: Border.all(
                          color: isDark
                              ? colorScheme.outlineVariant
                              : MyNoteDesign.dividerLight,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: isDark ? 0.25 : 0.08,
                            ),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: const BorderRadius.all(
                          Radius.circular(MyNoteDesign.thumbnailRadius - 1),
                        ),
                        child: thumbnail?.isNotEmpty ?? false
                            ? Image.memory(
                                thumbnail!,
                                fit: BoxFit.cover,
                                gaplessPlayback: true,
                                alignment: Alignment.center,
                                errorBuilder: (context, error, stackTrace) {
                                  return Center(
                                    child: PhosphorIcon(
                                      PhosphorIconsLight.warningCircle,
                                      color: MyNoteDesign.textSecondary,
                                    ),
                                  );
                                },
                              )
                            : Center(
                                child: PhosphorIcon(
                                  PhosphorIconsLight.noteBlank,
                                  size: 32,
                                  color: MyNoteDesign.textSecondary.withValues(
                                    alpha: 0.7,
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
                if (displayTitle.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: titleColor,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
