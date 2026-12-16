import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/database/database_helper.dart';
import '../../core/models/focus_model.dart';
import '../../core/p2p/discovery_service.dart';
import '../../core/p2p/p2p_client.dart';
import '../../core/storage/blob_storage.dart';
import '../../core/theme/theme.dart';
import '../ulwazi/viewers/image_viewer_screen.dart';

class FocusRoomScreen extends StatefulWidget {
  final FocusTask task;
  final VoidCallback onTaskUpdated;

  const FocusRoomScreen({
    super.key,
    required this.task,
    required this.onTaskUpdated,
  });

  @override
  State<FocusRoomScreen> createState() => _FocusRoomScreenState();
}

class _FocusRoomScreenState extends State<FocusRoomScreen> {
  late int _satisfaction;
  late String _status;
  late List<String> _imageHashes;
  final Map<String, File?> _resolvedFiles = {};
  final Set<String> _syncingHashes = {};
  bool _isAddingPictures = false;
  DateTime _lastSaved = DateTime.now();

  @override
  void initState() {
    super.initState();
    _satisfaction = widget.task.satisfactionPercent;
    _status = widget.task.status;
    _imageHashes = List<String>.from(widget.task.gnreImageHashes);
    _resolveAllImages();
  }

  Future<void> _resolveAllImages() async {
    for (final hash in _imageHashes) {
      final file = await BlobStorage.instance.getBlobFile(hash);
      if (file != null && await file.exists()) {
        if (mounted) {
          setState(() {
            _resolvedFiles[hash] = file;
          });
        }
      } else {
        _pullMissingImageFromMesh(hash);
      }
    }
  }

  Future<void> _pullMissingImageFromMesh(String hash) async {
    if (_syncingHashes.contains(hash)) return;
    final peers = DiscoveryService.instance.onlinePeers;
    if (peers.isEmpty) return;

    if (mounted) {
      setState(() => _syncingHashes.add(hash));
    }
    try {
      for (final peer in peers) {
        final ok = await P2PClient.instance.downloadBlob(peer, hash);
        if (ok) {
          final file = await BlobStorage.instance.getBlobFile(hash);
          if (file != null && await file.exists() && mounted) {
            setState(() {
              _resolvedFiles[hash] = file;
            });
            break;
          }
        }
      }
    } finally {
      if (mounted) {
        setState(() => _syncingHashes.remove(hash));
      }
    }
  }

  Future<void> _persistCanvasChanges() async {
    widget.task.docContent = FocusTask.encodeGnreImageHashes(_imageHashes);
    widget.task.satisfactionPercent = _satisfaction;
    widget.task.updatedAt = DateTime.now();
    await DatabaseHelper.instance.updateFocusTask(widget.task);
    widget.onTaskUpdated();
    if (mounted) {
      setState(() {
        _lastSaved = DateTime.now();
      });
    }
  }

