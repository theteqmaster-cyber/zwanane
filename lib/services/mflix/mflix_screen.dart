import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../core/database/database_helper.dart';
import '../../core/models/mflix_media_model.dart';
import '../../core/models/peer_device.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/p2p/discovery_service.dart';
import '../../core/p2p/p2p_client.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/theme.dart';

class MFlixScreen extends StatefulWidget {
  const MFlixScreen({super.key});

  @override
  State<MFlixScreen> createState() => _MFlixScreenState();
}

class _MFlixScreenState extends State<MFlixScreen> {
  List<MFlixMedia> _mediaList = [];
  bool _isLoading = true;
  int _totalStorageBytes = 0;
  bool _isSending = false;
  double _sendProgress = 0.0;
  String _sendFileName = '';

  @override
  void initState() {
    super.initState();
    _loadMedia();
    DiscoveryService.instance.addListener(_onPeersChanged);
  }

  @override
  void dispose() {
    DiscoveryService.instance.removeListener(_onPeersChanged);
    super.dispose();
  }

  void _onPeersChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadMedia() async {
    // 1. Sync from physical mflix folder
    final mflixDir = await AppStorage.instance.mflixDir;
    if (await mflixDir.exists()) {
      final entities = mflixDir.listSync();
      for (final entity in entities) {
        if (entity is File) {
          final ext = p.extension(entity.path).toLowerCase().replaceAll('.', '');
          if (['mkv', 'mp4', 'avi', 'webm', 'mov', 'm4v'].contains(ext)) {
            final existing = await DatabaseHelper.instance.getAllMFlixMedia();
            if (!existing.any((m) => m.filePath == entity.path)) {
              final rawName = p.basename(entity.path);
              final size = await entity.length();
              final item = MFlixMedia(
                id: const Uuid().v4(),
                title: MFlixMedia.cleanTitle(rawName),
                fileName: rawName,
                filePath: entity.path,
                fileSize: size,
                isWatched: false,
                addedAt: DateTime.now(),
              );
              await DatabaseHelper.instance.upsertMFlixMedia(item);
            }
          }
        }
      }
    }

    // 2. Load from DB
    final list = await DatabaseHelper.instance.getAllMFlixMedia();
    final total = await DatabaseHelper.instance.getMFlixTotalStorageBytes();
    if (mounted) {
      setState(() {
        _mediaList = list;
        _totalStorageBytes = total;
        _isLoading = false;
      });
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    } else if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    } else {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }
  }

  Future<void> _playMedia(MFlixMedia media) async {
    final file = File(media.filePath);
    if (!await file.exists()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Video file not found on disk.')),
        );
      }
      return;
    }

    // Mark as watched
    await DatabaseHelper.instance.toggleMFlixWatched(media.id, true);
    _loadMedia();

    // Hand off to system app (Lark Player, VLC, MX Player, MPV)
    final res = await OpenFilex.open(media.filePath);
    if (res.type != ResultType.done && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open video player: ${res.message}')),
      );
    }
  }

  Future<void> _deleteMedia(MFlixMedia media) async {
    final file = File(media.filePath);
    if (await file.exists()) {
      try {
        await file.delete();
      } catch (e) {
        debugPrint('Could not delete physical video file: $e');
      }
    }
    await DatabaseHelper.instance.deleteMFlixMedia(media.id);
    _loadMedia();
  }

  Future<void> _deleteWatchedMedia() async {
    final watched = _mediaList.where((m) => m.isWatched).toList();
    if (watched.isEmpty) return;

    for (final media in watched) {
      final file = File(media.filePath);
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
      await DatabaseHelper.instance.deleteMFlixMedia(media.id);
    }
    _loadMedia();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Purged ${watched.length} watched videos to free storage.')),
      );
    }
  }

  Future<void> _pickAndSendVideoToPeer() async {
    final peers = DiscoveryService.instance.onlinePeers;
    if (peers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No peer devices online. Ensure devices share local Wi-Fi / hotspot.')),
      );
      return;
    }

    // Pick target peer
    final PeerDevice? targetPeer = await showDialog<PeerDevice>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Select Recipient Device', style: TextStyle(fontSize: 16)),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: peers.length,
            itemBuilder: (ctx, idx) {
              final peer = peers[idx];
              return ListTile(
                leading: const Icon(Icons.devices_rounded, color: AppColors.cyan),
                title: Text(peer.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('${peer.platform} • ${peer.ip}', style: const TextStyle(fontSize: 11)),
                onTap: () => Navigator.pop(ctx, peer),
              );
            },
          ),
        ),
      ),
    );

    if (targetPeer == null) return;

    // Pick video file
    final pickedFiles = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['mkv', 'mp4', 'avi', 'webm', 'mov', 'm4v'],
    );

    if (pickedFiles.isEmpty || pickedFiles.first.path == null) return;

    final file = File(pickedFiles.first.path!);
    final rawName = p.basename(file.path);

    setState(() {
      _isSending = true;
      _sendProgress = 0.0;
      _sendFileName = rawName;
    });

    try {
      final success = await P2PClient.instance.sendMShareFile(
        targetPeer,
        file,
        onProgress: (prog, sentBytes, speed) {
          if (mounted) setState(() => _sendProgress = prog);
        },
      );

      if (mounted) {
        setState(() => _isSending = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              success
                  ? 'Successfully sent $rawName to ${targetPeer.name}!'
                  : 'Failed to send video to ${targetPeer.name}.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSending = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Transfer error: $e')),
        );
      }
    }
  }

  Future<void> _importLocalVideo() async {
    final pickedFiles = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['mkv', 'mp4', 'avi', 'webm', 'mov', 'm4v'],
    );
    if (pickedFiles.isEmpty || pickedFiles.first.path == null) return;

    final file = File(pickedFiles.first.path!);
    final rawName = p.basename(file.path);
    final size = await file.length();
    final item = MFlixMedia(
      id: const Uuid().v4(),
      title: MFlixMedia.cleanTitle(rawName),
      fileName: rawName,
      filePath: file.path,
      fileSize: size,
      isWatched: false,
      addedAt: DateTime.now(),
    );
    await DatabaseHelper.instance.upsertMFlixMedia(item);
    _loadMedia();
  }

  @override
  Widget build(BuildContext context) {
    final onlinePeers = DiscoveryService.instance.onlinePeers;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          'MFlix Lounge',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
        ),
        leadingWidth: Navigator.canPop(context) ? 84 : 48,
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: Icon(Icons.home_rounded, size: 20, color: AppColors.textPrimary),
              tooltip: 'Home Dashboard',
              onPressed: () => AppNavigation.toHome(context),
            ),
            if (Navigator.canPop(context))
              IconButton(
                icon: Icon(Icons.arrow_back_rounded, size: 20, color: AppColors.textPrimary),
                tooltip: 'Back',
                onPressed: () => Navigator.pop(context),
              ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.file_upload_outlined, size: 22, color: AppColors.textPrimary),
            tooltip: 'Import Local Video',
            onPressed: _importLocalVideo,
          ),
          IconButton(
            icon: const Icon(Icons.send_rounded, size: 20, color: AppColors.rose),
            tooltip: 'Send Anime to Device',
            onPressed: _pickAndSendVideoToPeer,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadMedia,
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                children: [
                  // Sending Progress Card
                  if (_isSending) ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.rose.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.rose.withValues(alpha: 0.3)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.upload_file_rounded, size: 18, color: AppColors.rose),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Streaming: $_sendFileName',
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.rose),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Text(
                                '${(_sendProgress * 100).toStringAsFixed(0)}%',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.rose),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          LinearProgressIndicator(
                            value: _sendProgress,
                            backgroundColor: Colors.white,
                            valueColor: const AlwaysStoppedAnimation<Color>(AppColors.rose),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],

                  // Storage & Cleanup Card
                  _buildStorageCard(onlinePeers.length),
                  const SizedBox(height: 16),

                  // Media Shelf Header
                  Row(
                    children: [
                      const Icon(Icons.movie_rounded, size: 18, color: AppColors.rose),
                      const SizedBox(width: 8),
                      Text(
                        'Watch Shelf',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                      ),
                      const Spacer(),
                      Text(
                        '${_mediaList.length} items',
                        style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  if (_mediaList.isEmpty)
                    _buildEmptyState()
                  else
                    ..._mediaList.map((media) => _buildMediaCard(media)),
                  const SizedBox(height: 40),
                ],
              ),
            ),
    );
  }

  Widget _buildStorageCard(int peerCount) {
    final watchedCount = _mediaList.where((m) => m.isWatched).length;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.rose.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.disc_full_rounded, size: 22, color: AppColors.rose),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_formatBytes(_totalStorageBytes)} in MFlix',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Autonomous local media • $peerCount peers online',
                      style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              if (watchedCount > 0)
                TextButton.icon(
                  onPressed: _deleteWatchedMedia,
                  icon: const Icon(Icons.cleaning_services_rounded, size: 14, color: AppColors.rose),
                  label: Text('Clear $watchedCount Watched', style: const TextStyle(fontSize: 11, color: AppColors.rose)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMediaCard(MFlixMedia media) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          // Play Button Icon Pill
          InkWell(
            onTap: () => _playMedia(media),
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.rose.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.play_arrow_rounded, size: 26, color: AppColors.rose),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  media.title,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text(
                      media.formattedSize,
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                    ),
                    Text(' • ', style: TextStyle(color: AppColors.textMuted)),
                    Text(
                      DateFormat.MMMd().format(media.addedAt),
                      style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                    ),
                    if (media.isWatched) ...[
                      Text(' • ', style: TextStyle(color: AppColors.textMuted)),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: AppColors.emerald.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          'Watched',
                          style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: AppColors.emerald),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.delete_outline_rounded, size: 18, color: AppColors.textMuted),
            tooltip: 'Delete Video',
            onPressed: () => _deleteMedia(media),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 40),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.video_library_outlined, size: 36, color: AppColors.textMuted),
          SizedBox(height: 10),
          Text(
            'Your MFlix shelf is empty.',
            style: TextStyle(fontSize: 13, color: AppColors.textMuted),
          ),
          SizedBox(height: 4),
          Text(
            'Send an episode from your PC or import a video file to watch.',
            style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}
