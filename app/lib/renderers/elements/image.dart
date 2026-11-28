part of '../renderer.dart';

class ImageRenderer extends Renderer<ImageElement> {
  static final Paint _fastPaint = Paint()
    ..filterQuality = FilterQuality.low
    ..isAntiAlias = false;
  static final Paint _mediumPaint = Paint()
    ..filterQuality = FilterQuality.medium
    ..isAntiAlias = true;
  static final Paint _placeholderPaint = Paint()
    ..color = Colors.grey.shade200
    ..style = PaintingStyle.fill;

  final AsyncResource<({ui.Image image, int? bucket, double? scale})> _image;
  ui.Image? get image => _image.value?.image;
  int? get _renderedBucket => _image.value?.bucket;
  double? get _renderedScale => _image.value?.scale;
  bool get ownsImage => _image.ownsValue;

  ImageRenderer(
    super.element, [
    super.layer,
    ui.Image? image,
    bool ownsImage = true,
    int? renderedBucket,
    double? renderedScale,
  ]) : _image = AsyncResource(
         disposeValue: (value) => value.image.dispose(),
         value: image == null
             ? null
             : (image: image, bucket: renderedBucket, scale: renderedScale),
         ownsValue: ownsImage,
       );

  Offset get _signedSize {
    final constraints = element.constraints;
    var width = element.width;
    var height = element.height;
    if (constraints is ScaledElementConstraints) {
      width *= constraints.scaleX == 0 ? 1 : constraints.scaleX;
      height *= constraints.scaleY == 0 ? 1 : constraints.scaleY;
    } else if (constraints is FixedElementConstraints) {
      width = constraints.width == 0 ? width : constraints.width;
      height = constraints.height == 0 ? height : constraints.height;
    } else if (constraints is DynamicElementConstraints) {
      width = constraints.width;
      height = constraints.height;
      final ratio = constraints.aspectRatio;
      if (ratio != 0) {
        if (width == 0) width = height * ratio;
        if (height == 0) height = width / ratio;
      }
      if (constraints.includeArea) {
        final areaRect = area?.rect;
        if (areaRect == null) {
          width = element.width;
          height = element.height;
        } else {
          final right = element.position.x + element.width;
          final areaWidth = min(areaRect.right, right) - element.position.x;
          width = areaWidth <= 0 ? element.width : areaWidth;
          final bottom = element.position.y + element.height;
          final areaHeight = min(areaRect.bottom, bottom) - element.position.y;
          height = areaHeight <= 0 ? element.height : areaHeight;
        }
      }
      if (width == 0) width = element.width;
      if (height == 0) height = element.height;
    }
    return Offset(width, height);
  }

  @override
  bool onAssetUpdate(
    NoteData document,
    AssetService assetService,
    DocumentPage page,
    String path,
  ) {
    final uri = Uri.tryParse(element.source);
    if (uri != null && uri.hasScheme && !uri.isScheme('file')) return false;
    final sourcePath = uri?.path ?? element.source;
    final shouldUpdate = sourcePath == path;
    if (shouldUpdate) {
      _image.clear();
    }
    return shouldUpdate;
  }

  @override
  void build(
    Canvas canvas,
    Size size,
    NoteData document,
    DocumentPage page,
    DocumentInfo info,
    CameraTransform transform, [
    ColorScheme? colorScheme,
    bool foreground = false,
  ]) {
    final loadedImage = image;
    if (loadedImage == null) {
      // Render placeholder
      canvas.drawRect(rect, _placeholderPaint);
      return;
    }
    final currentScale = transform.size * transform.pixelRatio;
    final isFastZoom =
        transform.friction != null ||
        (_renderedScale != null &&
            _renderedScale! > 0 &&
            (_renderedScale! - currentScale).abs() > _renderedScale! * 0.15);
    final paint = isFastZoom ? _fastPaint : _mediumPaint;

    final signedSize = _signedSize;
    canvas.save();
    canvas.translate(element.position.x, element.position.y);
    canvas.scale(signedSize.dx < 0 ? -1 : 1, signedSize.dy < 0 ? -1 : 1);
    canvas.drawImageRect(
      loadedImage,
      Rect.fromLTWH(
        0,
        0,
        loadedImage.width.toDouble(),
        loadedImage.height.toDouble(),
      ),
      Rect.fromLTWH(0, 0, signedSize.dx.abs(), signedSize.dy.abs()),
      paint,
    );
    canvas.restore();
  }

