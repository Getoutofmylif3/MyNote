import 'dart:convert';

/// Decodes raw SVG bytes for rendering.
String normalizeSvgBytes(List<int> bytes) => utf8.decode(bytes);
