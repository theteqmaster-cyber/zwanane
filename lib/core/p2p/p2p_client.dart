import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../models/peer_device.dart';
import '../models/sync_event.dart';
import '../storage/app_storage.dart';
import '../storage/blob_storage.dart';
import 'background_service.dart';
import 'device_identity.dart';
import 'transfer_manager.dart';
import 'update_manager.dart';

class P2PClient {
  static final P2PClient instance = P2PClient._internal();
  final HttpClient _httpClient = HttpClient()
    ..connectionTimeout = const Duration(seconds: 6)
    ..idleTimeout = const Duration(seconds: 30);

  String? lastMShareError;

  P2PClient._internal();

  /// Ping peer to get status and latest sync timestamp
  Future<Map<String, dynamic>?> ping(PeerDevice peer) async {
    try {
      final uri = Uri.parse('http://${peer.ip}:${peer.port}/api/v1/ping');
      final request = await _httpClient.getUrl(uri);
      final response = await request.close().timeout(const Duration(seconds: 4));

      if (response.statusCode == HttpStatus.ok) {
        final body = await utf8.decodeStream(response);
        return jsonDecode(body) as Map<String, dynamic>;
      } else {
        await response.drain<void>().catchError((_) {});
      }
    } catch (e) {
      debugPrint('Ping failed to ${peer.name} (${peer.ip}): $e');
    }
    return null;
  }

  /// Fetches delta sync events from a remote peer
  Future<List<SyncEvent>> fetchEvents(PeerDevice peer, int sinceTimestamp, {int limit = 250}) async {
    try {
      final uri = Uri.parse('http://${peer.ip}:${peer.port}/api/v1/sync/events?since=$sinceTimestamp&limit=$limit');
      final request = await _httpClient.getUrl(uri);
      final response = await request.close().timeout(const Duration(seconds: 15));

      if (response.statusCode == HttpStatus.ok) {
        final body = await utf8.decodeStream(response);
        final list = jsonDecode(body) as List<dynamic>;
        return list.map((m) => SyncEvent.fromMap(m as Map<String, dynamic>)).toList();
      } else {
        await response.drain<void>().catchError((_) {});
      }
    } catch (e) {
      debugPrint('Fetch events failed from ${peer.name}: $e');
    }
    return [];
  }

  /// Pushes local sync events to a remote peer
  Future<bool> pushEvents(PeerDevice peer, List<SyncEvent> events) async {
    if (events.isEmpty) return true;

    try {
      final uri = Uri.parse('http://${peer.ip}:${peer.port}/api/v1/sync/events');
      final request = await _httpClient.postUrl(uri);
      request.headers.contentType = ContentType.json;

      final body = jsonEncode(events.map((e) => e.toJson()).toList());
      request.write(body);

      final response = await request.close().timeout(const Duration(seconds: 15));
      final ok = response.statusCode == HttpStatus.ok;
      await response.drain<void>().catchError((_) {});
      return ok;
    } catch (e) {
      debugPrint('Push events failed to ${peer.name}: $e');
      return false;
    }
  }

