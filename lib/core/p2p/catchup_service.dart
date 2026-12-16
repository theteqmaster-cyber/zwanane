import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/constants.dart';
import '../database/database_helper.dart';
import '../models/peer_device.dart';
import '../storage/blob_storage.dart';
import 'discovery_service.dart';
import 'p2p_client.dart';

enum CatchupPhase {
  idle,
  checking,
  searchingPeers,
  syncingEvents,
  auditingFiles,
  downloadingFiles,
  completed,
  noPeersFound,
  failed,
}

class MissingFileItem {
  final String name;
  final String hash;
  final String type; // 'document' or 'media'
  final String? documentId;

  MissingFileItem({
    required this.name,
    required this.hash,
    required this.type,
    this.documentId,
  });
}

class CatchupProgress {
  final CatchupPhase phase;
  final String statusMessage;
  final int daysBehind;
  final int latestLocalTs;
  final int peerLatestTs;
  final PeerDevice? activePeer;
  final int eventsSynced;
  final int totalEventsEstimate;
  final int filesDownloaded;
  final int totalFiles;
  final String currentFileName;
  final double currentFileProgress;
  final double overallProgress;
  final String? errorMessage;

  const CatchupProgress({
    this.phase = CatchupPhase.idle,
    this.statusMessage = 'Ready',
    this.daysBehind = 0,
    this.latestLocalTs = 0,
    this.peerLatestTs = 0,
    this.activePeer,
    this.eventsSynced = 0,
    this.totalEventsEstimate = 0,
    this.filesDownloaded = 0,
    this.totalFiles = 0,
    this.currentFileName = '',
    this.currentFileProgress = 0.0,
    this.overallProgress = 0.0,
    this.errorMessage,
  });

