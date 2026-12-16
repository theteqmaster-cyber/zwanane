import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../constants/constants.dart';
import '../database/database_helper.dart';
import '../models/sync_event.dart';
import '../models/transfer_item.dart';
import '../storage/app_storage.dart';
import '../storage/blob_storage.dart';
import 'device_identity.dart';
import 'discovery_service.dart';
import 'sync_engine.dart';
import 'transfer_manager.dart';
import 'update_manager.dart';

class P2PServer {
  static final P2PServer instance = P2PServer._internal();
  HttpServer? _server;
  bool _isRunning = false;
  bool _wasStarted = false;

  bool get isRunning => _isRunning;
  int? _currentPort;
  int get currentPort => _currentPort ?? AppConstants.p2pServerPort;

  P2PServer._internal();

  /// Self-healing watchdog: restarts the HTTP server if it was started previously but dropped by the OS.
  Future<void> ensureRunning() async {
    if (!_wasStarted) return;
    if (_isRunning && _server != null) return;
    await start(port: _currentPort);
  }

  Future<void> start({int? port}) async {
    _wasStarted = true;
    if (_isRunning && _server != null) return;

    final targetPort = port ?? AppConstants.p2pServerPort;
    try {
      _server = await HttpServer.bind(
        InternetAddress.anyIPv4,
        targetPort,
        shared: true,
      );

      _isRunning = true;
      _currentPort = _server?.port;
      debugPrint('P2P Server listening on port ${_server?.port}');

      _server?.listen(
        (HttpRequest request) async {
          try {
            await _handleRequest(request);
          } catch (e) {
            debugPrint('Error handling P2P request: $e');
            try {
              request.response.statusCode = HttpStatus.internalServerError;
              request.response.write(jsonEncode({'error': e.toString()}));
              await request.response.close();
            } catch (_) {}
          }
        },
        onError: (e) {
          debugPrint('P2PServer stream error: $e');
        },
        onDone: () {
          _isRunning = false;
          _server = null;
        },
      );
    } catch (e) {
      debugPrint('Failed to start P2PServer: $e');
    }
  }

