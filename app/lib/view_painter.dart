import 'package:butterfly/cubits/settings.dart';
import 'package:butterfly/helpers/rect.dart';
import 'package:butterfly/models/viewport.dart';
import 'package:butterfly/renderers/renderer.dart';
import 'package:butterfly/views/navigator/constants.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_leap/material_leap.dart';

import 'cubits/transform.dart';
import 'selections/selection.dart';

void _paintRenderer(
  Canvas canvas,
  Size size,
  NoteData document,
  DocumentPage page,
  DocumentInfo info,
  CameraTransform transform,
  ColorScheme? colorScheme,
  Renderer renderer, {
  bool foreground = false,
  bool combined = false,
}) {
  final transformed = renderer.transformCanvas(canvas);
  if (combined && renderer is PenRenderer) {
    renderer.buildCombined(canvas);
  } else {
    renderer.build(
      canvas,
      size,
      document,
      page,
      info,
      transform,
      colorScheme,
      foreground,
    );
  }
  if (transformed) canvas.restore();
}

Rect? _groupBounds(Iterable<PenRenderer> renderers) {
  Rect? bounds;
  for (final renderer in renderers) {
    final rect = renderer.expandedRect;
    final property = renderer.element.property;
    // Let the canvas determine the layer bounds when blur extends past them.
    if (rect.isEmpty ||
        property.paint.blur > 0 ||
        property.fillPaint.blur > 0) {
      return null;
    }
    bounds = bounds?.expandToInclude(rect) ?? rect;
  }
  return bounds;
}

void _paintRenderers(
  Canvas canvas,
  Size size,
  NoteData document,
  DocumentPage page,
  DocumentInfo info,
  CameraTransform transform,
  ColorScheme? colorScheme,
  Iterable<Renderer> renderers, {
  bool foreground = false,
}) {
  final rendererList = renderers is List<Renderer>
      ? renderers
      : renderers.toList();
  Map<String, List<PenRenderer>>? groups;
  for (final renderer in rendererList.whereType<PenRenderer>()) {
    final combineId = renderer.element.combineId;
    if (combineId != null) {
      (groups ??= {}).putIfAbsent(combineId, () => []).add(renderer);
    }
  }
  if (groups == null) {
    for (final renderer in rendererList) {
      _paintRenderer(
        canvas,
        size,
        document,
        page,
        info,
        transform,
        colorScheme,
        renderer,
        foreground: foreground,
      );
    }
    return;
  }
  final paintedGroups = <String>{};
  for (final renderer in rendererList) {
    final combineId = renderer is PenRenderer
        ? renderer.element.combineId
        : null;
    if (combineId == null) {
      _paintRenderer(
        canvas,
        size,
        document,
        page,
        info,
        transform,
        colorScheme,
        renderer,
        foreground: foreground,
      );
      continue;
    }
    if (!paintedGroups.add(combineId)) continue;
    final group = groups[combineId]!;
    if (group.length == 1 && !group.single.hasStrokeAndFill) {
      _paintRenderer(
        canvas,
        size,
        document,
        page,
        info,
        transform,
        colorScheme,
        group.first,
        foreground: foreground,
      );
      continue;
    }
    final isHighlighterGroup =
        !foreground && group.every((r) => r.isHighlighter);
    canvas.saveLayer(
      _groupBounds(group),
      Paint()
        ..blendMode = isHighlighterGroup ? BlendMode.multiply : BlendMode.srcOver,
    );
    for (final groupedRenderer in group) {
      _paintRenderer(
        canvas,
        size,
        document,
        page,
        info,
        transform,
        colorScheme,
        groupedRenderer,
        foreground: foreground,
        combined: true,
      );
    }
    canvas.restore();
  }
}

class ForegroundPainter extends CustomPainter {
  final ColorScheme colorScheme;
  final NoteData document;
  final DocumentPage page;
  final DocumentInfo info;
  final List<Renderer> renderers;
  final CameraTransform transform;
  final CameraTransform Function()? transformProvider;
  final Selection? selection;
  final NavigatorPosition navigatorPosition;
  final List<Renderer> Function()? liveRenderers;

