import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/database_helper.dart';
import '../../core/export/zwanane_pdf_generator.dart';
import '../../core/markdown/markdown_aware_text_controller.dart';
import '../../core/markdown/zwanane_markdown_helper.dart';
import '../../core/markdown/zwanane_markdown_view.dart';
import '../../core/models/focus_model.dart';
import '../../core/models/receipt_model.dart';
import '../../core/models/task_model.dart';
import '../../core/p2p/device_identity.dart';
import '../../core/p2p/sync_engine.dart';
import '../../core/storage/blob_storage.dart';
import '../../core/theme/theme.dart';
import '../focus/focus_room_screen.dart';
import '../fr/widgets/p2p_sync_pill.dart';
import '../ulwazi/viewers/image_viewer_screen.dart';
import 'okum_screen.dart';

/// Dedicated full-screen workspace for a single Okum Task, Shopping List, or Quick Note.
/// Reached directly by tapping items in Okum or cards in the Offline Linker Bot.
class OkumDetailScreen extends StatefulWidget {
  final String taskId;

  const OkumDetailScreen({super.key, required this.taskId});

  @override
  State<OkumDetailScreen> createState() => _OkumDetailScreenState();
}

class _OkumDetailScreenState extends State<OkumDetailScreen> {
  static const Uuid _uuid = Uuid();

  TaskModel? _task;
  bool _isLoading = true;
  bool _isSaving = false;
  bool _isAddingPhoto = false;
  DateTime? _lastSavedAt;
  Timer? _debounce;

  final Map<String, File?> _resolvedBlobFiles = {};

  late final TextEditingController _titleController;
  late final MarkdownAwareTextController _descController;
  final TextEditingController _newItemController = TextEditingController();
  final TextEditingController _newPriceController = TextEditingController();
  final FocusNode _newItemFocus = FocusNode();
  final FocusNode _descFocusNode = FocusNode();

