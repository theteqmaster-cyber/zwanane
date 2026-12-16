import 'dart:io';
import 'package:flutter/material.dart';

import '../../../core/storage/blob_storage.dart';
import '../../../core/theme/theme.dart';

class BlobImageView extends StatelessWidget {
  final String blobHash;
  final double? width;
  final double? height;
  final double borderRadius;
  final BoxFit fit;
  final IconData fallbackIcon;
  final VoidCallback? onTap;

  const BlobImageView({
    super.key,
    required this.blobHash,
    this.width,
    this.height,
    this.borderRadius = 8.0,
    this.fit = BoxFit.cover,
    this.fallbackIcon = Icons.photo_outlined,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    if (blobHash.isEmpty) {
      return _buildPlaceholder(context);
    }

    return FutureBuilder<File?>(
      future: BlobStorage.instance.getBlobFile(blobHash),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              color: VaultTheme.surfaceElevated,
              borderRadius: BorderRadius.circular(borderRadius),
            ),
            child: const Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2, color: VaultTheme.emerald),
              ),
            ),
          );
        }

        final file = snapshot.data;
        if (file == null || !file.existsSync()) {
          return _buildPlaceholder(context, label: 'Missing Sync');
        }

        Widget imageWidget = ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: Image.file(
            file,
            width: width,
            height: height,
            fit: fit,
            errorBuilder: (_, _, _) => _buildPlaceholder(context),
          ),
        );

        if (onTap != null) {
          return InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(borderRadius),
            child: imageWidget,
          );
        }

        return GestureDetector(
          onTap: () => _showFullImageModal(context, file),
          child: imageWidget,
        );
      },
    );
  }

  Widget _buildPlaceholder(BuildContext context, {String? label}) {
    final compact = (height != null && height! < 76) ||
        (width != null && width! < 76);
    final showLabel = label != null && !compact;

    return Tooltip(
      message: label ?? 'Attachment',
      child: Container(
        width: width,
        height: height,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: VaultTheme.surfaceElevated,
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(color: VaultTheme.border),
        ),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(fallbackIcon, size: 22, color: VaultTheme.textMuted),
                if (showLabel) ...[
                  const SizedBox(height: 4),
                  Text(
                    label,
                    style: TextStyle(fontSize: 10, color: VaultTheme.textMuted),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showFullImageModal(BuildContext context, File file) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          alignment: Alignment.topRight,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: InteractiveViewer(
                child: Image.file(file),
              ),
            ),
            IconButton(
              onPressed: () => Navigator.of(ctx).pop(),
              icon: const CircleAvatar(
                backgroundColor: Colors.black54,
                child: Icon(Icons.close, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
