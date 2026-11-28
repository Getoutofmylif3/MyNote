import 'dart:typed_data';

import 'package:butterfly/api/file_system.dart';
import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/theme.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:butterfly/widgets/file_name_display.dart';

/// Dashed "New..." tile placed as the first item in the Library grid (`01-library-grid.jpg`).
class NewDocumentGridTile extends StatelessWidget {
  final VoidCallback onTap;
  final String? label;

  const NewDocumentGridTile({super.key, required this.onTap, this.label});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accentColor = isDark
        ? MyNoteDesign.selectionBlue
        : MyNoteDesign.primaryBlue;
    final title = label ?? '${AppLocalizations.of(context).newContent}...';
    return SizedBox(
      width: FileEntityGridItem.width,
      height: FileEntityGridItem.height,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Center(
                child: AspectRatio(
                  aspectRatio: 3 / 4,
                  child: Material(
                    color: Colors.transparent,
                    borderRadius: const BorderRadius.all(
                      Radius.circular(12),
                    ),
                    child: InkWell(
                      onTap: onTap,
                      borderRadius: const BorderRadius.all(
                        Radius.circular(12),
                      ),
                      child: CustomPaint(
                        painter: _DashedBorderPainter(
                          color: accentColor.withValues(alpha: 0.78),
                          radius: 12,
                        ),
                        child: Center(
                          child: PhosphorIcon(
                            PhosphorIconsLight.plus,
                            size: 28,
                            color: accentColor,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 28,
              child: Center(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: accentColor,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
          ],
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final double radius;

  const _DashedBorderPainter({required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    const dashWidth = 6.0;
    const dashSpace = 4.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = (distance + dashWidth).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dashWidth + dashSpace;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

/// GoodNotes-style folder silhouette with top-left tab (`01-library-grid.jpg`).
class _GoodNotesFolderPainter extends CustomPainter {
  final Color color;

  const _GoodNotesFolderPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final tabH = h * 0.12;
    final tabW = w * 0.44;
    final r = 12.0;

    // Subtle back tab layer
    final backColor = Color.lerp(color, Colors.black, 0.14)!;
    final backPath = Path()
      ..moveTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..lineTo(tabW - r * 0.6, 0)
      ..quadraticBezierTo(tabW + 2, 0, tabW + 8, tabH)
      ..lineTo(w - r, tabH)
      ..quadraticBezierTo(w, tabH, w, tabH + r)
      ..lineTo(w, h - r)
      ..quadraticBezierTo(w, h, w - r, h)
      ..lineTo(r, h)
      ..quadraticBezierTo(0, h, 0, h - r)
      ..close();
    canvas.drawPath(backPath, Paint()..color = backColor);

    // Front folder face with soft gradient
    final frontTop = tabH + 4;
    final frontRect = RRect.fromRectAndRadius(
      Rect.fromLTRB(0, frontTop, w, h),
      Radius.circular(r),
    );
    final gradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Color.lerp(color, Colors.white, 0.08)!,
        color,
      ],
    );
    canvas.drawRRect(
      frontRect,
      Paint()..shader = gradient.createShader(frontRect.outerRect),
    );
  }

  @override
  bool shouldRepaint(covariant _GoodNotesFolderPainter oldDelegate) =>
      oldDelegate.color != color;
}

class FileEntityGridItem extends StatelessWidget {
  static const width = 164.0;
  static const height = 260.0;

  final String? modifiedText, createdText;
  final bool active, editable, collapsed;
  final bool? selected;
  final Widget actionButton;
  final PhosphorIconData icon;
  final VoidCallback onTap, onDelete;
  final ValueChanged<bool> onEdit, onSelectedChanged;
  final Future<void> Function(String) onRename;
  final Uint8List? thumbnail;
  final FileSystemEntity<NoteFile> entity;
  final TextEditingController nameController;

  const FileEntityGridItem({
    super.key,
    this.createdText,
    this.modifiedText,
    this.selected = false,
    this.active = false,
    this.editable = false,
    this.collapsed = false,
    required this.actionButton,
    required this.icon,
    required this.onTap,
    required this.onDelete,
    required this.onEdit,
    required this.onRename,
    required this.onSelectedChanged,
    this.thumbnail,
    required this.entity,
    required this.nameController,
  });

  Color _folderColor(String name) {
    const palette = [
      MyNoteDesign.folderCyan,
      MyNoteDesign.folderLavender,
      MyNoteDesign.folderPink,
      MyNoteDesign.folderMint,
      MyNoteDesign.folderYellow,
    ];
    final hash = name.codeUnits.fold<int>(0, (acc, c) => acc + c);
    return palette[hash % palette.length];
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final highlighted = active || selected == true;
    final fileSystem = context.read<ButterflyFileSystem>();
    final settingsCubit = fileSystem.settingsCubit;
    final isDirectory = entity is FileSystemDirectory;
    final isStarred = context.select<SettingsCubit, bool>(
      (cubit) => cubit.state.isStarred(entity.location),
    );
    final titleColor = isDark
        ? MyNoteDesign.onBlue
        : MyNoteDesign.textPrimary;

    Widget visualCover;
    if (isDirectory) {
      final folderCol = _folderColor(entity.fileName);
      visualCover = AspectRatio(
        aspectRatio: 1.12,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.09),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(
                painter: _GoodNotesFolderPainter(color: folderCol),
              ),
              if (highlighted)
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: MyNoteDesign.selectionBlue,
                      width: 2.5,
                    ),
                  ),
                ),
              Positioned(
                top: 22,
                right: 10,
                child: _FavoriteStarBadge(
                  starred: isStarred,
                  onDarkSurface: true,
                  onTap: () => settingsCubit.toggleStarred(entity.location),
                ),
              ),
              if (selected != null)
                Align(
                  alignment: AlignmentDirectional.topStart,
                  child: Checkbox(
                    value: selected,
                    onChanged: (value) => onSelectedChanged(value ?? false),
                  ),
                ),
            ],
          ),
        ),
      );
    } else {
      const bookRadius = BorderRadius.only(
        topLeft: Radius.circular(4),
        bottomLeft: Radius.circular(4),
        topRight: Radius.circular(10),
        bottomRight: Radius.circular(10),
      );
      final coverPlaceholder = Container(
        color: MyNoteDesign.paperBg,
        child: Center(
          child: PhosphorIcon(
            icon,
            color: MyNoteDesign.textSecondary.withValues(alpha: 0.45),
            size: 38,
          ),
        ),
      );

      visualCover = AspectRatio(
        aspectRatio: 3 / 4,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: bookRadius,
            border: Border.all(
              color: highlighted
                  ? MyNoteDesign.selectionBlue
                  : (isDark
                        ? colorScheme.outlineVariant
                        : MyNoteDesign.dividerLight),
              width: highlighted ? 2 : 0.8,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.32 : 0.11),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: bookRadius,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (thumbnail != null)
                  Image.memory(
                    thumbnail!,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    cacheHeight: kThumbnailHeight,
                    cacheWidth: kThumbnailWidth,
                    errorBuilder: (context, error, stackTrace) =>
                        coverPlaceholder,
                  )
                else
                  coverPlaceholder,
                // GoodNotes-style subtle book-spine crease on left edge
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: 10,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.black.withValues(alpha: 0.12),
                            Colors.white.withValues(alpha: 0.16),
                            Colors.black.withValues(alpha: 0.05),
                            Colors.transparent,
                          ],
                          stops: const [0.0, 0.38, 0.7, 1.0],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 6,
                  right: 6,
                  child: _FavoriteStarBadge(
                    starred: isStarred,
                    onDarkSurface: false,
                    onTap: () => settingsCubit.toggleStarred(entity.location),
                  ),
                ),
                if (selected != null)
                  Align(
                    alignment: AlignmentDirectional.topStart,
                    child: Checkbox(
                      value: selected,
                      onChanged: (value) => onSelectedChanged(value ?? false),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: width,
      height: height,
      child: InkWell(
        onTap: onTap,
        borderRadius: const BorderRadius.all(
          Radius.circular(MyNoteDesign.buttonRadius),
        ),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: Center(child: visualCover)),
              const SizedBox(height: 8),
              SizedBox(
                height: 28,
                child: editable
                    ? TextField(
                        controller: nameController,
                        autofocus: true,
                        style: TextTheme.of(context).bodyMedium,
                        onSubmitted: onRename,
                        decoration: InputDecoration(
                          isDense: true,
                          filled: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          hintText: AppLocalizations.of(context).enterText,
                          suffixIcon: IconButton(
                            onPressed: () => onRename(nameController.text),
                            icon: const PhosphorIcon(
                              PhosphorIconsLight.check,
                              size: 16,
                              textDirection: .ltr,
                            ),
                            tooltip: AppLocalizations.of(context).save,
                          ),
                        ),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Tooltip(
                              message: entity.fileName,
                              child: GestureDetector(
                                onDoubleTap: () => onEdit(true),
                                child: FileNameDisplay(
                                  entity: entity,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w500,
                                    color: titleColor,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 24,
                            height: 24,
                            child: Center(child: actionButton),
                          ),
                        ],
                      ),
              ),
              SizedBox(
                height: 18,
                child: modifiedText != null
                    ? Tooltip(
                        message: AppLocalizations.of(context).modified,
                        child: Text(
                          modifiedText!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextTheme.of(context).bodySmall?.copyWith(
                            fontSize: 11.5,
                            color: isDark
                                ? colorScheme.onSurfaceVariant
                                : MyNoteDesign.textSecondary,
                          ),
                        ),
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FavoriteStarBadge extends StatelessWidget {
  final bool starred;
  final bool onDarkSurface;
  final VoidCallback onTap;

  const _FavoriteStarBadge({
    required this.starred,
    required this.onDarkSurface,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: starred
              ? Colors.white.withValues(alpha: 0.92)
              : (onDarkSurface
                    ? Colors.white.withValues(alpha: 0.25)
                    : Colors.white.withValues(alpha: 0.72)),
          shape: BoxShape.circle,
        ),
        child: Center(
          child: PhosphorIcon(
            starred ? PhosphorIconsFill.star : PhosphorIconsLight.star,
            size: 15,
            color: starred
                ? const Color(0xFFF59E0B)
                : (onDarkSurface
                      ? Colors.white.withValues(alpha: 0.9)
                      : MyNoteDesign.textSecondary),
          ),
        ),
      ),
    );
  }
}
