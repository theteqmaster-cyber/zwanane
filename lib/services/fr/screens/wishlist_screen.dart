import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/constants.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/models/wishlist_model.dart';
import '../../../core/p2p/device_identity.dart';
import '../../../core/p2p/sync_engine.dart';
import '../../../core/theme/theme.dart';
import '../widgets/blob_image_view.dart';
import '../widgets/image_picker_button.dart';
import '../widgets/p2p_sync_pill.dart';

class WishlistScreen extends StatefulWidget {
  const WishlistScreen({super.key});

  @override
  State<WishlistScreen> createState() => _WishlistScreenState();
}

class _WishlistScreenState extends State<WishlistScreen> {
  List<WishlistItem> _items = [];
  bool _isLoading = true;
  final currencyFormat = NumberFormat.currency(symbol: '\$', decimalDigits: 2);

  @override
  void initState() {
    super.initState();
    _loadItems();
  }

  Future<void> _loadItems() async {
    setState(() => _isLoading = true);
    final items = await DatabaseHelper.instance.getAllWishlistItems();
    if (mounted) {
      setState(() {
        _items = items;
        _isLoading = false;
      });
    }
  }

  double get _totalTargetValue => _items.fold(0.0, (sum, i) => sum + i.targetPrice);
  double get _totalSavedAmount => _items.fold(0.0, (sum, i) => sum + i.savedAmount);

