import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';

import '../models/document_model.dart';
import '../p2p/discovery_service.dart';
import '../p2p/p2p_client.dart';
import '../storage/app_storage.dart';
import '../storage/blob_storage.dart';

class ThumbnailService {
  static final ThumbnailService instance = ThumbnailService._internal();
  ThumbnailService._internal();

  final Map<String, ValueNotifier<File?>> _cacheNotifiers = {};
  final Set<String> _inFlightHashes = {};
  final Map<String, DateTime> _failedAttemptAt = {};
  final Set<String> _officeFailedHashes = {};
  Future<void> _officeQueue = Future.value();

  static const Duration _retryCooldown = Duration(minutes: 10);

  /// Clears peer-fetch failure cooldowns (e.g. when a new peer joins the mesh),
  /// while keeping local Office conversion timeouts quarantined for this session.
  void clearFailureCooldown() {
    _failedAttemptAt.clear();
  }

  ValueNotifier<File?> getThumbnailNotifier(DocumentModel doc) {
    if (_cacheNotifiers.containsKey(doc.fileHash)) {
      final existing = _cacheNotifiers[doc.fileHash]!;
      final failedAt = _failedAttemptAt[doc.fileHash];
      final inCooldown =
          failedAt != null && DateTime.now().difference(failedAt) < _retryCooldown;
      if (existing.value == null && !_inFlightHashes.contains(doc.fileHash) && !inCooldown) {
        _loadOrGenerateThumbnail(doc, existing);
      }
      return existing;
    }
    final notifier = ValueNotifier<File?>(null);
    _cacheNotifiers[doc.fileHash] = notifier;
    _loadOrGenerateThumbnail(doc, notifier);
    return notifier;
  }

  /// Checks if a non-empty thumbnail file already exists on disk for [fileHash].
  Future<bool> hasThumbnail(String fileHash) async {
    if (fileHash.isEmpty) return false;
    final dir = await AppStorage.instance.thumbnailsDir;
    final thumbFile = File(join(dir.path, '$fileHash.png'));
    return await thumbFile.exists() && await thumbFile.length() > 0;
  }

  /// Notifies any active UI listeners when a thumbnail is downloaded from a peer.
  void notifyThumbnailAvailable(String fileHash, File file) {
    _failedAttemptAt.remove(fileHash);
    final notifier = _cacheNotifiers[fileHash];
    if (notifier != null) {
      notifier.value = file;
    }
  }

  Future<File?> getThumbnail(DocumentModel doc) async {
    if (doc.fileHash.isEmpty) return null;
    try {
      final dir = await AppStorage.instance.thumbnailsDir;
      final thumbFile = File(join(dir.path, '${doc.fileHash}.png'));
      if (await thumbFile.exists() && await thumbFile.length() > 0) {
        // Auto-shrink legacy bloated thumbnails (> 180 KB) on Linux so they load & sync fast
        if (Platform.isLinux && await thumbFile.length() > 180 * 1024) {
          _compressExistingOnLinux(thumbFile);
        }
        return thumbFile;
      }

      if (_inFlightHashes.contains(doc.fileHash)) {
        return null;
      }
      final failedAt = _failedAttemptAt[doc.fileHash];
      if (failedAt != null && DateTime.now().difference(failedAt) < _retryCooldown) {
        return null;
      }
      _inFlightHashes.add(doc.fileHash);
      try {
        final generated = await _generateThumbnail(doc, thumbFile);
        if (generated != null && await generated.exists()) {
          notifyThumbnailAvailable(doc.fileHash, generated);
          return generated;
        }

        // If local generation isn't available (e.g. PDF/Slides on Android), pull lightweight cover from peers
        final peerThumb = await _fetchThumbnailFromPeers(doc.fileHash);
        if (peerThumb != null && await peerThumb.exists()) {
          notifyThumbnailAvailable(doc.fileHash, peerThumb);
          return peerThumb;
        }
        _failedAttemptAt[doc.fileHash] = DateTime.now();
      } finally {
        _inFlightHashes.remove(doc.fileHash);
      }
      return null;
    } catch (e) {
      debugPrint('Error in getThumbnail: $e');
      return null;
    }
  }

  Future<void> _loadOrGenerateThumbnail(DocumentModel doc, ValueNotifier<File?> notifier) async {
    final thumb = await getThumbnail(doc);
    if (thumb != null) {
      _failedAttemptAt.remove(doc.fileHash);
      notifier.value = thumb;
    } else if (doc.fileHash.isNotEmpty) {
      _failedAttemptAt[doc.fileHash] = DateTime.now();
    }
  }

  Future<File?> _fetchThumbnailFromPeers(String fileHash) async {
    final online = DiscoveryService.instance.onlinePeers;
    for (final peer in online) {
      final downloaded = await P2PClient.instance.downloadThumbnail(peer, fileHash);
      if (downloaded != null && await downloaded.exists()) {
        return downloaded;
      }
    }
    return null;
  }

  Future<void> _compressExistingOnLinux(File thumbFile) async {
    try {
      final tmp = File('${thumbFile.path}.opt.png');
      final res = await Process.run('convert', [
        thumbFile.path,
        '-resize',
        '420x420>',
        '-strip',
        '-quality',
        '82',
        tmp.path,
      ]);
      if (res.exitCode == 0 && await tmp.exists() && await tmp.length() > 0) {
        await tmp.rename(thumbFile.path);
      } else if (await tmp.exists()) {
        await tmp.delete();
      }
    } catch (_) {}
  }

