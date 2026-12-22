import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mime/mime.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/database_helper.dart';
import '../../core/models/receipt_model.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/p2p/background_service.dart';
import '../../core/p2p/device_identity.dart';
import '../../core/p2p/sync_engine.dart';
import '../../core/storage/blob_storage.dart';
import '../../core/theme/theme.dart';
import '../fr/widgets/blob_image_view.dart';
import '../fr/widgets/p2p_sync_pill.dart';
import '../ulwazi/viewers/image_viewer_screen.dart';
import 'mreceipt_workbench_service.dart';
import 'widgets/mreceipt_analytics_view.dart';

/// Dedicated mReceipt Camera Vault for physical receipts, warranties, and spend lookup.
class MReceiptScreen extends StatefulWidget {
  final String? initialReceiptId;

  const MReceiptScreen({super.key, this.initialReceiptId});

  /// Recovers any physical receipt photos captured on Android right before OS process death.
  static Future<List<ReceiptModel>> recoverPendingCapturedReceipts() async {
    final recovered =
        await BackgroundService.instance.consumePendingCapturedReceipts();
    if (recovered.isEmpty) return const [];

    final saved = <ReceiptModel>[];
    const uuid = Uuid();
    for (final entry in recovered) {
      final path = entry['path'] ?? '';
      final group = (entry['group'] ?? 'General').trim();
      final file = File(path);
      if (path.isEmpty || !await file.exists()) continue;
      final stored = await BlobStorage.instance.storeFile(file);
      final now = DateTime.now();
      final model = ReceiptModel(
        id: uuid.v4(),
        title: 'Receipt ${DateFormat('d MMM, HH:mm').format(now)}',
        merchant: '',
        groupName: group.isEmpty ? 'General' : group,
        totalAmount: 0.0,
        currency: 'R',
        blobHash: stored.hash,
        mimeType: 'image/jpeg',
        notes: '',
        purchasedAt: now,
        createdAt: now,
        updatedAt: now,
      );
      await DatabaseHelper.instance.upsertReceipt(
        model,
        DeviceIdentity.instance.deviceId,
      );
      saved.add(model);
    }

    if (saved.isNotEmpty) {
      SyncEngine.instance.notifyLocalMutation();
      SyncEngine.instance.triggerQuickSync(includeBlobs: true);
    }
    return saved;
  }

  @override
  State<MReceiptScreen> createState() => _MReceiptScreenState();
}

class _MReceiptScreenState extends State<MReceiptScreen> {
  static const Uuid _uuid = Uuid();

  List<ReceiptModel> _receipts = [];
  MReceiptSpendingBlueprint? _blueprint;
  bool _isLoading = true;
  bool _isCapturing = false;
  bool _isRefreshingWorkbench = false;
  int _activeTab = 0; // 0 = Vault, 1 = Spending Analytics
  String _selectedGroup = 'All';
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  bool _handledInitialReceipt = false;

  @override
  void initState() {
    super.initState();
    SyncEngine.instance.remoteChangeVersion.addListener(_loadReceipts);
    BackgroundService.instance.pendingReceiptsSignal.addListener(_checkRecoveredReceipts);
    _checkRecoveredReceipts();
    _loadReceipts();
  }

