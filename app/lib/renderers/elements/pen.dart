part of '../renderer.dart';

class PenRenderer extends Renderer<PenElement> {
  static const int _kMaxRetainedHiddenPaths = 1500;
  static final List<PenRenderer> _retainedHiddenPaths = [];

  @override
  Rect rect;

  PenRenderer(
    super.element, [
    super.layer,
    Rect? rect,
    Rect expandedRect = .zero,
  ]) : rect = rect ?? _calculateRect(element.points),
       expandedRect = expandedRect,
       _localExpandedRect = expandedRect {
    if (rotation != 0 || shear != 0) {
      _localExpandedRect = Renderer._inverseAabbFor(
        expandedRect,
        this.rect.center,
        rotation * pi / 180,
        shear,
      );
    }
  }

  @override
  Rect expandedRect;
  Rect _localExpandedRect;

  bool get hasStrokeAndFill =>
      element.property.paint.previewColor.a > 0 &&
      element.property.fillPaint.previewColor.a > 0;

  Path? _cachedFillPath;
  Path? _cachedStrokePath;
  PathHitCalculator? _cachedHitCalculator;
  Paint? _cachedSolidStrokePaint;
  Paint? _cachedSolidForegroundHighlighterPaint;
  Paint? _cachedSolidFillPaint;
  bool _isHidden = false;
  final _strokePaint = ElementPaintRenderer();
  final _fillPaint = ElementPaintRenderer();

