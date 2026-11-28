part of '../renderer.dart';

class PdfRenderer extends Renderer<PdfElement> {
  static const int _kMaxRetainedPdfImages = 28;
  static const int _kMaxTileEdge = 2048;
  static final List<PdfRenderer> _retainedPdfRenderers = [];
  static final Paint _bitmapPaint = Paint()
    ..filterQuality = FilterQuality.medium
    ..isAntiAlias = true;

  final AsyncResource<({ui.Image image, double? scale, int? bucket})> _image;
  final AsyncResource<({ui.Image image, Rect pageRect, double scale})> _tile =
      AsyncResource(disposeValue: (value) => value.image.dispose());
  bool _isHidden = false;
  ui.Image? get image => _image.value?.image;
  double? get renderedScale => _image.value?.scale;
  int? get _renderedBucket => _image.value?.bucket;
  bool get ownsImage => _image.ownsValue;

  PdfRenderer(
    super.element, [
    super.layer,
    ui.Image? image,
    double? renderedScale,
    bool ownsImage = true,
    int? renderedBucket,
  ]) : _image = AsyncResource(
         disposeValue: (value) => value.image.dispose(),
         value: image == null
             ? null
             : (image: image, scale: renderedScale, bucket: renderedBucket),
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
          width = areaWidth == 0 ? element.width : areaWidth;
          final bottom = element.position.y + element.height;
          final areaHeight = min(areaRect.bottom, bottom) - element.position.y;
          height = areaHeight == 0 ? element.height : areaHeight;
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
      _tile.clear();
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
    final image = this.image;

    if (image == null) {
      // Render crisp white/background placeholder while initial bitmap loads
      final paint = Paint()
        ..color = element.background.a > 0
            ? element.background.toColor()
            : Colors.white
        ..style = PaintingStyle.fill;
      canvas.drawRect(rect, paint);
    } else {
      final signedSize = _signedSize;
      canvas.save();
      canvas.translate(element.position.x, element.position.y);
      canvas.scale(signedSize.dx < 0 ? -1 : 1, signedSize.dy < 0 ? -1 : 1);
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Rect.fromLTWH(0, 0, signedSize.dx.abs(), signedSize.dy.abs()),
        _bitmapPaint,
      );
      canvas.restore();

      // Overlay crisp native-DPI cropped tile when zoomed in close on PDF text
      final tile = _tile.value;
      if (tile != null &&
          !element.invert &&
          signedSize.dx > 0 &&
          signedSize.dy > 0) {
        canvas.drawImageRect(
          tile.image,
          Rect.fromLTWH(
            0,
            0,
            tile.image.width.toDouble(),
            tile.image.height.toDouble(),
          ),
          tile.pageRect,
          _bitmapPaint,
        );
      }
    }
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

  @override
  void onHidden(
    EditorController editorController,
    DocumentLoaded blocState,
    CameraTransform renderTransform,
    ui.Size size,
  ) {
    _isHidden = true;
    _tile.clear();
    // Keep recently viewed PDF pages decoded in memory so scrolling back/forth
    // across pages is instant without re-rasterizing or flashing grey.
    _retainedPdfRenderers.remove(this);
    _retainedPdfRenderers.add(this);
    while (_retainedPdfRenderers.length > _kMaxRetainedPdfImages) {
      final oldest = _retainedPdfRenderers.removeAt(0);
      if (!identical(oldest, this) && oldest._isHidden) {
        oldest._image.clear();
        oldest._tile.clear();
      }
    }
  }

  @override
  Future<void> onVisible(
    EditorController editorController,
    DocumentLoaded blocState,
    CameraTransform renderTransform,
    ui.Size size,
  ) async {
    _isHidden = false;
    _retainedPdfRenderers.remove(this);
    final isInteracting = editorController.rendererCubit.isCameraInteracting;
    if (isInteracting && image != null) {
      return;
    }
    final liveTransform = editorController.transformCubit.state;
    final liveSize =
        editorController.rendererCubit.state.cameraViewport.viewportSize ??
        size;
    return _renderImage(
      blocState.assetService,
      blocState.data,
      renderTransform.size * renderTransform.pixelRatio,
      lowRes: isInteracting,
      viewTransform: liveTransform,
      viewportSize: liveSize,
      onRepaint: editorController.rendererCubit.refreshRepaint,
    );
  }

  @override
  Future<void> updateView(
    EditorController editorController,
    DocumentLoaded blocState,
    CameraTransform renderTransform,
    ui.Size size,
  ) async {
    final isInteracting = editorController.rendererCubit.isCameraInteracting;
    if (isInteracting && image != null) {
      return;
    }
    final liveTransform = editorController.transformCubit.state;
    final liveSize =
        editorController.rendererCubit.state.cameraViewport.viewportSize ??
        size;
    final scale = renderTransform.size * renderTransform.pixelRatio;
    return _renderImage(
      blocState.assetService,
      blocState.data,
      scale,
      lowRes: isInteracting,
      viewTransform: liveTransform,
      viewportSize: liveSize,
      onRepaint: editorController.rendererCubit.refreshRepaint,
    );
  }

