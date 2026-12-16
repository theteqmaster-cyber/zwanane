import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mime/mime.dart';
import 'package:uuid/uuid.dart';

import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/database/database_helper.dart';
import '../../core/models/document_model.dart';
import '../../core/models/peer_device.dart';
import '../../core/models/transfer_item.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/p2p/device_identity.dart';
import '../../core/p2p/discovery_service.dart';
import '../../core/p2p/p2p_client.dart';
import '../../core/storage/blob_storage.dart';
import '../../core/storage/thumbnail_service.dart';
import '../../core/theme/theme.dart';
import '../../core/p2p/transfer_manager.dart';
import '../fr/widgets/p2p_sync_pill.dart';
import '../ulwazi/viewers/image_viewer_screen.dart';

class MShareScreen extends StatefulWidget {
  const MShareScreen({super.key});

  @override
  State<MShareScreen> createState() => _MShareScreenState();
}

class _MShareScreenState extends State<MShareScreen> {
  List<TransferItem> _transfers = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadTransfers();
    DiscoveryService.instance.addListener(_onDiscoveryUpdated);
    TransferManager.instance.addListener(_onTransferManagerUpdated);
    TransferManager.instance.addCompletionListener(_onTransferCompleted);
  }

  @override
  void dispose() {
    DiscoveryService.instance.removeListener(_onDiscoveryUpdated);
    TransferManager.instance.removeListener(_onTransferManagerUpdated);
    TransferManager.instance.removeCompletionListener(_onTransferCompleted);
    super.dispose();
  }

  void _onDiscoveryUpdated() {
    if (mounted) setState(() {});
  }

  void _onTransferManagerUpdated() {
    if (mounted) setState(() {});
  }

  void _onTransferCompleted() {
    _loadTransfers();
  }

  Future<void> _loadTransfers() async {
    final list = await DatabaseHelper.instance.getRecentTransfers();
    if (mounted) {
      setState(() {
        _transfers = list;
        _isLoading = false;
      });
    }
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _sendToPeer(PeerDevice peer) async {
    final pickedFiles = await FilePicker.pickFiles(
      type: FileType.any,
    );

    if (pickedFiles.isEmpty) {
      return;
    }

    final validFiles = pickedFiles.where((f) => f.path != null && File(f.path!).existsSync()).toList();
    if (validFiles.isEmpty) return;

    int successCount = 0;
    int failCount = 0;

    for (final picked in validFiles) {
      final file = File(picked.path!);
      final fileName = picked.name;
      final fileSize = await file.length();
      final hash = await BlobStorage.instance.calculateFileHash(file);
      final transferId = const Uuid().v4();

      final success = await P2PClient.instance.sendMShareFile(
        peer,
        file,
        transferId: transferId,
      );

      if (success) {
        successCount++;
      } else {
        failCount++;
      }

      final transferItem = TransferItem(
        id: transferId,
        fileName: fileName,
        fileSize: fileSize,
        fileHash: hash,
        peerId: peer.id,
        peerName: peer.name,
        direction: TransferDirection.outgoing,
        status: success ? TransferStatus.completed : TransferStatus.failed,
        progress: success ? 1.0 : 0.0,
        localPath: file.path,
      );

      await DatabaseHelper.instance.saveTransfer(transferItem);
    }

    if (mounted) {
      final errDetail = P2PClient.instance.lastMShareError != null
          ? ' (${P2PClient.instance.lastMShareError})'
          : '';
      final msg = validFiles.length == 1
          ? (successCount == 1
              ? 'Sent ${validFiles.first.name} successfully!'
              : 'Failed to send ${validFiles.first.name}$errDetail')
          : 'Sent $successCount of ${validFiles.length} file(s) to ${peer.name}${failCount > 0 ? ' ($failCount failed)$errDetail' : ''}';

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: failCount == 0 ? AppColors.success : AppColors.amber,
        ),
      );
      _loadTransfers();
    }
  }

  Future<void> _addToUlwazi(TransferItem item) async {
    if (item.fileHash.isEmpty) return;
    final blobFile = await BlobStorage.instance.getBlobFile(item.fileHash);
    if (blobFile == null) return;

    final rawName = item.fileName;
    final mimeType = lookupMimeType(rawName) ?? 'application/octet-stream';
    final ext = rawName.contains('.') ? rawName.split('.').last.toLowerCase() : '';

    // 1. Auto-detect course code from filename using registered courses
    final courses = await DatabaseHelper.instance.getAllCourses();
    String detectedCourse = 'GENERAL';
    final normalizedName = rawName.replaceAll(RegExp(r'[\s_\-]'), '').toUpperCase();
    for (final c in courses) {
      final codeNorm = c.code.replaceAll(' ', '').toUpperCase();
      if (codeNorm.isNotEmpty && normalizedName.contains(codeNorm)) {
        detectedCourse = c.code;
        break;
      }
    }

    // 2. Auto-detect category matching Ulwazi tabs (Books, Slides, Papers, Media)
    String detectedCategory = 'Books';
    final lowerName = rawName.toLowerCase();
    if (ext == 'ppt' || ext == 'pptx' || lowerName.contains('slide') || lowerName.contains('lec')) {
      detectedCategory = 'Slides';
    } else if (lowerName.contains('exam') || lowerName.contains('test') || lowerName.contains('past') || lowerName.contains('paper')) {
      detectedCategory = 'Papers';
    } else if (['jpg', 'jpeg', 'png', 'webp', 'mp4', 'mp3', 'gif'].contains(ext) ||
        mimeType.startsWith('image/') ||
        mimeType.startsWith('video/')) {
      detectedCategory = 'Media';
    }

    // 3. Clean readable title
    String cleanTitle = rawName;
    if (cleanTitle.contains('.')) {
      cleanTitle = cleanTitle.substring(0, cleanTitle.lastIndexOf('.'));
    }
    cleanTitle = cleanTitle.replaceAll('_', ' ').replaceAll('-', ' ').trim();
    if (cleanTitle.isEmpty) cleanTitle = rawName;

    // 4. Avoid duplicates if same fileHash already exists in Ulwazi
    final existingDocs = await DatabaseHelper.instance.getAllDocuments();
    final existing = existingDocs.where((d) => d.fileHash == item.fileHash).firstOrNull;

    final doc = existing != null
        ? existing.copyWith(
            title: cleanTitle,
            courseCode: existing.courseCode.isNotEmpty && existing.courseCode != 'GENERAL'
                ? existing.courseCode
                : detectedCourse,
            category: (existing.category.isEmpty || existing.category == 'other')
                ? detectedCategory
                : existing.category,
            isDownloaded: true,
            updatedAt: DateTime.now(),
          )
        : DocumentModel(
            id: const Uuid().v4(),
            title: cleanTitle,
            fileName: rawName,
            fileSize: item.fileSize,
            mimeType: mimeType,
            fileHash: item.fileHash,
            courseCode: detectedCourse,
            topic: '',
            category: detectedCategory,
            isDownloaded: true,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );

    final deviceId = DeviceIdentity.instance.deviceId;
    await DatabaseHelper.instance.upsertDocument(doc, deviceId);
    ThumbnailService.instance.getThumbnail(doc);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Added "${doc.title}" (${doc.courseCode} • ${doc.category}) to Ulwazi!'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  void _confirmDeleteFile(TransferItem item) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Row(
          children: [
            Icon(Icons.delete_outline_rounded, color: AppColors.rose, size: 20),
            SizedBox(width: 8),
            Text('Delete File from Device', style: TextStyle(fontSize: 16)),
          ],
        ),
        content: Text(
          'Are you sure you want to delete "${item.fileName}" from this device to free up storage space?',
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await _executeDeleteFile(item);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.rose,
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  Future<void> _executeDeleteFile(TransferItem item) async {
    try {
      // 1. Delete blob file if it exists
      if (item.fileHash.isNotEmpty) {
        await BlobStorage.instance.deleteBlob(item.fileHash);
      }

      // 2. Delete preview/cached copy in temporary directory if exists
      try {
        final cacheDir = await getTemporaryDirectory();
        final previewFile = File('${cacheDir.path}/mshare_preview/${item.fileName}');
        if (await previewFile.exists()) {
          await previewFile.delete();
        }
      } catch (_) {}

      // 3. Delete local path if specified and exists
      if (item.localPath != null && item.localPath!.isNotEmpty) {
        try {
          final localFile = File(item.localPath!);
          if (await localFile.exists()) {
            await localFile.delete();
          }
        } catch (_) {}
      }

      // 4. Remove transfer entry from SQLite database
      await DatabaseHelper.instance.deleteTransfer(item.id);

      // 5. Reload transfers
      await _loadTransfers();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Deleted "${item.fileName}" from device storage.'),
            backgroundColor: AppColors.surfaceElevated,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to delete file: $e'), backgroundColor: AppColors.rose),
        );
      }
    }
  }

  void _openReceivedFile(TransferItem item) async {
    if (item.fileHash.isEmpty) return;
    final blobFile = await BlobStorage.instance.getBlobFile(item.fileHash);
    if (blobFile == null || !await blobFile.exists()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('File not found in local storage'), backgroundColor: AppColors.error),
      );
      return;
    }

    final ext = item.fileName.split('.').last.toLowerCase();
    if (['jpg', 'jpeg', 'png', 'webp', 'gif'].contains(ext)) {
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ImageViewerScreen(file: blobFile, title: item.fileName),
        ),
      );
      return;
    }

    try {
      final cacheDir = await getTemporaryDirectory();
      final targetDir = Directory('${cacheDir.path}/mshare_preview');
      if (!await targetDir.exists()) {
        await targetDir.create(recursive: true);
      }

      final exportFile = File('${targetDir.path}/${item.fileName}');
      if (!await exportFile.exists() || (await exportFile.length()) != (await blobFile.length())) {
        await blobFile.copy(exportFile.path);
      }

      final result = await OpenFilex.open(exportFile.path);
      if (result.type != ResultType.done && mounted) {
        String msg = 'Could not open file: ${result.message}';
        if (result.type == ResultType.noAppToOpen) {
          msg = 'No compatible application found to open this file.';
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: AppColors.surfaceElevated),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to open file: $e'), backgroundColor: AppColors.rose),
        );
      }
    }
  }

  Future<void> _downloadFileToDevice(TransferItem item) async {
    File? sourceFile;
    if (item.fileHash.isNotEmpty) {
      sourceFile = await BlobStorage.instance.getBlobFile(item.fileHash);
    }
    if (sourceFile == null || !await sourceFile.exists()) {
      if (item.localPath != null && item.localPath!.isNotEmpty) {
        final fallback = File(item.localPath!);
        if (await fallback.exists()) {
          sourceFile = fallback;
        }
      }
    }

    if (sourceFile == null || !await sourceFile.exists()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Source file not found in local vault'), backgroundColor: AppColors.error),
      );
      return;
    }

    try {
      Directory? downloadsDir;
      if (Platform.isLinux || Platform.isMacOS || Platform.isWindows) {
        final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
        if (home != null) {
          downloadsDir = Directory(p.join(home, 'Downloads'));
        }
      } else if (Platform.isAndroid) {
        final publicDownload = Directory('/storage/emulated/0/Download');
        if (await publicDownload.exists()) {
          downloadsDir = publicDownload;
        } else {
          downloadsDir = await getDownloadsDirectory() ?? await getExternalStorageDirectory();
        }
      }

      downloadsDir ??= await getApplicationDocumentsDirectory();
      if (!await downloadsDir.exists()) {
        await downloadsDir.create(recursive: true);
      }

      String targetPath = p.join(downloadsDir.path, item.fileName);
      File destFile = File(targetPath);
      int counter = 1;
      final nameWithoutExt = p.basenameWithoutExtension(item.fileName);
      final ext = p.extension(item.fileName);

      while (await destFile.exists()) {
        final existingSize = await destFile.length();
        if (existingSize == item.fileSize) {
          final existingHash = await BlobStorage.instance.calculateFileHash(destFile);
          if (existingHash == item.fileHash) {
            break;
          }
        }
        destFile = File(p.join(downloadsDir.path, '$nameWithoutExt ($counter)$ext'));
        counter++;
      }

      if (!await destFile.exists() || (await destFile.length()) != item.fileSize) {
        await sourceFile.copy(destFile.path);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Saved "${p.basename(destFile.path)}" to Downloads!'),
            backgroundColor: AppColors.success,
            duration: const Duration(seconds: 4),
            action: SnackBarAction(
              label: 'Open',
              textColor: Colors.white,
              onPressed: () => OpenFilex.open(destFile.path),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Download failed: $e'), backgroundColor: AppColors.error),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final onlinePeers = DiscoveryService.instance.onlinePeers;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Navigation Strip with Home Button
          _buildTopHeader(context),
          Divider(height: 1, color: AppColors.border),

          // Peer Radar Section
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              border: Border(bottom: BorderSide(color: AppColors.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.radar, size: 20, color: AppColors.secondary),
                    const SizedBox(width: 8),
                    Text(
                      'Nearby Device Radar',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const Spacer(),
                    // Turbo Scan Action Button
                    InkWell(
                      onTap: () {
                        DiscoveryService.instance.triggerTurboScan();
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: DiscoveryService.instance.isTurboScanning
                              ? AppColors.mint.withValues(alpha: 0.25)
                              : AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: DiscoveryService.instance.isTurboScanning
                                ? AppColors.mint
                                : AppColors.border,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.bolt,
                              size: 14,
                              color: DiscoveryService.instance.isTurboScanning
                                  ? AppColors.mint
                                  : AppColors.secondary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              DiscoveryService.instance.isTurboScanning ? 'Scanning...' : 'Turbo Scan',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: DiscoveryService.instance.isTurboScanning
                                    ? AppColors.mint
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: onlinePeers.isNotEmpty
                            ? AppColors.success.withValues(alpha: 0.15)
                            : AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: onlinePeers.isNotEmpty ? AppColors.success : AppColors.border,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: onlinePeers.isNotEmpty ? AppColors.success : AppColors.textMuted,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${onlinePeers.length} Online',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: onlinePeers.isNotEmpty ? AppColors.success : AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                if (onlinePeers.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        Icon(Icons.wifi_tethering_off, size: 36, color: AppColors.textMuted),
                        SizedBox(height: 8),
                        Text(
                          'Searching for other Zwanane devices...',
                          style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Ensure your devices are on the same Wi-Fi or hotspot',
                          style: TextStyle(color: AppColors.textMuted, fontSize: 11),
                        ),
                      ],
                    ),
                  )
                else
                  SizedBox(
                    height: 94,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: onlinePeers.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (context, idx) {
                        final peer = onlinePeers[idx];
                        return InkWell(
                          onTap: () => _sendToPeer(peer),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            width: 130,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  peer.platform == 'android' ? Icons.phone_android : Icons.laptop,
                                  color: AppColors.primaryLight,
                                  size: 26,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  peer.name,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                const Text(
                                  'Tap to send file',
                                  style: TextStyle(fontSize: 9, color: AppColors.secondary),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),

                // Active Transfer Stream Cards (Incoming & Outgoing)
                AnimatedBuilder(
                  animation: TransferManager.instance,
                  builder: (context, _) {
                    final activeList = TransferManager.instance.activeTransfers;
                    if (activeList.isEmpty) return const SizedBox.shrink();

                    return Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: activeList.map((transfer) {
                          final isIncoming = transfer.direction == ActiveTransferDirection.incoming;
                          final isCompleted = transfer.status == ActiveTransferStatus.completed;
                          final isFailed = transfer.status == ActiveTransferStatus.failed;
                          final isFinalizing = transfer.status == ActiveTransferStatus.finalizing;

                          final Color accentColor = isIncoming ? AppColors.mint : AppColors.secondary;

                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isCompleted
                                    ? AppColors.success.withValues(alpha: 0.7)
                                    : isFailed
                                        ? AppColors.rose.withValues(alpha: 0.7)
                                        : accentColor.withValues(alpha: 0.5),
                                width: 1.2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: accentColor.withValues(alpha: 0.08),
                                  blurRadius: 12,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Top row: Direction Badge, Speed & Status
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: accentColor.withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            isIncoming ? Icons.download_rounded : Icons.upload_rounded,
                                            size: 13,
                                            color: accentColor,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            isIncoming ? 'RECEIVING FILE' : 'SENDING FILE',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: 0.8,
                                              color: accentColor,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    if (!isCompleted && !isFailed)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.white.withValues(alpha: 0.06),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          transfer.formattedSpeed,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ),
                                    const Spacer(),
                                    // Status text / badge
                                    Text(
                                      isCompleted
                                          ? 'Completed ✓'
                                          : isFailed
                                              ? 'Failed'
                                              : isFinalizing
                                                  ? 'Verifying...'
                                                  : '${(transfer.progress * 100).toStringAsFixed(1)}%',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: isCompleted
                                            ? AppColors.success
                                            : isFailed
                                                ? AppColors.rose
                                                : AppColors.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),

                                // File Name & Progress Bytes
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        transfer.fileName,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textPrimary,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      transfer.formattedTransferred,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  isIncoming ? 'From: ${transfer.peerName}' : 'To: ${transfer.peerName}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                                const SizedBox(height: 8),

                                // Real-time Progress Bar
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    value: isFinalizing ? null : (transfer.progress > 0 ? transfer.progress : null),
                                    backgroundColor: Colors.white.withValues(alpha: 0.08),
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      isCompleted
                                          ? AppColors.success
                                          : isFailed
                                              ? AppColors.rose
                                              : accentColor,
                                    ),
                                    minHeight: 6,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),

          // Transfer History Title
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Row(
              children: [
                Text(
                  'Transfer History',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                const Spacer(),
                IconButton(
                  icon: Icon(Icons.refresh, size: 18, color: AppColors.textMuted),
                  onPressed: _loadTransfers,
                ),
              ],
            ),
          ),

          // Transfers List
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
                : _transfers.isEmpty
                    ? Center(
                        child: Text(
                          'No file transfers recorded yet',
                          style: TextStyle(color: AppColors.textMuted, fontSize: 14),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                        itemCount: _transfers.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, idx) {
                          final item = _transfers[idx];
                          final isIncoming = item.direction == TransferDirection.incoming;

                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: (isIncoming ? AppColors.secondary : AppColors.primary)
                                        .withValues(alpha: 0.15),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    isIncoming ? Icons.arrow_downward : Icons.arrow_upward,
                                    color: isIncoming ? AppColors.secondary : AppColors.primaryLight,
                                    size: 18,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.fileName,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textPrimary,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 3),
                                      Row(
                                        children: [
                                          Text(
                                            isIncoming ? 'From ${item.peerName}' : 'To ${item.peerName}',
                                            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            _formatFileSize(item.fileSize),
                                            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            DateFormat('MMM d, HH:mm').format(item.timestamp),
                                            style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                if (isIncoming && item.status == TransferStatus.completed) ...[
                                  IconButton(
                                    icon: const Icon(Icons.download_rounded, size: 18, color: AppColors.mint),
                                    tooltip: 'Download to Device',
                                    onPressed: () => _downloadFileToDevice(item),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.visibility_outlined, size: 18, color: AppColors.secondary),
                                    tooltip: 'View File',
                                    onPressed: () => _openReceivedFile(item),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.bookmark_add_outlined, size: 18, color: AppColors.primaryLight),
                                    tooltip: 'Add to Ulwazi Library',
                                    onPressed: () => _addToUlwazi(item),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline_rounded, size: 18, color: AppColors.rose),
                                    tooltip: 'Delete File from Device',
                                    onPressed: () => _confirmDeleteFile(item),
                                  ),
                                ] else ...[
                                  IconButton(
                                    icon: Icon(Icons.delete_outline_rounded, size: 18, color: AppColors.textMuted),
                                    tooltip: 'Delete Record',
                                    onPressed: () => _confirmDeleteFile(item),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopHeader(BuildContext context) {
    return Container(
      color: AppColors.surface,
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 6,
        left: 12,
        right: 12,
        bottom: 8,
      ),
      child: Row(
        children: [
          // Home Button to Dashboard
          IconButton(
            icon: Icon(Icons.home_rounded, size: 20, color: AppColors.textPrimary),
            tooltip: 'Home Dashboard',
            onPressed: () => AppNavigation.toHome(context),
          ),
          if (Navigator.canPop(context)) ...[
            IconButton(
              icon: Icon(Icons.arrow_back_rounded, size: 20, color: AppColors.textPrimary),
              tooltip: 'Back',
              onPressed: () => Navigator.pop(context),
            ),
            const SizedBox(width: 2),
          ],

          // Title
          Text(
            'MShare Radar',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
              letterSpacing: -0.3,
            ),
          ),
          const Spacer(),

          // Turbo Scan Action Button
          InkWell(
            onTap: () {
              DiscoveryService.instance.triggerTurboScan();
            },
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: DiscoveryService.instance.isTurboScanning
                    ? AppColors.mint.withValues(alpha: 0.25)
                    : AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: DiscoveryService.instance.isTurboScanning
                      ? AppColors.mint
                      : AppColors.border,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.bolt,
                    size: 14,
                    color: DiscoveryService.instance.isTurboScanning
                        ? AppColors.mint
                        : AppColors.secondary,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    DiscoveryService.instance.isTurboScanning ? 'Scanning...' : 'Turbo Scan',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: DiscoveryService.instance.isTurboScanning
                          ? AppColors.mint
                          : AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),

          // Mesh Peer & Sync Status Pill
          const P2PSyncPill(),
        ],
      ),
    );
  }
}