  // Creation and import handlers can transform strokes before asset setup.
  // Their local bounds must already be available to preserve the pivot.
  static Rect _calculateRect(List<PathPoint> points) {
    if (points.isEmpty) return Rect.zero;
    var left = points.first.x;
    var top = points.first.y;
    var right = left;
    var bottom = top;
    for (final point in points.skip(1)) {
      left = min(left, point.x);
      top = min(top, point.y);
      right = max(right, point.x);
      bottom = max(bottom, point.y);
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }

  void _clearCachedPaths() {
    _retainedHiddenPaths.remove(this);
    _cachedFillPath = null;
    _cachedStrokePath = null;
    _cachedHitCalculator = null;
    _cachedSolidStrokePaint = null;
    _cachedSolidForegroundHighlighterPaint = null;
    _cachedSolidFillPaint = null;
  }

  void _computePaths() {
    final points = element.points;
    if (points.isEmpty) return;
    final property = element.property;

    if (property.fillPaint.previewColor.a > 0) {
      _cachedFillPath = Path();
      final first = points.first;
      _cachedFillPath!.moveTo(first.x, first.y);
      for (var i = 1; i < points.length; i++) {
        final point = points[i];
        _cachedFillPath!.lineTo(point.x, point.y);
      }
    }

    if (property.paint.previewColor.a > 0) {
      if (points.length == 1) {
        final p = points.first;
        final radius = max(1.0, property.strokeWidth / 2);
        _cachedStrokePath = Path()
          ..addOval(Rect.fromCircle(center: Offset(p.x, p.y), radius: radius));
      } else {
        final outlinePoints = _getOutlinePoints();
        if (outlinePoints.isNotEmpty) {
          final strokePath = Path();
          if (outlinePoints.length < 2) {
            strokePath.addOval(
              Rect.fromCircle(center: outlinePoints[0], radius: 1),
            );
          } else {
            strokePath.moveTo(outlinePoints[0].dx, outlinePoints[0].dy);
            for (int i = 1; i < outlinePoints.length - 1; ++i) {
              final p0 = outlinePoints[i];
              final p1 = outlinePoints[i + 1];
              strokePath.quadraticBezierTo(
                p0.dx,
                p0.dy,
                (p0.dx + p1.dx) / 2,
                (p0.dy + p1.dy) / 2,
              );
            }
          }
          _cachedStrokePath = strokePath;
        }
      }
    }
  }

  bool shouldSimulatePressure() {
    final points = element.points;
    if (points.length < 2) return true;
    final pressure = points[1].pressure;
    for (var i = 2; i < points.length; i++) {
      if (points[i].pressure != pressure) return false;
    }
    return true;
  }

  @override
  Future<void> setup(
    TransformCubit transformCubit,
    NoteData document,
    AssetService assetService,
    DocumentPage page,
  ) async {
    final points = element.points;
    if (points.isEmpty) return;
    final property = element.property;
    rect = _calculateRect(points);
    var topLeftCorner = rect.topLeft;
    var bottomRightCorner = rect.bottomRight;
    for (final element in points) {
      final width = property.strokeWidth + element.pressure * property.thinning;
      topLeftCorner = Offset(
        min(topLeftCorner.dx, element.x - width),
        min(topLeftCorner.dy, element.y - width),
      );
      bottomRightCorner = Offset(
        max(bottomRightCorner.dx, element.x + width),
        max(bottomRightCorner.dy, element.y + width),
      );
    }
    _localExpandedRect = Rect.fromLTRB(
      topLeftCorner.dx,
      topLeftCorner.dy,
      bottomRightCorner.dx,
      bottomRightCorner.dy,
    );
    expandedRect = Renderer._expandedAabbFor(
      _localExpandedRect,
      rotation / 180 * pi,
      shear,
    );
    await Future.wait([
      _strokePaint.setup(property.paint, document, assetService),
      _fillPaint.setup(property.fillPaint, document, assetService),
    ]);
    await super.setup(transformCubit, document, assetService, page);
  }

  @override
  void dispose() {
    _strokePaint.dispose();
    _fillPaint.dispose();
    _clearCachedPaths();
    super.dispose();
  }

  @override
  bool onAssetUpdate(
    NoteData document,
    AssetService assetService,
    DocumentPage page,
    String path,
  ) => _strokePaint.uses(path) || _fillPaint.uses(path);

  @override
  void onVisible(
    EditorController editorController,
    DocumentLoaded blocState,
    CameraTransform renderTransform,
    ui.Size size,
  ) {
    _isHidden = false;
    _retainedHiddenPaths.remove(this);
  }

  @override
  void onHidden(
    EditorController editorController,
    DocumentLoaded blocState,
    CameraTransform renderTransform,
    ui.Size size,
  ) {
    _isHidden = true;
    // Keep recently computed stroke paths cached across pans so scrolling back
    // never triggers synchronous freehand.getStroke() stalls inside paint().
    if (_cachedStrokePath == null && _cachedFillPath == null) return;
    _retainedHiddenPaths.remove(this);
    _retainedHiddenPaths.add(this);
    while (_retainedHiddenPaths.length > _kMaxRetainedHiddenPaths) {
      final oldest = _retainedHiddenPaths.removeAt(0);
      if (!identical(oldest, this) && oldest._isHidden) {
        oldest._cachedFillPath = null;
        oldest._cachedStrokePath = null;
        oldest._cachedHitCalculator = null;
      }
    }
  }

  bool get isHighlighter =>
      element.property.paint.previewColor.a > 0 &&
      element.property.paint.previewColor.a < 200 &&
      element.property.fillPaint.previewColor.a == 0;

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
    _build(canvas, foreground: foreground);
  }

  void buildCombined(Canvas canvas) {
    _build(canvas, combined: true);
  }

  void _build(Canvas canvas, {bool combined = false, bool foreground = false}) {
    final points = element.points;
    if (points.isEmpty) return;
    final property = element.property;

    if (_cachedFillPath == null && _cachedStrokePath == null) {
      _computePaths();
    }

    if (property.fillPaint.previewColor.a > 0 && _cachedFillPath != null) {
      final Paint paint;
      if (!combined && property.fillPaint is SolidElementPaint) {
        paint = _cachedSolidFillPaint ??=
            (_fillPaint.build(property.fillPaint, rect, style: .fill)
              ..strokeCap = StrokeCap.round);
      } else {
        paint = _fillPaint.build(property.fillPaint, rect, style: .fill)
          ..strokeCap = StrokeCap.round;
      }
      _drawPath(canvas, _cachedFillPath!, paint, combined: combined);
    }
    if (property.paint.previewColor.a > 0 && _cachedStrokePath != null) {
      final Paint paint;
      if (!combined && property.paint is SolidElementPaint) {
        if (isHighlighter && foreground) {
          paint = _cachedSolidForegroundHighlighterPaint ??= (() {
            final p = _strokePaint.build(
              property.paint,
              expandedRect,
              style: .fill,
            )..strokeCap = StrokeCap.round;
            p.color = p.color.withValues(alpha: min(p.color.a, 0.3));
            return p;
          })();
        } else {
          paint = _cachedSolidStrokePaint ??= (() {
            final p = _strokePaint.build(
              property.paint,
              expandedRect,
              style: .fill,
            )..strokeCap = StrokeCap.round;
            if (isHighlighter) {
              // Multiply preserves dark PDF text underneath without washing it out.
              p.blendMode = BlendMode.multiply;
            }
            return p;
          })();
        }
      } else {
        paint = _strokePaint.build(
          property.paint,
          expandedRect,
          style: .fill,
        )..strokeCap = StrokeCap.round;
        if (!combined && isHighlighter) {
          if (foreground) {
            paint.color = paint.color.withValues(
              alpha: min(paint.color.a, 0.3),
            );
          } else {
            // Multiply preserves dark PDF text underneath without washing it out.
            paint.blendMode = BlendMode.multiply;
          }
        }
      }
      _drawPath(canvas, _cachedStrokePath!, paint, combined: combined);
    }
  }

