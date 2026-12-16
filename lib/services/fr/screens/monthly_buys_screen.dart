import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/models/monthly_buy_model.dart';
import '../../../core/theme/theme.dart';
import '../../../core/p2p/sync_engine.dart';

class MonthlyBuysScreen extends StatefulWidget {
  const MonthlyBuysScreen({super.key});

  @override
  State<MonthlyBuysScreen> createState() => _MonthlyBuysScreenState();
}

class _MonthlyBuysScreenState extends State<MonthlyBuysScreen> {
  DateTime _selectedMonth = DateTime(DateTime.now().year, DateTime.now().month, 1);
  List<MonthlyBuyItem> _items = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
    SyncEngine.instance.addListener(_onSyncUpdate);
  }

  @override
  void dispose() {
    SyncEngine.instance.removeListener(_onSyncUpdate);
    super.dispose();
  }

  void _onSyncUpdate() {
    if (mounted) {
      _loadDataSilently();
    }
  }

  Future<void> _loadDataSilently() async {
    final items = await DatabaseHelper.instance.getMonthlyBuys(_monthKey);
    if (mounted) {
      setState(() {
        _items = items;
      });
    }
  }

  String get _monthKey => DateFormat('yyyy-MM').format(_selectedMonth);
  String get _monthLabel => DateFormat('MMMM yyyy').format(_selectedMonth);

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final items = await DatabaseHelper.instance.getMonthlyBuys(_monthKey);
    if (mounted) {
      setState(() {
        _items = items;
        _isLoading = false;
      });
    }
  }

  void _prevMonth() {
    setState(() {
      _selectedMonth = DateTime(_selectedMonth.year, _selectedMonth.month - 1, 1);
    });
    _loadData();
  }

  void _nextMonth() {
    setState(() {
      _selectedMonth = DateTime(_selectedMonth.year, _selectedMonth.month + 1, 1);
    });
    _loadData();
  }

  double get _totalEstimated => _items.fold(0.0, (sum, i) => sum + i.estimatedPrice);
  double get _totalBought => _items.where((i) => i.isBought).fold(0.0, (sum, i) => sum + i.estimatedPrice);
  int get _boughtCount => _items.where((i) => i.isBought).length;

  void _showAddItemDialog() {
    final nameController = TextEditingController();
    final priceController = TextEditingController();
    final notesController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Intended Buy for $_monthLabel', style: const TextStyle(fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(labelText: 'Item Name (e.g. Winter Jacket, Desk Lamp)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: priceController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Estimated Price (USD)', prefixText: '\$ ', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: notesController,
              decoration: const InputDecoration(labelText: 'Notes / Link / Store (Optional)', border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final name = nameController.text.trim();
              final price = double.tryParse(priceController.text.trim()) ?? 0.0;
              final notes = notesController.text.trim();
              if (name.isEmpty) return;

              const uuid = Uuid();
              final now = DateTime.now();
              final item = MonthlyBuyItem(
                id: uuid.v4(),
                monthKey: _monthKey,
                name: name,
                estimatedPrice: price,
                notes: notes,
                createdAt: now,
                updatedAt: now,
              );
              Navigator.pop(ctx);
              await DatabaseHelper.instance.insertMonthlyBuyItem(item);
              _loadData();
            },
            style: ElevatedButton.styleFrom(backgroundColor: VaultTheme.purple, foregroundColor: Colors.white),
            child: const Text('Save Item'),
          ),
        ],
      ),
    );
  }

  void _carryOverUnbought() async {
    final unbought = _items.where((i) => !i.isBought).toList();
    if (unbought.isEmpty) return;

    final nextMonthDate = DateTime(_selectedMonth.year, _selectedMonth.month + 1, 1);
    final nextMonthKey = DateFormat('yyyy-MM').format(nextMonthDate);
    final nextMonthLabel = DateFormat('MMMM yyyy').format(nextMonthDate);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Carry Over to Next Month?'),
        content: Text(
          'Move ${unbought.length} unbought items from $_monthLabel to $nextMonthLabel? They will be added as new items in $nextMonthLabel while staying in $_monthLabel history.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await DatabaseHelper.instance.carryOverUnboughtToNextMonth(_monthKey, nextMonthKey);
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Carried over ${unbought.length} items to $nextMonthLabel.')),
              );
            },
            style: ElevatedButton.styleFrom(backgroundColor: VaultTheme.purple, foregroundColor: Colors.white),
            child: const Text('Carry Over'),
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

    final unboughtCount = _items.length - _boughtCount;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Bar
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Monthly Buys',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Month-scoped purchase intentions • Zero infinite clutter',
                      style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                    ),
                  ],
                ),
                ElevatedButton.icon(
                  onPressed: _showAddItemDialog,
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add Item'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: VaultTheme.purple,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 16),

            // Month Navigator Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    icon: Icon(Icons.chevron_left_rounded, size: 24, color: AppColors.textSecondary),
                    onPressed: _prevMonth,
                  ),
                  Row(
                    children: [
                      const Icon(Icons.calendar_month_rounded, size: 18, color: VaultTheme.purple),
                      const SizedBox(width: 8),
                      Text(
                        _monthLabel,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                      ),
                    ],
                  ),
                  IconButton(
                    icon: Icon(Icons.chevron_right_rounded, size: 24, color: AppColors.textSecondary),
                    onPressed: _nextMonth,
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // Month Summary Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: VaultTheme.purple.withValues(alpha: 0.25)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('PLANNED INTENTIONS', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textSecondary)),
                        const SizedBox(height: 4),
                        Text(
                          '\$${_totalEstimated.toStringAsFixed(2)}',
                          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: AppColors.textPrimary),
                        ),
                        Text('${_items.length} total items planned', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                      ],
                    ),
                  ),
                  Container(width: 1, height: 40, color: AppColors.border),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('PURCHASED SO FAR', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textSecondary)),
                        const SizedBox(height: 4),
                        Text(
                          '\$${_totalBought.toStringAsFixed(2)}',
                          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: VaultTheme.emeraldDark),
                        ),
                        Text('$_boughtCount of ${_items.length} bought', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // Carry over banner if unbought items exist
            if (unboughtCount > 0)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: VaultTheme.purple.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: VaultTheme.purple.withValues(alpha: 0.2)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.arrow_forward_rounded, size: 16, color: VaultTheme.purple),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '$unboughtCount unbought items in $_monthLabel',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: VaultTheme.purple),
                      ),
                    ),
                    TextButton(
                      onPressed: _carryOverUnbought,
                      child: const Text('Move to Next Month ▶', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: VaultTheme.purple)),
                    ),
                  ],
                ),
              ),

            // List of items
            Expanded(
              child: _items.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.bookmark_border_rounded, size: 48, color: VaultTheme.purple.withValues(alpha: 0.4)),
                          const SizedBox(height: 10),
                          Text('No intended buys set for $_monthLabel', style: TextStyle(color: AppColors.textMuted)),
                          const SizedBox(height: 10),
                          ElevatedButton.icon(
                            onPressed: _showAddItemDialog,
                            icon: const Icon(Icons.add),
                            label: const Text('Add Intended Buy'),
                            style: ElevatedButton.styleFrom(backgroundColor: VaultTheme.purple, foregroundColor: Colors.white),
                          ),
                        ],
                      ),
                    )
                  : ListView.separated(
                      itemCount: _items.length,
                      separatorBuilder: (c, i) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final item = _items[index];
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: item.isBought ? Colors.white.withValues(alpha: 0.85) : AppColors.surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: item.isBought ? VaultTheme.emerald.withValues(alpha: 0.3) : AppColors.border,
                            ),
                          ),
                          child: Row(
                            children: [
                              Checkbox(
                                value: item.isBought,
                                activeColor: VaultTheme.emerald,
                                onChanged: (val) async {
                                  await DatabaseHelper.instance.toggleMonthlyBuyBought(item.id, val ?? false);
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
                                        decoration: item.isBought ? TextDecoration.lineThrough : null,
                                      ),
                                    ),
                                    if (item.notes.isNotEmpty)
                                      Text(
                                        item.notes,
                                        style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                                      ),
                                  ],
                                ),
                              ),
                              Text(
                                item.estimatedPrice > 0 ? '\$${item.estimatedPrice.toStringAsFixed(2)}' : 'No Price',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: item.isBought ? VaultTheme.emeraldDark : AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                icon: Icon(Icons.close, size: 16, color: AppColors.textMuted),
                                onPressed: () async {
                                  await DatabaseHelper.instance.deleteMonthlyBuyItem(item.id);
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
        ),
      ),
    );
  }
}