  @override
  void dispose() {
    SyncEngine.instance.remoteChangeVersion.removeListener(_loadReceipts);
    BackgroundService.instance.pendingReceiptsSignal.removeListener(_checkRecoveredReceipts);
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _checkRecoveredReceipts() async {
    final recovered = await MReceiptScreen.recoverPendingCapturedReceipts();
    if (recovered.isEmpty || !mounted) return;
    await _loadReceipts();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('✓ Recovered & autosaved ${recovered.length} receipt photo(s)!'),
        backgroundColor: AppColors.emerald,
      ),
    );
    await _openReceiptEditorSheet(recovered.last);
  }

  Future<void> _loadReceipts() async {
    final list = await DatabaseHelper.instance.getAllReceipts();
    if (!mounted) return;
    setState(() {
      _receipts = list;
      _isLoading = false;
    });

    // Non-blocking background blueprint load & workbench export so UI settles immediately
    MReceiptWorkbenchService.instance.loadBlueprint().then((bp) {
      if (mounted && bp != null) {
        setState(() => _blueprint = bp);
      }
    });
    MReceiptWorkbenchService.instance.exportWorkbench(list);

    if (!_handledInitialReceipt && widget.initialReceiptId != null) {
      _handledInitialReceipt = true;
      final match = list.where((r) => r.id == widget.initialReceiptId).firstOrNull;
      if (match != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openReceiptDetailSheet(match);
        });
      }
    }
  }

  Future<void> _refreshSanitizedWorkbench() async {
    if (_isRefreshingWorkbench) return;
    setState(() => _isRefreshingWorkbench = true);
    try {
      final res = await MReceiptWorkbenchService.instance.refreshAndReconcile(
        DeviceIdentity.instance.deviceId,
      );
      await _loadReceipts();
      if (!mounted) return;
      final parts = <String>[];
      if (res.updatedCount > 0) parts.add('${res.updatedCount} receipt(s) sanitized');
      if (res.deletedDuplicatesCount > 0) parts.add('${res.deletedDuplicatesCount} duplicate(s) removed');
      if (res.blueprint != null) parts.add('blueprint loaded');
      final msg = parts.isNotEmpty
          ? '✓ Refreshed: ${parts.join(' · ')} (synced to peers)'
          : '✓ Workbench exported to ~/Zwanane/mreceipt_analytics/ — edit CSV/JSON then tap Refresh.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: parts.isNotEmpty ? AppColors.emerald : AppColors.surfaceElevated,
          duration: const Duration(seconds: 3),
        ),
      );
    } finally {
      if (mounted) setState(() => _isRefreshingWorkbench = false);
    }
  }

  List<String> get _availableGroups {
    final set = <String>{...ReceiptModel.defaultGroups};
    for (final r in _receipts) {
      if (r.groupName.trim().isNotEmpty) set.add(r.groupName.trim());
    }
    return ['All', 'Unsanitized', ...set];
  }

  List<ReceiptModel> get _filteredReceipts {
    final q = _searchQuery.trim().toLowerCase();
    return _receipts.where((r) {
      if (_selectedGroup == 'Unsanitized') {
        if (r.totalAmount > 0 && r.merchant.trim().isNotEmpty) return false;
      } else if (_selectedGroup != 'All' &&
          r.groupName.toLowerCase() != _selectedGroup.toLowerCase()) {
        return false;
      }
      if (q.isEmpty) return true;
      final hay =
          '${r.title} ${r.merchant} ${r.groupName} ${r.notes} ${r.totalAmount}'
              .toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  Future<void> _snapFromCamera() async {
    if (_isCapturing) return;
    if (!Platform.isAndroid) {
      await _importFromFilePicker();
      return;
    }

    setState(() => _isCapturing = true);
    try {
      final activeGroup = _selectedGroup == 'All' ? 'General' : _selectedGroup;
      final path = await BackgroundService.instance.captureCameraPhoto(
        groupName: activeGroup,
      );
      if (path != null && path.isNotEmpty) {
        await _ingestAndAutosaveFile(File(path), mimeType: 'image/jpeg');
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Camera cancelled or unavailable — use Import if picking from gallery.'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isCapturing = false);
    }
  }

  Future<void> _importFromFilePicker() async {
    if (_isCapturing) return;
    setState(() => _isCapturing = true);
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
      );
      if (result.isNotEmpty && result.first.path != null) {
        final file = File(result.first.path!);
        final mime = lookupMimeType(file.path) ?? 'image/jpeg';
        await _ingestAndAutosaveFile(file, mimeType: mime);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to import receipt: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isCapturing = false);
    }
  }

  Future<void> _ingestAndAutosaveFile(
    File sourceFile, {
    required String mimeType,
  }) async {
    if (!await sourceFile.exists()) return;
    final stored = await BlobStorage.instance.storeFile(sourceFile);
    final now = DateTime.now();
    final activeGroup =
        _selectedGroup == 'All' ? 'General' : _selectedGroup;

    final autosaved = ReceiptModel(
      id: _uuid.v4(),
      title: 'Receipt ${DateFormat('d MMM, HH:mm').format(now)}',
      merchant: '',
      groupName: activeGroup,
      totalAmount: 0.0,
      currency: 'R',
      blobHash: stored.hash,
      mimeType: mimeType,
      notes: '',
      purchasedAt: now,
      createdAt: now,
      updatedAt: now,
    );

    await DatabaseHelper.instance.upsertReceipt(
      autosaved,
      DeviceIdentity.instance.deviceId,
    );
    SyncEngine.instance.notifyLocalMutation();
    SyncEngine.instance.triggerQuickSync(includeBlobs: true);
    await _loadReceipts();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('✓ Receipt captured & autosaved to vault'),
        backgroundColor: AppColors.emerald,
        duration: const Duration(seconds: 2),
      ),
    );

    // Non-blocking optional details tagger (photo is already permanently saved)
    await _openReceiptEditorSheet(autosaved);
  }

  Future<void> _openReceiptEditorSheet(ReceiptModel receipt) async {
    final titleCtrl = TextEditingController(text: receipt.title);
    final merchantCtrl = TextEditingController(text: receipt.merchant);
    final amountCtrl = TextEditingController(
      text: receipt.totalAmount > 0 ? receipt.totalAmount.toStringAsFixed(2) : '',
    );
    final notesCtrl = TextEditingController(text: receipt.notes);
    final customGroupCtrl = TextEditingController();

    String selectedCurrency = receipt.currency;
    String selectedGroup = receipt.groupName;
    DateTime purchasedAt = receipt.purchasedAt;
    final groupOptions = {
      ...ReceiptModel.defaultGroups,
      ..._receipts.map((r) => r.groupName),
      receipt.groupName,
    }.where((g) => g.trim().isNotEmpty).toList();

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            left: 18,
            right: 18,
            top: 16,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    BlobImageView(
                      blobHash: receipt.blobHash,
                      width: 54,
                      height: 54,
                      borderRadius: 12,
                      fallbackIcon: receipt.isPdf
                          ? Icons.picture_as_pdf_rounded
                          : Icons.receipt_long_rounded,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Receipt Autosaved',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          Text(
                            'Tag item, store, or price (optional)',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: AppColors.mint,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Item / Receipt Title',
                    hintText: 'e.g. Double Curtain Rods / Groceries',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 5,
                      child: TextField(
                        controller: merchantCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Store / Vendor',
                          hintText: 'e.g. OK Mart, Build It',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 78,
                      child: DropdownButtonFormField<String>(
                        initialValue: const ['R', '\$', 'ZWG'].contains(
                                MReceiptWorkbenchService.normalizeCurrency(selectedCurrency))
                            ? MReceiptWorkbenchService.normalizeCurrency(selectedCurrency)
                            : 'R',
                        decoration: const InputDecoration(labelText: 'Cur'),
                        items: const ['R', '\$', 'ZWG']
                            .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setSheetState(() => selectedCurrency = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 4,
                      child: TextField(
                        controller: amountCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Total Price',
                          hintText: '0.00',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: groupOptions.contains(selectedGroup)
                      ? selectedGroup
                      : 'General',
                  decoration: const InputDecoration(labelText: 'Group / Folder'),
                  items: [
                    ...groupOptions.map(
                      (g) => DropdownMenuItem(value: g, child: Text(g)),
                    ),
                    const DropdownMenuItem(
                      value: '__CUSTOM__',
                      child: Text('+ New Custom Group...'),
                    ),
                  ],
                  onChanged: (val) {
                    if (val != null) {
                      setSheetState(() => selectedGroup = val);
                    }
                  },
                ),
                if (selectedGroup == '__CUSTOM__') ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: customGroupCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Custom Group Name',
                      hintText: 'e.g. Car Maintenance',
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Items / Warranty Notes',
                    hintText: 'Price per item, 12-month warranty, serial...',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(Icons.calendar_today_rounded, size: 15, color: AppColors.textMuted),
                    const SizedBox(width: 8),
                    Text(
                      DateFormat('EEE, d MMM yyyy').format(purchasedAt),
                      style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                    TextButton(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: purchasedAt,
                          firstDate: DateTime(2015),
                          lastDate: DateTime.now().add(const Duration(days: 30)),
                        );
                        if (picked != null) {
                          setSheetState(() => purchasedAt = picked);
                        }
                      },
                      child: const Text('Change Date'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      final finalGroup = selectedGroup == '__CUSTOM__'
                          ? (customGroupCtrl.text.trim().isNotEmpty
                              ? customGroupCtrl.text.trim()
                              : 'General')
                          : selectedGroup;
                      final cleanAmount = double.tryParse(
                            amountCtrl.text.trim().replaceAll(',', '.'),
                          ) ??
                          0.0;
                      final updated = receipt.copyWith(
                        title: titleCtrl.text.trim().isNotEmpty
                            ? titleCtrl.text.trim()
                            : receipt.title,
                        merchant: merchantCtrl.text.trim(),
                        groupName: finalGroup,
                        totalAmount: cleanAmount,
                        currency: selectedCurrency,
                        notes: notesCtrl.text.trim(),
                        purchasedAt: purchasedAt,
                        updatedAt: DateTime.now(),
                      );
                      await DatabaseHelper.instance.upsertReceipt(
                        updated,
                        DeviceIdentity.instance.deviceId,
                      );
                      SyncEngine.instance.notifyLocalMutation();
                      SyncEngine.instance.triggerQuickSync(includeBlobs: true);
                      await _loadReceipts();
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Save Receipt Details'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    titleCtrl.dispose();
    merchantCtrl.dispose();
    amountCtrl.dispose();
    notesCtrl.dispose();
    customGroupCtrl.dispose();
  }

  Future<void> _openReceiptDetailSheet(ReceiptModel receipt) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.82,
        minChildSize: 0.5,
        maxChildSize: 0.96,
        expand: false,
        builder: (_, sc) => ListView(
          controller: sc,
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.amber.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          receipt.groupName.toUpperCase(),
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: AppColors.amber,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        receipt.title,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        [
                          if (receipt.merchant.isNotEmpty) receipt.merchant,
                          DateFormat('d MMM yyyy, HH:mm').format(receipt.purchasedAt),
                        ].join(' • '),
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (receipt.totalAmount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.mint.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.mint.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      '${receipt.currency} ${receipt.totalAmount.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.mint,
                      ),
                    ),
                  ),
              ],
            ),
            if (receipt.notes.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  receipt.notes,
                  style: TextStyle(fontSize: 13, color: AppColors.textPrimary),
                ),
              ),
            ],
            const SizedBox(height: 14),

            // Tap-to-zoom full receipt photo or PDF opener
            InkWell(
              onTap: () => _openFullPreview(receipt),
              borderRadius: BorderRadius.circular(16),
              child: receipt.isPdf
                  ? Container(
                      height: 140,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.picture_as_pdf_rounded,
                              size: 44,
                              color: AppColors.rose,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Tap to open PDF Receipt',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: BlobImageView(
                        blobHash: receipt.blobHash,
                        height: 340,
                        width: double.infinity,
                        fit: BoxFit.contain,
                        borderRadius: 16,
                        onTap: () => _openFullPreview(receipt),
                      ),
                    ),
            ),
            const SizedBox(height: 16),

            // Actions Row: Edit, Print, Share, Download, Delete
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _openReceiptEditorSheet(receipt);
                  },
                  icon: const Icon(Icons.edit_rounded, size: 16),
                  label: const Text('Edit'),
                ),
                ElevatedButton.icon(
                  onPressed: () => _printReceipt(receipt),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.amber,
                    foregroundColor: Colors.black,
                  ),
                  icon: const Icon(Icons.print_rounded, size: 16),
                  label: const Text('Print'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _shareReceipt(receipt),
                  icon: const Icon(Icons.share_rounded, size: 16),
                  label: const Text('Share'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _saveReceiptToDownloads(receipt),
                  icon: const Icon(Icons.download_rounded, size: 16),
                  label: const Text('Save'),
                ),
                TextButton.icon(
                  onPressed: () async {
                    await DatabaseHelper.instance.softDeleteReceipt(
                      receipt.id,
                      DeviceIdentity.instance.deviceId,
                    );
                    SyncEngine.instance.notifyLocalMutation();
                    SyncEngine.instance.triggerQuickSync();
                    await _loadReceipts();
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  icon: const Icon(Icons.delete_outline, size: 16, color: AppColors.rose),
                  label: const Text('Delete', style: TextStyle(color: AppColors.rose)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openFullPreview(ReceiptModel receipt) async {
    final blob = await BlobStorage.instance.getBlobFile(receipt.blobHash);
    if (blob == null || !await blob.exists() || !mounted) return;
    if (receipt.isPdf) {
      final tmp = await getTemporaryDirectory();
      final out = File(p.join(tmp.path, '${receipt.id}.pdf'));
      await blob.copy(out.path);
      await OpenFilex.open(out.path, type: 'application/pdf');
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ImageViewerScreen(file: blob, title: receipt.title),
      ),
    );
  }

  Future<void> _printReceipt(ReceiptModel receipt) async {
    final blob = await BlobStorage.instance.getBlobFile(receipt.blobHash);
    if (blob == null || !await blob.exists()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Receipt file not synced locally yet.')),
        );
      }
      return;
    }
    final tmp = await getTemporaryDirectory();
    final ext = receipt.isPdf ? 'pdf' : 'jpg';
    final cleanName = receipt.title.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final printable = File(p.join(tmp.path, '${cleanName}_${receipt.id.substring(0, 6)}.$ext'));
    await blob.copy(printable.path);
    await BackgroundService.instance.printFile(
      sourcePath: printable.path,
      title: receipt.title,
      mimeType: receipt.mimeType,
    );
  }

  Future<void> _shareReceipt(ReceiptModel receipt) async {
    final blob = await BlobStorage.instance.getBlobFile(receipt.blobHash);
    if (blob == null || !await blob.exists()) return;
    final tmp = await getTemporaryDirectory();
    final ext = receipt.isPdf ? 'pdf' : 'jpg';
    final shareCopy = File(p.join(tmp.path, 'receipt_${receipt.id.substring(0, 8)}.$ext'));
    await blob.copy(shareCopy.path);
    final ok = await BackgroundService.instance.shareFile(
      sourcePath: shareCopy.path,
      mimeType: receipt.mimeType,
      subject: '${receipt.title} (${receipt.groupName})',
    );
    if (!Platform.isAndroid && ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Receipt copied to ~/Downloads for sharing')),
      );
    }
  }

  Future<void> _saveReceiptToDownloads(ReceiptModel receipt) async {
    final blob = await BlobStorage.instance.getBlobFile(receipt.blobHash);
    if (blob == null || !await blob.exists()) return;
    final ext = receipt.isPdf ? 'pdf' : 'jpg';
    final safeName =
        '${receipt.title.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')}_${DateFormat('yyyyMMdd').format(receipt.purchasedAt)}.$ext';
    final dest = await BackgroundService.instance.saveFileToDownloads(
      sourcePath: blob.path,
      fileName: safeName,
      mimeType: receipt.mimeType,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(dest != null ? 'Saved to $dest' : 'Failed to save receipt'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _filteredReceipts;
    final groups = _availableGroups;
    final zarRate = _blueprint?.zarPerUsd ?? MReceiptWorkbenchService.defaultZarPerUsd;
    final zwgRate = _blueprint?.zwgPerUsd ?? MReceiptWorkbenchService.defaultZwgPerUsd;
    final totalUsdNormalized = visible.fold<double>(
      0.0,
      (s, r) =>
          s +
          MReceiptWorkbenchService.convertAmount(
            amount: r.totalAmount,
            fromCurrency: r.currency,
            targetCurrency: '\$',
            zarPerUsd: zarRate,
            zwgPerUsd: zwgRate,
          ),
    );
    final unsanitizedCount = _receipts
        .where((r) => r.totalAmount <= 0 || r.merchant.trim().isEmpty)
        .length;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 0,
        leadingWidth: 90,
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
        title: Row(
          children: [
            const Icon(Icons.receipt_long_rounded, size: 19, color: AppColors.amber),
            const SizedBox(width: 8),
            Text(
              'mReceipt Vault',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
          ],
        ),
        actions: [
          Tooltip(
            message: 'Refresh Sanitized Workbench CSV/JSON (Zero-Rebuild)',
            child: IconButton(
              icon: _isRefreshingWorkbench
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.amber),
                    )
                  : const Icon(Icons.sync_rounded, size: 20, color: AppColors.amber),
              onPressed: _isRefreshingWorkbench ? null : _refreshSanitizedWorkbench,
            ),
          ),
          Tooltip(
            message: Platform.isAndroid
                ? 'Import from Gallery / PDF'
                : 'Import Receipt Image / PDF',
            child: IconButton(
              icon: Icon(Icons.upload_file_rounded, size: 20, color: AppColors.textPrimary),
              onPressed: _isCapturing ? null : _importFromFilePicker,
            ),
          ),
          const P2PSyncPill(),
          const SizedBox(width: 10),
        ],
      ),
      floatingActionButton: _activeTab == 0
          ? FloatingActionButton.extended(
              onPressed: _isCapturing ? null : _snapFromCamera,
              backgroundColor: AppColors.amber,
              foregroundColor: Colors.black,
              icon: _isCapturing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                    )
                  : Icon(
                      Platform.isAndroid
                          ? Icons.photo_camera_rounded
                          : Icons.add_a_photo_rounded,
                    ),
              label: Text(
                Platform.isAndroid ? 'Snap Receipt' : 'Add Receipt',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            )
          : null,
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Top Mode Switcher: Vault | Spending Analytics
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                  child: Row(
                    children: [
                      _buildModePill(0, 'Vault (${_receipts.length})', Icons.receipt_long_rounded),
                      const SizedBox(width: 8),
                      _buildModePill(1, 'Spending Analytics', Icons.auto_graph_rounded),
                      const Spacer(),
                      if (unsanitizedCount > 0)
                        InkWell(
                          onTap: () => setState(() {
                            _activeTab = 0;
                            _selectedGroup = 'Unsanitized';
                          }),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                            decoration: BoxDecoration(
                              color: AppColors.rose.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.rose.withValues(alpha: 0.35)),
                            ),
                            child: Text(
                              '$unsanitizedCount to clean',
                              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.rose),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: _activeTab == 1
                      ? MReceiptAnalyticsView(
                          receipts: _receipts,
                          blueprint: _blueprint,
                          isRefreshing: _isRefreshingWorkbench,
                          onRefreshWorkbench: _refreshSanitizedWorkbench,
                          onOpenUnsanitized: () => setState(() {
                            _activeTab = 0;
                            _selectedGroup = 'Unsanitized';
                          }),
                        )
                      : RefreshIndicator(
                          onRefresh: _refreshSanitizedWorkbench,
                          child: ListView(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                            children: [
                              // Search + Normalized Spend KPI Banner
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _searchController,
                                      onChanged: (v) => setState(() => _searchQuery = v),
                                      style: TextStyle(fontSize: 13, color: AppColors.textPrimary),
                                      decoration: InputDecoration(
                                        hintText: 'Search item, store, warranty, or price...',
                                        prefixIcon: Icon(
                                          Icons.search_rounded,
                                          size: 18,
                                          color: AppColors.textMuted,
                                        ),
                                        suffixIcon: _searchQuery.isNotEmpty
                                            ? IconButton(
                                                icon: Icon(Icons.clear, size: 16, color: AppColors.textMuted),
                                                onPressed: () {
                                                  _searchController.clear();
                                                  setState(() => _searchQuery = '');
                                                },
                                              )
                                            : null,
                                        isDense: true,
                                        contentPadding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 10,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 9,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.amber.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: AppColors.amber.withValues(alpha: 0.35),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          '${visible.length} receipts',
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.amber,
                                          ),
                                        ),
                                        Text(
                                          '~\$${totalUsdNormalized.toStringAsFixed(1)} USD',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.textPrimary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),

                              // Group Filter Chips
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: groups.map((group) {
                                    final count = group == 'All'
                                        ? _receipts.length
                                        : (group == 'Unsanitized'
                                            ? unsanitizedCount
                                            : _receipts
                                                .where((r) =>
                                                    r.groupName.toLowerCase() ==
                                                    group.toLowerCase())
                                                .length);
                                    final selected = _selectedGroup == group;
                                    final chipColor =
                                        group == 'Unsanitized' ? AppColors.rose : AppColors.amber;
                                    return Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: InkWell(
                                        onTap: () => setState(() => _selectedGroup = group),
                                        borderRadius: BorderRadius.circular(12),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 11,
                                            vertical: 7,
                                          ),
                                          decoration: BoxDecoration(
                                            color: selected
                                                ? chipColor.withValues(alpha: 0.16)
                                                : AppColors.surface,
                                            borderRadius: BorderRadius.circular(12),
                                            border: Border.all(
                                              color: selected ? chipColor : AppColors.border,
                                            ),
                                          ),
                                          child: Text(
                                            count > 0 || group == 'All'
                                                ? '$group ($count)'
                                                : group,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: selected
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: selected
                                                  ? chipColor
                                                  : AppColors.textSecondary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                              const SizedBox(height: 14),

                              if (visible.isEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 20),
                                  alignment: Alignment.center,
                                  child: Column(
                                    children: [
                                      Icon(
                                        Icons.receipt_long_outlined,
                                        size: 44,
                                        color: AppColors.textMuted,
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        _searchQuery.isNotEmpty
                                            ? 'No receipts matched "$_searchQuery".'
                                            : 'No receipts stored in $_selectedGroup yet.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        Platform.isAndroid
                                            ? 'Tap "Snap Receipt" to shoot physical receipts directly — every photo autosaves and syncs to your laptop.'
                                            : 'Click "Add Receipt" to import a receipt photo or PDF — it syncs automatically across your phone and laptop.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              else
                                ...visible.map((r) => _buildReceiptCard(r)),
                            ],
                          ),
                        ),
                ),
              ],
            ),
    );
  }

  Widget _buildModePill(int tab, String label, IconData icon) {
    final active = _activeTab == tab;
    return InkWell(
      onTap: () => setState(() => _activeTab = tab),
      borderRadius: BorderRadius.circular(11),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: active ? AppColors.amber.withValues(alpha: 0.18) : AppColors.surface,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: active ? AppColors.amber : AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: active ? AppColors.amber : AppColors.textSecondary),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                color: active ? AppColors.amber : AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReceiptCard(ReceiptModel receipt) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _openReceiptDetailSheet(receipt),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                BlobImageView(
                  blobHash: receipt.blobHash,
                  width: 58,
                  height: 64,
                  borderRadius: 12,
                  fallbackIcon: receipt.isPdf
                      ? Icons.picture_as_pdf_rounded
                      : Icons.receipt_long_rounded,
                  onTap: () => _openReceiptDetailSheet(receipt),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        receipt.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        [
                          if (receipt.merchant.isNotEmpty) receipt.merchant,
                          DateFormat.yMMMd().format(receipt.purchasedAt),
                        ].join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.amber.withValues(alpha: 0.13),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          receipt.groupName,
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: AppColors.amber,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      receipt.totalAmount > 0
                          ? '${receipt.currency} ${receipt.totalAmount.toStringAsFixed(2)}'
                          : 'Set price',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: receipt.totalAmount > 0
                            ? AppColors.mint
                            : AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: AppColors.textMuted,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