  /// Downloads a blob file by hash from a peer with progress reporting and strict SHA-256 validation
  Future<bool> downloadBlob(
    PeerDevice peer,
    String hash, {
    Function(double progress)? onProgress,
  }) async {
    if (hash.isEmpty) return false;
    File? tempFile;
    IOSink? sink;
    try {
      final uri = Uri.parse('http://${peer.ip}:${peer.port}/api/v1/blobs/$hash');
      final request = await _httpClient.getUrl(uri);
      final response = await request.close().timeout(const Duration(seconds: 20));

      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>().catchError((_) {});
        return false;
      }

      final contentLength = response.contentLength;
      final tempDocDir = await BlobStorage.instance.blobsDirectory;
      tempFile = File('${tempDocDir.path}/dl_${const Uuid().v4()}');
      sink = tempFile.openWrite();

      int receivedBytes = 0;
      DateTime lastProgressAt = DateTime.fromMillisecondsSinceEpoch(0);
      await response.timeout(const Duration(seconds: 120)).forEach((chunk) {
        sink!.add(chunk);
        receivedBytes += chunk.length;
        if (contentLength > 0 && onProgress != null) {
          final now = DateTime.now();
          if (receivedBytes >= contentLength ||
              now.difference(lastProgressAt).inMilliseconds >= 150) {
            lastProgressAt = now;
            onProgress(receivedBytes / contentLength);
          }
        }
      });
      await sink.flush();
      await sink.close();
      sink = null;

      // 1. Check received bytes > 0
      if (receivedBytes == 0 || (contentLength > 0 && receivedBytes != contentLength)) {
        debugPrint('Download truncated for $hash: expected $contentLength bytes, got $receivedBytes');
        if (await tempFile.exists()) await tempFile.delete();
        return false;
      }

      // 2. Strict SHA-256 verification against the requested hash
      final calculatedHash = await BlobStorage.instance.calculateFileHash(tempFile);
      if (calculatedHash.toLowerCase() != hash.toLowerCase()) {
        debugPrint('Checksum mismatch for blob $hash: calculated $calculatedHash');
        if (await tempFile.exists()) await tempFile.delete();
        return false;
      }

      // 3. Move directly into CAS with expectedHash guard
      await BlobStorage.instance.moveFileIntoStorage(tempFile, expectedHash: hash);
      if (await tempFile.exists()) {
        await tempFile.delete();
      }

      return true;
    } catch (e) {
      debugPrint('Blob download failed for hash $hash from ${peer.name}: $e');
      try {
        if (sink != null) await sink.close();
        if (tempFile != null && await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {}
      return false;
    }
  }

  /// Downloads a lightweight compressed thumbnail for a document from a peer
  Future<File?> downloadThumbnail(PeerDevice peer, String hash) async {
    if (hash.isEmpty) return null;
    File? tempFile;
    IOSink? sink;
    try {
      final uri = Uri.parse('http://${peer.ip}:${peer.port}/api/v1/thumbnails/$hash');
      final request = await _httpClient.getUrl(uri);
      final response = await request.close().timeout(const Duration(seconds: 8));
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>().catchError((_) {});
        return null;
      }

      final thumbDir = await AppStorage.instance.thumbnailsDir;
      final targetFile = File(p.join(thumbDir.path, '$hash.png'));
      tempFile = File(p.join(thumbDir.path, 'dl_thumb_${const Uuid().v4()}.png'));
      sink = tempFile.openWrite();

      int receivedBytes = 0;
      await response.timeout(const Duration(seconds: 15)).forEach((chunk) {
        sink!.add(chunk);
        receivedBytes += chunk.length;
      });
      await sink.flush();
      await sink.close();
      sink = null;

      if (receivedBytes <= 0) {
        if (await tempFile.exists()) await tempFile.delete();
        return null;
      }

      try {
        await tempFile.rename(targetFile.path);
      } catch (_) {
        await tempFile.copy(targetFile.path);
        if (await tempFile.exists()) await tempFile.delete();
      }
      return targetFile;
    } catch (_) {
      try {
        if (sink != null) await sink.close();
        if (tempFile != null && await tempFile.exists()) await tempFile.delete();
      } catch (_) {}
      return null;
    }
  }

  /// Sends a file to a peer via MShare with true physical streaming & progress reporting
  Future<bool> sendMShareFile(
    PeerDevice peer,
    File file, {
    String? transferId,
    Function(double progress, int sentBytes, double speedBps)? onProgress,
  }) async {
    final tId = transferId ?? const Uuid().v4();
    lastMShareError = null;
    final transferClient = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..idleTimeout = const Duration(seconds: 60);
    try {
      await BackgroundService.instance.bindToLocalWifi();

      final fileName = p.basename(file.path);
      final fileSize = await file.length();
      final hash = await BlobStorage.instance.calculateFileHash(file);
      final identity = DeviceIdentity.instance;

      TransferManager.instance.registerTransfer(
        ActiveTransfer(
          id: tId,
          fileName: fileName,
          fileSize: fileSize,
          fileHash: hash,
          peerId: peer.id,
          peerName: peer.name,
          direction: ActiveTransferDirection.outgoing,
          localPath: file.path,
        ),
      );

      final uri = Uri.parse('http://${peer.ip}:${peer.port}/api/v1/mshare/transfer');
      final request = await transferClient.postUrl(uri);
      request.bufferOutput = false;
      request.contentLength = fileSize;

      request.headers.set('X-File-Name', Uri.encodeComponent(fileName));
      request.headers.set('X-File-Size', fileSize.toString());
      request.headers.set('X-File-Hash', hash);
      request.headers.set('X-Transfer-Id', tId);
      request.headers.set('X-Sender-Id', identity.deviceId);
      request.headers.set('X-Sender-Name', Uri.encodeComponent(identity.deviceName));
      request.headers.contentType = ContentType.binary;

      int sentBytes = 0;
      final stopwatch = Stopwatch()..start();
      DateTime lastUpdate = DateTime.now();

      // Stream with socket backpressure so chunks are yielded at physical network speed
      final rawStream = file.openRead();
      final progressStream = rawStream.map((chunk) {
        sentBytes += chunk.length;
        final now = DateTime.now();
        if (now.difference(lastUpdate).inMilliseconds >= 120 || sentBytes == fileSize) {
          lastUpdate = now;
          final elapsedSec = stopwatch.elapsedMilliseconds / 1000.0;
          final speed = elapsedSec > 0 ? (sentBytes / elapsedSec) : 0.0;
          final progress = fileSize > 0 ? (sentBytes / fileSize).clamp(0.0, 0.99) : 0.0;

          TransferManager.instance.updateProgress(tId, sentBytes, fileSize, speed);
          if (onProgress != null) {
            onProgress(progress, sentBytes, speed);
          }
        }
        return chunk;
      });

      // addStream waits for socket flush as each chunk is written
      await request.addStream(progressStream);

      // Now set finalizing status while peer writes to CAS and responds
      TransferManager.instance.markFinalizing(tId);

      // Dynamic timeout: minimum 20 minutes, plus 1 minute per 10 MB for large transfers
      final timeoutMinutes = 20 + (fileSize ~/ (10 * 1024 * 1024));
      final response = await request.close().timeout(Duration(minutes: timeoutMinutes));

      final success = response.statusCode == HttpStatus.ok;
      if (success) {
        TransferManager.instance.completeTransfer(tId, localPath: file.path, fileHash: hash);
        if (onProgress != null) onProgress(1.0, fileSize, 0.0);
      } else {
        lastMShareError = 'HTTP ${response.statusCode} from ${peer.name} (${peer.ip})';
        TransferManager.instance.failTransfer(tId, lastMShareError!);
      }
      return success;
    } catch (e) {
      debugPrint('MShare file transfer failed to ${peer.name}: $e');
      lastMShareError = '${peer.ip}:${peer.port} - $e';
      TransferManager.instance.failTransfer(tId, e.toString());
      return false;
    } finally {
      transferClient.close(force: false);
    }
  }