  @override
  void buildSvg(
    XmlDocument xml,
    NoteData document,
    DocumentPage page,
    Rect viewportRect,
  ) {
    if (!rect.overlaps(viewportRect)) return;
    // Create data url
    final data = element.getUriData(document, 'image/png').toString();
    final signedSize = _signedSize;
    final flipX = signedSize.dx < 0;
    final flipY = signedSize.dy < 0;
    final svgTransform = flipX || flipY
        ? 'translate(${flipX ? rect.left + rect.right : 0} '
              '${flipY ? rect.top + rect.bottom : 0}) '
              'scale(${flipX ? -1 : 1} ${flipY ? -1 : 1})'
        : null;
    // Create image
    xml
        .getElement('svg')
        ?.createElement(
          'image',
          attributes: {
            'x': '${rect.left}px',
            'y': '${rect.top}px',
            'width': '${rect.width}px',
            'height': '${rect.height}px',
            'xlink:href': data,
            'transform': ?svgTransform,
          },
        );
  }

  Future<void> _loadScaledImage(
    EditorController editorController,
    DocumentLoaded blocState,
    CameraTransform renderTransform,
  ) async {
    final isInteracting =
        editorController.rendererCubit.isCameraInteracting ||
        renderTransform.friction != null;
    if (isInteracting && image != null) return;

    final scale = renderTransform.size * renderTransform.pixelRatio;
    final renderRect = rect;
    final maxSide = max(renderRect.width.abs(), renderRect.height.abs());
    final effectiveScale = isInteracting ? scale * 0.5 : scale;
    final desiredBucket = AssetService.quantizeImageDimension(
      maxSide > 0 ? maxSide * effectiveScale : 1024,
      lowRes: isInteracting,
    );
    if (image != null && _renderedBucket == desiredBucket) return;

    if (image == null) {
      final cachedPreview = blocState.assetService.getAnyCachedScaledImage(
        element.source,
      );
      if (cachedPreview != null) {
        await _image.load(
          (_) async => (image: cachedPreview, bucket: -1, scale: 0.0),
        );
        editorController.rendererCubit.refreshRepaint();
        if (isInteracting) return;
      }
    }

    try {
      await _image.load((task) async {
        final loaded = await blocState.assetService.getImageForScale(
          element.source,
          blocState.data,
          bucket: desiredBucket,
          originalWidth: element.width,
          originalHeight: element.height,
        );
        if (loaded == null || task.isCanceled) {
          loaded?.dispose();
          return null;
        }
        return (image: loaded, bucket: desiredBucket, scale: scale);
      });
      editorController.rendererCubit.refreshRepaint();
    } catch (_) {}
  }

  @override
  Future<void> onVisible(
    EditorController editorController,
    DocumentLoaded blocState,
    CameraTransform renderTransform,
    ui.Size size,
  ) => _loadScaledImage(editorController, blocState, renderTransform);

  @override
  Future<void> updateView(
    EditorController editorController,
    DocumentLoaded blocState,
    CameraTransform renderTransform,
    ui.Size size,
  ) => _loadScaledImage(editorController, blocState, renderTransform);

  @override
  void onHidden(
    EditorController editorController,
    DocumentLoaded blocState,
    CameraTransform renderTransform,
    ui.Size size,
  ) {
    _image.clear();
  }

  @override
  Rect get rect {
    final position = element.position.toOffset();
    return Rect.fromPoints(position, position + _signedSize);
  }

  @override
  ImageRenderer _transform({
    required Offset position,
    required double rotation,
    required double shear,
    double scaleX = 1,
    double scaleY = 1,
    // ignore: unused_element_parameter
    double strokeWidthFactor = 1,
  }) {
    return ImageRenderer(
      element.copyWith(
        position: position.toPoint(),
        rotation: rotation,
        shear: shear,
        constraints: element.constraints.scale(scaleX, scaleY),
      ),
      layer,
      image,
      false,
      _renderedBucket,
      _renderedScale,
    );
  }

  @override
  void dispose() {
    _image.dispose();
  }

  @override
  Map<RendererOperation, RendererOperationCallback> getOperations() {
    Future<void> updateImage(
      DocumentBloc bloc,
      void Function(img.Command) update,
    ) async {
      final asset = Uri.tryParse(element.source);
      if (asset == null ||
          (!asset.isScheme('file') && asset.scheme.isNotEmpty)) {
        return;
      }
      final docState = bloc.state;
      final fullImage = docState is DocumentLoaded
          ? await docState.assetService.getImage(element.source, docState.data)
          : null;
      final sourceImage = fullImage ?? image;
      if (sourceImage == null) return;
      try {
        final imgImage = await convertFlutterUiToImage(sourceImage);
        var cmd = img.Command()..image(imgImage);
        update(cmd);
        cmd.encodePng();
        final converted = await cmd.getBytesThread();
        if (converted == null) return;
        bloc.add(AssetUpdated(asset.path, converted));
      } finally {
        fullImage?.dispose();
      }
    }

    return {
      .invert: (bloc, context) => updateImage(bloc, (cmd) => cmd.invert()),
      .background: (bloc, context) =>
          updateImage(bloc, (cmd) => cmd.filter(updateImageBackground())),
      .grayscale: (bloc, context) =>
          updateImage(bloc, (cmd) => cmd.grayscale()),
    };
  }
}
