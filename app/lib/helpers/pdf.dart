import 'package:butterfly_api/butterfly_api.dart';
import 'package:pdfrx/pdfrx.dart';

/// Convert between PDF points (72 per inch) and canvas units (96 per inch).
const kPdfPointsPerCanvasUnit = 72 / kCanvasUnitsPerInch;

double canvasUnitsToPdfPoints(double value) => value * kPdfPointsPerCanvasUnit;

double pdfPointsToCanvasUnits(double value) => value / kPdfPointsPerCanvasUnit;

Future<void>? _pdfrxInitFuture;

/// Lazily initializes PDFium only when a PDF is actually opened, imported, or exported,
/// preventing the 5+ MB PDFium engine from blocking app startup.
Future<void> ensurePdfrxInitialized() =>
    _pdfrxInitFuture ??= pdfrxFlutterInitialize();
