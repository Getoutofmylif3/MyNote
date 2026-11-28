import 'dart:async';
import 'dart:collection';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:butterfly/services/logger.dart';
import 'package:butterfly/helpers/pdf.dart';
import 'package:butterfly/helpers/svg.dart';
import 'package:butterfly_api/butterfly_api.dart';
import 'package:butterfly/helpers/element.dart' as element_helper;
import 'package:flutter/foundation.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:pdfrx/pdfrx.dart';

Uint8List? _getDataFromSource((NoteData, String) message) =>
    element_helper.getDataFromSource(message.$1, message.$2);

typedef _PdfPageKey = ({String source, int page, int bucket, bool invert});
typedef _ScaledImageKey = ({String path, int bucket});

class _RenderSemaphore {
  _RenderSemaphore(this._maxConcurrent);

  final int _maxConcurrent;
  int _running = 0;
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();

  Future<T> run<T>(Future<T> Function() action) async {
    if (_running >= _maxConcurrent) {
      final waiter = Completer<void>();
      _waiters.addLast(waiter);
      await waiter.future;
    }
    _running++;
    try {
      return await action();
    } finally {
      _running--;
      if (_waiters.isNotEmpty) {
        _waiters.removeFirst().complete();
      }
    }
  }
}

class AssetService() {
  static const List<int> _pdfScaleBuckets = [
    384,
    512,
    768,
    1024,
    1448,
    2048,
  ];
  static const List<int> _imageScaleBuckets = [512, 1024, 2048];
  static const int _maxPdfCacheBytes = 160 * 1024 * 1024;
  static const int _maxScaledImageCacheBytes = 64 * 1024 * 1024;

  final Map<String, Future<ui.Image?>> _images = {};
  final Map<String, Future<Uint8List?>> _dataCache = {};
  final Map<String, Future<PdfDocument?>> _pdfs = {};
  final LinkedHashMap<_PdfPageKey, ({ui.Image image, int bytes})>
  _pdfPageCache = LinkedHashMap();
  final LinkedHashMap<_ScaledImageKey, ({ui.Image image, int bytes})>
  _scaledImageCache = LinkedHashMap();
  final Map<_ScaledImageKey, Future<ui.Image?>> _pendingScaledImages = {};
  final _RenderSemaphore _pdfRenderSemaphore = _RenderSemaphore(4);
  final Set<_PdfPageKey> _pendingPrefetches = {};

  int _pdfCacheBytes = 0;
  int _scaledImageCacheBytes = 0;
  int _prefetchRunning = 0;
  bool _disposed = false;

  static int quantizePdfDimension(double targetMaxEdge, {bool lowRes = false}) {
    final cap = lowRes ? 1024 : 2048;
    final clamped = targetMaxEdge.clamp(384.0, cap.toDouble());
    for (final bucket in _pdfScaleBuckets) {
      if (bucket >= cap) return cap;
      if (clamped <= bucket * 1.12) return bucket;
    }
    return cap;
  }

  static int quantizeImageDimension(
    double targetMaxEdge, {
    bool lowRes = false,
  }) {
    final cap = lowRes ? 768 : 2048;
    final clamped = targetMaxEdge.clamp(256.0, cap.toDouble());
    for (final bucket in _imageScaleBuckets) {
      if (bucket >= cap) return cap;
      if (clamped <= bucket * 1.15) return bucket;
    }
    return cap;
  }

  Future<T> runPdfRenderTask<T>(Future<T> Function() action) =>
      _pdfRenderSemaphore.run(action);

  bool hasCachedPdfPage(String source, int page, int bucket, bool invert) =>
      !_disposed &&
      _pdfPageCache.containsKey((
        source: source,
        page: page,
        bucket: bucket,
        invert: invert,
      ));

  Future<void> prefetchAdjacentPdfPages({
    required String source,
    required int currentPage,
    required int bucket,
    required double pageWidth,
    required double pageHeight,
    required NoteData document,
  }) async {
    for (final targetPage in [currentPage + 1, currentPage - 1, currentPage + 2]) {
      if (_disposed || _prefetchRunning >= 2) break;
      if (targetPage < 0) continue;
      unawaited(
        prefetchPdfPage(
          source: source,
          page: targetPage,
          bucket: bucket,
          pageWidth: pageWidth,
          pageHeight: pageHeight,
          document: document,
        ),
      );
    }
  }