  Future<File?> _generateThumbnail(DocumentModel doc, File targetFile) async {
    final blobFile = await BlobStorage.instance.getBlobFile(doc.fileHash);
    if (blobFile == null || !await blobFile.exists()) return null;

    final ext = doc.fileName.contains('.') ? doc.fileName.split('.').last.toLowerCase() : '';

    // 1. Images: Downscale to 420px lightweight thumbnail on both Linux & Android
    if (['jpg', 'jpeg', 'png', 'webp'].contains(ext) || doc.mimeType.startsWith('image/')) {
      if (Platform.isLinux) {
        try {
          final res = await Process.run('convert', [
            '${blobFile.path}[0]',
            '-resize',
            '420x420>',
            '-strip',
            '-quality',
            '82',
            targetFile.path,
          ]);
          if (res.exitCode == 0 && await targetFile.exists() && await targetFile.length() > 0) {
            return targetFile;
          }
        } catch (_) {}
      }

      // Cross-platform Flutter codec downscaler (Android & fallback)
      try {
        final bytes = await blobFile.readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes, targetWidth: 420);
        final frame = await codec.getNextFrame();
        final byteData = await frame.image.toByteData(format: ui.ImageByteFormat.png);
        frame.image.dispose();
        if (byteData != null) {
          await targetFile.writeAsBytes(byteData.buffer.asUint8List(), flush: true);
          return targetFile;
        }
      } catch (_) {
        try {
          await blobFile.copy(targetFile.path);
          return targetFile;
        } catch (_) {}
      }
    }

    // 2. PDFs on Linux: Render page 1 scaled to 420px (~20-40 KB instead of 1.5 MB)
    if (ext == 'pdf' || doc.mimeType == 'application/pdf') {
      if (Platform.isLinux) {
        return await _renderPdfFirstPageLinux(blobFile.path, targetFile, doc.fileHash);
      }
    }

    // 3. Presentation Slides & Office Documents (.pptx, .ppt, .docx, .doc, .odt, .odp) on Linux
    if (['pptx', 'ppt', 'docx', 'doc', 'odt', 'odp'].contains(ext)) {
      if (Platform.isLinux) {
        if (_officeFailedHashes.contains(doc.fileHash)) {
          return null;
        }
        final completer = Completer<File?>();
        _officeQueue = _officeQueue.then((_) async {
          try {
            final res = await _renderOfficeFirstPageLinux(blobFile, ext, targetFile, doc.fileHash);
            if (res == null) {
              _officeFailedHashes.add(doc.fileHash);
            }
            completer.complete(res);
          } catch (_) {
            _officeFailedHashes.add(doc.fileHash);
            completer.complete(null);
          }
        });
        return await completer.future;
      }
    }

    // 4. Videos (.mp4, .mkv, .webm, .mov) on Linux
    if (['mp4', 'mkv', 'webm', 'mov'].contains(ext) || doc.mimeType.startsWith('video/')) {
      if (Platform.isLinux) {
        try {
          final res = await Process.run('ffmpeg', [
            '-y',
            '-ss',
            '00:00:01',
            '-i',
            blobFile.path,
            '-frames:v',
            '1',
            '-vf',
            'scale=420:-1',
            targetFile.path,
          ]);
          if (res.exitCode == 0 && await targetFile.exists() && await targetFile.length() > 0) {
            return targetFile;
          }
        } catch (_) {}
      }
    }

    return null;
  }

  Future<File?> _renderPdfFirstPageLinux(String pdfPath, File targetFile, String hash) async {
    try {
      final tempPrefix = join(targetFile.parent.path, 'tmp_$hash');
      final res = await Process.run('pdftoppm', [
        '-png',
        '-scale-to',
        '420',
        '-singlefile',
        '-f',
        '1',
        '-l',
        '1',
        pdfPath,
        tempPrefix,
      ]);

      if (res.exitCode == 0) {
        final fSingle = File('$tempPrefix.png');
        final f1 = File('$tempPrefix-1.png');
        final f01 = File('$tempPrefix-01.png');
        for (final cand in [fSingle, f1, f01]) {
          if (await cand.exists() && await cand.length() > 0) {
            await cand.rename(targetFile.path);
            return targetFile;
          }
        }
      }
    } catch (e) {
      debugPrint('PDF thumbnail extraction failed: $e');
    }
    return null;
  }

  Future<File?> _renderOfficeFirstPageLinux(
    File blobFile,
    String ext,
    File targetFile,
    String hash,
  ) async {
    Directory? workDir;
    Process? proc;
    try {
      final sysTemp = Directory.systemTemp;
      workDir = await sysTemp.createTemp('zw_thumb_${hash.substring(0, 8)}_');
      final inputFile = File(join(workDir.path, 'doc.$ext'));
      await blobFile.copy(inputFile.path);

      final userProfileUri = 'file://${workDir.path}/lo_profile';
      // Run under low CPU priority + OS-level hard kill timeout so soffice.bin can NEVER leak as an orphan.
      proc = await Process.start(
        'nice',
        [
          '-n',
          '15',
          'timeout',
          '-k',
          '3s',
          '25s',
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
        ],
      );
      // Drain streams so LibreOffice never blocks on a full stdout/stderr pipe.
      unawaited(proc.stdout.drain<void>());
      unawaited(proc.stderr.drain<void>());

      final exitCode = await proc.exitCode.timeout(
        const Duration(seconds: 30),
        onTimeout: () {
          proc?.kill(ProcessSignal.sigkill);
          return -1;
        },
      );

      if (exitCode == 0) {
        final pdfFile = File(join(workDir.path, 'doc.pdf'));
        if (await pdfFile.exists() && await pdfFile.length() > 0) {
          return await _renderPdfFirstPageLinux(pdfFile.path, targetFile, hash);
        }
      }
    } catch (e) {
      debugPrint('Office thumbnail extraction failed: $e');
    } finally {
      if (workDir != null) {
        // Reap any lingering oosplash/soffice.bin child spawned for this unique temp profile.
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