  bool _hasDescMarkdown = false;
  bool _isDescCleanView = false;
  bool _showDescAiBanner = false;
  bool _initializedDescMode = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController();
    _descController = MarkdownAwareTextController(
      accentColor: AppColors.okumPurpleLight,
      preserveLineHeight: false,
    );
    SyncEngine.instance.remoteChangeVersion.addListener(_reloadFromDb);
    _loadTask();
  }

  @override
  void didUpdateWidget(covariant OkumDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.taskId != widget.taskId) {
      _debounce?.cancel();
      _initializedDescMode = false;
      _hasDescMarkdown = false;
      _isDescCleanView = false;
      _showDescAiBanner = false;
      _isLoading = true;
      _task = null;
      _titleController.clear();
      _descController.clear();
      _loadTask();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    SyncEngine.instance.remoteChangeVersion.removeListener(_reloadFromDb);
    _titleController.dispose();
    _descController.dispose();
    _newItemController.dispose();
    _newPriceController.dispose();
    _newItemFocus.dispose();
    _descFocusNode.dispose();
    super.dispose();
  }

  Future<void> _reloadFromDb() async {
    if (_isSaving) return;
    await _loadTask(updateControllersIfDifferent: true);
  }

  Future<void> _loadTask({bool updateControllersIfDifferent = false}) async {
    final loaded = await DatabaseHelper.instance.getTaskById(widget.taskId);
    if (!mounted) return;

    if (loaded == null || loaded.isDeleted) {
      setState(() {
        _task = null;
        _isLoading = false;
      });
      return;
    }

    if (!updateControllersIfDifferent || _titleController.text.isEmpty) {
      if (_titleController.text != loaded.title) {
        _titleController.text = loaded.title;
      }
      if (_descController.text != loaded.description) {
        _descController.text = loaded.description;
      }
    }

    final descHasMd =
        !loaded.isList && ZwananeMarkdownHelper.hasRichMarkdown(loaded.description);
    if (!_initializedDescMode) {
      _initializedDescMode = true;
      _hasDescMarkdown = descHasMd;
      _isDescCleanView = descHasMd;
    } else if (!loaded.isList && !descHasMd && _hasDescMarkdown) {
      _hasDescMarkdown = false;
      _isDescCleanView = false;
      _showDescAiBanner = false;
    }

    setState(() {
      _task = loaded;
      _isLoading = false;
    });

    if (loaded.isList) {
      await _resolveListAttachmentFiles(loaded.shoppingListData);
    }
  }

  Future<void> _resolveListAttachmentFiles(ShoppingListData data) async {
    final hashes = <String>[
      ...data.imageHashes,
      if (data.receiptBlobHash != null && data.receiptBlobHash!.isNotEmpty)
        data.receiptBlobHash!,
    ];
    bool changed = false;
    for (final h in hashes) {
      if (!_resolvedBlobFiles.containsKey(h)) {
        final file = await BlobStorage.instance.getBlobFile(h);
        _resolvedBlobFiles[h] = file;
        changed = true;
      }
    }
    if (changed && mounted) setState(() {});
  }

  Future<void> _persist(TaskModel updated, {bool includeBlobs = false}) async {
    _isSaving = true;
    setState(() {
      _task = updated;
    });
    try {
      await DatabaseHelper.instance.upsertTask(
        updated,
        DeviceIdentity.instance.deviceId,
      );
      SyncEngine.instance.notifyLocalMutation();
      SyncEngine.instance.triggerQuickSync(includeBlobs: includeBlobs);
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _lastSavedAt = DateTime.now();
      });
    } finally {
      _isSaving = false;
    }
  }

  Future<void> _persistListData(
    TaskModel cur,
    ShoppingListData nextData, {
    bool? isCompletedOverride,
    bool includeBlobs = false,
  }) async {
    final nextCompleted = isCompletedOverride ?? cur.isCompleted;
    await _persist(
      cur.copyWith(
        docContent: TaskModel.encodeShoppingListData(nextData),
        isCompleted: nextCompleted,
        updatedAt: DateTime.now(),
      ),
      includeBlobs: includeBlobs,
    );
  }

  void _scheduleTextSave() {
    final cur = _task;
    if (cur == null) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () {
      _commitTextFields();
    });
  }

  Future<void> _commitTextFields() async {
    final cur = _task;
    if (cur == null) return;
    final nextTitle = _titleController.text.trim();
    final nextDesc = _descController.text.trim();
    if (nextTitle.isEmpty) return;
    if (nextTitle == cur.title && nextDesc == cur.description) return;

    await _persist(
      cur.copyWith(
        title: nextTitle,
        description: nextDesc,
        updatedAt: DateTime.now(),
      ),
    );
  }

  double? _parsePriceInput(String raw) {
    final cleaned = raw.trim().replaceAll(',', '.');
    if (cleaned.isEmpty) return null;
    final val = double.tryParse(cleaned);
    if (val == null || val < 0) return null;
    return double.parse(val.toStringAsFixed(2));
  }

  Future<void> _toggleChecklistItem(ChecklistItem target) async {
    final cur = _task;
    if (cur == null) return;
    final data = cur.shoppingListData;
    final nextStatus = target.isDone
        ? ChecklistItemStatus.pending
        : ChecklistItemStatus.done;
    final updatedItems = data.items
        .map((c) => c.id == target.id ? c.copyWith(status: nextStatus) : c)
        .toList();
    final nextData = data.copyWith(items: updatedItems);
    await _persistListData(cur, nextData);
  }

  Future<void> _toggleItemUnavailable(ChecklistItem target) async {
    final cur = _task;
    if (cur == null) return;
    final data = cur.shoppingListData;
    final nextStatus = target.isUnavailable
        ? ChecklistItemStatus.pending
        : ChecklistItemStatus.unavailable;
    final updatedItems = data.items
        .map((c) => c.id == target.id ? c.copyWith(status: nextStatus) : c)
        .toList();
    await _persistListData(cur, data.copyWith(items: updatedItems));
  }

  Future<void> _addChecklistItem() async {
    final cur = _task;
    final label = _newItemController.text.trim();
    if (cur == null || label.isEmpty) return;

    final price = _parsePriceInput(_newPriceController.text);
    final data = cur.shoppingListData;
    final updatedItems = List<ChecklistItem>.from(data.items)
      ..add(
        ChecklistItem(
          id: _uuid.v4(),
          title: label,
          price: price,
        ),
      );
    _newItemController.clear();
    _newPriceController.clear();
    await _persistListData(
      cur,
      data.copyWith(items: updatedItems, clearClosedAt: true),
      isCompletedOverride: false,
    );
    if (mounted) _newItemFocus.requestFocus();
  }

  Future<void> _deleteChecklistItem(ChecklistItem target) async {
    final cur = _task;
    if (cur == null) return;
    final data = cur.shoppingListData;
    final updatedItems = data.items.where((c) => c.id != target.id).toList();
    await _persistListData(cur, data.copyWith(items: updatedItems));
  }

  Future<void> _editChecklistItemDialog(ChecklistItem target) async {
    final cur = _task;
    if (cur == null) return;
    final data = cur.shoppingListData;
    final currency = data.currency;

    final titleCtrl = TextEditingController(text: target.title);
    final priceCtrl = TextEditingController(
      text: target.price != null ? target.price!.toStringAsFixed(2) : '',
    );
    var selectedStatus = target.status;

    final result = await showDialog<({String title, double? price, ChecklistItemStatus status})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            backgroundColor: AppColors.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Text('Edit List Item', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: titleCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Item name',
                      hintText: 'e.g. 2L Fresh Milk',
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: priceCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                    ],
                    decoration: InputDecoration(
                      labelText: 'Price (${currency.label})',
                      prefixText: '${currency.symbol} ',
                      hintText: '0.00 (optional)',
                      suffixIcon: priceCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 16),
                              onPressed: () {
                                priceCtrl.clear();
                                setDialogState(() {});
                              },
                            )
                          : null,
                    ),
                    onChanged: (_) => setDialogState(() {}),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'ITEM STATUS',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Pending'),
                        selected: selectedStatus == ChecklistItemStatus.pending,
                        onSelected: (_) => setDialogState(
                          () => selectedStatus = ChecklistItemStatus.pending,
                        ),
                      ),
                      ChoiceChip(
                        label: const Text('Found ✓'),
                        selectedColor: AppColors.mint.withValues(alpha: 0.24),
                        selected: selectedStatus == ChecklistItemStatus.done,
                        onSelected: (_) => setDialogState(
                          () => selectedStatus = ChecklistItemStatus.done,
                        ),
                      ),
                      ChoiceChip(
                        label: const Text('Out of Stock ×'),
                        selectedColor: AppColors.rose.withValues(alpha: 0.24),
                        selected: selectedStatus == ChecklistItemStatus.unavailable,
                        onSelected: (_) => setDialogState(
                          () => selectedStatus = ChecklistItemStatus.unavailable,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () {
                  final nextTitle = titleCtrl.text.trim();
                  if (nextTitle.isEmpty) return;
                  Navigator.pop(
                    ctx,
                    (
                      title: nextTitle,
                      price: _parsePriceInput(priceCtrl.text),
                      status: selectedStatus,
                    ),
                  );
                },
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    );
    titleCtrl.dispose();
    priceCtrl.dispose();

    final latest = _task;
    if (result == null || latest == null) return;
    final latestData = latest.shoppingListData;
    final updatedItems = latestData.items
        .map(
          (c) => c.id == target.id
              ? c.copyWith(
                  title: result.title,
                  status: result.status,
                  price: result.price,
                  clearPrice: result.price == null,
                )
              : c,
        )
        .toList();
    await _persistListData(latest, latestData.copyWith(items: updatedItems));
  }

  Future<void> _setCurrency(ListCurrency nextCurrency) async {
    final cur = _task;
    if (cur == null) return;
    final data = cur.shoppingListData;
    if (data.currency == nextCurrency) return;
    await _persistListData(cur, data.copyWith(currencyCode: nextCurrency.code));
  }

  Future<void> _toggleCloseList() async {
    final cur = _task;
    if (cur == null) return;
    final data = cur.shoppingListData;
    final wasClosed = cur.isListClosed;

    if (wasClosed) {
      await _persistListData(
        cur,
        data.copyWith(clearClosedAt: true),
        isCompletedOverride: false,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('List reopened — you can keep checking or adding items.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      final now = DateTime.now();
      await _persistListData(
        cur,
        data.copyWith(closedAt: now),
        isCompletedOverride: true,
      );
      if (!mounted) return;
      final summaryParts = <String>[
        '${data.doneCount} found',
        if (data.unavailableCount > 0) '${data.unavailableCount} out of stock',
        if (data.pendingCount > 0) '${data.pendingCount} left',
        if (data.foundTotal > 0) data.currency.format(data.foundTotal),
      ];
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('List closed (${summaryParts.join(" · ")})'),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'Undo',
            textColor: AppColors.amber,
            onPressed: () {
              final latest = _task;
              if (latest == null) return;
              _persistListData(
                latest,
                latest.shoppingListData.copyWith(clearClosedAt: true),
                isCompletedOverride: false,
              );
            },
          ),
        ),
      );
    }
  }

  Future<void> _pickAndAttachListPhotos() async {
    final cur = _task;
    if (cur == null || _isAddingPhoto) return;
    final data = cur.shoppingListData;
    final remaining = TaskModel.maxListImages - data.imageHashes.length;
    if (remaining <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Maximum 2 photos attached to this list.'),
          backgroundColor: AppColors.amber,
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

      setState(() => _isAddingPhoto = true);
      final updatedHashes = List<String>.from(data.imageHashes);
      int added = 0;

      for (final picked in pickedFiles) {
        if (updatedHashes.length >= TaskModel.maxListImages) break;
        final path = picked.path;
        if (path == null) continue;
        final file = File(path);
        if (!await file.exists()) continue;

        final stored = await BlobStorage.instance.storeCompressedImage(file);
        if (!updatedHashes.contains(stored.hash)) {
          updatedHashes.add(stored.hash);
          _resolvedBlobFiles[stored.hash] = File(stored.path);
          added++;
        }
      }

      if (added > 0) {
        await _persistListData(
          cur,
          data.copyWith(imageHashes: updatedHashes),
          includeBlobs: true,
        );
      }

      if (mounted) {
        setState(() => _isAddingPhoto = false);
        if (added > 0) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Attached $added photo${added == 1 ? "" : "s"} (${updatedHashes.length}/${TaskModel.maxListImages})',
              ),
              backgroundColor: const Color(0xFF064E3B),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isAddingPhoto = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not attach photo: $e'),
            backgroundColor: AppColors.rose,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _removeListPhoto(String hash) async {
    final cur = _task;
    if (cur == null) return;
    final data = cur.shoppingListData;
    final nextHashes = data.imageHashes.where((h) => h != hash).toList();
    await _persistListData(cur, data.copyWith(imageHashes: nextHashes));
  }

  Future<void> _showAttachReceiptSheet() async {
    final cur = _task;
    if (cur == null) return;
    final receipts = await DatabaseHelper.instance.getAllReceipts();
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.receipt_long_rounded,
                      size: 20,
                      color: AppColors.amber,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Attach Related Receipt',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: Icon(Icons.close_rounded, color: AppColors.textMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Upload a receipt photo (also saved to mReceipt) or link an existing receipt from your mReceipt vault.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _attachNewReceiptImage();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.amber,
                    foregroundColor: const Color(0xFF0F172A),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.add_a_photo_rounded, size: 18),
                  label: const Text(
                    'Upload New Receipt Photo',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'OR LINK EXISTING mRECEIPT (${receipts.length})',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 8),
                if (receipts.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'No receipts in mReceipt yet — upload a receipt photo above.',
                      style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: receipts.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final rec = receipts[idx];
                        final amountLabel = rec.totalAmount > 0
                            ? '${rec.currency} ${rec.totalAmount.toStringAsFixed(2)}'
                            : '';
                        return InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () async {
                            Navigator.pop(ctx);
                            await _linkExistingReceipt(rec);
                          },
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceElevated.withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.borderSubtle),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: AppColors.amber.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Icon(
                                    Icons.receipt_long_rounded,
                                    size: 16,
                                    color: AppColors.amber,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        rec.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                      Text(
                                        [
                                          if (rec.merchant.isNotEmpty) rec.merchant,
                                          DateFormat('MMM d, yyyy').format(rec.purchasedAt),
                                        ].join(' · '),
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (amountLabel.isNotEmpty)
                                  Text(
                                    amountLabel,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.amber,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _linkExistingReceipt(ReceiptModel rec) async {
    final cur = _task;
    if (cur == null) return;
    final data = cur.shoppingListData;
    final label = rec.merchant.isNotEmpty
        ? '${rec.title} (${rec.merchant})'
        : rec.title;
    final nextData = data.copyWith(
      receiptId: rec.id,
      receiptTitle: label,
      receiptBlobHash: rec.blobHash,
    );
    await _persistListData(cur, nextData, includeBlobs: true);
    await _resolveListAttachmentFiles(nextData);
  }

  Future<void> _attachNewReceiptImage() async {
    final cur = _task;
    if (cur == null) return;
    try {
      final pickedFiles = await FilePicker.pickFiles(type: FileType.image);
      if (pickedFiles.isEmpty) return;
      final path = pickedFiles.first.path;
      if (path == null) return;
      final file = File(path);
      if (!await file.exists()) return;

      final stored = await BlobStorage.instance.storeCompressedImage(file);
      _resolvedBlobFiles[stored.hash] = File(stored.path);

      final data = cur.shoppingListData;
      final now = DateTime.now();
      final totalForReceipt =
          data.foundTotal > 0 ? data.foundTotal : data.activeTotal;
      final receipt = ReceiptModel(
        id: _uuid.v4(),
        title: '${cur.title} Receipt',
        merchant: '',
        groupName: 'Groceries',
        totalAmount: totalForReceipt,
        currency: data.currency.symbol,
        blobHash: stored.hash,
        mimeType: 'image/jpeg',
        notes: 'Attached from Shopping List: ${cur.title}',
        purchasedAt: now,
        createdAt: now,
        updatedAt: now,
      );

      await DatabaseHelper.instance.upsertReceipt(
        receipt,
        DeviceIdentity.instance.deviceId,
      );

      final nextData = data.copyWith(
        receiptId: receipt.id,
        receiptTitle: receipt.title,
        receiptBlobHash: stored.hash,
      );
      await _persistListData(cur, nextData, includeBlobs: true);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Receipt attached to list & saved in mReceipt!'),
          backgroundColor: Color(0xFF064E3B),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not attach receipt: $e'),
            backgroundColor: AppColors.rose,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _unlinkReceipt() async {
    final cur = _task;
    if (cur == null) return;
    final data = cur.shoppingListData;
    await _persistListData(cur, data.copyWith(clearReceipt: true));
  }

  Future<void> _openImagePreview(String hash, String title) async {
    var file = _resolvedBlobFiles[hash];
    file ??= await BlobStorage.instance.getBlobFile(hash);
    final exists = file != null && await file.exists();
    if (!mounted) return;
    if (!exists) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Image is syncing from peer — try again in a moment.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    _resolvedBlobFiles[hash] = file;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ImageViewerScreen(file: file!, title: title),
      ),
    );
  }

  Future<void> _deleteWholeTask() async {
    final cur = _task;
    if (cur == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Delete Item', style: TextStyle(fontSize: 16)),
        content: Text('Delete "${cur.title}" permanently?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.rose),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await DatabaseHelper.instance.softDeleteTask(
        cur.id,
        DeviceIdentity.instance.deviceId,
      );
      SyncEngine.instance.notifyLocalMutation();
      SyncEngine.instance.triggerQuickSync();
      if (mounted) Navigator.pop(context, true);
    }
  }

  Future<void> _exportTaskPdf() async {
    await _commitTextFields();
    final cur = _task;
    if (cur == null || !mounted) return;
    final bytes = ZwananePdfGenerator.generateTaskOrListPdf(cur);
    if (!mounted) return;
    await ZwananePdfGenerator.exportAndPresentSheet(
      context: context,
      pdfBytes: bytes,
      rawTitle: cur.title,
      documentKind: cur.isList
          ? 'Shopping List'
          : (cur.isQuickNote ? 'Quick Note' : 'Okum Task'),
    );
  }

  void _openGnreRoom() {
    final cur = _task;
    if (cur == null) return;
    final focusTask = FocusTask(
      id: cur.id,
      title: cur.title,
      docContent: cur.docContent,
      satisfactionPercent: cur.satisfactionPercent,
      status: cur.isCompleted ? 'completed' : 'in_progress',
      createdAt: cur.createdAt,
      updatedAt: cur.updatedAt,
    );
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => FocusRoomScreen(
          task: focusTask,
          onTaskUpdated: () {
            SyncEngine.instance.notifyLocalMutation();
            SyncEngine.instance.triggerQuickSync();
            _loadTask();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final task = _task;
    final modeColor = task == null
        ? AppColors.okumPurple
        : (task.isList
            ? AppColors.gold
            : (task.isQuickNote ? AppColors.cyan : AppColors.mint));

    return PopScope(
      onPopInvokedWithResult: (didPop, _) async {
        await _commitTextFields();
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          titleSpacing: 0,
          title: Row(
            children: [
              Flexible(
                child: Text(
                  task == null
                      ? 'Item'
                      : (task.isList
                          ? 'Shopping List'
                          : (task.isQuickNote ? 'Quick Note' : 'Task Workspace')),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              if (_lastSavedAt != null) ...[
                const SizedBox(width: 8),
                Text(
                  'Saved ${DateFormat('HH:mm').format(_lastSavedAt!)}',
                  style: const TextStyle(fontSize: 11, color: AppColors.mint),
                ),
              ],
            ],
          ),
          actions: [
            if (task != null)
              IconButton(
                tooltip: 'Share / Print PDF',
                icon: const Icon(Icons.picture_as_pdf_rounded, color: AppColors.amber),
                onPressed: _exportTaskPdf,
              ),
            if (task != null)
              IconButton(
                tooltip: 'Delete',
                icon: const Icon(Icons.delete_outline_rounded, color: AppColors.rose),
                onPressed: _deleteWholeTask,
              ),
            const ThemeToggleButton(),
            const SizedBox(width: 12),
          ],
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : task == null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.inbox_outlined, size: 40, color: AppColors.textMuted),
                        const SizedBox(height: 10),
                        Text(
                          'This item was deleted or is unavailable.',
                          style: TextStyle(color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  )
                : SafeArea(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 820),
                        child: task.isList
                            ? _buildListDetailBody(task, modeColor)
                            : _buildTaskNoteDetailBody(task, modeColor),
                      ),
                    ),
                  ),
      ),
    );
  }

  // ============================================================================
  // SPACIOUS UPGRADED SHOPPING LIST WORKSPACE
  // ============================================================================

  Widget _buildListDetailBody(TaskModel task, Color accent) {
    final data = task.shoppingListData;
    final items = data.items;
    final doneCount = data.doneCount;
    final oosCount = data.unavailableCount;
    final pendingCount = data.pendingCount;
    final total = items.length;
    final resolvedCount = doneCount + oosCount;
    final progress = total == 0 ? 0.0 : resolvedCount / total;
    final allDone = total > 0 && doneCount == total;
    final isClosed = task.isListClosed;
    final currency = data.currency;
    final dateFmt = DateFormat('MMM d, yyyy · HH:mm');

    final String statusLabel;
    final Color statusColor;
    if (isClosed) {
      statusLabel = oosCount > 0
          ? 'Closed · $doneCount found · $oosCount out of stock'
          : 'Closed · $doneCount of $total found';
      statusColor = AppColors.mint;
    } else if (oosCount > 0) {
      statusLabel = '$doneCount found · $oosCount out of stock · $pendingCount left';
      statusColor = accent;
    } else if (allDone) {
      statusLabel = 'All $total bought ✓';
      statusColor = AppColors.mint;
    } else {
      statusLabel = '$doneCount of $total items done';
      statusColor = accent;
    }

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
            children: [
              // 1. Spacious Title, Metadata, Progress & Close/Reopen Header Card
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: (isClosed ? AppColors.mint : accent).withValues(alpha: 0.36),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _titleController,
                            onChanged: (_) => _scheduleTextSave(),
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: AppColors.textPrimary,
                            ),
                            decoration: const InputDecoration(
                              hintText: 'List Name...',
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              contentPadding: EdgeInsets.zero,
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        OutlinedButton.icon(
                          key: const Key('list_close_toggle_btn'),
                          onPressed: _toggleCloseList,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: isClosed ? AppColors.amber : AppColors.mint,
                            side: BorderSide(
                              color: (isClosed ? AppColors.amber : AppColors.mint)
                                  .withValues(alpha: 0.45),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: Icon(
                            isClosed
                                ? Icons.lock_open_rounded
                                : Icons.task_alt_rounded,
                            size: 16,
                          ),
                          label: Text(
                            isClosed ? 'Reopen List' : 'Close List',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Clean Metadata Strip: Date Created + Date Last Modified (+ Closed)
                    Wrap(
                      spacing: 14,
                      runSpacing: 6,
                      children: [
                        _metaStamp(
                          Icons.calendar_today_outlined,
                          'Created ${dateFmt.format(task.createdAt)}',
                        ),
                        _metaStamp(
                          Icons.update_rounded,
                          'Modified ${dateFmt.format(task.updatedAt)}',
                        ),
                        if (data.closedAt != null)
                          _metaStamp(
                            Icons.lock_clock_outlined,
                            'Closed ${dateFmt.format(data.closedAt!)}',
                            color: AppColors.mint,
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Status Pill + Quick List Actions
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            statusLabel,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: statusColor,
                            ),
                          ),
                        ),
                        if (!isClosed && doneCount > 0)
                          TextButton(
                            onPressed: () async {
                              final remaining =
                                  items.where((c) => !c.isDone).toList();
                              await _persistListData(
                                task,
                                data.copyWith(items: remaining),
                                isCompletedOverride: false,
                              );
                            },
                            child: const Text(
                              'Clear Found',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        if (!isClosed && (doneCount > 0 || oosCount > 0))
                          TextButton(
                            onPressed: () async {
                              final reset = items
                                  .map(
                                    (c) => c.copyWith(
                                      status: ChecklistItemStatus.pending,
                                    ),
                                  )
                                  .toList();
                              await _persistListData(
                                task,
                                data.copyWith(items: reset),
                                isCompletedOverride: false,
                              );
                            },
                            child: const Text(
                              'Reset All',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                      ],
                    ),

                    if (total > 0) ...[
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 6,
                          backgroundColor: AppColors.surfaceElevated,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            (allDone || isClosed) ? AppColors.mint : accent,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 2. Compact & Breathable Currency + Auto-Total Strip
              _buildCurrencyAndTotalsCard(data, currency, accent),
              const SizedBox(height: 18),

              // 3. Checklist Items Section Header (immediately visible on screen!)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'LIST ITEMS',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                            color: AppColors.textMuted,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '($total)',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      'Tap price to edit · × if out of stock',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              if (items.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 20),
                  decoration: BoxDecoration(
                    color: AppColors.surface.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.borderSubtle),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        Icons.shopping_bag_outlined,
                        size: 32,
                        color: AppColors.textMuted,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Your list is empty — add items below with optional prices.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                )
              else
                ...items.map(
                  (ci) => _buildChecklistItemRow(
                    ci,
                    currency: currency,
                    accent: accent,
                    isListClosed: isClosed,
                  ),
                ),

              const SizedBox(height: 14),

              // 4. Photos (Max 2) & Linked Receipt Card (generous breathing room below items)
              _buildPhotosAndReceiptCard(data, accent),

              if (isClosed) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.mint.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AppColors.mint.withValues(alpha: 0.30),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.verified_rounded,
                        size: 20,
                        color: AppColors.mint,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'This list is closed. Reopen anytime to add more items or edit prices.',
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.35,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),

        // 5. Sticky Spacious Bottom Adder (shown while list is open)
        if (!isClosed)
          Container(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
            decoration: BoxDecoration(
              color: AppColors.background,
              border: Border(top: BorderSide(color: AppColors.borderSubtle)),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: accent.withValues(alpha: 0.42)),
              ),
              child: Row(
                children: [
                  Icon(Icons.add_shopping_cart_rounded, size: 18, color: accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      key: const Key('list_new_item_field'),
                      controller: _newItemController,
                      focusNode: _newItemFocus,
                      onSubmitted: (_) => _addChecklistItem(),
                      textInputAction: TextInputAction.send,
                      style: TextStyle(fontSize: 14, color: AppColors.textPrimary),
                      decoration: const InputDecoration(
                        hintText: 'Add item...',
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        contentPadding: EdgeInsets.symmetric(vertical: 10),
                        isDense: true,
                      ),
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 22,
                    margin: const EdgeInsets.symmetric(horizontal: 8),
                    color: AppColors.borderSubtle,
                  ),
                  SizedBox(
                    width: 88,
                    child: TextField(
                      key: const Key('list_new_item_price_field'),
                      controller: _newPriceController,
                      onSubmitted: (_) => _addChecklistItem(),
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                      ],
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                      decoration: InputDecoration(
                        prefixText: '${currency.symbol} ',
                        prefixStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: accent,
                        ),
                        hintText: '0.00',
                        hintStyle: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textMuted,
                        ),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        contentPadding: const EdgeInsets.symmetric(vertical: 10),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  ElevatedButton(
                    key: const Key('list_add_item_btn'),
                    onPressed: _addChecklistItem,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 11,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'Add',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _metaStamp(IconData icon, String label, {Color? color}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12.5, color: color ?? AppColors.textMuted),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: color ?? AppColors.textMuted,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCurrencyAndTotalsCard(
    ShoppingListData data,
    ListCurrency currency,
    Color accent,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.payments_outlined, size: 16, color: accent),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      'Currency & Totals',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: ListCurrency.values.map((c) {
                  final selected = currency == c;
                  return InkWell(
                    key: Key('list_currency_${c.code}'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _setCurrency(c),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? accent.withValues(alpha: 0.18)
                            : AppColors.surfaceElevated.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected ? accent : AppColors.borderSubtle,
                        ),
                      ),
                      child: Text(
                        c == ListCurrency.usd
                            ? 'USD (\$)'
                            : (c == ListCurrency.zar ? 'Rand (R)' : 'ZWG'),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                          color: selected ? accent : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _totalTile(
                  label: 'Found / Spent',
                  value: currency.format(data.foundTotal),
                  color: AppColors.mint,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _totalTile(
                  label: 'Remaining',
                  value: currency.format(data.pendingTotal),
                  color: accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _totalTile(
                  label: 'Est. Total',
                  value: currency.format(data.activeTotal),
                  color: AppColors.cyan,
                ),
              ),
            ],
          ),
          if (data.unavailableCount > 0) ...[
            const SizedBox(height: 10),
            Text(
              '${data.unavailableCount} out-of-stock item${data.unavailableCount == 1 ? "" : "s"} excluded from totals'
              '${data.unavailableTotal > 0 ? " (${currency.format(data.unavailableTotal)} skipped)" : ""}.',
              style: TextStyle(
                fontSize: 11,
                color: AppColors.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _totalTile({
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhotosAndReceiptCard(ShoppingListData data, Color accent) {
    final photoCount = data.imageHashes.length;
    final hasReceipt = data.hasLinkedReceipt;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.photo_library_outlined,
                    size: 17,
                    color: AppColors.okumPurpleLight,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Photos & Receipt',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.okumPurple.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      '$photoCount/${TaskModel.maxListImages}',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.okumPurpleLight,
                      ),
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    key: const Key('list_attach_photo_btn'),
                    onPressed: (_isAddingPhoto || photoCount >= TaskModel.maxListImages)
                        ? null
                        : _pickAndAttachListPhotos,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.okumPurpleLight,
                      side: BorderSide(
                        color: AppColors.okumPurple.withValues(alpha: 0.4),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 7,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.add_photo_alternate_outlined, size: 15),
                    label: Text(
                      photoCount >= TaskModel.maxListImages
                          ? 'Photos Full (2/2)'
                          : 'Attach Photo',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    key: const Key('list_attach_receipt_btn'),
                    onPressed: _showAttachReceiptSheet,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.amber,
                      side: BorderSide(
                        color: AppColors.amber.withValues(alpha: 0.45),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 7,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.receipt_long_rounded, size: 15),
                    label: Text(
                      hasReceipt ? 'Change Receipt' : 'Attach Receipt',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),

          if (photoCount > 0) ...[
            const SizedBox(height: 14),
            Row(
              children: data.imageHashes.asMap().entries.map((entry) {
                final idx = entry.key;
                final hash = entry.value;
                final file = _resolvedBlobFiles[hash];
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: idx == 0 && photoCount > 1 ? 12 : 0),
                    child: GestureDetector(
                      onTap: () => _openImagePreview(hash, 'List Photo ${idx + 1}'),
                      child: Stack(
                        children: [
                          Container(
                            height: 126,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: AppColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: AppColors.borderSubtle),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: file != null && file.existsSync()
                                ? Image.file(file, fit: BoxFit.cover)
                                : Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.image_outlined,
                                          size: 26,
                                          color: AppColors.textMuted,
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          'Photo ${idx + 1}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: AppColors.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                          ),
                          Positioned(
                            top: 6,
                            right: 6,
                            child: InkWell(
                              onTap: () => _removeListPhoto(hash),
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.65),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.close_rounded,
                                  size: 14,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],

          if (hasReceipt) ...[
            const SizedBox(height: 14),
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () {
                if (data.receiptBlobHash != null &&
                    data.receiptBlobHash!.isNotEmpty) {
                  _openImagePreview(
                    data.receiptBlobHash!,
                    data.receiptTitle ?? 'Linked Receipt',
                  );
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                decoration: BoxDecoration(
                  color: AppColors.amber.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppColors.amber.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.amber.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.receipt_long_rounded,
                        size: 18,
                        color: AppColors.amber,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'LINKED RECEIPT',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                              color: AppColors.amber,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            data.receiptTitle ?? 'Receipt attached',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Unlink Receipt',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.link_off_rounded,
                        size: 17,
                        color: AppColors.textMuted,
                      ),
                      onPressed: _unlinkReceipt,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildChecklistItemRow(
    ChecklistItem ci, {
    required ListCurrency currency,
    required Color accent,
    required bool isListClosed,
  }) {
    final isDone = ci.isDone;
    final isOos = ci.isUnavailable;

    final Color borderColor = isOos
        ? AppColors.rose.withValues(alpha: 0.35)
        : (isDone ? AppColors.mint.withValues(alpha: 0.30) : AppColors.border);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: isOos
            ? AppColors.rose.withValues(alpha: 0.05)
            : AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _toggleChecklistItem(ci),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
            child: Row(
              children: [
                // Left Status Indicator: Pending box / Mint Check / Rose X (Out of Stock)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    color: isDone
                        ? AppColors.mint
                        : (isOos
                            ? AppColors.rose.withValues(alpha: 0.18)
                            : AppColors.surfaceElevated),
                    border: Border.all(
                      color: isDone
                          ? AppColors.mint
                          : (isOos
                              ? AppColors.rose
                              : accent.withValues(alpha: 0.55)),
                      width: 1.5,
                    ),
                  ),
                  child: isDone
                      ? const Icon(Icons.check_rounded, size: 17, color: Colors.white)
                      : (isOos
                          ? const Icon(Icons.close_rounded, size: 17, color: AppColors.rose)
                          : null),
                ),
                const SizedBox(width: 14),

                // Item Name + Subtle Out-of-Stock Pill
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ci.title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: (isDone || isOos)
                              ? AppColors.textMuted
                              : AppColors.textPrimary,
                          decoration: (isDone || isOos)
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      if (isOos) ...[
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.rose.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'OUT OF STOCK ×',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                              color: AppColors.rose,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),

                // Neat Price Pill (tap to edit or set price)
                InkWell(
                  key: Key('list_item_price_${ci.id}'),
                  borderRadius: BorderRadius.circular(9),
                  onTap: () => _editChecklistItemDialog(ci),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: ci.hasPrice
                          ? (isOos
                              ? AppColors.surfaceElevated
                              : (isDone ? AppColors.mint : accent)
                                  .withValues(alpha: 0.13))
                          : AppColors.surfaceElevated.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: ci.hasPrice
                            ? (isOos
                                ? AppColors.borderSubtle
                                : (isDone ? AppColors.mint : accent)
                                    .withValues(alpha: 0.35))
                            : AppColors.borderSubtle,
                      ),
                    ),
                    child: Text(
                      ci.hasPrice
                          ? currency.format(ci.price!)
                          : '+ ${currency.symbol}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        decoration: isOos ? TextDecoration.lineThrough : null,
                        color: ci.hasPrice
                            ? (isOos
                                ? AppColors.textMuted
                                : (isDone ? AppColors.mint : accent))
                            : AppColors.textMuted,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),

                // 1-Tap Out-of-Stock (×) Toggle
                IconButton(
                  key: Key('list_item_oos_${ci.id}'),
                  tooltip: isOos
                      ? 'Restore Item (Available)'
                      : 'Mark Out of Stock / Not Found (×)',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                  icon: Icon(
                    isOos ? Icons.undo_rounded : Icons.block_rounded,
                    size: 17,
                    color: isOos ? AppColors.amber : AppColors.rose.withValues(alpha: 0.78),
                  ),
                  onPressed: () => _toggleItemUnavailable(ci),
                ),

                // Clean Overflow Menu (keeps every row airy)
                PopupMenuButton<String>(
                  tooltip: 'Item options',
                  padding: EdgeInsets.zero,
                  iconSize: 18,
                  icon: Icon(Icons.more_vert_rounded, color: AppColors.textMuted),
                  color: AppColors.surface,
                  onSelected: (action) {
                    if (action == 'edit') _editChecklistItemDialog(ci);
                    if (action == 'toggle') _toggleChecklistItem(ci);
                    if (action == 'oos') _toggleItemUnavailable(ci);
                    if (action == 'delete') _deleteChecklistItem(ci);
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'edit',
                      child: Row(
                        children: [
                          Icon(Icons.edit_outlined, size: 15),
                          SizedBox(width: 8),
                          Text('Edit Name & Price', style: TextStyle(fontSize: 12.5)),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'oos',
                      child: Row(
                        children: [
                          Icon(
                            isOos ? Icons.undo_rounded : Icons.block_rounded,
                            size: 15,
                            color: AppColors.rose,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            isOos ? 'Mark Available' : 'Mark Out of Stock (×)',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(Icons.delete_outline_rounded, size: 15, color: AppColors.rose),
                          SizedBox(width: 8),
                          Text(
                            'Remove Item',
                            style: TextStyle(fontSize: 12.5, color: AppColors.rose),
                          ),
                        ],
                      ),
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

  // ============================================================================
  // TASK / QUICK NOTE DETAIL BODY (UNCHANGED)
  // ============================================================================

  Widget _buildTaskNoteDetailBody(TaskModel task, Color accent) {
    final tags = OkumScreen.extractTags(
      '${_titleController.text} ${_descController.text}',
    );
    final gnreCount = task.gnreImageHashes.length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      children: [
        // Top Status + Type Bar
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (!task.isQuickNote)
              InkWell(
                onTap: () => _persist(
                  task.copyWith(
                    isCompleted: !task.isCompleted,
                    updatedAt: DateTime.now(),
                  ),
                ),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: task.isCompleted
                        ? AppColors.mint.withValues(alpha: 0.16)
                        : AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: task.isCompleted ? AppColors.mint : AppColors.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        task.isCompleted
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 16,
                        color: task.isCompleted ? AppColors.mint : AppColors.textMuted,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        task.isCompleted ? 'Completed' : 'Mark Done',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: task.isCompleted
                              ? AppColors.mint
                              : AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            for (final pr in ['high', 'medium', 'low'])
              InkWell(
                onTap: () => _persist(
                  task.copyWith(priority: pr, updatedAt: DateTime.now()),
                ),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: task.priority == pr
                        ? _priorityColor(pr).withValues(alpha: 0.16)
                        : AppColors.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: task.priority == pr ? _priorityColor(pr) : AppColors.border,
                    ),
                  ),
                  child: Text(
                    pr.toUpperCase(),
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: task.priority == pr
                          ? _priorityColor(pr)
                          : AppColors.textMuted,
                    ),
                  ),
                ),
              ),
            InkWell(
              onTap: _openGnreRoom,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: AppColors.okumPurple.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColors.okumPurple.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.gps_fixed_rounded,
                      size: 14,
                      color: AppColors.okumPurpleLight,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      gnreCount > 0 ? 'GNRE ($gnreCount/4)' : 'GNRE Photos',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.okumPurpleLight,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Due Date Controls
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Icon(Icons.event_rounded, size: 16, color: AppColors.textMuted),
            Text(
              task.dueDate != null
                  ? DateFormat('EEE, MMM d • h:mm a').format(task.dueDate!)
                  : 'No due date',
              style: TextStyle(
                fontSize: 12,
                color: task.dueDate != null ? AppColors.mint : AppColors.textMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
            TextButton(
              onPressed: () {
                final now = DateTime.now();
                _persist(
                  task.copyWith(
                    dueDate: DateTime(now.year, now.month, now.day, 20, 0),
                    updatedAt: now,
                  ),
                );
              },
              child: const Text('Today', style: TextStyle(fontSize: 11.5)),
            ),
            TextButton(
              onPressed: () {
                final tom = DateTime.now().add(const Duration(days: 1));
                _persist(
                  task.copyWith(
                    dueDate: DateTime(tom.year, tom.month, tom.day, 18, 0),
                    updatedAt: DateTime.now(),
                  ),
                );
              },
              child: const Text('Tomorrow', style: TextStyle(fontSize: 11.5)),
            ),
            TextButton(
              onPressed: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: task.dueDate ?? DateTime.now(),
                  firstDate: DateTime.now().subtract(const Duration(days: 30)),
                  lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
                );
                if (picked != null && mounted) {
                  await _persist(
                    task.copyWith(
                      dueDate: DateTime(picked.year, picked.month, picked.day, 18, 0),
                      updatedAt: DateTime.now(),
                    ),
                  );
                }
              },
              child: const Text('Pick Date', style: TextStyle(fontSize: 11.5)),
            ),
            if (task.dueDate != null)
              TextButton(
                onPressed: () => _persist(
                  TaskModel(
                    id: task.id,
                    title: task.title,
                    description: task.description,
                    isCompleted: task.isCompleted,
                    isQuickNote: task.isQuickNote,
                    priority: task.priority,
                    dueDate: null,
                    docContent: task.docContent,
                    satisfactionPercent: task.satisfactionPercent,
                    createdAt: task.createdAt,
                    updatedAt: DateTime.now(),
                  ),
                ),
                child: const Text('Clear', style: TextStyle(fontSize: 11.5)),
              ),
          ],
        ),
        const SizedBox(height: 12),

        // Main Title & Notes Card
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _titleController,
                      onChanged: (_) => _scheduleTextSave(),
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Title...',
                        hintStyle: TextStyle(color: AppColors.textMuted),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        contentPadding: EdgeInsets.zero,
                        isDense: true,
                      ),
                    ),
                  ),
                  if (_hasDescMarkdown && !_isDescCleanView) ...[
                    const SizedBox(width: 4),
                    Tooltip(
                      message: 'Tidy AI Paste Formatting',
                      child: InkWell(
                        onTap: _tidyDescAiPaste,
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: AppColors.mint.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppColors.mint.withValues(alpha: 0.35),
                            ),
                          ),
                          child: const Icon(
                            Icons.cleaning_services_rounded,
                            size: 14,
                            color: AppColors.mint,
                          ),
                        ),
                      ),
                    ),
                  ],
                  // Smart Auto-Detected Edit / Done pill (ONLY visible when AI Markdown was caught!)
                  if (_hasDescMarkdown) ...[
                    const SizedBox(width: 8),
                    InkWell(
                      key: const Key('okum_markdown_mode_toggle'),
                      onTap: () {
                        if (_isDescCleanView) {
                          _enterDescEditMode();
                        } else {
                          _enterDescCleanView();
                        }
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: (_isDescCleanView ? accent : AppColors.mint)
                              .withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: (_isDescCleanView ? accent : AppColors.mint)
                                .withValues(alpha: 0.42),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _isDescCleanView
                                  ? Icons.edit_rounded
                                  : Icons.auto_awesome_rounded,
                              size: 13,
                              color: _isDescCleanView ? accent : AppColors.mint,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              _isDescCleanView ? 'Edit' : 'Done',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: _isDescCleanView ? accent : AppColors.mint,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              Divider(height: 1, color: AppColors.borderSubtle),
              if (_showDescAiBanner && !_isDescCleanView) ...[
                const SizedBox(height: 10),
                Container(
                  key: const Key('okum_ai_paste_banner'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: accent.withValues(alpha: 0.28)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.auto_awesome_rounded, size: 14, color: accent),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          'AI Markdown detected — render clean tables & headings?',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      TextButton(
                        style: TextButton.styleFrom(
                          backgroundColor: accent.withValues(alpha: 0.2),
                          foregroundColor: accent,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: _enterDescCleanView,
                        child: const Text(
                          'Render Clean',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      IconButton(
                        icon: Icon(
                          Icons.close_rounded,
                          size: 14,
                          color: AppColors.textMuted,
                        ),
                        onPressed: () =>
                            setState(() => _showDescAiBanner = false),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 22,
                          minHeight: 22,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              if (_isDescCleanView && _hasDescMarkdown)
                ZwananeMarkdownView(
                  key: const Key('okum_markdown_clean_view'),
                  data: _descController.text,
                  variant: ZwananeMarkdownVariant.okumCard,
                  accentColor: accent,
                  onToggleCheckbox: _toggleDescChecklistLine,
                  onRequestEdit: () => _enterDescEditMode(moveCursorToEnd: true),
                  showContinueWritingHint: true,
                )
              else
                TextField(
                  key: const Key('okum_desc_editor_field'),
                  controller: _descController,
                  focusNode: _descFocusNode,
                  onChanged: _onDescChanged,
                  maxLines: null,
                  minLines: 10,
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.55,
                    color: AppColors.textPrimary,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Write details, steps, links, or #tags...',
                    hintStyle: TextStyle(color: AppColors.textMuted),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              if (tags.isNotEmpty) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: tags
                      .map(
                        (t) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.okumPurple.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '#$t',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.okumPurpleLight,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerRight,
          child: Text(
            'Created ${DateFormat('MMM d, yyyy · HH:mm').format(task.createdAt)}  •  Modified ${DateFormat('MMM d, yyyy · HH:mm').format(task.updatedAt)}',
            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
          ),
        ),
      ],
    );
  }

  void _onDescChanged(String value) {
    final detected = ZwananeMarkdownHelper.hasRichMarkdown(value);
    if (detected != _hasDescMarkdown) {
      setState(() {
        if (!_hasDescMarkdown && detected && !_isDescCleanView) {
          _showDescAiBanner = true;
        }
        _hasDescMarkdown = detected;
        if (!detected) {
          _isDescCleanView = false;
          _showDescAiBanner = false;
        }
      });
    }
    _scheduleTextSave();
  }

  void _enterDescEditMode({bool moveCursorToEnd = false}) {
    setState(() {
      _isDescCleanView = false;
      _showDescAiBanner = false;
    });
    if (moveCursorToEnd) {
      _descController.selection = TextSelection.collapsed(
        offset: _descController.text.length,
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _descFocusNode.requestFocus();
    });
  }

  void _enterDescCleanView() {
    setState(() {
      _isDescCleanView = true;
      _showDescAiBanner = false;
    });
  }

  Future<void> _toggleDescChecklistLine(int lineIndex) async {
    final updatedText = ZwananeMarkdownHelper.toggleCheckboxAtLine(
      _descController.text,
      lineIndex,
    );
    if (updatedText == _descController.text) return;
    _descController.text = updatedText;
    setState(() {});
    await _commitTextFields();
  }

  Future<void> _tidyDescAiPaste() async {
    final cleaned = ZwananeMarkdownHelper.tidyAiPaste(_descController.text);
    if (cleaned != _descController.text) {
      _descController.text = cleaned;
      await _commitTextFields();
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tidied AI formatting & table spacing'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  Color _priorityColor(String priority) {
    switch (priority) {
      case 'high':
        return AppColors.rose;
      case 'low':
        return AppColors.cyan;
      default:
        return AppColors.mint;
    }
  }
}
