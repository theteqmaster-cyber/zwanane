import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/constants.dart';
import '../database/database_helper.dart';
import '../models/peer_device.dart';
import '../storage/blob_storage.dart';
import '../storage/thumbnail_service.dart';
import '../storage/vault_service.dart';
import '../../services/timio/analytics/timio_analytics_service.dart';
import 'device_identity.dart';
import 'discovery_service.dart';
import 'p2p_client.dart';

enum SyncStatus { idle, syncing, success, error }

class SyncEngine extends ChangeNotifier {
  static final SyncEngine instance = SyncEngine._internal();
  SyncStatus _status = SyncStatus.idle;
  String _statusMessage = 'Ready';
  DateTime? _lastSyncTime;
  final Set<String> _activeSyncPeers = {};
  final Map<String, DateTime> _lastBlobCheckAt = {};
  Timer? _periodicSyncTimer;
  Timer? _quickSyncDebounce;

  /// Incremented strictly when remote data is actually applied to SQLite/vaults
  /// (either pulled by SyncEngine or pushed to P2PServer), so screens update live.
  final ValueNotifier<int> remoteChangeVersion = ValueNotifier<int>(0);

  SyncStatus get status => _status;
  String get statusMessage => _statusMessage;
  DateTime? get lastSyncTime => _lastSyncTime;
  bool get isSyncing => _status == SyncStatus.syncing;

  SyncEngine._internal();