  Future<void> _renderDetailTile({
    required AssetService assetService,
    required NoteData document,
    required double scale,
    required CameraTransform viewTransform,
    required ui.Size viewportSize,
    VoidCallback? onRepaint,
  }) async {
    final signedSize = _signedSize;
    if (element.invert || signedSize.dx <= 0 || signedSize.dy <= 0) {
      _tile.clear();
      return;
    }
    final pageRect = rect;
    final screenDocRect = viewTransform.localToGlobalRect(
      Offset.zero & viewportSize,
    );
    final visibleOnPage = pageRect.intersect(screenDocRect);
    if (visibleOnPage.isEmpty ||
        visibleOnPage.width < 1 ||
        visibleOnPage.height < 1) {
      _tile.clear();
      return;
    }

    // Check if existing crisp tile already covers the visible region at matching scale
    final existingTile = _tile.value;
    if (existingTile != null &&
        (existingTile.scale - scale).abs() <= existingTile.scale * 0.14 &&
        existingTile.pageRect.left <= visibleOnPage.left + 0.5 &&
        existingTile.pageRect.top <= visibleOnPage.top + 0.5 &&
        existingTile.pageRect.right >= visibleOnPage.right - 0.5 &&
        existingTile.pageRect.bottom >= visibleOnPage.bottom - 0.5) {
      return;
    }

    // Expand visible crop by 35% overscan so small pans stay crisp with zero re-render
    final padX = visibleOnPage.width * 0.35;
    final padY = visibleOnPage.height * 0.35;
    final targetRect = visibleOnPage
        .inflate(max(padX, padY))
        .intersect(pageRect);
    if (targetRect.width < 1 || targetRect.height < 1) return;

    // Clamp tile pixel dimensions so rasterization stays fast (~15-30ms) & low-RAM
    var tileScale = scale;
    final rawTileW = targetRect.width * tileScale;
    final rawTileH = targetRect.height * tileScale;
    final maxTileDim = max(rawTileW, rawTileH);
    if (maxTileDim > _kMaxTileEdge) {
      tileScale *= _kMaxTileEdge / maxTileDim;
    }

    final fullWInt = max(1, (pageRect.width * tileScale).round());
    final fullHInt = max(1, (pageRect.height * tileScale).round());
    final scaleX = fullWInt / pageRect.width;
    final scaleY = fullHInt / pageRect.height;
    final cropX = ((targetRect.left - pageRect.left) * scaleX).floor().clamp(
      0,
      fullWInt - 1,
    );
    final cropY = ((targetRect.top - pageRect.top) * scaleY).floor().clamp(
      0,
      fullHInt - 1,
    );
    final tileW = max(
      1,
      min(fullWInt - cropX, (targetRect.width * scaleX).ceil()),
    );
    final tileH = max(
      1,
      min(fullHInt - cropY, (targetRect.height * scaleY).ceil()),
    );
    if (tileW <= 0 || tileH <= 0) return;

    final exactPageRect = Rect.fromLTWH(
      pageRect.left + cropX / scaleX,
      pageRect.top + cropY / scaleY,
      tileW / scaleX,
      tileH / scaleY,
    );

    await _tile.load(
      (task) async {
        final data = await assetService.getPdfDocument(
          element.source,
          document,
        );
        if (data == null || task.isCanceled) return null;
        return assetService.runPdfRenderTask(() async {
          if (task.isCanceled) return null;
          final raster = await data.pages
              .elementAtOrNull(element.page)
              ?.render(
                x: cropX,
                y: cropY,
                width: tileW,
                height: tileH,
                fullWidth: fullWInt.toDouble(),
                fullHeight: fullHInt.toDouble(),
              );
          if (raster == null) return null;
          try {
            if (task.isCanceled) return null;
            final uiImage = await raster.createImage();
            return (
              image: uiImage,
              pageRect: exactPageRect,
              scale: scale,
            );
          } finally {
            raster.dispose();
          }
        });
      },
      onError: (_, _) => _tile.clear(),
    );
    onRepaint?.call();
  }

