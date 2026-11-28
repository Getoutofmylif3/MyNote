import 'package:butterfly/api/window.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_leap/material_leap.dart';
import 'package:window_manager/window_manager.dart';

import 'main.dart';

Future<void> setup({required bool nativeTitleBar}) async {
  // PDFium is now lazily initialized on demand via ensurePdfrxInitialized()
  // so startup never blocks waiting for pdfium.wasm / libpdfium.so.
  if (!kIsWeb && isWindow) {
    await windowManager.ensureInitialized();
    const windowOptions = WindowOptions(
      minimumSize: Size(410, 300),
      title: applicationName,
      backgroundColor: Colors.transparent,
    );

    await windowManager.waitUntilReadyToShow(windowOptions);

    await windowManager.setResizable(true);
    await windowManager.setPreventClose(false);
    await applyNativeTitleBar(nativeTitleBar);
  }
  setupFullScreen();
}
