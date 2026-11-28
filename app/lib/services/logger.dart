import 'package:flutter/foundation.dart';

/// Minimal zero-dependency logger for personal single-device use.
/// Zero allocation in release builds so drawing/panning/zooming stays fast.
final talker = _MinimalLogger();

class _MinimalLogger {
  void verbose(Object? msg) {
    if (kDebugMode) debugPrint('[VERBOSE] $msg');
  }

  void debug(Object? msg) {
    if (kDebugMode) debugPrint('[DEBUG] $msg');
  }

  void info(Object? msg) {
    if (kDebugMode) debugPrint('[INFO] $msg');
  }

  void warning(Object? msg, [Object? exception, StackTrace? stackTrace]) {
    if (kDebugMode) debugPrint('[WARN] $msg ${exception ?? ''}');
  }

  void error(Object? msg, [Object? exception, StackTrace? stackTrace]) {
    if (kDebugMode) {
      debugPrint('[ERROR] $msg ${exception ?? ''}');
      if (stackTrace != null) debugPrintStack(stackTrace: stackTrace);
    }
  }

  void handle(Object exception, [StackTrace? stackTrace, String? msg]) {
    if (kDebugMode) {
      debugPrint('[HANDLE] ${msg ?? ''} $exception');
      if (stackTrace != null) debugPrintStack(stackTrace: stackTrace);
    }
  }
}

void initLogger() {}
