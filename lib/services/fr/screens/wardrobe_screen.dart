import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/constants.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/models/wardrobe_model.dart';
import '../../../core/p2p/device_identity.dart';
import '../../../core/p2p/sync_engine.dart';
import '../../../core/theme/theme.dart';
import '../widgets/blob_image_view.dart';
import '../widgets/image_picker_button.dart';
import '../widgets/p2p_sync_pill.dart';

class WardrobeScreen extends StatefulWidget {
  const WardrobeScreen({super.key});

  @override
  State<WardrobeScreen> createState() => _WardrobeScreenState();
}

class _WardrobeScreenState extends State<WardrobeScreen> {
  List<WardrobeItem> _items = [];
  bool _isLoading = true;
  String _selectedCategory = 'All';
  final currencyFormat = NumberFormat.currency(symbol: '\$', decimalDigits: 2);
  final dateFormat = DateFormat('MMM yyyy');

  @override
  void initState() {
    super.initState();
    _loadItems();
  }

  Future<void> _loadItems() async {
    setState(() => _isLoading = true);
    final items = await DatabaseHelper.instance.getAllWardrobeItems();
    if (mounted) {
      setState(() {
        _items = items;
        _isLoading = false;
      });
    }
  }

  double get _totalSpentOnClothes {
    return _items.fold(0.0, (sum, i) => sum + i.price);
  }

  List<WardrobeItem> get _filteredItems {
    if (_selectedCategory == 'All') return _items;
    return _items.where((i) => i.category == _selectedCategory).toList();
  }

  void _showAddClothingDialog([WardrobeItem? editItem]) {
    final nameCtrl = TextEditingController(text: editItem?.name ?? '');
    final priceCtrl = TextEditingController(text: editItem != null ? editItem.price.toStringAsFixed(2) : '');
    final storeCtrl = TextEditingController(text: editItem?.storeOrBrand ?? '');
    final notesCtrl = TextEditingController(text: editItem?.notes ?? '');
    String category = editItem?.category ?? AppConstants.wardrobeCategories.first;
    DateTime purchaseDate = editItem?.purchaseDate ?? DateTime.now();
    String photoHash = editItem?.photoHash ?? '';
    int wearCount = editItem?.wearCount ?? 0;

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
                          editItem == null ? 'Track Clothes Bought' : 'Edit Clothing Item',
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
                        hintText: 'e.g. Navy Wool Blazer, White Sneakers',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: category,
                      decoration: const InputDecoration(labelText: 'Category'),
                      dropdownColor: VaultTheme.surfaceElevated,
                      items: AppConstants.wardrobeCategories.map((c) {
                        return DropdownMenuItem(value: c, child: Text(c));
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) setDialogState(() => category = val);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: priceCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Purchase Price (\$)',
                        hintText: '0.00',
                        prefixIcon: Icon(Icons.attach_money, color: VaultTheme.purple),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: storeCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Store / Brand',
                        hintText: 'e.g. Zara, Nike, Thrifted',
                      ),
                    ),
                    const SizedBox(height: 12),
                    ImagePickerField(
                      initialHash: photoHash,
                      label: 'Photo of the Clothing Item',
                      onImageSelected: (hash) => photoHash = hash,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Notes',
                        hintText: 'e.g. For formal occasions only',
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () async {
                              final name = nameCtrl.text.trim();
                              final price = double.tryParse(priceCtrl.text.trim()) ?? 0.0;
                              if (name.isEmpty || price <= 0) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Please enter item name and price')),
                                );
                                return;
                              }

                              final now = DateTime.now();
                              final deviceId = DeviceIdentity.instance.deviceId;

                              if (editItem == null) {
                                final newItem = WardrobeItem(
                                  id: const Uuid().v4(),
                                  name: name,
                                  category: category,
                                  price: price,
                                  purchaseDate: purchaseDate,
                                  storeOrBrand: storeCtrl.text.trim(),
                                  photoHash: photoHash,
                                  wearCount: wearCount,
                                  notes: notesCtrl.text.trim(),
                                  createdAt: now,
                                  updatedAt: now,
                                );
                                await DatabaseHelper.instance.insertWardrobeItem(newItem, deviceId);
                              } else {
                                final updated = editItem.copyWith(
                                  name: name,
                                  category: category,
                                  price: price,
                                  purchaseDate: purchaseDate,
                                  storeOrBrand: storeCtrl.text.trim(),
                                  photoHash: photoHash,
                                  notes: notesCtrl.text.trim(),
                                  updatedAt: now,
                                );
                                await DatabaseHelper.instance.updateWardrobeItem(updated, deviceId);
                              }

