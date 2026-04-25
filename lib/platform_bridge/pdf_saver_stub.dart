// lib/platform_bridge/pdf_saver_stub.dart
// ─────────────────────────────────────────────────────────────────────────────
//  Mobile/desktop implementation of PdfSaver.
//  Saves the PDF bytes to the device's temp directory, then opens it with
//  whatever PDF viewer the user has installed.
//
//  Requires in pubspec.yaml:
//    path_provider: ^2.1.0
//    open_file: ^3.3.2
// ─────────────────────────────────────────────────────────────────────────────

import 'dart:io';
import 'dart:typed_data';

import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';

class PdfSaver {
  PdfSaver._();

  /// Saves [bytes] to a temp file named [filename] and opens it.
  static Future<void> saveAndOpen(
    Uint8List bytes, {
    required String filename,
  }) async {
    // Use the app's temp directory — no special permissions needed
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$filename');
    await file.writeAsBytes(bytes, flush: true);
    await OpenFile.open(file.path);
  }
}