  Future<void> _pickAndAddPictures() async {
    final remainingSlots = FocusTask.maxGnreImages - _imageHashes.length;
    if (remainingSlots <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Canvas is maxed out at 4 pictures per task.'),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    try {
      final pickedFiles = await FilePicker.pickFiles(
        type: FileType.image,
      );
      if (pickedFiles.isEmpty) return;

      setState(() => _isAddingPictures = true);

      int addedCount = 0;
      for (final picked in pickedFiles) {
        if (_imageHashes.length >= FocusTask.maxGnreImages) break;
        final path = picked.path;
        if (path == null) continue;
        final sourceFile = File(path);
        if (!await sourceFile.exists()) continue;

        final stored = await BlobStorage.instance.storeCompressedImage(sourceFile);
        if (!_imageHashes.contains(stored.hash)) {
          _imageHashes.add(stored.hash);
          _resolvedFiles[stored.hash] = File(stored.path);
          addedCount++;
        }
      }

      if (addedCount > 0) {
        await _persistCanvasChanges();
      }

      if (mounted) {
        setState(() => _isAddingPictures = false);
        if (addedCount > 0) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '✓ Added $addedCount picture(s) to Canvas (${_imageHashes.length}/${FocusTask.maxGnreImages})',
              ),
              backgroundColor: const Color(0xFF064E3B),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isAddingPictures = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not add picture: $e'),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _deletePictureAt(int index) async {
    if (index < 0 || index >= _imageHashes.length) return;
    setState(() {
      _imageHashes.removeAt(index);
    });
    await _persistCanvasChanges();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Picture removed from Canvas (${_imageHashes.length}/${FocusTask.maxGnreImages})',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _openPictureInternally(int index, File file) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ImageViewerScreen(
          file: file,
          title: '${widget.task.title} • Picture ${index + 1} of ${_imageHashes.length}',
        ),
      ),
    );
  }

  Future<void> _toggleComplete() async {
    final newStatus = _status == 'completed' ? 'in_progress' : 'completed';
    widget.task.status = newStatus;
    widget.task.satisfactionPercent = _satisfaction;
    await DatabaseHelper.instance.updateFocusTask(widget.task);
    widget.onTaskUpdated();

    if (mounted) {
      setState(() => _status = newStatus);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            newStatus == 'completed'
                ? 'Task marked as completed with $_satisfaction% satisfaction rating!'
                : 'Task reopened for active work.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Color _getCanvasBadgeColor(int count) {
    if (count >= FocusTask.maxGnreImages) {
      return AppColors.error; // Red when maxed out (4/4)
    }
    if (count > 0) {
      return const Color(0xFFF59E0B); // Yellow/Amber when holding pictures (1-3)
    }
    return AppColors.okumPurple; // Default purple when empty (0)
  }

  String _getCanvasBadgeLabel(int count) {
    if (count >= FocusTask.maxGnreImages) {
      return 'MAXED OUT • 4/4 PICS';
    }
    if (count > 0) {
      return 'HOLDING $count/4 PICS';
    }
    return 'EMPTY • 0/4 PICS';
  }

  Color _getSatisfactionColor(int val) {
    if (val >= 90) return VaultTheme.emeraldDark;
    if (val >= 75) return VaultTheme.emerald;
    if (val >= 50) return VaultTheme.gold;
    return VaultTheme.danger;
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final count = _imageHashes.length;
    final badgeColor = _getCanvasBadgeColor(count);
    final isMaxed = count >= FocusTask.maxGnreImages;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: AppColors.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.task.title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: badgeColor.withValues(alpha: 0.45)),
                  ),
                  child: Text(
                    _getCanvasBadgeLabel(count),
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: badgeColor,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'Saved ${DateFormat('HH:mm').format(_lastSaved)}',
                  style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                ),
              ],
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ElevatedButton.icon(
              onPressed: _isAddingPictures || isMaxed ? null : _pickAndAddPictures,
              icon: _isAddingPictures
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Icon(
                      isMaxed ? Icons.lock_rounded : Icons.add_photo_alternate_rounded,
                      size: 16,
                    ),
              label: Text(
                isMaxed ? 'Max 4 Pics' : 'Add Picture ($count/4)',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: isMaxed ? AppColors.error : badgeColor,
                foregroundColor: Colors.white,
                disabledBackgroundColor: AppColors.error.withValues(alpha: 0.22),
                disabledForegroundColor: AppColors.error,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
          IconButton(
            icon: Icon(
              _status == 'completed'
                  ? Icons.check_circle_rounded
                  : Icons.check_circle_outline_rounded,
              color: _status == 'completed'
                  ? VaultTheme.emerald
                  : AppColors.textSecondary,
            ),
            tooltip: _status == 'completed' ? 'Reopen Task' : 'Complete Task',
            onPressed: _toggleComplete,
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            // Compact Task Completion & Satisfaction Bar
            _buildCompactControlHeader(),
            const SizedBox(height: 14),
            // Main Visual Picture Canvas
            Expanded(
              child: _buildVisualCanvas(count, badgeColor, isMaxed),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompactControlHeader() {
    final satColor = _getSatisfactionColor(_satisfaction);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 8,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.bolt_rounded, size: 18, color: AppColors.okumPurple),
              const SizedBox(width: 6),
              Text(
                'TASK SATISFACTION',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textSecondary,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: satColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '$_satisfaction%',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    color: satColor,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(
            width: 220,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              ),
              child: Slider(
                value: _satisfaction.toDouble(),
                min: 0,
                max: 100,
                divisions: 20,
                activeColor: satColor,
                onChanged: (val) {
                  setState(() => _satisfaction = val.round());
                },
                onChangeEnd: (_) => _persistCanvasChanges(),
              ),
            ),
          ),
          OutlinedButton.icon(
            onPressed: _toggleComplete,
            icon: Icon(
              _status == 'completed'
                  ? Icons.restart_alt_rounded
                  : Icons.check_circle_rounded,
              size: 15,
              color: _status == 'completed'
                  ? AppColors.textSecondary
                  : VaultTheme.emeraldDark,
            ),
            label: Text(
              _status == 'completed' ? 'Reopen Task' : 'Mark Completed',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: _status == 'completed'
                    ? AppColors.textSecondary
                    : VaultTheme.emeraldDark,
              ),
            ),
            style: OutlinedButton.styleFrom(
              side: BorderSide(
                color: _status == 'completed'
                    ? AppColors.border
                    : VaultTheme.emerald.withValues(alpha: 0.5),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVisualCanvas(int count, Color badgeColor, bool isMaxed) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: count > 0 ? badgeColor.withValues(alpha: 0.45) : AppColors.border,
          width: count > 0 ? 1.4 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          // Canvas Header Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.border)),
            ),
            child: Row(
              children: [
                Icon(Icons.collections_rounded, size: 18, color: badgeColor),
                const SizedBox(width: 8),
                Text(
                  'Canvas',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$count / ${FocusTask.maxGnreImages} Pictures',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: badgeColor,
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  'Smart HD Compression • Internal Viewer',
                  style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                ),
              ],
            ),
          ),

          // Picture Grid or Empty State
          Expanded(
            child: count == 0
                ? _buildEmptyCanvasPrompt()
                : Padding(
                    padding: const EdgeInsets.all(14.0),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final isWide = constraints.maxWidth >= 620;
                        return GridView.builder(
                          itemCount: isMaxed ? count : count + 1,
                          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: isWide ? 2 : (count == 1 ? 1 : 2),
                            crossAxisSpacing: 14,
                            mainAxisSpacing: 14,
                            childAspectRatio: isWide ? 1.45 : 1.05,
                          ),
                          itemBuilder: (context, index) {
                            if (index == count && !isMaxed) {
                              return _buildAddSlotCard(count);
                            }
                            return _buildPictureCard(index, _imageHashes[index]);
                          },
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyCanvasPrompt() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: AppColors.okumPurple.withValues(alpha: 0.1),
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.okumPurple.withValues(alpha: 0.25),
                ),
              ),
              child: const Icon(
                Icons.add_photo_alternate_outlined,
                size: 32,
                color: AppColors.okumPurple,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Visual Task Canvas is Empty',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Store up to 4 reference pictures, diagrams, receipts, or whiteboard snaps for this task.\nImages are smart-compressed with crisp clarity and open right inside Zwanane.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),
            ElevatedButton.icon(
              onPressed: _isAddingPictures ? null : _pickAndAddPictures,
              icon: const Icon(Icons.add_photo_alternate_rounded, size: 18),
              label: const Text('Add Pictures to Canvas'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.okumPurple,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAddSlotCard(int currentCount) {
    final remaining = FocusTask.maxGnreImages - currentCount;
    return InkWell(
      onTap: _isAddingPictures ? null : _pickAndAddPictures,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: const Color(0xFFF59E0B).withValues(alpha: 0.45),
            width: 1.2,
          ),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.add_circle_outline_rounded,
                size: 30,
                color: Color(0xFFF59E0B),
              ),
              const SizedBox(height: 8),
              Text(
                'Add Picture',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '$remaining slot${remaining == 1 ? '' : 's'} remaining',
                style: TextStyle(
                  fontSize: 11,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPictureCard(int index, String hash) {
    final file = _resolvedFiles[hash];
    final isSyncing = _syncingHashes.contains(hash);
    final hasLocalFile = file != null && file.existsSync();

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (hasLocalFile)
            InkWell(
              onTap: () => _openPictureInternally(index, file),
              child: Hero(
                tag: 'gnre_pic_${widget.task.id}_$index',
                child: Image.file(
                  file,
                  fit: BoxFit.cover,
                  cacheWidth: 900,
                ),
              ),
            )
          else
            InkWell(
              onTap: () => _pullMissingImageFromMesh(hash),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isSyncing)
                      const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: AppColors.okumPurple,
                        ),
                      )
                    else
                      Icon(
                        Icons.cloud_download_outlined,
                        size: 28,
                        color: AppColors.textMuted,
                      ),
                    const SizedBox(height: 8),
                    Text(
                      isSyncing ? 'Syncing picture from mesh...' : 'Tap to fetch picture from peer',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // Top Bar Overlay: Slot Number & Delete Button
          Positioned(
            top: 8,
            left: 8,
            right: 8,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.68),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.photo_rounded, size: 12, color: Colors.white),
                      const SizedBox(width: 4),
                      Text(
                        '#${index + 1}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      if (hasLocalFile) ...[
                        const SizedBox(width: 6),
                        Text(
                          _formatBytes(file.lengthSync()),
                          style: const TextStyle(
                            fontSize: 10,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Material(
                  color: Colors.black.withValues(alpha: 0.68),
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    onTap: () => _deletePictureAt(index),
                    borderRadius: BorderRadius.circular(8),
                    child: const Padding(
                      padding: EdgeInsets.all(6.0),
                      child: Tooltip(
                        message: 'Delete Picture',
                        child: Icon(
                          Icons.delete_outline_rounded,
                          size: 16,
                          color: Color(0xFFFF6B6B),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Bottom Hint Overlay when local file is present
          if (hasLocalFile)
            Positioned(
              bottom: 8,
              right: 8,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.62),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.zoom_out_map_rounded, size: 12, color: Colors.white),
                      SizedBox(width: 4),
                      Text(
                        'Tap to View',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