  void _drawPath(
    Canvas canvas,
    Path path,
    Paint paint, {
    required bool combined,
  }) {
    if (combined) {
      final blur = paint.maskFilter;
      if (blur == null) {
        paint.blendMode = BlendMode.src;
      } else {
        // Impeller draws the blurred mask as a rectangle, so src would also
        // replace pixels with zero coverage. Remove the destination by the
        // mask's coverage, then add the blurred source at its original opacity.
        canvas.drawPath(
          path,
          Paint()
            ..maskFilter = blur
            ..blendMode = BlendMode.dstOut,
        );
        paint.blendMode = BlendMode.plus;
      }
    }
    canvas.drawPath(path, paint);
  }

  List<Offset> _getOutlinePoints() {
    final currentZoom = element.zoom ?? kMaxZoom;
    final property = element.property;
    final center = rect.center;
    var outlinePoints = freehand.getStroke(
      [
        for (final point in element.points)
          point.scale(currentZoom, center).toFreehandPoint(),
      ],
      options: freehand.StrokeOptions(
        size: property.strokeWidth * currentZoom,
        thinning: property.thinning.clamp(0, 1),
        smoothing: property.smoothing.clamp(0, 1),
        streamline: property.streamline.clamp(.1, 1),
        simulatePressure: shouldSimulatePressure(),
      ),
    );

    return [
      for (final point in outlinePoints)
        point.scaleFromCenter(1 / currentZoom, center),
    ];
  }

  @override
  void buildSvg(
    XmlDocument xml,
    NoteData document,
    DocumentPage page,
    Rect viewportRect,
  ) {
    final points = element.points;
    final property = element.property;
    if (points.isEmpty) return;
    final svg = xml.getElement('svg');
    if (svg == null) return;

    if (property.fillPaint.previewColor.a > 0) {
      final first = points.first;
      final path = StringBuffer('M ${first.x} ${first.y}');
      for (var i = 1; i < points.length; i++) {
        final point = points[i];
        path.write(' L ${point.x} ${point.y}');
      }
      svg.createElement(
        'path',
        attributes: {
          'd': path.toString(),
          ..._svgPaintAttributes(svg, 'fill', property.fillPaint, rect),
          'stroke': 'none',
          'stroke-linecap': 'round',
          'stroke-linejoin': 'round',
        },
      );
    }
    if (property.paint.previewColor.a > 0) {
      // 1. Get the outline points from the input points
      var outlinePoints = _getOutlinePoints();

      // 2. Render the points as a path
      if (outlinePoints.isEmpty) {
        // If the list is empty, don't do anything.
        return;
      }

      final first = outlinePoints.first;
      final path = StringBuffer('M ${first.roundedX()} ${first.roundedY()}');
      for (var i = 1; i < outlinePoints.length; i++) {
        final point = outlinePoints[i];
        path.write(' L ${point.roundedX()} ${point.roundedY()}');
      }
      path.write(' Z');

      svg.createElement(
        'path',
        attributes: {
          'd': path.toString(),
          ..._svgPaintAttributes(svg, 'fill', property.paint, expandedRect),
          'stroke': 'none',
          'stroke-linecap': 'round',
          'stroke-linejoin': 'round',
        },
      );
    }
  }