  void initialize() {
    // 1. Backfill sync events for any local items that don't have them (single indexed scan)
    // 1. Ensure existing records are in sync_events BEFORE initial peer sync & watermark rewind
    SharedPreferences.getInstance().then((prefs) async {
      await DatabaseHelper.instance.ensureSyncEventsForExistingEntities(
        DeviceIdentity.instance.deviceId,
      );

      // Connect disk vault & curated analytics blueprint updates directly to instant delta push
      VaultService.instance.onLocalVaultMutated = triggerQuickSync;
      TimioAnalyticsService.instance.onLocalBlueprintMutated = triggerQuickSync;

      const migrationKey = 'reconcile_watermarks_v1_1_4_12';
      if (!(prefs.getBool(migrationKey) ?? false)) {
        await resetAllWatermarks();
        await prefs.setBool(migrationKey, true);
      }
      _lastBlobCheckAt.clear();
      syncWithAllOnlinePeers(includeBlobs: true);
    });

    // 3. Listen to newly discovered peers
    DiscoveryService.instance.addListener(_onPeersChanged);

    // 4. Periodic sync attempt every 15 seconds if peers are online
    _periodicSyncTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      syncWithAllOnlinePeers();
    });
  }

  /// Called by P2PServer when an incoming HTTP event push applies >= 1 record.
  void notifyRemoteDataApplied() {
    remoteChangeVersion.value++;
    _lastBlobCheckAt.clear();
    ThumbnailService.instance.clearFailureCooldown();
    _status = SyncStatus.success;
    _statusMessage = 'Live update received';
    notifyListeners();

    // Immediately pull any newly referenced blobs (e.g. mReceipt photos / GNRE attachments)
    _quickSyncDebounce?.cancel();
    _quickSyncDebounce = Timer(const Duration(milliseconds: 250), () {
      syncWithAllOnlinePeers(includeBlobs: true);
    });
  }

  /// Immediately notifies mounted screens (Okum, Qprint, Ulwazi, mReceipt, Timio) of a local write.
  void notifyLocalMutation() {
    remoteChangeVersion.value++;
  }

  /// Coalesced near-instant delta event sync (for Shopping Lists, tasks, receipts, timio, & vaults).
  void triggerQuickSync({bool includeBlobs = false}) {
    _quickSyncDebounce?.cancel();
    _quickSyncDebounce = Timer(const Duration(milliseconds: 150), () {
      if (includeBlobs) _lastBlobCheckAt.clear();
      syncWithAllOnlinePeers(includeBlobs: includeBlobs);
    });
  }

  /// Rewinds all peer watermarks to 0 so every peer replays and verifies all history safely.
  Future<void> resetAllWatermarks() async {
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs.getKeys().toList();
    int removed = 0;
    for (final key in keys) {
      if (key.startsWith('sync_watermark_') || key.startsWith('sync_pushed_watermark_')) {
        await prefs.remove(key);
        removed++;
      }
    }
    debugPrint('🔄 [SyncEngine] Rewound $removed peer sync watermarks to 0.');
  }

  void disposeEngine() {
    _periodicSyncTimer?.cancel();
    _quickSyncDebounce?.cancel();
    DiscoveryService.instance.removeListener(_onPeersChanged);
  }

  void _onPeersChanged() {
    final online = DiscoveryService.instance.onlinePeers;
    if (online.isNotEmpty) {
      ThumbnailService.instance.clearFailureCooldown();
      if (_status != SyncStatus.syncing) {
        syncWithAllOnlinePeers();
      }
    }
  }

  Future<void> syncWithAllOnlinePeers({bool includeBlobs = true}) async {
    final online = DiscoveryService.instance.onlinePeers;
    if (online.isEmpty) return;

    // Detect any CourseVault JSONs or Timio Analytics Blueprints updated on disk
    await VaultService.instance.scanDiskToJournal(DeviceIdentity.instance.deviceId);
    await TimioAnalyticsService.instance
        .scanDiskToJournal(DeviceIdentity.instance.deviceId);

    for (final peer in online) {
      if (!_activeSyncPeers.contains(peer.id)) {
        await syncWithPeer(peer, includeBlobs: includeBlobs);
      }
    }
  }

  Future<void> syncWithPeer(PeerDevice peer, {bool includeBlobs = true}) async {
    if (_activeSyncPeers.contains(peer.id)) return;
    _activeSyncPeers.add(peer.id);

    _status = SyncStatus.syncing;
    _statusMessage = 'Syncing with ${peer.name}...';
    notifyListeners();

    try {
      // 1. Handshake & check peer's latest sync state
      final pingRes = await P2PClient.instance.ping(peer);
      if (pingRes == null) {
        _activeSyncPeers.remove(peer.id);
        _status = SyncStatus.idle;
        notifyListeners();
        return;
      }

      final prefs = await SharedPreferences.getInstance();
      final String watermarkKey = 'sync_watermark_${peer.id}';
      final int lastSyncedFromPeer = prefs.getInt(watermarkKey) ?? 0;

      // 2. Fetch remote events from peer with pagination
      int appliedCount = 0;
      int maxReceivedTs = lastSyncedFromPeer;
      bool hasMoreRemote = true;
      int remotePageCount = 0;

      while (hasMoreRemote && remotePageCount < 100) {
        remotePageCount++;
        final remoteEvents = await P2PClient.instance.fetchEvents(peer, maxReceivedTs, limit: 250);
        if (remoteEvents.isEmpty) {
          hasMoreRemote = false;
          break;
        }

        int pageMaxTs = maxReceivedTs;
        for (final event in remoteEvents) {
          final applied = await DatabaseHelper.instance.applyRemoteEvent(event);
          if (applied) appliedCount++;
          if (event.timestamp > pageMaxTs) {
            pageMaxTs = event.timestamp;
          }
        }

        if (pageMaxTs > maxReceivedTs) {
          maxReceivedTs = pageMaxTs;
          await prefs.setInt(watermarkKey, maxReceivedTs);
        } else {
          // If no timestamp progression occurred, stop to prevent looping
          break;
        }

        if (remoteEvents.length < 250) {
          hasMoreRemote = false;
        }
      }

      if (appliedCount > 0) {
        remoteChangeVersion.value++;
        ThumbnailService.instance.clearFailureCooldown();
      }

      // 3. Push our local events to peer with pagination
      final String peerSentWatermarkKey = 'sync_pushed_watermark_${peer.id}';
      final int lastPushedToPeer = prefs.getInt(peerSentWatermarkKey) ?? 0;
      int currentPushWatermark = lastPushedToPeer;
      bool hasMoreToPush = true;
      int pushPageCount = 0;

      while (hasMoreToPush && pushPageCount < 100) {
        pushPageCount++;
        final myEventsToSend = await DatabaseHelper.instance.getEventsSince(
          timestamp: currentPushWatermark,
          limit: 200,
        );
        if (myEventsToSend.isEmpty) {
          hasMoreToPush = false;
          break;
        }

        final filtered = myEventsToSend.where((e) => e.originDeviceId != peer.id).toList();
        final pushed = filtered.isEmpty || await P2PClient.instance.pushEvents(peer, filtered);
        if (pushed) {
          int pageMaxPushedTs = currentPushWatermark;
          for (final ev in myEventsToSend) {
            if (ev.timestamp > pageMaxPushedTs) {
              pageMaxPushedTs = ev.timestamp;
            }
          }
          if (pageMaxPushedTs > currentPushWatermark) {
            currentPushWatermark = pageMaxPushedTs;
            await prefs.setInt(peerSentWatermarkKey, currentPushWatermark);
          } else {
            break;
          }

          if (myEventsToSend.length < 200) {
            hasMoreToPush = false;
          }
        } else {
          // Push failed (network or peer error)
          break;
        }
      }

      // 4. Only scan blobs/thumbnails when newly applied events landed or >= 60s elapsed
      if (includeBlobs) {
        final lastBlob = _lastBlobCheckAt[peer.id];
        final dueForBlobScan = lastBlob == null ||
            appliedCount > 0 ||
            DateTime.now().difference(lastBlob) >= const Duration(seconds: 60);
        if (dueForBlobScan) {
          _lastBlobCheckAt[peer.id] = DateTime.now();
          await _checkAndSyncMissingBlobs(peer);
        }
      }

      _lastSyncTime = DateTime.now();
      _status = SyncStatus.success;
      _statusMessage = 'Synced with ${peer.name} ($appliedCount new items)';
      notifyListeners();
    } catch (e) {
      debugPrint('Sync failed with ${peer.name}: $e');
      _status = SyncStatus.error;
      _statusMessage = 'Sync error with ${peer.name}';
      notifyListeners();
    } finally {
      _activeSyncPeers.remove(peer.id);
      Future.delayed(const Duration(seconds: 4), () {
        if (_status != SyncStatus.syncing) {
          _status = SyncStatus.idle;
          notifyListeners();
        }
      });
    }
  }

  Future<void> _checkAndSyncMissingBlobs(PeerDevice peer) async {
    final prefs = await SharedPreferences.getInstance();
    final autoSync = prefs.getBool(AppConstants.prefAutoSyncBlobs) ?? true;
    if (!autoSync) return;

    // 1. Check Document Blobs for Ulwazi
    final allDocs = await DatabaseHelper.instance.getAllDocuments();
    DateTime lastProgressEmit = DateTime.fromMillisecondsSinceEpoch(0);
    for (final doc in allDocs) {
      if (doc.fileHash.isNotEmpty) {
        final hasLocally = await BlobStorage.instance.hasBlob(doc.fileHash);
        if (hasLocally) {
          if (!doc.isDownloaded) {
            await DatabaseHelper.instance.updateDocumentDownloadedStatus(doc.id, true);
          }
        } else {
          if (doc.isDownloaded) {
            await DatabaseHelper.instance.updateDocumentDownloadedStatus(doc.id, false);
          }

          _statusMessage = 'Downloading ${doc.fileName}...';
          notifyListeners();

          final downloaded = await P2PClient.instance.downloadBlob(
            peer,
            doc.fileHash,
            onProgress: (p) {
              final now = DateTime.now();
              if (now.difference(lastProgressEmit).inMilliseconds >= 350 || p >= 1.0) {
                lastProgressEmit = now;
                _statusMessage = 'Receiving ${doc.fileName} (${(p * 100).toStringAsFixed(0)}%)...';
                notifyListeners();
              }
            },
          );
          if (downloaded) {
            await DatabaseHelper.instance.updateDocumentDownloadedStatus(doc.id, true);
            remoteChangeVersion.value++;
          }
        }

        // Sync or generate lightweight cover thumbnail so all peers get rich covers
        final hasThumb = await ThumbnailService.instance.hasThumbnail(doc.fileHash);
        if (!hasThumb) {
          final peerThumb = await P2PClient.instance.downloadThumbnail(peer, doc.fileHash);
          if (peerThumb != null) {
            ThumbnailService.instance.notifyThumbnailAvailable(doc.fileHash, peerThumb);
          } else {
            ThumbnailService.instance.getThumbnail(doc);
          }
        }
      }
    }

    // 2. Check active attachment & GNRE Canvas image blobs
    final Set<String> allReferencedHashes = {};

    final debtors = await DatabaseHelper.instance.getAllDebtors();
    for (final d in debtors) {
      if (d.agreementHash.isNotEmpty) allReferencedHashes.add(d.agreementHash);
    }

    final tasks = await DatabaseHelper.instance.getAllTasks();
    for (final t in tasks) {
      allReferencedHashes.addAll(t.allAttachmentBlobHashes);
    }

    final receipts = await DatabaseHelper.instance.getAllReceipts();
    for (final r in receipts) {
      if (r.blobHash.isNotEmpty) allReferencedHashes.add(r.blobHash);
    }

    for (final hash in allReferencedHashes) {
      final hasLocally = await BlobStorage.instance.hasBlob(hash);
      if (!hasLocally) {
        _statusMessage = 'Downloading photo attachment...';
        notifyListeners();
        final ok = await P2PClient.instance.downloadBlob(peer, hash);
        if (ok) {
          remoteChangeVersion.value++;
        }
      }
    }
  }
}
