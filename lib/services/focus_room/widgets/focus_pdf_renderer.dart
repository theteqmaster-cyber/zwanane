import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 100% offline cross-platform PDF page renderer for Focus Room's in-pane viewer.
/// - Linux Desktop: uses native `pdfinfo` + `pdftoppm` (already proven in ThumbnailService).
/// - Android: uses Android SDK's built-in `android.graphics.pdf.PdfRenderer` via MethodChannel.
/// Also supports headless LibreOffice -> PDF preview conversion on Linux for Office slides/docs.
class FocusPdfRenderer {
  FocusPdfRenderer._();
  static final FocusPdfRenderer instance = FocusPdfRenderer._();

  static const MethodChannel _androidChannel =
      MethodChannel('com.mpas.zwanane/pdf_renderer');

  final Map<String, Future<File?>> _inFlightPages = {};
  final Map<String, Future<File?>> _inFlightOffice = {};

  Future<Directory> _cacheRoot() async {
    final tmp = await getTemporaryDirectory();
    final dir = Directory(p.join(tmp.path, 'zwanane_focus_pdf'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Returns total page count of [pdfFile], or 0 if unreadable/unsupported.
  Future<int> getPageCount(File pdfFile) async {
    if (!await pdfFile.exists()) return 0;

    if (Platform.isLinux) {
      try {
        final res = await Process.run('pdfinfo', [pdfFile.path]);
        if (res.exitCode == 0) {
          final out = res.stdout.toString();
          final match = RegExp(r'Pages:\s+(\d+)').firstMatch(out);
          if (match != null) {
            return int.tryParse(match.group(1)!) ?? 0;
          }
        }
      } catch (e) {
        debugPrint('FocusPdfRenderer.getPageCount (Linux) error: $e');
      }
      return 0;
    }

    if (Platform.isAndroid) {
      try {
        final count = await _androidChannel.invokeMethod<int>(
          'getPageCount',
          {'path': pdfFile.path},
        );
        return count ?? 0;
      } catch (e) {
        debugPrint('FocusPdfRenderer.getPageCount (Android) error: $e');
        return 0;
      }
    }

    return 0;
  }

  /// Renders a 0-based [pageIndex] of [pdfFile] into a cached PNG file scaled to [widthPx].
  Future<File?> renderPage({
    required File pdfFile,
    required String cacheKey,
    required int pageIndex,
    int widthPx = 1280,
  }) async {
    if (!await pdfFile.exists() || pageIndex < 0) return null;

    final safeKey = cacheKey.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final root = await _cacheRoot();
    final docDir = Directory(p.join(root.path, safeKey));
    if (!await docDir.exists()) {
      await docDir.create(recursive: true);
    }

    final targetFile = File(p.join(docDir.path, 'p${pageIndex}_w$widthPx.png'));
    if (await targetFile.exists() && await targetFile.length() > 0) {
      return targetFile;
    }

    final jobKey = '${safeKey}_${pageIndex}_$widthPx';
    if (_inFlightPages.containsKey(jobKey)) {
      return _inFlightPages[jobKey];
    }

    final future = _renderPageUncached(
      pdfFile: pdfFile,
      targetFile: targetFile,
      pageIndex: pageIndex,
      widthPx: widthPx,
    );
    _inFlightPages[jobKey] = future;
    try {
      return await future;
    } finally {
      _inFlightPages.remove(jobKey);
    }
  }

  Future<File?> _renderPageUncached({
    required File pdfFile,
    required File targetFile,
    required int pageIndex,
    required int widthPx,
  }) async {
    if (Platform.isLinux) {
      try {
        final page1 = pageIndex + 1;
        final tmpPrefix = '${targetFile.path}.tmp';
        final res = await Process.run('pdftoppm', [
          '-png',
          '-scale-to',
          '$widthPx',
          '-singlefile',
          '-f',
          '$page1',
          '-l',
          '$page1',
          pdfFile.path,
          tmpPrefix,
        ]);
        if (res.exitCode == 0) {
          final candidates = [
            File('$tmpPrefix.png'),
            File('$tmpPrefix-$page1.png'),
            File('$tmpPrefix-${page1.toString().padLeft(2, '0')}.png'),
          ];
          for (final cand in candidates) {
            if (await cand.exists() && await cand.length() > 0) {
              await cand.rename(targetFile.path);
              return targetFile;
            }
          }
        }
      } catch (e) {
        debugPrint('FocusPdfRenderer.renderPage (Linux) error: $e');
      }
      return null;
    }

    if (Platform.isAndroid) {
      try {
        final outPath = await _androidChannel.invokeMethod<String>(
          'renderPage',
          {
            'path': pdfFile.path,
            'pageIndex': pageIndex,
            'width': widthPx,
            'outputPath': targetFile.path,
          },
        );
        if (outPath != null) {
          final f = File(outPath);
          if (await f.exists() && await f.length() > 0) return f;
        }
      } catch (e) {
        debugPrint('FocusPdfRenderer.renderPage (Android) error: $e');
      }
      return null;
    }

    return null;
  }

  /// Linux-only helper: converts `.pptx`/`.ppt`/`.docx`/`.doc`/`.odt`/`.odp`
  /// into a cached temporary PDF so it can be read right inside `LeftV`/`RightV`.
  Future<File?> convertOfficeToPdfLinux({
    required File sourceFile,
    required String ext,
    required String cacheKey,
  }) async {
    if (!Platform.isLinux || !await sourceFile.exists()) return null;

    final safeKey = cacheKey.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final root = await _cacheRoot();
    final targetPdf = File(p.join(root.path, 'office_$safeKey.pdf'));
    if (await targetPdf.exists() && await targetPdf.length() > 0) {
      return targetPdf;
    }

    if (_inFlightOffice.containsKey(safeKey)) {
      return _inFlightOffice[safeKey];
    }

    final future = _convertOfficeUncached(
      sourceFile: sourceFile,
      ext: ext,
      targetPdf: targetPdf,
      safeKey: safeKey,
    );
    _inFlightOffice[safeKey] = future;
    try {
      return await future;
    } finally {
      _inFlightOffice.remove(safeKey);
    }
  }

  Future<File?> _convertOfficeUncached({
    required File sourceFile,
    required String ext,
    required File targetPdf,
    required String safeKey,
  }) async {
    Directory? workDir;
    Process? proc;
    try {
      workDir = await Directory.systemTemp.createTemp(
        'zw_focus_lo_${safeKey.substring(0, safeKey.length.clamp(0, 8))}_',
      );
      final inputFile = File(p.join(workDir.path, 'doc.$ext'));
      await sourceFile.copy(inputFile.path);

      final userProfileUri = 'file://${workDir.path}/lo_profile';
      proc = await Process.start('nice', [
        '-n',
        '10',
        'timeout',
        '-k',
        '3s',
        '30s',
        'libreoffice',
        '--headless',
        '--nologo',
        '--nofirststartwizard',
        '-env:UserInstallation=$userProfileUri',
        '--convert-to',
        'pdf',
        '--outdir',
        workDir.path,
        inputFile.path,
      ]);
      unawaited(proc.stdout.drain<void>());
      unawaited(proc.stderr.drain<void>());

      final exitCode = await proc.exitCode.timeout(
        const Duration(seconds: 35),
        onTimeout: () {
          proc?.kill(ProcessSignal.sigkill);
          return -1;
        },
      );

      if (exitCode == 0) {
        final generated = File(p.join(workDir.path, 'doc.pdf'));
        if (await generated.exists() && await generated.length() > 0) {
          await generated.copy(targetPdf.path);
          return targetPdf;
        }
      }
    } catch (e) {
      debugPrint('FocusPdfRenderer.convertOfficeToPdfLinux error: $e');
    } finally {
      if (workDir != null) {
        try {
          await Process.run('pkill', ['-9', '-f', workDir.path]);
        } catch (_) {}
        try {
          if (await workDir.exists()) {
            await workDir.delete(recursive: true);
          }
        } catch (_) {}
      }
    }
    return null;
  }
}