  Future<void> prefetchPdfPage({
    required String source,
    required int page,
    required int bucket,
    required double pageWidth,
    required double pageHeight,
    required NoteData document,
  }) async {
    final key = (source: source, page: page, bucket: bucket, invert: false);
    if (_disposed ||
        page < 0 ||
        _prefetchRunning >= 2 ||
        _pendingPrefetches.contains(key) ||
        hasCachedPdfPage(source, page, bucket, false)) {
      return;
    }
    final maxSide = max(pageWidth.abs(), pageHeight.abs());
    if (maxSide <= 0) return;
    final ratio = bucket / maxSide;
    final width = max(1, (pageWidth.abs() * ratio).round());
    final height = max(1, (pageHeight.abs() * ratio).round());
    _pendingPrefetches.add(key);
    _prefetchRunning++;
    try {
      final doc = await getPdfDocument(source, document);
      if (doc == null || _disposed || page >= doc.pages.length) return;
      if (hasCachedPdfPage(source, page, bucket, false)) return;
      await runPdfRenderTask(() async {
        if (_disposed || hasCachedPdfPage(source, page, bucket, false)) return;
        final raster = await doc.pages[page].render(
          x: 0,
          y: 0,
          width: width,
          height: height,
          fullWidth: width.toDouble(),
          fullHeight: height.toDouble(),
        );
        if (raster == null) return;
        try {
          if (_disposed) return;
          final uiImage = await raster.createImage();
          try {
            putCachedPdfPage(source, page, bucket, false, uiImage);
          } finally {
            uiImage.dispose();
          }
        } finally {
          raster.dispose();
        }
      });
    } catch (_) {
    } finally {
      _pendingPrefetches.remove(key);
      _prefetchRunning--;
    }
  }

  ui.Image? getCachedPdfPage(
    String source,
    int page,
    int bucket,
    bool invert,
  ) {
    if (_disposed) return null;
    final key = (source: source, page: page, bucket: bucket, invert: invert);
    final entry = _pdfPageCache.remove(key);
    if (entry == null) return null;
    _pdfPageCache[key] = entry;
    return entry.image.clone();
  }

  ui.Image? getAnyCachedPdfPage(
    String source,
    int page,
    bool invert, {
    int? preferredBucket,
  }) {
    if (_disposed) return null;
    _PdfPageKey? bestKey;
    int? bestDistance;
    for (final key in _pdfPageCache.keys) {
      if (key.source != source || key.page != page || key.invert != invert) {
        continue;
      }
      if (preferredBucket == null) {
        bestKey = key;
      } else {
        final distance = (key.bucket - preferredBucket).abs();
        if (bestDistance == null || distance < bestDistance) {
          bestDistance = distance;
          bestKey = key;
        }
      }
    }
    if (bestKey == null) return null;
    final entry = _pdfPageCache.remove(bestKey);
    if (entry == null) return null;
    _pdfPageCache[bestKey] = entry;
    return entry.image.clone();
  }

  void putCachedPdfPage(
    String source,
    int page,
    int bucket,
    bool invert,
    ui.Image image,
  ) {
    if (_disposed) return;
    final key = (source: source, page: page, bucket: bucket, invert: invert);
    final existing = _pdfPageCache.remove(key);
    if (existing != null) {
      _pdfCacheBytes -= existing.bytes;
      existing.image.dispose();
    }
    final bytes = max(1, image.width * image.height * 4);
    if (bytes > _maxPdfCacheBytes) return;
    _pdfPageCache[key] = (image: image.clone(), bytes: bytes);
    _pdfCacheBytes += bytes;
    while (_pdfCacheBytes > _maxPdfCacheBytes && _pdfPageCache.isNotEmpty) {
      final oldestKey = _pdfPageCache.keys.first;
      final oldest = _pdfPageCache.remove(oldestKey);
      if (oldest != null) {
        _pdfCacheBytes -= oldest.bytes;
        oldest.image.dispose();
      }
    }
  }

  Future<void> removeUnusedSources(DocumentPage page) async {
    final sources = page.sources;
    final unused = {
      ..._images.keys,
      ..._dataCache.keys,
      ..._pdfs.keys,
      ..._pdfPageCache.keys.map((k) => k.source),
      ..._scaledImageCache.keys.map((k) => k.path),
    }.difference(sources);
    await Future.wait(unused.map(invalidate));
  }

  Future<ui.Image?> getImage(String path, NoteData document) async {
    if (_disposed) return null;
    var future = _images[path];
    if (future == null) {
      late final Future<ui.Image?> loading;
      loading = _importImage(path, document).then(
        (image) {
          if (image == null && identical(_images[path], loading)) {
            _images.remove(path);
          }
          return image;
        },
        onError: (Object error, StackTrace stackTrace) {
          if (identical(_images[path], loading)) _images.remove(path);
          Error.throwWithStackTrace(error, stackTrace);
        },
      );
      _images[path] = future = loading;
    }
    final image = await future;
    // Invalidation/disposal owns the cached image, including pending loads.
    if (_disposed || !identical(_images[path], future)) return null;
    return image?.clone();
  }