  ForegroundPainter(
    this.renderers,
    this.document,
    this.page,
    this.info,
    this.colorScheme, [
    this.transform = const CameraTransform(),
    this.selection,
    this.navigatorPosition = .left,
    Listenable? repaint,
    this.liveRenderers,
    this.transformProvider,
  ]) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final sel = selection;
    final live = liveRenderers?.call();
    final hasLive = live != null && live.isNotEmpty;
    if (renderers.isEmpty && !hasLive && sel == null) return;
    final activeTransform = transformProvider?.call() ?? transform;
    canvas.save();
    activeTransform.applyToCanvas(canvas);
    final allRenderers = hasLive ? [...renderers, ...live] : renderers;
    _paintRenderers(
      canvas,
      size,
      document,
      page,
      info,
      activeTransform,
      colorScheme,
      allRenderers,
      foreground: true,
    );
    if (sel is ElementSelection) {
      _drawSelection(canvas, size, sel, activeTransform);
    }
    canvas.restore();
  }

  void _drawSelection(
    Canvas canvas,
    Size size,
    ElementSelection selection,
    CameraTransform activeTransform,
  ) {
    final rect = selection.expandedRect;
    if (rect == null) return;
    // Don't allow drawing outside the bounds of the viewport.
    var viewport =
        Offset.zero & Size(size.width - kNavigationRailWidth, size.height);
    if (navigatorPosition == .left) {
      viewport = viewport.translate(kNavigationRailWidth, 0);
    }
    final bounds = activeTransform.localToGlobalRect(viewport);
    final intersection = rect.intersect(bounds);
    if (intersection.isEmpty) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(intersection, const Radius.circular(2)),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = colorScheme.primary
        ..strokeWidth = 5 / activeTransform.size,
    );
  }

  @override
  bool shouldRepaint(ForegroundPainter oldDelegate) =>
      oldDelegate.renderers != renderers ||
      (transformProvider == null && oldDelegate.transform != transform) ||
      oldDelegate.selection != selection ||
      oldDelegate.colorScheme != colorScheme;
}

class ViewPainter extends CustomPainter {
  static final Paint _imagePaint = Paint()..filterQuality = FilterQuality.medium;

  final NoteData document;
  final DocumentPage page;
  final DocumentInfo info;
  final Area? currentArea;
  final bool renderBackground, renderBaked, renderBakedLayers;
  final CameraViewport cameraViewport;
  final CameraTransform transform;
  final CameraTransform Function()? transformProvider;
  final ColorScheme? colorScheme;
  final Set<String>? invisibleLayers;
  final Rect? notebookPageRect;
  final bool isNotebookFramed;
  final bool showCanvasGuide;
  final bool isDark;
  final Color? backdropColor;

  const ViewPainter(
    this.document,
    this.page,
    this.info, {
    super.repaint,
    this.currentArea,
    this.invisibleLayers,
    this.renderBackground = true,
    this.renderBaked = true,
    this.renderBakedLayers = true,
    required this.cameraViewport,
    this.colorScheme,
    this.transform = const CameraTransform(),
    this.transformProvider,
    this.notebookPageRect,
    this.isNotebookFramed = false,
    this.showCanvasGuide = false,
    this.isDark = false,
    this.backdropColor,
  });

  void _paintNotebookShadow(Canvas canvas, Rect pageScreenRect) {
    // Cheap multi-layer elevation drop shadow (zero GPU MaskFilter.blur pass).
    final baseAlpha = isDark ? 0.16 : 0.05;
    final p1 = Paint()..color = Colors.black.withValues(alpha: baseAlpha * 0.55);
    final p2 = Paint()..color = Colors.black.withValues(alpha: baseAlpha * 0.85);
    final p3 = Paint()..color = Colors.black.withValues(alpha: baseAlpha * 1.15);
    canvas.drawRect(pageScreenRect.inflate(6).shift(const Offset(0, 4)), p1);
    canvas.drawRect(pageScreenRect.inflate(3).shift(const Offset(0, 2.5)), p2);
    canvas.drawRect(pageScreenRect.inflate(1).shift(const Offset(0, 1.5)), p3);
  }

  void _paintNotebookBorder(Canvas canvas, Rect pageScreenRect) {
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = isDark ? const Color(0xFF333844) : const Color(0xFFD9DEE8);
    canvas.drawRect(pageScreenRect, borderPaint);
  }

  void _paintNotebookCanvasGuide(Canvas canvas, Rect pageScreenRect) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..color = (isDark ? Colors.white : const Color(0xFF2E5A9E))
          .withValues(alpha: 0.32);
    const dashLength = 8.0;
    const gapLength = 6.0;
    final path = Path();
    void addDashedLine(Offset start, Offset end) {
      final total = (end - start).distance;
      if (total <= 0) return;
      final dir = (end - start) / total;
      var dist = 0.0;
      while (dist < total) {
        final next = (dist + dashLength).clamp(0.0, total);
        final p0 = start + dir * dist;
        final p1 = start + dir * next;
        path.moveTo(p0.dx, p0.dy);
        path.lineTo(p1.dx, p1.dy);
        dist += dashLength + gapLength;
      }
    }

