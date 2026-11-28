part of 'texture.dart';

void drawPatternTextureOnCanvas(
  PatternTexture texture,
  Canvas canvas,
  double scale,
  Offset offset,
  Size size, [
  Offset translation = .zero,
  bool extraLines = false,
  double cameraScale = 1,
]) {
  canvas.drawRect(
    Rect.fromLTWH(translation.dx, translation.dy, size.width, size.height),
    Paint()
      ..color = texture.boxColor.toColor()
      ..style = PaintingStyle.fill,
  );
  if (scale <= 0) return;
  final effectiveCameraScale = cameraScale > 0 ? cameraScale : 1.0;
  if (texture.boxWidth > 0 && texture.boxXCount > 0) {
    final relativeWidth = texture.boxWidth * scale;
    final relativeSpace = texture.boxXSpace * scale;
    final part = texture.boxWidth * texture.boxXCount + texture.boxXSpace;
    final relativePart = relativeWidth * texture.boxXCount + relativeSpace;
    // Skip ultra-dense sub-pixel grids when zoomed far out to avoid thousands
    // of redundant line segments per frame.
    if (relativeWidth * effectiveCameraScale >= 2.5) {
      var xCount = (offset.dx / part).floor();
      if (extraLines) xCount--;
      var x = (xCount * part - offset.dx) * scale;
      final xLimit = size.width + (extraLines ? relativePart : 0);
      final top = translation.dy;
      final bottom = size.height + translation.dy;
      final xPath = Path();
      var count = 0;
      var guard = 0;
      while (x < xLimit && guard < 600) {
        final drawX = x + translation.dx;
        xPath.moveTo(drawX, top);
        xPath.lineTo(drawX, bottom);
        count++;
        guard++;
        if (count >= texture.boxXCount) {
          count = 0;
          x += relativeSpace;
        }
        x += relativeWidth;
      }
      if (guard > 0) {
        final xPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = texture.boxXStroke * scale
          ..color = texture.boxXColor.toColor();
        canvas.drawPath(xPath, xPaint);
      }
    }
  }
  if (texture.boxHeight > 0 && texture.boxYCount > 0) {
    final relativeHeight = texture.boxHeight * scale;
    final relativeSpace = texture.boxYSpace * scale;
    final part = texture.boxHeight * texture.boxYCount + texture.boxYSpace;
    final relativePart = relativeHeight * texture.boxYCount + relativeSpace;
    if (relativeHeight * effectiveCameraScale >= 2.5) {
      var yCount = (offset.dy / part).floor();
      if (extraLines) yCount--;
      var y = (yCount * part - offset.dy) * scale;
      final yLimit = size.height + (extraLines ? relativePart : 0);
      final left = translation.dx;
      final right = size.width + translation.dx;
      final yPath = Path();
      var count = 0;
      var guard = 0;
      while (y < yLimit && guard < 600) {
        final drawY = y + translation.dy;
        yPath.moveTo(left, drawY);
        yPath.lineTo(right, drawY);
        count++;
        guard++;
        if (count >= texture.boxYCount) {
          count = 0;
          y += relativeSpace;
        }
        y += relativeHeight;
      }
      if (guard > 0) {
        final yPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = texture.boxYStroke * scale
          ..color = texture.boxYColor.toColor();
        canvas.drawPath(yPath, yPaint);
      }
    }
  }
}

void drawPatternTextureOnSvg(
  PatternTexture texture,
  XmlDocument xml,
  Offset offset,
  Size size, [
  Offset translation = .zero,
  bool extraLines = false,
]) {
  final id = createUniqueId();
  var g = xml
      .getOrCreateElement('svg')
      .createElement('g', id: 'pattern-texture-$id');

  g.createElement(
    'rect',
    attributes: {
      'x': '${translation.dx}px',
      'y': '${translation.dy}px',
      'width': '${size.width}px',
      'height': '${size.height}px',
      'fill': texture.boxColor.toHexString(alpha: false),
      'fill-opacity': '${texture.boxColor.a / 255}',
    },
  );
  if (texture.boxWidth > 0 && texture.boxXCount > 0) {
    final part = texture.boxWidth * texture.boxXCount + texture.boxXSpace;
    final xLimit = size.width + (extraLines ? part : 0);
    int xCount = (offset.dx / part).floor();
    if (extraLines) xCount--;
    double x = xCount * part - offset.dx;

    int count = 0;
    while (x < xLimit) {
      final currentX = translation.dx + x;
      g.createElement(
        'line',
        attributes: {
          'x1': '${currentX}px',
          'y1': '${translation.dy}px',
          'x2': '${currentX}px',
          'y2': '${translation.dy + size.height}px',
          'stroke': texture.boxXColor.toHexString(alpha: false),
          'stroke-opacity': '${texture.boxXColor.a / 255}',
          'stroke-width': '${texture.boxXStroke}',
        },
      );
      count++;
      if (count >= texture.boxXCount) {
        count = 0;
        x += texture.boxXSpace;
      }
      x += texture.boxWidth;
    }
  }
  if (texture.boxHeight > 0 && texture.boxYCount > 0) {
    final part = texture.boxHeight * texture.boxYCount + texture.boxYSpace;
    final yLimit = size.height + (extraLines ? part : 0);
    int yCount = (offset.dy / part).floor();
    if (extraLines) yCount--;
    double y = yCount * part - offset.dy;

    int count = 0;
    while (y < yLimit) {
      final currentY = translation.dy + y;
      g.createElement(
        'line',
        attributes: {
          'x1': '${translation.dx}px',
          'y1': '${currentY}px',
          'x2': '${translation.dx + size.width}px',
          'y2': '${currentY}px',
          'stroke': texture.boxYColor.toHexString(alpha: false),
          'stroke-opacity': '${texture.boxYColor.a / 255}',
          'stroke-width': '${texture.boxYStroke}',
        },
      );
      count++;
      if (count >= texture.boxYCount) {
        count = 0;
        y += texture.boxYSpace;
      }
      y += texture.boxHeight;
    }
  }
}