  ui.Image? getAnyCachedScaledImage(String path) {
    if (_disposed) return null;
    _ScaledImageKey? bestKey;
    for (final key in _scaledImageCache.keys) {
      if (key.path == path) {
        bestKey = key;
      }
    }
    if (bestKey == null) return null;
    final entry = _scaledImageCache.remove(bestKey);
    if (entry == null) return null;
    _scaledImageCache[bestKey] = entry;
    return entry.image.clone();
  }

  Future<ui.Image?> getImageForScale(
    String path,
    NoteData document, {
    required int bucket,
    required double originalWidth,
    required double originalHeight,
  }) async {
    if (_disposed) return null;
    final isSvg = path.startsWith('data:')
        ? Uri.tryParse(path)?.data?.isMimeType('image/svg+xml') ?? false
        : path.toLowerCase().endsWith('.svg');
    final maxOrig = max(originalWidth.abs(), originalHeight.abs());
    if (isSvg || maxOrig <= 0 || bucket >= maxOrig) {
      return getImage(path, document);
    }

    final key = (path: path, bucket: bucket);
    final cached = _scaledImageCache.remove(key);
    if (cached != null) {
      _scaledImageCache[key] = cached;
      return cached.image.clone();
    }

    var pending = _pendingScaledImages[key];
    if (pending == null) {
      late final Future<ui.Image?> loading;
      loading = _importScaledImage(
        path,
        document,
        bucket: bucket,
        originalWidth: originalWidth.abs(),
        originalHeight: originalHeight.abs(),
      ).then(
        (decoded) {
          if (identical(_pendingScaledImages[key], loading)) {
            _pendingScaledImages.remove(key);
          }
          if (decoded != null && !_disposed) {
            _putScaledImage(key, decoded);
          }
          return decoded;
        },
        onError: (Object error, StackTrace stackTrace) {
          if (identical(_pendingScaledImages[key], loading)) {
            _pendingScaledImages.remove(key);
          }
          Error.throwWithStackTrace(error, stackTrace);
        },
      );
      _pendingScaledImages[key] = pending = loading;
    }

    final decoded = await pending;
    if (_disposed || decoded == null) return null;
    final stored = _scaledImageCache[key];
    if (stored != null) {
      return stored.image.clone();
    }
    return decoded;
  }

  void _putScaledImage(_ScaledImageKey key, ui.Image image) {
    final existing = _scaledImageCache.remove(key);
    if (existing != null) {
      _scaledImageCacheBytes -= existing.bytes;
      existing.image.dispose();
    }
    final bytes = max(1, image.width * image.height * 4);
    if (bytes > _maxScaledImageCacheBytes) {
      image.dispose();
      return;
    }
    _scaledImageCache[key] = (image: image, bytes: bytes);
    _scaledImageCacheBytes += bytes;
    while (_scaledImageCacheBytes > _maxScaledImageCacheBytes &&
        _scaledImageCache.isNotEmpty) {
      final oldestKey = _scaledImageCache.keys.first;
      final oldest = _scaledImageCache.remove(oldestKey);
      if (oldest != null) {
        _scaledImageCacheBytes -= oldest.bytes;
        oldest.image.dispose();
      }
    }
  }

  Future<ui.Image?> _importScaledImage(
    String path,
    NoteData document, {
    required int bucket,
    required double originalWidth,
    required double originalHeight,
  }) async {
    final data = await computeDataFromSource(path, document);
    if (data == null) return null;
    final ratio = bucket / max(originalWidth, originalHeight);
    final targetWidth = max(1, (originalWidth * ratio).round());
    final targetHeight = max(1, (originalHeight * ratio).round());
    final codec = await ui.instantiateImageCodec(
      data,
      targetWidth: targetWidth,
      targetHeight: targetHeight,
    );
    try {
      final frameInfo = await codec.getNextFrame();
      return frameInfo.image;
    } finally {
      codec.dispose();
    }
  }

  Future<ui.Image?> _importImage(String path, NoteData document) async {
    var data = await compute(_getDataFromSource, (document, path));
    if (data == null) return null;
    final isSvg = path.startsWith('data:')
        ? Uri.tryParse(path)?.data?.isMimeType('image/svg+xml') ?? false
        : path.toLowerCase().endsWith('.svg');
    if (isSvg) {
      return _importSvgImage(data);
    }
    final codec = await ui.instantiateImageCodec(data);
    try {
      final frameInfo = await codec.getNextFrame();
      final image = frameInfo.image;
      return image;
    } finally {
      codec.dispose();
    }
  }