  CatchupProgress copyWith({
    CatchupPhase? phase,
    String? statusMessage,
    int? daysBehind,
    int? latestLocalTs,
    int? peerLatestTs,
    PeerDevice? activePeer,
    int? eventsSynced,
    int? totalEventsEstimate,
    int? filesDownloaded,
    int? totalFiles,
    String? currentFileName,
    double? currentFileProgress,
    double? overallProgress,
    String? errorMessage,
  }) {
    return CatchupProgress(
      phase: phase ?? this.phase,
      statusMessage: statusMessage ?? this.statusMessage,
      daysBehind: daysBehind ?? this.daysBehind,
      latestLocalTs: latestLocalTs ?? this.latestLocalTs,
      peerLatestTs: peerLatestTs ?? this.peerLatestTs,
      activePeer: activePeer ?? this.activePeer,
      eventsSynced: eventsSynced ?? this.eventsSynced,
      totalEventsEstimate: totalEventsEstimate ?? this.totalEventsEstimate,
      filesDownloaded: filesDownloaded ?? this.filesDownloaded,
      totalFiles: totalFiles ?? this.totalFiles,
      currentFileName: currentFileName ?? this.currentFileName,
      currentFileProgress: currentFileProgress ?? this.currentFileProgress,
      overallProgress: overallProgress ?? this.overallProgress,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

class CatchupService extends ChangeNotifier {
  static final CatchupService instance = CatchupService._internal();
  CatchupService._internal();

  CatchupProgress _progress = const CatchupProgress();
  CatchupProgress get progress => _progress;

  bool _isCancelled = false;

  void _updateProgress(CatchupProgress p) {
    _progress = p;
    notifyListeners();
  }

  /// Evaluates whether the device is out of sync by [AppConstants.catchupThresholdDays] (5+ days)
  /// or is starting fresh with missing data/files.
  Future<bool> checkIfOutOfSync() async {
    try {
      final latestLocalTs = await DatabaseHelper.instance.getLatestSyncTimestamp();
      final nowMs = DateTime.now().millisecondsSinceEpoch;

      if (latestLocalTs == 0) {
        // Fresh device or empty event store
        return true;
      }

      final diffDays = ((nowMs - latestLocalTs) / (1000 * 60 * 60 * 24)).floor();
      if (diffDays >= AppConstants.catchupThresholdDays) {
        return true;
      }

      // Check against online peers if any were discovered already
      final online = DiscoveryService.instance.onlinePeers;
      for (final peer in online) {
        final ping = await P2PClient.instance.ping(peer);
        if (ping != null && ping['latest_sync_timestamp'] != null) {
          final peerTs = (ping['latest_sync_timestamp'] as num).toInt();
          final peerDiffDays = ((peerTs - latestLocalTs) / (1000 * 60 * 60 * 24)).floor();
          if (peerDiffDays >= AppConstants.catchupThresholdDays) {
            return true;
          }
        }
      }

      // Check if there are missing physical blobs for existing documents
      final docs = await DatabaseHelper.instance.getAllDocuments();
      int missingCount = 0;
      for (final doc in docs) {
        if (doc.fileHash.isNotEmpty) {
          final exists = await BlobStorage.instance.hasBlob(doc.fileHash);
          if (!exists) {
            missingCount++;
            if (missingCount >= 3 && diffDays >= 2) {
              return true;
            }
          }
        }
      }

      return false;
    } catch (e) {
      debugPrint('Error checking catchup status: $e');
      return false;
    }
  }

  /// Cancels any in-flight catchup procedure (e.g. if user chooses to proceed offline)
  void cancelCatchup() {
    _isCancelled = true;
    _updateProgress(_progress.copyWith(
      phase: CatchupPhase.idle,
      statusMessage: 'Catchup skipped',
    ));
  }

  /// Starts the dedicated Catchup pipeline
  Future<bool> startCatchup({PeerDevice? preferredPeer}) async {
    _isCancelled = false;

    final latestLocalTs = await DatabaseHelper.instance.getLatestSyncTimestamp();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final days = latestLocalTs > 0
        ? ((nowMs - latestLocalTs) / (1000 * 60 * 60 * 24)).floor()
        : 5;

    _updateProgress(CatchupProgress(
      phase: CatchupPhase.searchingPeers,
      statusMessage: 'Scanning local mesh for peers...',
      daysBehind: days,
      latestLocalTs: latestLocalTs,
      overallProgress: 0.05,
    ));

    // 1. Locate best peer with recent data
    PeerDevice? targetPeer = preferredPeer;
    int targetPeerLatestTs = 0;

    if (targetPeer == null) {
      final startTime = DateTime.now();
      while (targetPeer == null && !_isCancelled) {
        final online = DiscoveryService.instance.onlinePeers;
        for (final peer in online) {
          final ping = await P2PClient.instance.ping(peer);
          if (ping != null) {
            final pTs = (ping['latest_sync_timestamp'] as num?)?.toInt() ?? 0;
            if (pTs > targetPeerLatestTs) {
              targetPeer = peer;
              targetPeerLatestTs = pTs;
            }
          }
        }

        if (targetPeer != null) break;

        // Timeout search after 8 seconds
        if (DateTime.now().difference(startTime).inSeconds >= 8) {
          break;
        }
        await Future.delayed(const Duration(milliseconds: 600));
      }
    }

    if (_isCancelled) return false;

    if (targetPeer == null) {
      _updateProgress(_progress.copyWith(
        phase: CatchupPhase.noPeersFound,
        statusMessage: 'No mesh peers found nearby.',
        overallProgress: 0.0,
      ));
      return false;
    }

    // 2. High-speed Batch Event Synchronization
    _updateProgress(_progress.copyWith(
      phase: CatchupPhase.syncingEvents,
      activePeer: targetPeer,
      peerLatestTs: targetPeerLatestTs,
      statusMessage: 'Catching up data with ${targetPeer.name}...',
      overallProgress: 0.15,
    ));

    try {
      final prefs = await SharedPreferences.getInstance();
      final String watermarkKey = 'sync_watermark_${targetPeer.id}';
      int currentWatermark = prefs.getInt(watermarkKey) ?? 0;
      int totalEventsApplied = 0;

      // Paging loop until all events are ingested
      while (!_isCancelled) {
        final batch = await P2PClient.instance.fetchEvents(
          targetPeer,
          currentWatermark,
          limit: 500,
        );

        if (batch.isEmpty) break;

        int batchMaxTs = currentWatermark;
        for (final event in batch) {
          if (_isCancelled) break;
          final applied = await DatabaseHelper.instance.applyRemoteEvent(event);
          if (applied) totalEventsApplied++;
          if (event.timestamp > batchMaxTs) {
            batchMaxTs = event.timestamp;
          }
        }

        if (batchMaxTs > currentWatermark) {
          currentWatermark = batchMaxTs;
          await prefs.setInt(watermarkKey, currentWatermark);
        }

        _updateProgress(_progress.copyWith(
          eventsSynced: totalEventsApplied,
          statusMessage: 'Ingested $totalEventsApplied events from ${targetPeer.name}...',
          overallProgress: 0.15 + (totalEventsApplied > 0 ? 0.35 : 0.0),
        ));

        // If returned less than requested limit, we've caught up to the peer's head
        if (batch.length < 500) break;
      }

      if (_isCancelled) return false;

      // fetchEvents() swallows network errors and returns an empty page, so make
      // sure the peer is still reachable before claiming the backlog is ingested.
      if (await P2PClient.instance.ping(targetPeer) == null) {
        throw Exception('Lost connection to ${targetPeer.name}');
      }

      // Also push our local events that the peer may be missing
      final String peerSentWatermarkKey = 'sync_pushed_watermark_${targetPeer.id}';
      final int lastPushedToPeer = prefs.getInt(peerSentWatermarkKey) ?? 0;
      final myEventsToSend = await DatabaseHelper.instance.getEventsSince(timestamp: lastPushedToPeer, limit: 500);
      if (myEventsToSend.isNotEmpty) {
        final peerId = targetPeer.id;
        final filtered = myEventsToSend.where((e) => e.originDeviceId != peerId).toList();
        final pushed = filtered.isEmpty ||
            await P2PClient.instance.pushEvents(targetPeer, filtered);
        if (pushed) {
          int maxPushed = lastPushedToPeer;
          for (final ev in myEventsToSend) {
            if (ev.timestamp > maxPushed) maxPushed = ev.timestamp;
          }
          await prefs.setInt(peerSentWatermarkKey, maxPushed);
        }
      }

      // 3. Physical File & Media Audit
      _updateProgress(_progress.copyWith(
        phase: CatchupPhase.auditingFiles,
        statusMessage: 'Auditing missing files and documents...',
        overallProgress: 0.55,
      ));

      final List<MissingFileItem> missingItems = [];

      // Check Ulwazi Documents
      final allDocs = await DatabaseHelper.instance.getAllDocuments();
      for (final doc in allDocs) {
        if (doc.fileHash.isNotEmpty) {
          final hasLocally = await BlobStorage.instance.hasBlob(doc.fileHash);
          if (!hasLocally) {
            missingItems.add(MissingFileItem(
              name: doc.fileName,
              hash: doc.fileHash,
              type: 'document',
              documentId: doc.id,
            ));
          } else if (!doc.isDownloaded) {
            await DatabaseHelper.instance.updateDocumentDownloadedStatus(doc.id, true);
          }
        }
      }

      // Check Financial Attachments
      final inflows = await DatabaseHelper.instance.getAllInflows();
      for (final i in inflows) {
        if (i.receiptHash.isNotEmpty && !await BlobStorage.instance.hasBlob(i.receiptHash)) {
          missingItems.add(MissingFileItem(
            name: 'Receipt: ${i.source}',
            hash: i.receiptHash,
            type: 'media',
          ));
        }
      }

      final groceries = await DatabaseHelper.instance.getAllGroceryItems();
      for (final g in groceries) {
        if (g.photoHash.isNotEmpty && !await BlobStorage.instance.hasBlob(g.photoHash)) {
          missingItems.add(MissingFileItem(
            name: 'Photo: ${g.name}',
            hash: g.photoHash,
            type: 'media',
          ));
        }
      }

      final clothes = await DatabaseHelper.instance.getAllWardrobeItems();
      for (final c in clothes) {
        if (c.photoHash.isNotEmpty && !await BlobStorage.instance.hasBlob(c.photoHash)) {
          missingItems.add(MissingFileItem(
            name: 'Wardrobe: ${c.name}',
            hash: c.photoHash,
            type: 'media',
          ));
        }
      }

      final wishlist = await DatabaseHelper.instance.getAllWishlistItems();
      for (final w in wishlist) {
        if (w.photoHash.isNotEmpty && !await BlobStorage.instance.hasBlob(w.photoHash)) {
          missingItems.add(MissingFileItem(
            name: 'Wishlist: ${w.name}',
            hash: w.photoHash,
            type: 'media',
          ));
        }
      }

      final investments = await DatabaseHelper.instance.getAllInvestments();
      for (final inv in investments) {
        if (inv.documentHash.isNotEmpty && !await BlobStorage.instance.hasBlob(inv.documentHash)) {
          missingItems.add(MissingFileItem(
            name: 'Investment doc: ${inv.name}',
            hash: inv.documentHash,
            type: 'media',
          ));
        }
      }

      final debtors = await DatabaseHelper.instance.getAllDebtors();
      for (final d in debtors) {
        if (d.agreementHash.isNotEmpty && !await BlobStorage.instance.hasBlob(d.agreementHash)) {
          missingItems.add(MissingFileItem(
            name: 'Agreement: ${d.name}',
            hash: d.agreementHash,
            type: 'media',
          ));
        }
      }

      // Deduplicate hashes
      final Set<String> seenHashes = {};
      final uniqueMissing = <MissingFileItem>[];
      for (final item in missingItems) {
        if (seenHashes.add(item.hash)) {
          uniqueMissing.add(item);
        }
      }

      // 4. Download Missing Files
      if (uniqueMissing.isNotEmpty) {
        _updateProgress(_progress.copyWith(
          phase: CatchupPhase.downloadingFiles,
          totalFiles: uniqueMissing.length,
          filesDownloaded: 0,
          statusMessage: 'Downloading ${uniqueMissing.length} missing files...',
          overallProgress: 0.60,
        ));

        int filesSuccess = 0;
        for (int i = 0; i < uniqueMissing.length; i++) {
          if (_isCancelled) break;
          final item = uniqueMissing[i];

          _updateProgress(_progress.copyWith(
            currentFileName: item.name,
            currentFileProgress: 0.0,
            filesDownloaded: filesSuccess,
            statusMessage: 'Receiving file ${i + 1}/${uniqueMissing.length}: ${item.name}',
            overallProgress: 0.60 + (0.35 * (i / uniqueMissing.length)),
          ));

          final success = await P2PClient.instance.downloadBlob(
            targetPeer,
            item.hash,
            onProgress: (p) {
              _updateProgress(_progress.copyWith(
                currentFileProgress: p,
              ));
            },
          );

          if (success) {
            filesSuccess++;
            if (item.type == 'document' && item.documentId != null) {
              await DatabaseHelper.instance.updateDocumentDownloadedStatus(
                item.documentId!,
                true,
              );
            }
          }
        }

        if (_isCancelled) return false;

        final failedFiles = uniqueMissing.length - filesSuccess;
        if (failedFiles > 0) {
          _updateProgress(_progress.copyWith(
            phase: CatchupPhase.failed,
            filesDownloaded: filesSuccess,
            errorMessage: '$failedFiles file(s) could not be downloaded',
            statusMessage:
                '$failedFiles of ${uniqueMissing.length} files could not be downloaded. Try again.',
          ));
          return false;
        }
      }

      if (_isCancelled) return false;

      // 5. Completion
      _updateProgress(_progress.copyWith(
        phase: CatchupPhase.completed,
        overallProgress: 1.0,
        statusMessage: 'All caught up! Welcome to Zwanane.',
      ));

      return true;
    } catch (e) {
      debugPrint('Catchup error: $e');
      _updateProgress(_progress.copyWith(
        phase: CatchupPhase.failed,
        errorMessage: e.toString(),
        statusMessage: 'Catchup interrupted: $e',
      ));
      return false;
    }
  }
}