  void _showAddWishlistDialog([WishlistItem? editItem]) {
    final nameCtrl = TextEditingController(text: editItem?.name ?? '');
    final priceCtrl = TextEditingController(text: editItem != null ? editItem.targetPrice.toStringAsFixed(2) : '');
    final savedCtrl = TextEditingController(text: editItem != null ? editItem.savedAmount.toStringAsFixed(2) : '0');
    final storeCtrl = TextEditingController(text: editItem?.urlOrStore ?? '');
    final notesCtrl = TextEditingController(text: editItem?.notes ?? '');
    String priority = editItem?.priority ?? 'Desire / Want';
    DateTime coolOffStart = editItem?.coolOffStart ?? DateTime.now();
    String photoHash = editItem?.photoHash ?? '';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return Dialog(
            backgroundColor: VaultTheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: VaultTheme.border),
            ),
            insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          editItem == null ? 'Track Purchase Target' : 'Edit Target',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: Icon(Icons.close, color: VaultTheme.textSecondary),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Item Name',
                        hintText: 'e.g. Ergonomic Chair, New Smartphone',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: priceCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Target Price (\$)',
                              hintText: '0.00',
                              prefixIcon: Icon(Icons.attach_money, color: VaultTheme.gold),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: savedCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Saved So Far (\$)',
                              hintText: '0.00',
                              prefixIcon: Icon(Icons.savings, color: VaultTheme.emerald),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: priority,
                      decoration: const InputDecoration(labelText: 'Priority / Urgency'),
                      dropdownColor: VaultTheme.surfaceElevated,
                      items: AppConstants.wishlistPriorities.map((p) {
                        return DropdownMenuItem(value: p, child: Text(p));
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) setDialogState(() => priority = val);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: storeCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Store / Link (Optional)',
                        hintText: 'e.g. Amazon, Local Electronics Store',
                      ),
                    ),
                    const SizedBox(height: 12),
                    ImagePickerField(
                      initialHash: photoHash,
                      label: 'Photo / Mockup of Item',
                      onImageSelected: (hash) => photoHash = hash,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: notesCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Why do I need this?',
                        hintText: 'Prevents impulse buying by articulating real need',
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () async {
                              final name = nameCtrl.text.trim();
                              final targetPrice = double.tryParse(priceCtrl.text.trim()) ?? 0.0;
                              if (name.isEmpty || targetPrice <= 0) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Please enter item name and target price')),
                                );
                                return;
                              }

                              final saved = double.tryParse(savedCtrl.text.trim()) ?? 0.0;
                              final now = DateTime.now();
                              final deviceId = DeviceIdentity.instance.deviceId;

                              if (editItem == null) {
                                final newItem = WishlistItem(
                                  id: const Uuid().v4(),
                                  name: name,
                                  targetPrice: targetPrice,
                                  savedAmount: saved,
                                  priority: priority,
                                  urlOrStore: storeCtrl.text.trim(),
                                  photoHash: photoHash,
                                  coolOffStart: coolOffStart,
                                  notes: notesCtrl.text.trim(),
                                  createdAt: now,
                                  updatedAt: now,
                                );
                                await DatabaseHelper.instance.insertWishlistItem(newItem, deviceId);
                              } else {
                                final updated = editItem.copyWith(
                                  name: name,
                                  targetPrice: targetPrice,
                                  savedAmount: saved,
                                  priority: priority,
                                  urlOrStore: storeCtrl.text.trim(),
                                  photoHash: photoHash,
                                  notes: notesCtrl.text.trim(),
                                  updatedAt: now,
                                );
                                await DatabaseHelper.instance.updateWishlistItem(updated, deviceId);
                              }

                              SyncEngine.instance.syncWithAllOnlinePeers();
                              if (ctx.mounted) Navigator.of(ctx).pop();
                              _loadItems();
                            },
                            child: Text(editItem == null ? 'Add to Wishlist' : 'Save Changes'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _showAddSavingsDialog(WishlistItem item) {
    final amountCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: VaultTheme.surface,
        title: Text('Allocate Savings: ${item.name}', style: const TextStyle(fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Current Saved: ${currencyFormat.format(item.savedAmount)} of ${currencyFormat.format(item.targetPrice)}',
              style: TextStyle(fontSize: 12, color: VaultTheme.textSecondary),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: amountCtrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Add Savings Amount (\$)',
                prefixIcon: Icon(Icons.attach_money, color: VaultTheme.emerald),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final added = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
              if (added <= 0) return;

              final newTotal = item.savedAmount + added;
              await DatabaseHelper.instance.updateWishlistSavings(
                item.id,
                newTotal,
                DeviceIdentity.instance.deviceId,
              );
              SyncEngine.instance.syncWithAllOnlinePeers();
              if (ctx.mounted) Navigator.of(ctx).pop();
              _loadItems();
            },
            child: const Text('Add Savings'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Things I Want to Buy (Wishlist)'),
        actions: const [
          P2PSyncPill(),
          SizedBox(width: 16),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddWishlistDialog(),
        icon: const Icon(Icons.favorite_border),
        label: const Text('Add Target'),
      ),
      body: Column(
        children: [
          // Wishlist Savings Summary Banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            color: VaultTheme.surface,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('TOTAL SAVED / TOTAL GOALS', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 1.1, color: VaultTheme.textSecondary)),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          currencyFormat.format(_totalSavedAmount),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: VaultTheme.emerald),
                        ),
                        Text(' saved of ', style: TextStyle(fontSize: 12, color: VaultTheme.textSecondary)),
                        Text(
                          currencyFormat.format(_totalTargetValue),
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: VaultTheme.gold),
                        ),
                      ],
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: VaultTheme.gold.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.hourglass_bottom, color: VaultTheme.gold, size: 22),
                ),
              ],
            ),
          ),

          // Wishlist Items List
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: VaultTheme.emerald))
                : _items.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.favorite_border_outlined, size: 48, color: VaultTheme.textMuted.withValues(alpha: 0.4)),
                            const SizedBox(height: 12),
                            Text('No purchase targets set', style: TextStyle(color: VaultTheme.textMuted)),
                            const SizedBox(height: 4),
                            Text('Add things you want to buy to enforce the 30-day impulse rule and save up', style: TextStyle(fontSize: 12, color: VaultTheme.textMuted), textAlign: TextAlign.center),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _loadItems,
                        color: VaultTheme.emerald,
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
                          itemCount: _items.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                            final item = _items[index];
                            final progress = item.savingsProgress;
                            final daysLeft = item.coolOffDaysRemaining;

                            return Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: VaultTheme.surface,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: VaultTheme.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      if (item.photoHash.isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.only(right: 12),
                                          child: BlobImageView(
                                            blobHash: item.photoHash,
                                            width: 56,
                                            height: 56,
                                            borderRadius: 10,
                                          ),
                                        ),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    item.name,
                                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                                  ),
                                                ),
                                                Text(
                                                  currencyFormat.format(item.targetPrice),
                                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: VaultTheme.gold),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            Row(
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: VaultTheme.surfaceHighlight,
                                                    borderRadius: BorderRadius.circular(4),
                                                  ),
                                                  child: Text(
                                                    item.priority,
                                                    style: TextStyle(fontSize: 10, color: VaultTheme.textSecondary),
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                if (daysLeft > 0)
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: VaultTheme.blue.withValues(alpha: 0.15),
                                                      borderRadius: BorderRadius.circular(4),
                                                    ),
                                                    child: Text(
                                                      '$daysLeft days cool-off',
                                                      style: const TextStyle(fontSize: 10, color: VaultTheme.blue, fontWeight: FontWeight.bold),
                                                    ),
                                                  )
                                                else
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: VaultTheme.emerald.withValues(alpha: 0.15),
                                                      borderRadius: BorderRadius.circular(4),
                                                    ),
                                                    child: const Text(
                                                      'Ready to buy',
                                                      style: TextStyle(fontSize: 10, color: VaultTheme.emerald, fontWeight: FontWeight.bold),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  // Progress Bar
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: LinearProgressIndicator(
                                      value: progress,
                                      minHeight: 8,
                                      backgroundColor: VaultTheme.surfaceElevated,
                                      color: progress >= 1.0 ? VaultTheme.emerald : VaultTheme.gold,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Saved: ${currencyFormat.format(item.savedAmount)} (${(progress * 100).toStringAsFixed(0)}%)',
                                        style: TextStyle(fontSize: 11, color: VaultTheme.textSecondary),
                                      ),
                                      Text(
                                        'Remaining: ${currencyFormat.format((item.targetPrice - item.savedAmount).clamp(0.0, double.infinity))}',
                                        style: TextStyle(fontSize: 11, color: VaultTheme.textSecondary),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      ElevatedButton.icon(
                                        onPressed: () => _showAddSavingsDialog(item),
                                        icon: const Icon(Icons.add, size: 14),
                                        label: const Text('Add Savings'),
                                        style: ElevatedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                          textStyle: const TextStyle(fontSize: 11),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      IconButton(
                                        icon: Icon(Icons.edit_outlined, size: 18, color: VaultTheme.textSecondary),
                                        onPressed: () => _showAddWishlistDialog(item),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.delete_outline, size: 18, color: VaultTheme.danger),
                                        onPressed: () async {
                                          await DatabaseHelper.instance.deleteWishlistItem(item.id, DeviceIdentity.instance.deviceId);
                                          SyncEngine.instance.syncWithAllOnlinePeers();
                                          _loadItems();
                                        },
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}