  Future<ui.Image?> _importSvgImage(Uint8List data) async {
    final pictureInfo = await vg.loadPicture(
      SvgStringLoader(normalizeSvgBytes(data)),
      null,
      clipViewbox: false,
    );
    try {
      final width = max(1, pictureInfo.size.width.ceil());
      final height = max(1, pictureInfo.size.height.ceil());
      return await pictureInfo.picture.toImage(width, height);
    } finally {
      pictureInfo.picture.dispose();
    }
  }

  Future<void> invalidateImage(String path) async {
    final scaledKeys = _scaledImageCache.keys
        .where((k) => k.path == path)
        .toList();
    for (final key in scaledKeys) {
      final entry = _scaledImageCache.remove(key);
      if (entry != null) {
        _scaledImageCacheBytes -= entry.bytes;
        entry.image.dispose();
      }
    }
    _pendingScaledImages.removeWhere((k, _) => k.path == path);
    try {
      final imageFuture = _images.remove(path);
      if (imageFuture != null) {
        final image = await imageFuture;
        image?.dispose();
      }
    } catch (_) {}
  }

  Future<Uint8List?> computeDataFromSource(String source, NoteData document) {
    if (_disposed) return Future.value(null);
    if (_dataCache.containsKey(source)) {
      return _dataCache[source]!;
    }
    late final Future<Uint8List?> data;
    data = element_helper
        .computeDataFromSource(document, source)
        .then(
          (bytes) {
            if (bytes == null && identical(_dataCache[source], data)) {
              _dataCache.remove(source);
            }
            return bytes;
          },
          onError: (Object error, StackTrace stackTrace) {
            if (identical(_dataCache[source], data)) _dataCache.remove(source);
            Error.throwWithStackTrace(error, stackTrace);
          },
        );
    _dataCache[source] = data;
    return data;
  }

  void invalidateData(String source) {
    _dataCache.remove(source);
  }

  Future<PdfDocument?> getPdfDocument(String source, NoteData document) async {
    if (_disposed) return null;
    final cached = _pdfs[source];
    if (cached != null) return cached;
    late final Future<PdfDocument?> future;
    future = _loadPdfDocument(source, document).then(
      (pdf) {
        if (pdf == null && identical(_pdfs[source], future)) {
          _pdfs.remove(source);
        }
        return pdf;
      },
      onError: (Object error, StackTrace stackTrace) {
        if (identical(_pdfs[source], future)) _pdfs.remove(source);
        talker.error('Failed to load PDF document $source', error, stackTrace);
        return null;
      },
    );
    _pdfs[source] = future;
    return future;
  }

  Future<PdfDocument?> _loadPdfDocument(
    String source,
    NoteData document,
  ) async {
    final uri = Uri.tryParse(source);
    // Embedded PDFs can be much larger than other assets. Read their bytes
    // directly so neither the note archive nor the PDF is copied to an isolate.
    final data = uri != null && (!uri.hasScheme || uri.isScheme('file'))
        ? document.getAsset(uri.path)
        : await computeDataFromSource(source, document);
    if (data == null) return null;
    await ensurePdfrxInitialized();
    return PdfDocument.openData(data);
  }

  void _clearCachedPdfPagesForSource(String source) {
    final keys = _pdfPageCache.keys.where((k) => k.source == source).toList();
    for (final key in keys) {
      final entry = _pdfPageCache.remove(key);
      if (entry != null) {
        _pdfCacheBytes -= entry.bytes;
        entry.image.dispose();
      }
    }
  }

  Future<void> invalidatePdfDocument(String source) async {
    _clearCachedPdfPagesForSource(source);
    final pdf = await _pdfs.remove(source);
    await pdf?.dispose();
  }

  Future<void> invalidate(String source) async {
    invalidateData(source);
    await Future.wait([invalidatePdfDocument(source), invalidateImage(source)]);
  }

  Future<void> dispose() async {
    _disposed = true;
    for (final entry in _pdfPageCache.values) {
      entry.image.dispose();
    }
    _pdfPageCache.clear();
    _pdfCacheBytes = 0;

    for (final entry in _scaledImageCache.values) {
      entry.image.dispose();
    }
    _scaledImageCache.clear();
    _scaledImageCacheBytes = 0;
    _pendingScaledImages.clear();

    final imageFutures = _images.values.toList();
    _images.clear();
    _dataCache.clear();
    final pdfSources = _pdfs.keys.toList();
    await Future.wait([
      ...imageFutures.map((future) async {
        try {
          final image = await future;
          image?.dispose();
        } catch (_) {
          // Failed loads have no native image to release.
        }
      }),
      ...pdfSources.map(invalidatePdfDocument),
    ]);
  }
}
