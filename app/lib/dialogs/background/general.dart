part of 'dialog.dart';

class _GeneralBackgroundPropertiesView extends StatefulWidget {
  final ValueChanged<Background> onChanged;

  const _GeneralBackgroundPropertiesView({required this.onChanged});

  @override
  State<_GeneralBackgroundPropertiesView> createState() =>
      _GeneralBackgroundPropertiesViewState();
}

class _GeneralBackgroundPropertiesViewState
    extends State<_GeneralBackgroundPropertiesView> {
  @override
  Widget build(BuildContext context) {
    final patterns = PatternTemplate.values
        .where((element) => element.background != .dark)
        .toList();

    return Column(
      children: [
        Expanded(
          child: GridView(
            padding: const EdgeInsets.all(16),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 200,
              childAspectRatio: 1.1,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            children: [
              ...patterns.map((template) {
                return _BackgroundCard(
                  title: notebookPaperTemplateLabel(template),
                  painter: PaperPatternPreviewPainter(template: template),
                  onTap: () {
                    widget.onChanged(Background.texture(texture: template.create()));
                  },
                );
              }),
              _BackgroundCard(
                title: AppLocalizations.of(context).image,
                icon: const Icon(PhosphorIconsLight.image, size: 48),
                onTap: () async {
                  final state = context.read<DocumentBloc>().state;
                  if (state is! DocumentLoaded) return;
                  final (result, _, _) = await importFile(context, [
                    AssetFileType.image,
                  ]);
                  if (result == null) return;
                  final dataPath = Uri.dataFromBytes(result).toString();
                  final codec = await ui.instantiateImageCodec(result);
                  try {
                    final frame = await codec.getNextFrame();
                    final image = frame.image;
                    final width = image.width.toDouble(),
                        height = image.height.toDouble();
                    image.dispose();
                    widget.onChanged(
                      ImageBackground(
                        source: dataPath,
                        width: width,
                        height: height,
                      ),
                    );
                  } finally {
                    codec.dispose();
                  }
                },
              ),
              _BackgroundCard(
                title: AppLocalizations.of(context).svg,
                icon: const Icon(
                  PhosphorIconsLight.fileSvg,
                  textDirection: .ltr,
                  size: 48,
                ),
                onTap: () async {
                  final state = context.read<DocumentBloc>().state;
                  if (state is! DocumentLoaded) return;
                  final (result, _, _) = await importFile(context, [
                    AssetFileType.svg,
                  ]);
                  if (result == null) return;
                  final dataPath = Uri.dataFromBytes(result).toString();
                  final contentString = normalizeSvgBytes(result);
                  var info = await vg.loadPicture(
                    SvgStringLoader(contentString),
                    null,
                  );
                  try {
                    final size = info.size;
                    var height = size.height, width = size.width;
                    if (!height.isFinite) height = 0;
                    if (!width.isFinite) width = 0;
                    widget.onChanged(
                      SvgBackground(
                        source: dataPath,
                        width: width,
                        height: height,
                      ),
                    );
                  } finally {
                    info.picture.dispose();
                  }
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BackgroundCard extends StatelessWidget {
  final String title;
  final ImageProvider? image;
  final Widget? icon;
  final CustomPainter? painter;
  final VoidCallback onTap;

  const _BackgroundCard({
    required this.title,
    this.image,
    this.icon,
    this.painter,
    required this.onTap,
  }) : assert(image != null || icon != null || painter != null);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = ColorScheme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: const BorderRadius.all(
        Radius.circular(MyNoteDesign.buttonRadius),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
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
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: painter != null
                    ? CustomPaint(painter: painter, size: Size.infinite)
                    : (image != null
                        ? Image(image: image!, fit: BoxFit.cover)
                        : Center(child: icon)),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              title,
              style: TextTheme.of(context).bodyMedium?.copyWith(
                fontWeight: FontWeight.w500,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