  /// Fetches list of available update packages hosted on a remote peer
  Future<List<AppUpdateInfo>> fetchAvailableUpdates(PeerDevice peer) async {
    try {
      final uri = Uri.parse('http://${peer.ip}:${peer.port}/api/v1/updates/available');
      final request = await _httpClient.getUrl(uri);
      final response = await request.close().timeout(const Duration(seconds: 15));

      if (response.statusCode == HttpStatus.ok) {
        final body = await utf8.decodeStream(response);
        final map = jsonDecode(body) as Map<String, dynamic>;
        final list = map['updates'] as List<dynamic>? ?? [];
        return list.map((item) => AppUpdateInfo.fromJson(item as Map<String, dynamic>)).toList();
      }
    } catch (e) {
      debugPrint('Failed to query updates from peer ${peer.name}: $e');
    }
    return [];
  }

  /// Downloads an update file directly into ~/Zwanane/updates/ with live progress and speed
  Future<File?> downloadUpdateFile(
    PeerDevice peer,
    AppUpdateInfo update, {
    Function(double progress, int receivedBytes, int totalBytes, double speedBps)? onProgress,
  }) async {
    try {
      final uri = Uri.parse('http://${peer.ip}:${peer.port}/api/v1/updates/download?file=${Uri.encodeComponent(update.fileName)}');
      final request = await _httpClient.getUrl(uri);
      final response = await request.close().timeout(const Duration(minutes: 10));

      if (response.statusCode != HttpStatus.ok) {
        debugPrint('Download failed with status: ${response.statusCode}');
        return null;
      }

      final totalBytes = response.contentLength > 0 ? response.contentLength : update.fileSize;
      final updatesDir = await AppStorage.instance.updatesDir;
      final targetFile = File('${updatesDir.path}/${update.fileName}');
      final tempFile = File('${updatesDir.path}/temp_${const Uuid().v4()}_${update.fileName}');
      final sink = tempFile.openWrite();

      int receivedBytes = 0;
      final stopwatch = Stopwatch()..start();
      DateTime lastUpdate = DateTime.now();

      try {
        await for (final chunk in response) {
          sink.add(chunk);
          receivedBytes += chunk.length;

          final now = DateTime.now();
          if (now.difference(lastUpdate).inMilliseconds >= 120 || receivedBytes == totalBytes) {
            lastUpdate = now;
            final elapsedSec = stopwatch.elapsedMilliseconds / 1000.0;
            final speed = elapsedSec > 0 ? (receivedBytes / elapsedSec) : 0.0;
            final progress = totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : 0.0;

            if (onProgress != null) {
              onProgress(progress, receivedBytes, totalBytes, speed);
            }
          }
        }
        await sink.close();

        // Move temp file to final target file
        if (await targetFile.exists()) {
          await targetFile.delete();
        }
        await tempFile.rename(targetFile.path);

        if (onProgress != null) {
          onProgress(1.0, receivedBytes, totalBytes, 0.0);
        }
        return targetFile;
      } catch (e) {
        sink.close();
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
        rethrow;
      }
    } catch (e) {
      debugPrint('Failed to download update ${update.fileName} from ${peer.name}: $e');
      return null;
    }
  }
}
