import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/constants.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/models/grocery_model.dart';
import '../../../core/p2p/device_identity.dart';
import '../../../core/p2p/sync_engine.dart';
import '../../../core/theme/theme.dart';
import '../widgets/blob_image_view.dart';
import '../widgets/image_picker_button.dart';
import '../widgets/p2p_sync_pill.dart';

class GroceriesScreen extends StatefulWidget {
  const GroceriesScreen({super.key});

  @override
  State<GroceriesScreen> createState() => _GroceriesScreenState();
}

class _GroceriesScreenState extends State<GroceriesScreen> {
  List<GroceryItem> _items = [];
  bool _isLoading = true;
  String _selectedCategory = 'All';
  final currencyFormat = NumberFormat.currency(symbol: '\$', decimalDigits: 2);

  @override
  void initState() {
    super.initState();
    _loadItems();
  }

  Future<void> _loadItems() async {
    setState(() => _isLoading = true);
    final items = await DatabaseHelper.instance.getAllGroceryItems();
    if (mounted) {
      setState(() {
        _items = items;
        _isLoading = false;
      });
    }
  }

  double get _spentTotal {
    return _items.where((i) => i.isBought).fold(0.0, (sum, i) => sum + i.effectiveCost);
  }

  double get _estimatedPendingTotal {
    return _items.where((i) => !i.isBought).fold(0.0, (sum, i) => sum + i.estimatedPrice);
  }

  double get _grandTotal => _spentTotal + _estimatedPendingTotal;

  List<GroceryItem> get _filteredItems {
    if (_selectedCategory == 'All') return _items;
    return _items.where((i) => i.category == _selectedCategory).toList();
  }