  List<PathPoint> movePoints(Offset position, double scaleX, double scaleY) {
    final points = element.points;
    if (points.isEmpty) return const [];
    var left = points.first.x;
    var top = points.first.y;
    for (var i = 1; i < points.length; i++) {
      left = min(left, points[i].x);
      top = min(top, points[i].y);
    }
    return [
      for (final point in points)
        point.copyWith(
          x: (point.x - left) * scaleX + position.dx,
          y: (point.y - top) * scaleY + position.dy,
        ),
    ];
  }

  Rect moveRect(
    Offset position,
    double scaleX,
    double scaleY, [
    bool expanded = false,
  ]) {
    final rect = expanded ? expandedRect : this.rect;
    return Rect.fromPoints(
      position,
      position + Offset(rect.width * scaleX, rect.height * scaleY),
    );
  }

  @override
  PenRenderer _transform({
    required Offset position,
    required double rotation,
    required double shear,
    double scaleX = 1,
    double scaleY = 1,
    double strokeWidthFactor = 1,
  }) => PenRenderer(
    element.copyWith(
      rotation: rotation,
      shear: shear,
      points: movePoints(position, scaleX, scaleY),
      property: element.property.copyWith(
        strokeWidth: element.property.strokeWidth * strokeWidthFactor,
      ),
    ),
    layer,
    moveRect(position, scaleX, scaleY),
    moveRect(position, scaleX, scaleY, true),
  );

  @override
  PathHitCalculator createHitCalculator() {
    _cachedHitCalculator ??= PathHitCalculator(rect, element.points, 0);
    return _cachedHitCalculator!;
  }
}

class PathHitCalculator extends HitCalculator {
  final Rect elementRect;
  final List<PathPoint> points;
  final double rotation;
  final double _cos;
  final double _sin;

  PathHitCalculator(this.elementRect, this.points, this.rotation)
    : _cos = rotation == 0 ? 1 : cos(rotation),
      _sin = rotation == 0 ? 0 : sin(rotation);

  Offset _rotatePoint(PathPoint point) {
    if (rotation == 0) return point.toOffset();
    final center = elementRect.center;
    final dx = point.x - center.dx;
    final dy = point.y - center.dy;
    return Offset(
      center.dx + dx * _cos - dy * _sin,
      center.dy + dx * _sin + dy * _cos,
    );
  }

  @override
  bool hitPolygon(
    List<ui.Offset> polygon, {
    HitElementMode hitElementMode = .touchAnywhere,
  }) {
    if (points.isEmpty || polygon.isEmpty || hitElementMode == .none) {
      return false;
    }
    if (!isFinitePolygon(polygon)) return false;
    final path = points.map(_rotatePoint).toList();
    if (hitElementMode == .full) {
      return path.every((point) => isPointInPolygon(polygon, point));
    }
    if (path.length == 1) return isPointInPolygon(polygon, path.first);

    // Precompute polygon AABB once so 99% of stroke segments reject in 4 float
    // comparisons with zero allocations instead of running polygon tests per
    // segment.
    var polyLeft = polygon.first.dx;
    var polyRight = polyLeft;
    var polyTop = polygon.first.dy;
    var polyBottom = polyTop;
    for (var i = 1; i < polygon.length; i++) {
      final p = polygon[i];
      if (p.dx < polyLeft) polyLeft = p.dx;
      if (p.dx > polyRight) polyRight = p.dx;
      if (p.dy < polyTop) polyTop = p.dy;
      if (p.dy > polyBottom) polyBottom = p.dy;
    }
    const epsilon = 1e-10;
    final minX = polyLeft - epsilon;
    final maxX = polyRight + epsilon;
    final minY = polyTop - epsilon;
    final maxY = polyBottom + epsilon;

    // A pen path is open: test each segment without closing the last point
    // back to the first, and include crossings between sparse samples.
    for (var i = 1; i < path.length; i++) {
      final a = path[i - 1];
      final b = path[i];
      if (a.dx < minX && b.dx < minX) continue;
      if (a.dx > maxX && b.dx > maxX) continue;
      if (a.dy < minY && b.dy < minY) continue;
      if (a.dy > maxY && b.dy > maxY) continue;
      if (isPolygonInPolygon(polygon, [a, b])) return true;
    }
    return false;
  }
}
