// lib/platform_bridge/pdf_saver_web.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Web implementation of PdfSaver.
//
//  Migrated from `dart:html` to `package:web` + `dart:js_interop`. `dart:html`
//  is deprecated and is not available when compiling to WebAssembly, so the
//  old implementation would have blocked a future `flutter build web --wasm`.
//  Behaviour is unchanged: open the PDF in a new tab, and also trigger a
//  download as a fallback for browsers that block the popup.
// ─────────────────────────────────────────────────────────────────────────────

import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

class PdfSaver {
  PdfSaver._();

  static Future<void> saveAndOpen(
    Uint8List bytes, {
    required String filename,
  }) async {
    final blob = web.Blob(
      <JSAny>[bytes.toJS].toJS,
      web.BlobPropertyBag(type: 'application/pdf'),
    );
    final url = web.URL.createObjectURL(blob);

    // Open in a new tab so the user sees it immediately (not just a download).
    web.window.open(url, '_blank');

    // Also trigger a download as a fallback.
    final anchor = web.HTMLAnchorElement()
      ..href = url
      ..download = filename
      ..style.display = 'none';
    web.document.body!.appendChild(anchor);
    anchor.click();
    anchor.remove();

    // Small delay before revoking so the new tab has time to load the blob.
    Future.delayed(const Duration(seconds: 3), () {
      web.URL.revokeObjectURL(url);
    });
  }
}
