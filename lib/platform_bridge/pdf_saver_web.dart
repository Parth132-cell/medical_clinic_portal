// lib/platform_bridge/pdf_saver_web.dart
// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:typed_data';

class PdfSaver {
  PdfSaver._();

  static Future<void> saveAndOpen(
    Uint8List bytes, {
    required String filename,
  }) async {
    final blob = html.Blob([bytes], 'application/pdf');
    final url = html.Url.createObjectUrlFromBlob(blob);

    // Open in new tab so user sees it immediately (not just a download)
    html.window.open(url, '_blank');

    // Also trigger download as fallback
    final anchor = html.AnchorElement(href: url)
      ..setAttribute('download', filename)
      ..style.display = 'none';
    html.document.body!.append(anchor);
    anchor.click();
    anchor.remove();

    // Small delay before revoking so the tab has time to load
    Future.delayed(const Duration(seconds: 3), () {
      html.Url.revokeObjectUrl(url);
    });
  }
}