  Future<void> _renderImage(
    AssetService assetService,
    NoteData document,
    double scale, {
    bool lowRes = false,
    CameraTransform? viewTransform,
    ui.Size? viewportSize,
    VoidCallback? onRepaint,
  }) async {
    final renderRect = rect;
    final maxSide = max(renderRect.width.abs(), renderRect.height.abs());
    if (maxSide <= 0) return;

    final targetMaxEdge = maxSide * scale;
    final needsDetailTile =
        !lowRes &&
        !element.invert &&
        targetMaxEdge > 2048 * 1.12 &&
        viewTransform != null &&
        viewportSize != null &&
        viewportSize.width > 0 &&
        viewportSize.height > 0;
    if (!needsDetailTile && _tile.value != null) {
      _tile.clear();
    }

    final effectiveScale = lowRes ? scale * 0.5 : scale;
    final desiredBucket = AssetService.quantizePdfDimension(
      maxSide * effectiveScale,
      lowRes: lowRes,
    );

    final baseReady =
        image != null && (lowRes || _renderedBucket == desiredBucket);
    if (baseReady) {
      if (needsDetailTile) {
        await _renderDetailTile(
          assetService: assetService,
          document: document,
          scale: scale,
          viewTransform: viewTransform,
          viewportSize: viewportSize,
          onRepaint: onRepaint,
        );
      }
      return;
    }

    // Fast synchronous LRU cache hit for exact bucket (zero frame delay!)
    final exactCached = assetService.getCachedPdfPage(
      element.source,
      element.page,
      desiredBucket,
      element.invert,
    );
    if (exactCached != null) {
      _image.setValue((
        image: exactCached,
        scale: effectiveScale,
        bucket: desiredBucket,
      ));
      onRepaint?.call();
      if (!lowRes && !element.invert) {
        unawaited(
          assetService.prefetchAdjacentPdfPages(
            source: element.source,
            currentPage: element.page,
            bucket: min(desiredBucket, 1448),
            pageWidth: renderRect.width,
            pageHeight: renderRect.height,
            document: document,
          ),
        );
      }
      if (needsDetailTile) {
        await _renderDetailTile(
          assetService: assetService,
          document: document,
          scale: scale,
          viewTransform: viewTransform,
          viewportSize: viewportSize,
          onRepaint: onRepaint,
        );
      }
      return;
    }

    // Seed synchronously with any already-cached resolution so there is ZERO grey flash
    if (image == null) {
      final fallbackCached = assetService.getAnyCachedPdfPage(
        element.source,
        element.page,
        element.invert,
        preferredBucket: desiredBucket,
      );
      if (fallbackCached != null) {
        _image.setValue((image: fallbackCached, scale: 0.0, bucket: -1));
        onRepaint?.call();
        if (lowRes) return;
      }
    }

    await _image.load(
      (task) async {
        final data = await assetService.getPdfDocument(
          element.source,
          document,
        );
        if (data == null || task.isCanceled) return null;

        final ratio = desiredBucket / maxSide;
        final width = max(1, (renderRect.width.abs() * ratio).round());
        final height = max(1, (renderRect.height.abs() * ratio).round());
        if (width <= 0 || height <= 0) return null;

        return assetService.runPdfRenderTask(() async {
          if (task.isCanceled) return null;
          final rechecked = assetService.getCachedPdfPage(
            element.source,
            element.page,
            desiredBucket,
            element.invert,
          );
          if (rechecked != null) {
            return (
              image: rechecked,
              scale: effectiveScale,
              bucket: desiredBucket,
            );
          }

          final raster = await data.pages
              .elementAtOrNull(element.page)
              ?.render(
                x: 0,
                y: 0,
                width: width,
                height: height,
                fullWidth: width.toDouble(),
                fullHeight: height.toDouble(),
              );
          if (raster == null) return null;
          late ui.Image uiImage;
          img.Image? imageToInvert;
          try {
            if (task.isCanceled) return null;
            if (element.invert) {
              imageToInvert = raster.createImageNF();
            } else {
              uiImage = await raster.createImage();
            }
          } finally {
            raster.dispose();
          }
          if (imageToInvert != null) {
            final cmd = img.Command()
              ..image(imageToInvert)
              ..invert();
            final converted = await cmd.getImage();
            if (task.isCanceled) return null;
            uiImage = await convertImageToFlutterUi(converted ?? imageToInvert);
          }
          assetService.putCachedPdfPage(
            element.source,
            element.page,
            desiredBucket,
            element.invert,
            uiImage,
          );
          if (!lowRes && !element.invert) {
            unawaited(
              assetService.prefetchAdjacentPdfPages(
                source: element.source,
                currentPage: element.page,
                bucket: min(desiredBucket, 1448),
                pageWidth: renderRect.width,
                pageHeight: renderRect.height,
                document: document,
              ),
            );
          }
          return (
            image: uiImage,
            scale: effectiveScale,
            bucket: desiredBucket,
          );
        });
      },
      onError: (error, stackTrace) {
        talker.error(
          'Failed to render PDF element ${element.source}',
          error,
          stackTrace,
        );
        _image.clear();
      },
    );
    onRepaint?.call();
    if (needsDetailTile) {
      await _renderDetailTile(
        assetService: assetService,
        document: document,
        scale: scale,
        viewTransform: viewTransform,
        viewportSize: viewportSize,
        onRepaint: onRepaint,
      );
    }
  }

  @override
  Rect get rect {
    final position = element.position.toOffset();
    return Rect.fromPoints(position, position + _signedSize);
  }

  @override
  PdfRenderer _transform({
    required Offset position,
    required double rotation,
    required double shear,
    double scaleX = 1,
    double scaleY = 1,
    // ignore: unused_element_parameter
    double strokeWidthFactor = 1,
  }) {
    return PdfRenderer(
      element.copyWith(
        position: position.toPoint(),
        rotation: rotation,
        shear: shear,
        constraints: element.constraints.scale(scaleX, scaleY),
      ),
      layer,
      image,
      renderedScale,
      false,
      _renderedBucket,
    );
  }

  @override
  void dispose() {
    _retainedPdfRenderers.remove(this);
    _tile.dispose();
    _image.dispose();
  }
}