                              SyncEngine.instance.syncWithAllOnlinePeers();
                              if (ctx.mounted) Navigator.of(ctx).pop();
                              _loadItems();
                            },
                            child: Text(editItem == null ? 'Add to Wardrobe' : 'Save Changes'),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Wardrobe & Clothes'),
        actions: const [
          P2PSyncPill(),
          SizedBox(width: 16),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddClothingDialog(),
        icon: const Icon(Icons.checkroom),
        label: const Text('Add Clothes'),
      ),
      body: Column(
        children: [
          // Total Spent Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            color: VaultTheme.surface,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('TOTAL APPAREL SPENT (${_items.length} ITEMS)', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 1.1, color: VaultTheme.textSecondary)),
                    const SizedBox(height: 4),
                    Text(
                      currencyFormat.format(_totalSpentOnClothes),
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: VaultTheme.purple),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: VaultTheme.purple.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.dry_cleaning_outlined, color: VaultTheme.purple, size: 22),
                ),
              ],
            ),
          ),

          // Category Filter
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: ['All', ...AppConstants.wardrobeCategories].map((cat) {
                final isSelected = _selectedCategory == cat;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(cat),
                    selected: isSelected,
                    selectedColor: VaultTheme.purple.withValues(alpha: 0.25),
                    checkmarkColor: VaultTheme.purple,
                    labelStyle: TextStyle(
                      color: isSelected ? VaultTheme.purple : VaultTheme.textSecondary,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                      fontSize: 12,
                    ),
                    backgroundColor: VaultTheme.surfaceElevated,
                    onSelected: (_) {
                      setState(() => _selectedCategory = cat);
                    },
                  ),
                );
              }).toList(),
            ),
          ),

          // Wardrobe Grid
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: VaultTheme.emerald))
                : _filteredItems.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.checkroom_outlined, size: 48, color: VaultTheme.textMuted.withValues(alpha: 0.4)),
                            const SizedBox(height: 12),
                            Text('No clothes recorded yet', style: TextStyle(color: VaultTheme.textMuted)),
                            const SizedBox(height: 4),
                            Text('Track clothes to stop overspending and track cost-per-wear', style: TextStyle(fontSize: 12, color: VaultTheme.textMuted)),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _loadItems,
                        color: VaultTheme.emerald,
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final isWide = constraints.maxWidth > 650;
                            return GridView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
                              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: isWide ? 3 : 2,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                                childAspectRatio: isWide ? 0.75 : 0.68,
                              ),
                              itemCount: _filteredItems.length,
                              itemBuilder: (context, index) {
                                final item = _filteredItems[index];

                                return Container(
                                  decoration: BoxDecoration(
                                    color: VaultTheme.surface,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: VaultTheme.border),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      // Image
                                      Expanded(
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            BlobImageView(
                                              blobHash: item.photoHash,
                                              borderRadius: 16,
                                              fallbackIcon: Icons.checkroom,
                                            ),
                                            Positioned(
                                              top: 8,
                                              right: 8,
                                              child: Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                decoration: BoxDecoration(
                                                  color: Colors.black.withValues(alpha: 0.7),
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                                child: Text(
                                                  '${item.wearCount} Wears',
                                                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item.name,
                                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              item.storeOrBrand.isNotEmpty ? item.storeOrBrand : item.category,
                                              style: TextStyle(fontSize: 11, color: VaultTheme.textSecondary),
                                              maxLines: 1,
                                            ),
                                            const SizedBox(height: 6),
                                            Row(
                                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                              children: [
                                                Text(
                                                  currencyFormat.format(item.price),
                                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: VaultTheme.purple),
                                                ),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: VaultTheme.emerald.withValues(alpha: 0.15),
                                                    borderRadius: BorderRadius.circular(6),
                                                  ),
                                                  child: Text(
                                                    '${currencyFormat.format(item.costPerWear)}/wear',
                                                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: VaultTheme.emerald),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 8),
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: OutlinedButton.icon(
                                                    onPressed: () async {
                                                      await DatabaseHelper.instance.incrementWardrobeWear(
                                                        item.id,
                                                        DeviceIdentity.instance.deviceId,
                                                      );
                                                      SyncEngine.instance.syncWithAllOnlinePeers();
                                                      _loadItems();
                                                    },
                                                    icon: const Icon(Icons.add, size: 14),
                                                    label: const Text('+1 Wear', style: TextStyle(fontSize: 11)),
                                                    style: OutlinedButton.styleFrom(
                                                      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                                                    ),
                                                  ),
                                                ),
                                                PopupMenuButton<String>(
                                                  icon: Icon(Icons.more_vert, size: 16, color: VaultTheme.textMuted),
                                                  color: VaultTheme.surfaceElevated,
                                                  onSelected: (val) async {
                                                    if (val == 'edit') {
                                                      _showAddClothingDialog(item);
                                                    } else if (val == 'delete') {
                                                      await DatabaseHelper.instance.deleteWardrobeItem(item.id, DeviceIdentity.instance.deviceId);
                                                      SyncEngine.instance.syncWithAllOnlinePeers();
                                                      _loadItems();
                                                    }
                                                  },
                                                  itemBuilder: (ctx) => [
                                                    const PopupMenuItem(value: 'edit', child: Text('Edit')),
                                                    const PopupMenuItem(value: 'delete', child: Text('Delete', style: TextStyle(color: VaultTheme.danger))),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                );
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
}
