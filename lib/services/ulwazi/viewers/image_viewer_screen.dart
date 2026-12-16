import 'dart:io';
import 'package:flutter/material.dart';
import 'package:photo_view/photo_view.dart';

import '../../../core/theme/theme.dart';

class ImageViewerScreen extends StatelessWidget {
  final File file;
  final String title;

  const ImageViewerScreen({
    super.key,
    required this.file,
    required this.title,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black.withValues(alpha: 0.7),
        title: Text(
          title,
          style: const TextStyle(fontSize: 15, color: Colors.white),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: PhotoView(
        imageProvider: FileImage(file),
        minScale: PhotoViewComputedScale.contained,
        maxScale: PhotoViewComputedScale.covered * 3.0,
        loadingBuilder: (context, event) => const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
        errorBuilder: (context, error, stackTrace) => const Center(
          child: Text('Failed to load image', style: TextStyle(color: AppColors.error)),
        ),
      ),
    );
  }
}