  void _showAddGroceryDialog([GroceryItem? editItem]) {
    final nameCtrl = TextEditingController(text: editItem?.name ?? '');
    final qtyCtrl = TextEditingController(text: editItem != null ? editItem.quantity.toString() : '1');
    final unitCtrl = TextEditingController(text: editItem?.unit ?? 'items');
    final estPriceCtrl = TextEditingController(text: editItem != null && editItem.estimatedPrice > 0 ? editItem.estimatedPrice.toStringAsFixed(2) : '');
    final storeCtrl = TextEditingController(text: editItem?.storeTag ?? '');
    final notesCtrl = TextEditingController(text: editItem?.notes ?? '');
    String category = editItem?.category ?? AppConstants.groceryCategories.first;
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
                          editItem == null ? 'Add Grocery Item' : 'Edit Item',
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
                        hintText: 'e.g. Fresh Milk, Brown Rice, Apples',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: category,
                      decoration: const InputDecoration(labelText: 'Category'),
                      dropdownColor: VaultTheme.surfaceElevated,
                      items: AppConstants.groceryCategories.map((c) {
                        return DropdownMenuItem(value: c, child: Text(c));
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) setDialogState(() => category = val);
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: qtyCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(labelText: 'Quantity', hintText: '1'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: unitCtrl,
                            decoration: const InputDecoration(labelText: 'Unit', hintText: 'kg, pack, L'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: estPriceCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(labelText: 'Est. Price (\$)', hintText: '0.00'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: storeCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Store / Market (Optional)',
                        hintText: 'e.g. OK Supermarket, Farmers Market',
                      ),
                    ),
                    const SizedBox(height: 12),
                    ImagePickerField(
                      initialHash: photoHash,
                      label: 'Brand / Packaging Photo (Optional)',
                      onImageSelected: (hash) {
                        photoHash = hash;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Notes',
                        hintText: 'e.g. Get the low-fat version',
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () async {
                              final name = nameCtrl.text.trim();
                              if (name.isEmpty) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Please enter an item name')),
                                );
                                return;
                              }

                              final qty = double.tryParse(qtyCtrl.text.trim()) ?? 1.0;
                              final estPrice = double.tryParse(estPriceCtrl.text.trim()) ?? 0.0;
                              final now = DateTime.now();
                              final deviceId = DeviceIdentity.instance.deviceId;

                              if (editItem == null) {
                                final newItem = GroceryItem(
                                  id: const Uuid().v4(),
                                  name: name,
                                  category: category,
                                  quantity: qty,
                                  unit: unitCtrl.text.trim(),
                                  estimatedPrice: estPrice,
                                  storeTag: storeCtrl.text.trim(),
                                  photoHash: photoHash,
                                  notes: notesCtrl.text.trim(),
                                  createdAt: now,
                                  updatedAt: now,
                                );
                                await DatabaseHelper.instance.insertGroceryItem(newItem, deviceId);
                              } else {
                                final updated = editItem.copyWith(
                                  name: name,
                                  category: category,
                                  quantity: qty,
                                  unit: unitCtrl.text.trim(),
                                  estimatedPrice: estPrice,
                                  storeTag: storeCtrl.text.trim(),
                                  photoHash: photoHash,
                                  notes: notesCtrl.text.trim(),
                                  updatedAt: now,
                                );
                                await DatabaseHelper.instance.updateGroceryItem(updated, deviceId);
                              }

                              SyncEngine.instance.syncWithAllOnlinePeers();
                              if (ctx.mounted) Navigator.of(ctx).pop();
                              _loadItems();
                            },
                            child: Text(editItem == null ? 'Add to List' : 'Save Changes'),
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

  void _promptActualPrice(GroceryItem item) {
    final priceCtrl = TextEditingController(
      text: item.actualPrice > 0 ? item.actualPrice.toStringAsFixed(2) : (item.estimatedPrice > 0 ? item.estimatedPrice.toStringAsFixed(2) : ''),
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: VaultTheme.surface,
        title: Text('Bought: ${item.name}', style: const TextStyle(fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Enter actual price paid at checkout:', style: TextStyle(color: VaultTheme.textSecondary, fontSize: 13)),
            const SizedBox(height: 12),
            TextField(
              controller: priceCtrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Price Paid (\$)',
                prefixIcon: Icon(Icons.attach_money, color: VaultTheme.emerald),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final actual = double.tryParse(priceCtrl.text.trim()) ?? item.estimatedPrice;
              await DatabaseHelper.instance.toggleGroceryBought(item.id, true, actual, DeviceIdentity.instance.deviceId);
              SyncEngine.instance.syncWithAllOnlinePeers();
              if (ctx.mounted) Navigator.of(ctx).pop();
              _loadItems();
            },
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pendingCount = _items.where((i) => !i.isBought).length;
    final boughtCount = _items.where((i) => i.isBought).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Grocery Shopping List'),
        actions: const [
          P2PSyncPill(),
          SizedBox(width: 16),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddGroceryDialog(),
        icon: const Icon(Icons.add_shopping_cart),
        label: const Text('Add Item'),
      ),
      body: Column(
        children: [
          // Live Shopping Cart Tally Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            color: VaultTheme.surface,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('BOUGHT ($boughtCount) / PENDING ($pendingCount)', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 1.1, color: VaultTheme.textSecondary)),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          currencyFormat.format(_spentTotal),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: VaultTheme.emerald),
                        ),
                        Text(' spent', style: TextStyle(fontSize: 12, color: VaultTheme.textSecondary)),
                        Text(' • ', style: TextStyle(color: VaultTheme.borderLight)),
                        Text(
                          currencyFormat.format(_grandTotal),
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: VaultTheme.gold),
                        ),
                        Text(' total', style: TextStyle(fontSize: 12, color: VaultTheme.textSecondary)),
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
                  child: const Icon(Icons.shopping_bag_outlined, color: VaultTheme.gold, size: 22),
                ),
              ],
            ),
          ),

          // Category Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: ['All', ...AppConstants.groceryCategories].map((cat) {
                final isSelected = _selectedCategory == cat;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(cat),
                    selected: isSelected,
                    selectedColor: VaultTheme.gold.withValues(alpha: 0.2),
                    checkmarkColor: VaultTheme.gold,
                    labelStyle: TextStyle(
                      color: isSelected ? VaultTheme.gold : VaultTheme.textSecondary,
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

          // Items Checklist
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: VaultTheme.emerald))
                : _filteredItems.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.shopping_cart_outlined, size: 48, color: VaultTheme.textMuted.withValues(alpha: 0.4)),
                            const SizedBox(height: 12),
                            Text('Grocery list is empty', style: TextStyle(color: VaultTheme.textMuted)),
                            const SizedBox(height: 4),
                            Text('Add items you need to buy on your next supermarket trip', style: TextStyle(fontSize: 12, color: VaultTheme.textMuted)),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _loadItems,
                        color: VaultTheme.emerald,
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 80),
                          itemCount: _filteredItems.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final item = _filteredItems[index];
                            final isBought = item.isBought;

                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: isBought ? VaultTheme.surfaceElevated.withValues(alpha: 0.5) : VaultTheme.surface,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isBought ? VaultTheme.border.withValues(alpha: 0.5) : VaultTheme.border,
                                ),
                              ),
                              child: Row(
                                children: [
                                  // Checkbox for shopping mode
                                  Checkbox(
                                    value: isBought,
                                    activeColor: VaultTheme.emerald,
                                    onChanged: (val) async {
                                      if (val == true) {
                                        _promptActualPrice(item);
                                      } else {
                                        await DatabaseHelper.instance.toggleGroceryBought(
                                          item.id,
                                          false,
                                          0.0,
                                          DeviceIdentity.instance.deviceId,
                                        );
                                        SyncEngine.instance.syncWithAllOnlinePeers();
                                        _loadItems();
                                      }
                                    },
                                  ),
                                  if (item.photoHash.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 10),
                                      child: BlobImageView(
                                        blobHash: item.photoHash,
                                        width: 40,
                                        height: 40,
                                        borderRadius: 6,
                                      ),
                                    ),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.name,
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                            decoration: isBought ? TextDecoration.lineThrough : null,
                                            color: isBought ? VaultTheme.textMuted : VaultTheme.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${item.quantity} ${item.unit} • ${item.category}${item.storeTag.isNotEmpty ? " • ${item.storeTag}" : ""}',
                                          style: TextStyle(fontSize: 11, color: VaultTheme.textSecondary),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        currencyFormat.format(item.effectiveCost),
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                          color: isBought ? VaultTheme.emerald : VaultTheme.gold,
                                        ),
                                      ),
                                      if (isBought && item.actualPrice != item.estimatedPrice && item.estimatedPrice > 0)
                                        Text(
                                          'est. ${currencyFormat.format(item.estimatedPrice)}',
                                          style: TextStyle(fontSize: 10, color: VaultTheme.textMuted),
                                        ),
                                    ],
                                  ),
                                  PopupMenuButton<String>(
                                    icon: Icon(Icons.more_vert, size: 18, color: VaultTheme.textMuted),
                                    color: VaultTheme.surfaceElevated,
                                    onSelected: (val) async {
                                      if (val == 'edit') {
                                        _showAddGroceryDialog(item);
                                      } else if (val == 'delete') {
                                        await DatabaseHelper.instance.deleteGroceryItem(item.id, DeviceIdentity.instance.deviceId);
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
