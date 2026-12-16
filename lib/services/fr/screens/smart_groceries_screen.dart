import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/models/grocery_trip_model.dart';
import '../../../core/theme/theme.dart';

class SmartGroceriesScreen extends StatefulWidget {
  const SmartGroceriesScreen({super.key});

  @override
  State<SmartGroceriesScreen> createState() => _SmartGroceriesScreenState();
}

class _SmartGroceriesScreenState extends State<SmartGroceriesScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  GroceryTrip? _activeTrip;
  List<GroceryTripItem> _activeItems = [];
  List<GroceryTrip> _pastTrips = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final active = await DatabaseHelper.instance.getActiveGroceryTrip();
    List<GroceryTripItem> items = [];
    if (active != null) {
      items = await DatabaseHelper.instance.getGroceryTripItems(active.id);
    }
    final past = await DatabaseHelper.instance.getGroceryTrips(onlyCompleted: true);

    if (mounted) {
      setState(() {
        _activeTrip = active;
        _activeItems = items;
        _pastTrips = past;
        _isLoading = false;
      });
    }
  }

  double get _cartTotal {
    return _activeItems
        .where((i) => i.isInCart)
        .fold(0.0, (sum, i) => sum + i.subtotal);
  }

  int get _cartCount => _activeItems.where((i) => i.isInCart).length;

  void _showNewTripDialog() {
    final storeController = TextEditingController(text: 'Supermarket');
    final budgetController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Start Shopping Trip', style: TextStyle(fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: storeController,
              decoration: const InputDecoration(labelText: 'Store Name (e.g. OK Mart, Pick n Pay)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: budgetController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Budget Limit (Optional)', prefixText: '\$ ', border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final store = storeController.text.trim();
              final budget = double.tryParse(budgetController.text.trim()) ?? 0.0;
              if (store.isEmpty) return;

              const uuid = Uuid();
              final now = DateTime.now();
              final trip = GroceryTrip(
                id: uuid.v4(),
                storeName: store,
                date: now,
                budgetLimit: budget,
                createdAt: now,
                updatedAt: now,
              );
              Navigator.pop(ctx);
              await DatabaseHelper.instance.insertGroceryTrip(trip);
              _loadData();
            },
            style: ElevatedButton.styleFrom(backgroundColor: VaultTheme.gold, foregroundColor: Colors.white),
            child: const Text('Start Trip'),
          ),
        ],
      ),
    );
  }

  void _showAddItemDialog() {
    if (_activeTrip == null) return;
    final nameController = TextEditingController();
    final qtyController = TextEditingController(text: '1');
    final priceController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Grocery Item', style: TextStyle(fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(labelText: 'Item Name (e.g. Milk 2L, Bread)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: qtyController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Quantity', border: OutlineInputBorder()),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: priceController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Shelf Price', prefixText: '\$ ', border: OutlineInputBorder()),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final name = nameController.text.trim();
              final qty = double.tryParse(qtyController.text.trim()) ?? 1.0;
              final price = double.tryParse(priceController.text.trim()) ?? 0.0;
              if (name.isEmpty) return;

              const uuid = Uuid();
              final now = DateTime.now();
              final item = GroceryTripItem(
                id: uuid.v4(),
                tripId: _activeTrip!.id,
                name: name,
                quantity: qty,
                unitPrice: price,
                isInCart: price > 0, // Auto check if price already entered
                createdAt: now,
                updatedAt: now,
              );
              Navigator.pop(ctx);
              await DatabaseHelper.instance.insertGroceryTripItem(item);
              _loadData();
            },
            style: ElevatedButton.styleFrom(backgroundColor: VaultTheme.gold, foregroundColor: Colors.white),
            child: const Text('Add Item'),
          ),
        ],
      ),
    );
  }

  void _showEditPriceDialog(GroceryTripItem item) {
    final priceController = TextEditingController(text: item.unitPrice > 0 ? item.unitPrice.toStringAsFixed(2) : '');
    final qtyController = TextEditingController(text: item.quantity.toString());

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Price Math: ${item.name}', style: const TextStyle(fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Enter unit shelf price. The app automatically calculates item subtotal.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: qtyController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Quantity', border: OutlineInputBorder()),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: priceController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Unit Shelf Price', prefixText: '\$ ', border: OutlineInputBorder()),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final p = double.tryParse(priceController.text.trim()) ?? 0.0;
              final q = double.tryParse(qtyController.text.trim()) ?? item.quantity;
              item.unitPrice = p;
              item.quantity = q;
              item.isInCart = true;
              Navigator.pop(ctx);
              await DatabaseHelper.instance.updateGroceryTripItem(item);
              _loadData();
            },
            style: ElevatedButton.styleFrom(backgroundColor: VaultTheme.gold, foregroundColor: Colors.white),
            child: const Text('Save Price & Put in Cart'),
          ),
        ],
      ),
    );
  }

  void _completeTrip() {
    if (_activeTrip == null) return;
    final total = _cartTotal;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Finish Shopping Trip?'),
        content: Text(
          'Complete trip at "${_activeTrip!.storeName}" with total \$${total.toStringAsFixed(2)}? This will archive your receipt for future reference.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Keep Shopping')),
          ElevatedButton(
            onPressed: () async {
              final tripId = _activeTrip!.id;
              Navigator.pop(ctx);
              await DatabaseHelper.instance.completeGroceryTrip(tripId, total);
              _loadData();
            },
            style: ElevatedButton.styleFrom(backgroundColor: VaultTheme.emerald, foregroundColor: Colors.white),
            child: const Text('Archive Trip'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header with tabs
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Smart Groceries',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'In-store live shelf math • Automatic totaling & receipts',
                      style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                    ),
                  ],
                ),
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: TabBar(
                    controller: _tabController,
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    indicatorColor: VaultTheme.gold,
                    labelColor: VaultTheme.gold,
                    unselectedLabelColor: AppColors.textSecondary,
                    indicatorSize: TabBarIndicatorSize.tab,
                    tabs: const [
                      Tab(text: 'Live Shopping'),
                      Tab(text: 'Past Receipts'),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 16),

            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildLiveShoppingTab(),
                  _buildPastReceiptsTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveShoppingTab() {
    if (_activeTrip == null) {
      return Center(
        child: Container(
          padding: const EdgeInsets.all(32),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.shopping_bag_outlined, size: 54, color: VaultTheme.gold.withValues(alpha: 0.6)),
              const SizedBox(height: 14),
              Text(
                'No Active Shopping Trip',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
              ),
              const SizedBox(height: 6),
              Text(
                'Start a trip, add items, and calculate your total in real-time as you read shelf prices.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: _showNewTripDialog,
                icon: const Icon(Icons.add_shopping_cart_rounded),
                label: const Text('Start New Shopping Trip'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: VaultTheme.gold,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final total = _cartTotal;
    final trip = _activeTrip!;
    final hasBudget = trip.budgetLimit > 0;
    final budgetPercent = hasBudget ? (total / trip.budgetLimit).clamp(0.0, 1.0) : 0.0;

    return Column(
      children: [
        // Live Cashier Register Banner
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: VaultTheme.gold.withValues(alpha: 0.3), width: 1.5),
            boxShadow: [
              BoxShadow(
                color: VaultTheme.gold.withValues(alpha: 0.06),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: VaultTheme.gold.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              trip.storeName.toUpperCase(),
                              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: VaultTheme.gold),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            DateFormat('d MMM yyyy').format(trip.date),
                            style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'LIVE CART TOTAL',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.textSecondary),
                      ),
                      Text(
                        '\$${total.toStringAsFixed(2)}',
                        style: TextStyle(fontSize: 32, fontWeight: FontWeight.w900, color: AppColors.textPrimary, letterSpacing: -1),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '$_cartCount of ${_activeItems.length} in Cart',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                      ),
                      const SizedBox(height: 8),
                      ElevatedButton.icon(
                        onPressed: _completeTrip,
                        icon: const Icon(Icons.check, size: 16),
                        label: const Text('Finish Trip'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: VaultTheme.emerald,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (hasBudget) ...[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: budgetPercent,
                    minHeight: 6,
                    backgroundColor: AppColors.surfaceElevated,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      budgetPercent > 0.95 ? VaultTheme.danger : VaultTheme.gold,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Budget: \$${trip.budgetLimit.toStringAsFixed(2)}', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                    Text(
                      (trip.budgetLimit - total) >= 0 ? '\$${(trip.budgetLimit - total).toStringAsFixed(2)} remaining' : 'Over budget by \$${(total - trip.budgetLimit).toStringAsFixed(2)}',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: total > trip.budgetLimit ? VaultTheme.danger : VaultTheme.emeraldDark),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 12),

        // Quick add bar
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Items Checklist',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
            ),
            TextButton.icon(
              onPressed: _showAddItemDialog,
              icon: const Icon(Icons.add, size: 16, color: VaultTheme.gold),
              label: const Text('Add Item', style: TextStyle(color: VaultTheme.gold, fontWeight: FontWeight.bold)),
            ),
          ],
        ),

        const SizedBox(height: 6),

        // Items list
        Expanded(
          child: _activeItems.isEmpty
              ? Center(
                  child: TextButton.icon(
                    onPressed: _showAddItemDialog,
                    icon: const Icon(Icons.add),
                    label: const Text('Add your first grocery item'),
                  ),
                )
              : ListView.separated(
                  itemCount: _activeItems.length,
                  separatorBuilder: (c, i) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = _activeItems[index];
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: item.isInCart ? Colors.white.withValues(alpha: 0.9) : AppColors.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: item.isInCart ? VaultTheme.emerald.withValues(alpha: 0.4) : AppColors.border,
                        ),
                      ),
                      child: Row(
                        children: [
                          Checkbox(
                            value: item.isInCart,
                            activeColor: VaultTheme.emerald,
                            onChanged: (val) async {
                              await DatabaseHelper.instance.toggleGroceryTripItemCart(item.id, val ?? false);
                              _loadData();
                            },
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.name,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary,
                                    decoration: item.isInCart ? TextDecoration.none : null,
                                  ),
                                ),
                                Text(
                                  'Qty: ${item.quantity.toStringAsFixed(item.quantity % 1 == 0 ? 0 : 2)} • Unit: \$${item.unitPrice.toStringAsFixed(2)}',
                                  style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                                ),
                              ],
                            ),
                          ),
                          InkWell(
                            onTap: () => _showEditPriceDialog(item),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: item.isInCart ? VaultTheme.emerald.withValues(alpha: 0.12) : AppColors.surfaceElevated,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Text(
                                item.subtotal > 0 ? '\$${item.subtotal.toStringAsFixed(2)}' : 'Set Price',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: item.subtotal > 0 ? VaultTheme.emeraldDark : AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            icon: Icon(Icons.close, size: 16, color: AppColors.textMuted),
                            onPressed: () async {
                              await DatabaseHelper.instance.deleteGroceryTripItem(item.id);
                              _loadData();
                            },
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildPastReceiptsTab() {
    if (_pastTrips.isEmpty) {
      return Center(
        child: Text('No archived grocery receipts yet.', style: TextStyle(color: AppColors.textMuted)),
      );
    }

    return ListView.separated(
      itemCount: _pastTrips.length,
      separatorBuilder: (c, i) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final trip = _pastTrips[index];
        return _PastReceiptCard(
          trip: trip,
          onReuse: () async {
            await DatabaseHelper.instance.duplicateGroceryTrip(trip.id, '${trip.storeName} (New Run)');
            _tabController.animateTo(0);
            _loadData();
          },
        );
      },
    );
  }
}

class _PastReceiptCard extends StatefulWidget {
  final GroceryTrip trip;
  final VoidCallback onReuse;

  const _PastReceiptCard({
    required this.trip,
    required this.onReuse,
  });

  @override
  State<_PastReceiptCard> createState() => _PastReceiptCardState();
}

class _PastReceiptCardState extends State<_PastReceiptCard> {
  bool _isExpanded = false;
  List<GroceryTripItem>? _items;
  bool _loadingItems = false;

  Future<void> _toggleExpand() async {
    setState(() => _isExpanded = !_isExpanded);
    if (_isExpanded && _items == null) {
      setState(() => _loadingItems = true);
      final items = await DatabaseHelper.instance.getGroceryTripItems(widget.trip.id);
      if (mounted) {
        setState(() {
          _items = items;
          _loadingItems = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: _isExpanded ? VaultTheme.emerald.withValues(alpha: 0.4) : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row (Tap to expand/collapse)
          InkWell(
            onTap: _toggleExpand,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: VaultTheme.emerald.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.receipt_long_rounded, size: 20, color: VaultTheme.emeraldDark),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.trip.storeName,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          DateFormat('d MMMM yyyy • HH:mm').format(widget.trip.date),
                          style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: VaultTheme.emerald.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '\$${widget.trip.totalAmount.toStringAsFixed(2)}',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: VaultTheme.emeraldDark),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: widget.onReuse,
                    icon: const Icon(Icons.copy_rounded, size: 14),
                    label: const Text('Re-use List'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.surfaceElevated,
                      foregroundColor: AppColors.textPrimary,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    _isExpanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                    color: AppColors.textMuted,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),

          // Expanded Itemized Details
          if (_isExpanded) ...[
            Divider(height: 1, color: AppColors.border),
            if (_loadingItems)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))),
              )
            else if (_items == null || _items!.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 16, horizontal: 16),
                child: Text('No itemized items found in this receipt record.', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${_items!.length} Items Purchased',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textSecondary),
                        ),
                        Text(
                          'Itemized Breakdown',
                          style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ..._items!.map((item) {
                      final qtyStr = item.quantity > 0
                          ? (item.quantity % 1 == 0 ? item.quantity.toInt().toString() : item.quantity.toString())
                          : '1';
                      return Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceElevated.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.borderSubtle),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              item.isInCart ? Icons.check_circle_rounded : Icons.circle_outlined,
                              size: 16,
                              color: item.isInCart ? VaultTheme.emeraldDark : AppColors.textMuted,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.name,
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                                  ),
                                  if (item.category.isNotEmpty && item.category != 'General')
                                    Text(
                                      item.category,
                                      style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                                    ),
                                ],
                              ),
                            ),
                            Text(
                              '$qtyStr × \$${item.unitPrice.toStringAsFixed(2)}',
                              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                            ),
                            const SizedBox(width: 14),
                            Text(
                              '\$${item.subtotal.toStringAsFixed(2)}',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: VaultTheme.emeraldDark),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
