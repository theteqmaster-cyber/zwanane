import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:crypto/crypto.dart';
import 'package:path/path.dart';

import 'app_storage.dart';

class BlobStorageResult {
  final String hash;
  final int size;
  final String path;

  BlobStorageResult({
    required this.hash,
    required this.size,
    required this.path,
  });
}

class BlobStorage {
  static final BlobStorage instance = BlobStorage._internal();

  BlobStorage._internal();

  Future<Directory> get blobsDirectory async {
    return await AppStorage.instance.libraryDir;
  }

  /// Calculates SHA-256 hash of a file
  Future<String> calculateFileHash(File file) async {
    final stream = file.openRead();
    final digest = await sha256.bind(stream).first;
    return digest.toString();
  }

  /// Calculates SHA-256 hash of raw bytes
  String calculateBytesHash(List<int> bytes) {
    return sha256.convert(bytes).toString();
  }

  /// Stores a file into Content-Addressable Storage. Deduplicates if identical hash exists.
  Future<BlobStorageResult> storeFile(File sourceFile, {String? expectedHash}) async {
    final dir = await blobsDirectory;
    final hash = await calculateFileHash(sourceFile);
    if (expectedHash != null && expectedHash.isNotEmpty && hash.toLowerCase() != expectedHash.toLowerCase()) {
      throw Exception('Checksum mismatch: expected $expectedHash, got $hash');
    }
    final targetPath = join(dir.path, hash);
    final targetFile = File(targetPath);

    if (await targetFile.exists()) {
      final size = await targetFile.length();
      return BlobStorageResult(hash: hash, size: size, path: targetPath);
    }

    await sourceFile.copy(targetPath);
    final size = await targetFile.length();
    return BlobStorageResult(hash: hash, size: size, path: targetPath);
  }

  /// Moves a temporary file directly into Content-Addressable Storage without a second disk copy.
  Future<BlobStorageResult> moveFileIntoStorage(File tempFile, {String? expectedHash}) async {
    final dir = await blobsDirectory;
    final hash = await calculateFileHash(tempFile);
    if (expectedHash != null && expectedHash.isNotEmpty && hash.toLowerCase() != expectedHash.toLowerCase()) {
      throw Exception('Checksum mismatch: expected $expectedHash, got $hash');
    }
    final targetPath = join(dir.path, hash);
    final targetFile = File(targetPath);

    if (await targetFile.exists() && await targetFile.length() > 0) {
      final size = await targetFile.length();
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
      return BlobStorageResult(hash: hash, size: size, path: targetPath);
    }

    try {
      await tempFile.rename(targetPath);
    } catch (_) {
      await tempFile.copy(targetPath);
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
    }
    final size = await targetFile.length();
    return BlobStorageResult(hash: hash, size: size, path: targetPath);
  }

  /// Stores raw bytes directly into storage with known or calculated hash.
  Future<BlobStorageResult> storeBytes(Uint8List bytes, {String? knownHash}) async {
    final dir = await blobsDirectory;
    final hash = knownHash ?? calculateBytesHash(bytes);
    final targetPath = join(dir.path, hash);
    final targetFile = File(targetPath);

    if (!await targetFile.exists()) {
      await targetFile.writeAsBytes(bytes, flush: true);
    }

    return BlobStorageResult(
      hash: hash,
      size: bytes.length,
      path: targetPath,
    );
  }

  /// Checks if a blob exists locally and is non-empty
  Future<bool> hasBlob(String hash) async {
    final dir = await blobsDirectory;
    final file = File(join(dir.path, hash));
    if (!await file.exists()) return false;
    final len = await file.length();
    return len > 0;
  }

  /// Gets the local File handle for a blob
  Future<File?> getBlobFile(String hash) async {
    final dir = await blobsDirectory;
    final file = File(join(dir.path, hash));
    if (await file.exists()) {
      return file;
    }
    return null;
  }

  /// Opens a byte stream for a blob for network transfer
  Future<Stream<List<int>>?> getBlobStream(String hash) async {
    final file = await getBlobFile(hash);
    if (file == null) return null;
    return file.openRead();
  }

  /// Compresses an image while preserving visual clarity (max 1440px, ~85% quality)
  /// and stores it in Content-Addressable Storage.
  Future<BlobStorageResult> storeCompressedImage(File sourceFile) async {
    final originalSize = await sourceFile.length();
    if (Platform.isLinux) {
      try {
        final dir = await blobsDirectory;
        final tmpFile = File(
          join(dir.path, 'tmp_gnre_${DateTime.now().microsecondsSinceEpoch}.jpg'),
        );
        final res = await Process.run('convert', [
          '${sourceFile.path}[0]',
          '-resize',
          '1440x1440>',
          '-strip',
          '-quality',
          '85',
          tmpFile.path,
        ]);
        if (res.exitCode == 0 && await tmpFile.exists()) {
          final compressedSize = await tmpFile.length();
          if (compressedSize > 0 &&
              (compressedSize < originalSize || originalSize > 250 * 1024)) {
            return await moveFileIntoStorage(tmpFile);
          }
          await tmpFile.delete();
        }
      } catch (_) {}
    }

    if (originalSize > 300 * 1024) {
      try {
        final bytes = await sourceFile.readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes, targetWidth: 1280);
        final frame = await codec.getNextFrame();
        final byteData =
            await frame.image.toByteData(format: ui.ImageByteFormat.png);
        frame.image.dispose();
        if (byteData != null) {
          final outBytes = byteData.buffer.asUint8List();
          if (outBytes.isNotEmpty && outBytes.length < originalSize) {
            return await storeBytes(outBytes);
          }
        }
      } catch (_) {}
    }

    return await storeFile(sourceFile);
  }

  /// Deletes a blob if no longer referenced
  Future<void> deleteBlob(String hash) async {
    final dir = await blobsDirectory;
    final file = File(join(dir.path, hash));
    if (await file.exists()) {
      await file.delete();
    }
  }
}