  Future<void> stop() async {
    _wasStarted = false;
    await _server?.close(force: true);
    _server = null;
    _isRunning = false;
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final path = request.uri.path;
    final method = request.method;

    // CORS / Preflight
    request.response.headers.set('Access-Control-Allow-Origin', '*');
    request.response.headers.set('Access-Control-Allow-Methods', 'GET, POST, HEAD, OPTIONS');
    request.response.headers.set('Access-Control-Allow-Headers', '*');

    if (method == 'OPTIONS') {
      request.response.statusCode = HttpStatus.ok;
      await request.response.close();
      return;
    }

    // Ping / Handshake
    if (method == 'GET' && path == '/api/v1/ping') {
      final latestTs = await DatabaseHelper.instance.getLatestSyncTimestamp();
      final identity = DeviceIdentity.instance;

      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'status': 'ok',
        'device_id': identity.deviceId,
        'name': identity.deviceName,
        'platform': identity.platformName,
        'cluster_id': identity.clusterId,
        'app_version': AppConstants.appVersion,
        'build_number': AppConstants.appBuildNumber,
        'latest_sync_timestamp': latestTs,
      }));
      await request.response.close();
      return;
    }

    // Bidirectional HTTP Peer Announce (instant QR/direct connect even when UDP broadcast is dropped)
    if (method == 'POST' && path == '/api/v1/announce') {
      final bodyStr = await utf8.decodeStream(request);
      final map = jsonDecode(bodyStr) as Map<String, dynamic>;
      final identity = DeviceIdentity.instance;

      final clusterId = (map['cluster_id'] ?? '').toString();
      final peerId = (map['device_id'] ?? '').toString();
      if (clusterId != identity.clusterId) {
        request.response.statusCode = HttpStatus.forbidden;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({'error': 'Cluster mismatch'}));
        await request.response.close();
        return;
      }

      var peerIp = request.connectionInfo?.remoteAddress.address ?? '';
      if (peerIp.startsWith('::ffff:')) {
        peerIp = peerIp.substring(7);
      }
      if (peerIp.isEmpty || peerIp == '127.0.0.1' || peerIp == '::1') {
        peerIp = (map['ip'] ?? '').toString();
      }

      if (peerId.isNotEmpty && peerId != identity.deviceId && peerIp.isNotEmpty) {
        final peer = DiscoveryService.instance.registerAnnouncedPeer(
          deviceId: peerId,
          name: (map['name'] ?? 'Peer $peerId').toString(),
          platform: (map['platform'] ?? 'unknown').toString(),
          ip: peerIp,
          port: (map['tcp_port'] as num?)?.toInt() ?? AppConstants.p2pServerPort,
          clusterId: clusterId,
          appVersion: (map['app_version'] ?? '1.0.0').toString(),
          buildNumber: (map['build_number'] as num?)?.toInt() ?? 1,
        );
        SyncEngine.instance.syncWithPeer(peer, includeBlobs: true);
      }

      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'status': 'ok',
        'device_id': identity.deviceId,
        'name': identity.deviceName,
        'platform': identity.platformName,
        'cluster_id': identity.clusterId,
        'app_version': AppConstants.appVersion,
        'build_number': AppConstants.appBuildNumber,
      }));
      await request.response.close();
      return;
    }

    // Get delta sync events
    if (method == 'GET' && path == '/api/v1/sync/events') {
      final sinceStr = request.uri.queryParameters['since'] ?? '0';
      final limitStr = request.uri.queryParameters['limit'] ?? '200';
      final since = int.tryParse(sinceStr) ?? 0;
      final limit = int.tryParse(limitStr) ?? 200;

      final events = await DatabaseHelper.instance.getEventsSince(
        timestamp: since,
        limit: limit,
      );

      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(events.map((e) => e.toJson()).toList()));
      await request.response.close();
      return;
    }

    // Receive incoming sync events
    if (method == 'POST' && path == '/api/v1/sync/events') {
      final bodyStr = await utf8.decodeStream(request);
      final list = jsonDecode(bodyStr) as List<dynamic>;

      int appliedCount = 0;
      for (final item in list) {
        final event = SyncEvent.fromMap(item as Map<String, dynamic>);
        final applied = await DatabaseHelper.instance.applyRemoteEvent(event);
        if (applied) appliedCount++;
      }

      if (appliedCount > 0) {
        SyncEngine.instance.notifyRemoteDataApplied();
      }

      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'status': 'success',
        'received': list.length,
        'applied': appliedCount,
      }));
      await request.response.close();
      return;
    }

    // Check blob presence
    if (method == 'HEAD' && path.startsWith('/api/v1/blobs/')) {
      final hash = path.substring('/api/v1/blobs/'.length);
      final file = await BlobStorage.instance.getBlobFile(hash);

      if (file != null && await file.exists()) {
        final size = await file.length();
        request.response.statusCode = HttpStatus.ok;
        request.response.headers.set(HttpHeaders.contentLengthHeader, size);
        request.response.headers.set(HttpHeaders.contentTypeHeader, 'application/octet-stream');
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
      return;
    }

    // Stream blob content
    if (method == 'GET' && path.startsWith('/api/v1/blobs/')) {
      final hash = path.substring('/api/v1/blobs/'.length);
      final file = await BlobStorage.instance.getBlobFile(hash);

      if (file != null && await file.exists()) {
        final size = await file.length();
        request.response.statusCode = HttpStatus.ok;
        request.response.headers.set(HttpHeaders.contentLengthHeader, size);
        request.response.headers.set(HttpHeaders.contentTypeHeader, 'application/octet-stream');

        await request.response.addStream(file.openRead());
      } else {
        request.response.statusCode = HttpStatus.notFound;
        request.response.write(jsonEncode({'error': 'Blob not found'}));
      }
      await request.response.close();
      return;
    }

    // Check thumbnail presence
    if (method == 'HEAD' && path.startsWith('/api/v1/thumbnails/')) {
      final hash = path.substring('/api/v1/thumbnails/'.length).trim();
      final thumbDir = await AppStorage.instance.thumbnailsDir;
      final thumbFile = File('${thumbDir.path}/$hash.png');
      if (await thumbFile.exists() && await thumbFile.length() > 0) {
        final size = await thumbFile.length();
        request.response.statusCode = HttpStatus.ok;
        request.response.headers.set(HttpHeaders.contentLengthHeader, size);
        request.response.headers.set(HttpHeaders.contentTypeHeader, 'image/png');
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
      return;
    }

    // Stream lightweight compressed thumbnail
    if (method == 'GET' && path.startsWith('/api/v1/thumbnails/')) {
      final hash = path.substring('/api/v1/thumbnails/'.length).trim();
      final thumbDir = await AppStorage.instance.thumbnailsDir;
      final thumbFile = File('${thumbDir.path}/$hash.png');
      if (await thumbFile.exists() && await thumbFile.length() > 0) {
        final size = await thumbFile.length();
        request.response.statusCode = HttpStatus.ok;
        request.response.headers.set(HttpHeaders.contentLengthHeader, size);
        request.response.headers.set(HttpHeaders.contentTypeHeader, 'image/png');
        await request.response.addStream(thumbFile.openRead());
      } else {
        request.response.statusCode = HttpStatus.notFound;
        request.response.write(jsonEncode({'error': 'Thumbnail not found'}));
      }
      await request.response.close();
      return;
    }

    // MShare file reception
    if (method == 'POST' && path == '/api/v1/mshare/transfer') {
      final fileName = Uri.decodeComponent(request.headers.value('X-File-Name') ?? 'received_file');
      final fileSize = int.tryParse(request.headers.value('X-File-Size') ?? '0') ?? 0;
      final expectedHash = request.headers.value('X-File-Hash') ?? '';
      final transferId = request.headers.value('X-Transfer-Id') ?? const Uuid().v4();
      final senderId = request.headers.value('X-Sender-Id') ?? 'unknown';
      final senderName = Uri.decodeComponent(request.headers.value('X-Sender-Name') ?? 'Peer');

      // 1. Immediately register incoming transfer so receiver UI displays live stream!
      TransferManager.instance.registerTransfer(
        ActiveTransfer(
          id: transferId,
          fileName: fileName,
          fileSize: fileSize,
          fileHash: expectedHash,
          peerId: senderId,
          peerName: senderName,
          direction: ActiveTransferDirection.incoming,
        ),
      );

      final tempDocDir = await BlobStorage.instance.blobsDirectory;
      final tempFile = File('${tempDocDir.path}/temp_${const Uuid().v4()}');
      final sink = tempFile.openWrite();

      int receivedBytes = 0;
      final stopwatch = Stopwatch()..start();
      DateTime lastUpdate = DateTime.now();

      try {
        await for (final chunk in request) {
          sink.add(chunk);
          receivedBytes += chunk.length;

          final now = DateTime.now();
          if (now.difference(lastUpdate).inMilliseconds >= 120 || (fileSize > 0 && receivedBytes == fileSize)) {
            lastUpdate = now;
            final elapsedSec = stopwatch.elapsedMilliseconds / 1000.0;
            final speed = elapsedSec > 0 ? (receivedBytes / elapsedSec) : 0.0;
            TransferManager.instance.updateProgress(transferId, receivedBytes, fileSize, speed);
          }
        }
        await sink.close();

        // 2. Mark finalizing while storing to CAS and SQLite
        TransferManager.instance.markFinalizing(transferId);

        // Move directly into CAS without copying a second time on disk
        final result = await BlobStorage.instance.moveFileIntoStorage(tempFile);
        if (await tempFile.exists()) {
          await tempFile.delete();
        }

        final finalHash = expectedHash.isNotEmpty ? expectedHash : result.hash;
        final finalSize = fileSize > 0 ? fileSize : result.size;

        // Record transfer in history
        final transferItem = TransferItem(
          id: transferId,
          fileName: fileName,
          fileSize: finalSize,
          fileHash: finalHash,
          peerId: senderId,
          peerName: senderName,
          direction: TransferDirection.incoming,
          status: TransferStatus.completed,
          progress: 1.0,
          localPath: result.path,
        );
        await DatabaseHelper.instance.saveTransfer(transferItem);

        // 3. Mark completed in TransferManager
        TransferManager.instance.completeTransfer(
          transferId,
          localPath: result.path,
          fileHash: finalHash,
        );

        request.response.statusCode = HttpStatus.ok;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({
          'status': 'received',
          'hash': finalHash,
          'size': finalSize,
        }));
        await request.response.close();
      } catch (e) {
        sink.close();
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
        TransferManager.instance.failTransfer(transferId, e.toString());
        rethrow;
      }
      return;
    }

    // List available update packages hosted on this node
    if (method == 'GET' && path == '/api/v1/updates/available') {
      final updates = await UpdateManager.instance.getLocalAvailableUpdates();
      final identity = DeviceIdentity.instance;

      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'status': 'ok',
        'device_id': identity.deviceId,
        'device_name': identity.deviceName,
        'platform': identity.platformName,
        'app_version': AppConstants.appVersion,
        'build_number': AppConstants.appBuildNumber,
        'updates': updates.map((u) => u.toJson()).toList(),
      }));
      await request.response.close();
      return;
    }

    // Download update package by filename
    if (method == 'GET' && path == '/api/v1/updates/download') {
      final fileName = request.uri.queryParameters['file'] ?? '';
      if (fileName.isEmpty) {
        request.response.statusCode = HttpStatus.badRequest;
        request.response.write(jsonEncode({'error': 'Missing file parameter'}));
        await request.response.close();
        return;
      }

      final file = await UpdateManager.instance.getLocalUpdateFile(fileName);
      if (file != null && await file.exists()) {
        final size = await file.length();
        final ext = fileName.toLowerCase();
        final mimeType = ext.endsWith('.apk')
            ? 'application/vnd.android.package-archive'
            : 'application/octet-stream';

        request.response.statusCode = HttpStatus.ok;
        request.response.headers.set(HttpHeaders.contentLengthHeader, size);
        request.response.headers.set(HttpHeaders.contentTypeHeader, mimeType);
        request.response.headers.set('Content-Disposition', 'attachment; filename="${Uri.encodeComponent(fileName)}"');

        await request.response.addStream(file.openRead());
      } else {
        request.response.statusCode = HttpStatus.notFound;
        request.response.write(jsonEncode({'error': 'Update file not found'}));
      }
      await request.response.close();
      return;
    }

    // Default 404
    request.response.statusCode = HttpStatus.notFound;
    request.response.write(jsonEncode({'error': 'Endpoint not found'}));
    await request.response.close();
  }
}