    addDashedLine(pageScreenRect.topLeft, pageScreenRect.topRight);
    addDashedLine(pageScreenRect.topRight, pageScreenRect.bottomRight);
    addDashedLine(pageScreenRect.bottomRight, pageScreenRect.bottomLeft);
    addDashedLine(pageScreenRect.bottomLeft, pageScreenRect.topLeft);
    canvas.drawPath(path, paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final activeTransform = transformProvider?.call() ?? transform;
    final pageScreenRect = notebookPageRect != null
        ? activeTransform.globalToLocalRect(notebookPageRect!)
        : null;
    final clipToNotebook = isNotebookFramed && pageScreenRect != null;

    if (renderBackground) {
      if (clipToNotebook) {
        if (backdropColor != null) {
          canvas.drawColor(backdropColor!, BlendMode.src);
        }
        _paintNotebookShadow(canvas, pageScreenRect);
        canvas.save();
        canvas.clipRect(pageScreenRect);
        canvas.drawRect(
          pageScreenRect,
          Paint()..color = Colors.white,
        );
      } else {
        canvas.drawColor(Colors.white, BlendMode.src);
      }
    }

    canvas.save();
    activeTransform.applyToCanvas(canvas);
    if (renderBackground) {
      for (final e in cameraViewport.backgrounds) {
        e.build(
          canvas,
          size,
          document,
          page,
          info,
          activeTransform,
          colorScheme,
        );
      }
    }
    final belowLayerImage = cameraViewport.belowLayerImage;
    final bakedRect = cameraViewport.toRect();
    if (renderBakedLayers && belowLayerImage != null) {
      canvas.drawImageRect(
        belowLayerImage,
        cameraViewport.toImageSourceRect(
          Size(
            belowLayerImage.width.toDouble(),
            belowLayerImage.height.toDouble(),
          ),
        ),
        bakedRect,
        _imagePaint,
      );
    }
    final areaRect = currentArea?.rect;
    final areaSelectionWidth = 5 / activeTransform.size;
    if (areaRect != null) {
      final visibleRect = activeTransform.localToGlobalRect(Offset.zero & size);
      final currentAreaColor = currentArea?.color?.toColor();
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..color = currentAreaColor ?? colorScheme?.primary ?? Colors.green
        ..strokeWidth = areaSelectionWidth;
      canvas.drawRect(areaRect.inflate(areaSelectionWidth / 2), paint);
      for (final area in page.areas) {
        if (area == currentArea || !area.rect.overlaps(visibleRect)) continue;
        if (areaRect.overlaps(area.rect)) continue;
        final areaPaint = Paint()
          ..style = PaintingStyle.stroke
          ..color =
              area.color?.toColor() ?? colorScheme?.secondary ?? Colors.grey
          ..strokeWidth = areaSelectionWidth;
        canvas.drawRect(area.rect.inflate(areaSelectionWidth / 2), areaPaint);
      }
      canvas.clipRect(areaRect);
    }
    final image = cameraViewport.image;
    if (image != null &&
        renderBaked &&
        (cameraViewport.bakedElements.isNotEmpty ||
            cameraViewport.visibleUnbakedElements.isNotEmpty)) {
      // Draw our baked image, scaling it down with drawImageRect.
      try {
        canvas.drawImageRect(
          image,
          cameraViewport.toImageSourceRect(
            Size(image.width.toDouble(), image.height.toDouble()),
          ),
          bakedRect,
          _imagePaint,
        );
      } catch (_) {}
    }
    final screenDocRect = activeTransform.localToGlobalRect(Offset.zero & size);
    final renderers = cameraViewport.visibleUnbakedElements.where((renderer) {
      final state = cameraViewport.rendererStates[renderer.id];
      if ((invisibleLayers?.contains(renderer.layer) ?? false) ||
          state == .hidden) {
        return false;
      }
      final bounds = renderer.expandedRect;
      return bounds == null || bounds.overlaps(screenDocRect);
    });
    _paintRenderers(
      canvas,
      size,
      document,
      page,
      info,
      activeTransform,
      colorScheme,
      renderers,
    );
    final aboveLayerImage = cameraViewport.aboveLayerImage;
    if (renderBakedLayers && aboveLayerImage != null) {
      canvas.drawImageRect(
        aboveLayerImage,
        cameraViewport.toImageSourceRect(
          Size(
            aboveLayerImage.width.toDouble(),
            aboveLayerImage.height.toDouble(),
          ),
        ),
        bakedRect,
        _imagePaint,
      );
    }
    canvas.restore();

    if (renderBackground && clipToNotebook) {
      canvas.restore();
      _paintNotebookBorder(canvas, pageScreenRect);
    } else if (renderBackground && showCanvasGuide && pageScreenRect != null) {
      _paintNotebookCanvasGuide(canvas, pageScreenRect);
    }
  }

  @override
  bool shouldRepaint(ViewPainter oldDelegate) {
    final shouldRepaint =
        !identical(document, oldDelegate.document) ||
        !identical(page, oldDelegate.page) ||
        !identical(info, oldDelegate.info) ||
        renderBackground != oldDelegate.renderBackground ||
        renderBaked != oldDelegate.renderBaked ||
        renderBakedLayers != oldDelegate.renderBakedLayers ||
        (transformProvider == null && transform != oldDelegate.transform) ||
        !identical(cameraViewport, oldDelegate.cameraViewport) ||
        (!identical(invisibleLayers, oldDelegate.invisibleLayers) &&
            !setEquals(invisibleLayers, oldDelegate.invisibleLayers)) ||
        !identical(currentArea, oldDelegate.currentArea) ||
        colorScheme != oldDelegate.colorScheme ||
        notebookPageRect != oldDelegate.notebookPageRect ||
        isNotebookFramed != oldDelegate.isNotebookFramed ||
        showCanvasGuide != oldDelegate.showCanvasGuide ||
        isDark != oldDelegate.isDark ||
        backdropColor != oldDelegate.backdropColor;
    return shouldRepaint;
  }
}
