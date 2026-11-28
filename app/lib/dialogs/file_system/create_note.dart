import 'package:butterfly/helpers/notebook.dart';
import 'package:butterfly/src/generated/i18n/app_localizations.dart';
import 'package:butterfly/theme.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

class CreateNoteResult {
  final String name;
  final bool isNotebook;
  final AreaSizePreset paperPreset;
  final bool landscape;
  final PatternTemplate paperTemplate;
  final Color coverColor;

  const CreateNoteResult({
    required this.name,
    this.isNotebook = false,
    this.paperPreset = AreaSizePreset.a4,
    this.landscape = false,
    this.paperTemplate = PatternTemplate.plain,
    this.coverColor = const Color(0xFF2E5A9E),
  });
}

/// GoodNotes-style New Notebook & Paper Template picker (`12-new-notebook-paper-templates.jpg`).
class CreateNoteDialog extends StatefulWidget {
  final String suffix;
  final bool initialNotebookMode;
  final AreaSizePreset initialPaperPreset;
  final bool initialLandscape;
  final PatternTemplate initialPaperTemplate;

  const CreateNoteDialog({
    super.key,
    this.suffix = '.bfly',
    this.initialNotebookMode = false,
    this.initialPaperPreset = AreaSizePreset.a4,
    this.initialLandscape = false,
    this.initialPaperTemplate = PatternTemplate.plain,
  });

  @override
  State<CreateNoteDialog> createState() => _CreateNoteDialogState();
}

class _CreateNoteDialogState extends State<CreateNoteDialog> {
  final _formKey = GlobalKey<FormState>();
  String _name = '';
  late bool _isNotebook = widget.initialNotebookMode;
  late AreaSizePreset _paperPreset = widget.initialPaperPreset;
  late bool _landscape = widget.initialLandscape;
  late PatternTemplate _paperTemplate = widget.initialPaperTemplate;
  int _coverColorIndex = 1; // Classic Navy default
  int _activeTab = 1; // 0 = Cover, 1 = Paper (matching 12-new-notebook-paper-templates.jpg)

  Color get _coverColor => MyNoteDesign.notebookCoverColors[_coverColorIndex];

