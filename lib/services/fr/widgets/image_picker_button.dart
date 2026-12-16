import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../core/storage/blob_storage.dart';
import '../../../core/theme/theme.dart';
import 'blob_image_view.dart';

class ImagePickerField extends StatefulWidget {
  final String? initialHash;
  final String label;
  final ValueChanged<String> onImageSelected;

  const ImagePickerField({
    super.key,
    this.initialHash,
    this.label = 'Attach Photo / Receipt',
    required this.onImageSelected,
  });

  @override
  State<ImagePickerField> createState() => _ImagePickerFieldState();
}

class _ImagePickerFieldState extends State<ImagePickerField> {
  String _currentHash = '';
  bool _isProcessing = false;

  @override
  void initState() {
    super.initState();
    _currentHash = widget.initialHash ?? '';
  }

  Future<void> _pickImage() async {
    try {
      final pickedFiles = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
      );

      if (pickedFiles.isNotEmpty && pickedFiles.first.path != null) {
        setState(() => _isProcessing = true);
        final file = File(pickedFiles.first.path!);
        final stored = await BlobStorage.instance.storeFile(file);

        setState(() {
          _currentHash = stored.hash;
          _isProcessing = false;
        });

        widget.onImageSelected(stored.hash);
      }
    } catch (e) {
      setState(() => _isProcessing = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to pick image: $e')),
        );
      }
    }
  }

  void _removeImage() {
    setState(() {
      _currentHash = '';
    });
    widget.onImageSelected('');
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.label,
          style: TextStyle(fontSize: 13, color: VaultTheme.textSecondary, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 8),
        if (_currentHash.isNotEmpty)
          Row(
            children: [
              BlobImageView(
                blobHash: _currentHash,
                width: 72,
                height: 72,
                borderRadius: 12,
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OutlinedButton.icon(
                    onPressed: _pickImage,
                    icon: const Icon(Icons.refresh, size: 16),
                    label: const Text('Change Photo'),
                  ),
                  const SizedBox(height: 6),
                  TextButton.icon(
                    onPressed: _removeImage,
                    icon: const Icon(Icons.delete_outline, size: 16, color: VaultTheme.danger),
                    label: const Text('Remove', style: TextStyle(color: VaultTheme.danger)),
                  ),
                ],
              ),
            ],
          )
        else
          InkWell(
            onTap: _isProcessing ? null : _pickImage,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              height: 60,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: VaultTheme.surfaceElevated,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: VaultTheme.border, style: BorderStyle.solid),
              ),
              child: Row(
                children: [
                  Icon(
                    _isProcessing ? Icons.hourglass_top : Icons.add_a_photo_outlined,
                    color: VaultTheme.emerald,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    _isProcessing ? 'Processing image...' : 'Select image from device',
                    style: TextStyle(color: VaultTheme.textSecondary, fontSize: 14),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
