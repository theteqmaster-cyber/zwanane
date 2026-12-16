import 'dart:io';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../../services/ulwazi/viewers/image_viewer_screen.dart';
import '../database/database_helper.dart';
import '../models/document_model.dart';
import '../storage/blob_storage.dart';
import '../theme/theme.dart';

/// Shared document launcher used by both Ulwazi Library and the Offline Linker Bot.
class DocumentLauncher {
  DocumentLauncher._();

  /// Opens [doc] from CAS blob storage via the in-app image viewer or external viewer.
  /// Calls [onMissingBlob] if the local file is absent (e.g. to trigger a peer fetch).
  static Future<bool> openDocument(
    BuildContext context,
    DocumentModel doc, {
    Future<void> Function(DocumentModel doc)? onMissingBlob,
    VoidCallback? onStudyRecorded,
  }) async {
    final blobFile = await BlobStorage.instance.getBlobFile(doc.fileHash);
    if (blobFile == null || !await blobFile.exists()) {
      if (doc.isDownloaded) {
        await DatabaseHelper.instance
            .updateDocumentDownloadedStatus(doc.id, false);
      }
      if (onMissingBlob != null) {
        await onMissingBlob(doc);
      } else if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${doc.title} is not cached locally yet — open Ulwazi to sync it from a peer.',
            ),
            backgroundColor: AppColors.surfaceElevated,
          ),
        );
      }
      return false;
    }

    await DatabaseHelper.instance.recordStudySession(doc);
    onStudyRecorded?.call();

    final ext = doc.fileName.split('.').last.toLowerCase();
    if (['jpg', 'jpeg', 'png', 'webp', 'gif'].contains(ext) ||
        doc.mimeType.startsWith('image/')) {
      if (!context.mounted) return true;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ImageViewerScreen(file: blobFile, title: doc.title),
        ),
      );
      return true;
    }

    try {
      final cacheDir = await getTemporaryDirectory();
      final targetDir = Directory('${cacheDir.path}/ulwazi_preview');
      if (!await targetDir.exists()) {
        await targetDir.create(recursive: true);
      }

      final exportFile = File('${targetDir.path}/${doc.fileName}');
      if (!await exportFile.exists() ||
          (await exportFile.length()) != (await blobFile.length())) {
        await blobFile.copy(exportFile.path);
      }

      final result = await OpenFilex.open(
        exportFile.path,
        type: doc.mimeType.isNotEmpty ? doc.mimeType : null,
      );

      if (result.type != ResultType.done && context.mounted) {
        String msg = 'Could not open file: ${result.message}';
        if (result.type == ResultType.noAppToOpen) {
          msg =
              'No compatible application found. Please install a document viewer to open this file.';
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: AppColors.surfaceElevated,
            duration: const Duration(seconds: 4),
          ),
        );
      }
      return result.type == ResultType.done;
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to launch external viewer: $e'),
            backgroundColor: AppColors.rose,
          ),
        );
      }
      return false;
    }
  }
}