  void _submit() {
    if (_formKey.currentState!.validate()) {
      Navigator.of(context).pop(
        CreateNoteResult(
          name: _name,
          isNotebook: _isNotebook,
          paperPreset: _paperPreset,
          landscape: _landscape,
          paperTemplate: _paperTemplate,
          coverColor: _coverColor,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = ColorScheme.of(context);
    final textTheme = TextTheme.of(context);
    final fileName = convertNameToFile(
      name: _name,
      suffix: widget.suffix,
      getUnnamed: () => loc.untitled,
    );

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MyNoteDesign.cardRadius),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 740, maxHeight: 680),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // GoodNotes top dialog header bar
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? MyNoteDesign.surfaceDark
                      : MyNoteDesign.surfaceLight,
                  border: Border(
                    bottom: BorderSide(
                      color: isDark
                          ? colorScheme.outlineVariant
                          : MyNoteDesign.dividerLight,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(
                        MaterialLocalizations.of(context).cancelButtonLabel,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        _isNotebook ? 'Tạo sổ ghi chú mới' : loc.newNote,
                        textAlign: TextAlign.center,
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    FilledButton(
                      onPressed: _submit,
                      style: FilledButton.styleFrom(
                        backgroundColor: MyNoteDesign.selectionBlue,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 10,
                        ),
                      ),
                      child: Text(LeapLocalizations.of(context).create),
                    ),
                  ],
                ),
              ),

              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Top Preview + Title row (`12-new-notebook-paper-templates.jpg`)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_isNotebook) ...[
                            _PreviewSelectorCard(
                              label: 'BÌA SỔ',
                              subtitle: 'Màu bìa',
                              selected: _activeTab == 0,
                              onTap: () => setState(() => _activeTab = 0),
                              child: _NotebookCoverMini(color: _coverColor),
                            ),
                            const SizedBox(width: 10),
                          ],
                          _PreviewSelectorCard(
                            label: _isNotebook ? 'MẪU GIẤY' : 'NỀN CANVAS',
                            subtitle: notebookPaperTemplateLabel(
                              _paperTemplate,
                            ),
                            selected: !_isNotebook || _activeTab == 1,
                            onTap: () => setState(() => _activeTab = 1),
                            child: _PaperTemplateMini(
                              template: _paperTemplate,
                              landscape: _isNotebook ? _landscape : true,
                            ),
                          ),
                          const SizedBox(width: 18),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextFormField(
                                  autofocus: true,
                                  decoration: InputDecoration(
                                    filled: true,
                                    labelText: loc.noteTitle,
                                    hintText: 'Nhập tên sổ hoặc ghi chú...',
                                  ),
                                  onChanged: (value) =>
                                      setState(() => _name = value),
                                  validator: (value) =>
                                      value == null || value.trim().isEmpty
                                      ? LeapLocalizations.of(
                                          context,
                                        ).shouldNotEmpty
                                      : null,
                                  onFieldSubmitted: (_) => _submit(),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    const PhosphorIcon(
                                      PhosphorIconsLight.file,
                                      size: 16,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        fileName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: textTheme.bodySmall?.copyWith(
                                          color: isDark
                                              ? colorScheme.onSurfaceVariant
                                              : MyNoteDesign.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                SegmentedButton<bool>(
                                  segments: const [
                                    ButtonSegment<bool>(
                                      value: true,
                                      label: Text('Sổ ghi chú'),
                                      icon: PhosphorIcon(
                                        PhosphorIconsLight.bookOpen,
                                        size: 17,
                                      ),
                                    ),
                                    ButtonSegment<bool>(
                                      value: false,
                                      label: Text('Canvas vô hạn'),
                                      icon: PhosphorIcon(
                                        PhosphorIconsLight.infinity,
                                        size: 17,
                                      ),
                                    ),
                                  ],
                                  selected: {_isNotebook},
                                  onSelectionChanged: (values) => setState(() {
                                    _isNotebook = values.first;
                                    if (!_isNotebook) _activeTab = 1;
                                  }),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),

                      if (_isNotebook) ...[
                        const SizedBox(height: 18),
                        // GoodNotes filter bar: Paper size | Portrait/Landscape
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? colorScheme.surfaceContainerHigh
                                : MyNoteDesign.surfaceVariantLight,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Wrap(
                            spacing: 12,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            alignment: WrapAlignment.spaceBetween,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const PhosphorIcon(
                                    PhosphorIconsLight.fileText,
                                    size: 18,
                                    color: MyNoteDesign.primaryBlue,
                                  ),
                                  const SizedBox(width: 6),
                                  DropdownButton<AreaSizePreset>(
                                    value: _paperPreset,
                                    underline: const SizedBox.shrink(),
                                    isDense: true,
                                    style: textTheme.bodyMedium?.copyWith(
                                      color: isDark
                                          ? MyNoteDesign.selectionBlue
                                          : MyNoteDesign.primaryBlue,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    items: [
                                      for (final p in kNotebookPaperPresets)
                                        DropdownMenuItem(
                                          value: p,
                                          child: Text('Khổ ${p.label}'),
                                        ),
                                    ],
                                    onChanged: (v) {
                                      if (v != null) {
                                        setState(() => _paperPreset = v);
                                      }
                                    },
                                  ),
                                ],
                              ),
                              SegmentedButton<bool>(
                                style: const ButtonStyle(
                                  visualDensity: VisualDensity.compact,
                                ),
                                segments: const [
                                  ButtonSegment<bool>(
                                    value: false,
                                    label: Text('Dọc'),
                                    icon: PhosphorIcon(
                                      PhosphorIconsLight.file,
                                      size: 15,
                                    ),
                                  ),
                                  ButtonSegment<bool>(
                                    value: true,
                                    label: Text('Ngang'),
                                    icon: PhosphorIcon(
                                      PhosphorIconsLight.rectangle,
                                      size: 15,
                                    ),
                                  ),
                                ],
                                selected: {_landscape},
                                onSelectionChanged: (values) =>
                                    setState(() => _landscape = values.first),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),

                      if (_isNotebook && _activeTab == 0) ...[
                        Text(
                          'MÀU BÌA SỔ',
                          style: textTheme.labelSmall?.copyWith(
                            letterSpacing: 0.8,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? colorScheme.onSurfaceVariant
                                : MyNoteDesign.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 14,
                          runSpacing: 14,
                          children: [
                            for (
                              var i = 0;
                              i < MyNoteDesign.notebookCoverColors.length;
                              i++
                            )
                              _CoverOptionTile(
                                color: MyNoteDesign.notebookCoverColors[i],
                                selected: _coverColorIndex == i,
                                onTap: () =>
                                    setState(() => _coverColorIndex = i),
                              ),
                          ],
                        ),
                      ] else ...[
                        Text(
                          _isNotebook ? 'MẪU GIẤY CƠ BẢN' : 'MẪU NỀN CANVAS',
                          style: textTheme.labelSmall?.copyWith(
                            letterSpacing: 0.8,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? colorScheme.onSurfaceVariant
                                : MyNoteDesign.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 14,
                          runSpacing: 16,
                          children: [
                            for (final template in kNotebookPaperTemplates)
                              _PaperTemplateOptionTile(
                                template: template,
                                landscape: _isNotebook ? _landscape : true,
                                selected: _paperTemplate == template,
                                onTap: () => setState(
                                  () => _paperTemplate = template,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewSelectorCard extends StatelessWidget {
  final String label;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  const _PreviewSelectorCard({
    required this.label,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 108,
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
        decoration: BoxDecoration(
          color: selected
              ? (isDark
                    ? MyNoteDesign.primaryBlueDarkMode.withValues(alpha: 0.35)
                    : MyNoteDesign.selectedChipBg.withValues(alpha: 0.45))
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? MyNoteDesign.selectionBlue
                : (isDark
                      ? ColorScheme.of(context).outlineVariant
                      : MyNoteDesign.dividerLight),
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: selected
                    ? MyNoteDesign.selectionBlue
                    : MyNoteDesign.textSecondary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            SizedBox(height: 92, child: Center(child: child)),
          ],
        ),
      ),
    );
  }
}

class _NotebookCoverMini extends StatelessWidget {
  final Color color;

  const _NotebookCoverMini({required this.color});

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 3 / 4,
      child: Container(
        decoration: BoxDecoration(
          color: color,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(3),
            bottomLeft: Radius.circular(3),
            topRight: Radius.circular(8),
            bottomRight: Radius.circular(8),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.16),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 8,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.18),
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(3),
                    bottomLeft: Radius.circular(3),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 8,
              bottom: 10,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    width: 24,
                    height: 2,
                    color: Colors.white.withValues(alpha: 0.45),
                  ),
                  const SizedBox(height: 3),
                  Container(
                    width: 16,
                    height: 2,
                    color: Colors.white.withValues(alpha: 0.35),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CoverOptionTile extends StatelessWidget {
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _CoverOptionTile({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 82,
        height: 112,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Center(child: _NotebookCoverMini(color: color)),
            if (selected)
              const Positioned(
                bottom: 2,
                right: 2,
                child: _BlueCheckBadge(),
              ),
          ],
        ),
      ),
    );
  }
}

class _PaperTemplateOptionTile extends StatelessWidget {
  final PatternTemplate template;
  final bool landscape;
  final bool selected;
  final VoidCallback onTap;

  const _PaperTemplateOptionTile({
    required this.template,
    required this.landscape,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: landscape ? 116 : 96,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Container(
                  height: landscape ? 82 : 118,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: selected
                          ? MyNoteDesign.selectionBlue
                          : MyNoteDesign.dividerLight,
                      width: selected ? 2.2 : 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.08),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: _PaperTemplateMini(
                      template: template,
                      landscape: landscape,
                    ),
                  ),
                ),
                if (selected)
                  const Positioned(
                    bottom: -6,
                    child: _BlueCheckBadge(),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              notebookPaperTemplateLabel(template),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? MyNoteDesign.selectionBlue : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BlueCheckBadge extends StatelessWidget {
  const _BlueCheckBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      decoration: const BoxDecoration(
        color: MyNoteDesign.selectionBlue,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 4,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: const Center(
        child: PhosphorIcon(
          PhosphorIconsBold.check,
          size: 13,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _PaperTemplateMini extends StatelessWidget {
  final PatternTemplate template;
  final bool landscape;

  const _PaperTemplateMini({
    required this.template,
    this.landscape = false,
  });

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: landscape ? 4 / 3 : 3 / 4,
      child: CustomPaint(
        painter: PaperPatternPreviewPainter(template: template),
      ),
    );
  }
}
