import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/constants.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/models/inflow_model.dart';
import '../../../core/p2p/device_identity.dart';
import '../../../core/p2p/sync_engine.dart';
import '../../../core/theme/theme.dart';
import '../widgets/blob_image_view.dart';
import '../widgets/image_picker_button.dart';
import '../widgets/p2p_sync_pill.dart';

class InflowsScreen extends StatefulWidget {
  const InflowsScreen({super.key});

  @override
  State<InflowsScreen> createState() => _InflowsScreenState();
}

class _InflowsScreenState extends State<InflowsScreen> {
  List<InflowItem> _inflows = [];
  bool _isLoading = true;
  String _selectedCategory = 'All';
  final currencyFormat = NumberFormat.currency(symbol: '\$', decimalDigits: 2);
  final dateFormat = DateFormat('MMM dd, yyyy');

  @override
  void initState() {
    super.initState();
    _loadInflows();
  }

  Future<void> _loadInflows() async {
    setState(() => _isLoading = true);
    final items = await DatabaseHelper.instance.getAllInflows();
    if (mounted) {
      setState(() {
        _inflows = items;
        _isLoading = false;
      });
    }
  }

  double get _totalInflows {
    return _filteredInflows.fold(0.0, (sum, item) => sum + item.amount);
  }

  List<InflowItem> get _filteredInflows {
    if (_selectedCategory == 'All') return _inflows;
    return _inflows.where((i) => i.category == _selectedCategory).toList();
  }

  void _showAddInflowDialog([InflowItem? editItem]) {
    final titleCtrl = TextEditingController(text: editItem?.title ?? '');
    final amountCtrl = TextEditingController(text: editItem != null ? editItem.amount.toStringAsFixed(2) : '');
    final sourceCtrl = TextEditingController(text: editItem?.source ?? '');
    final notesCtrl = TextEditingController(text: editItem?.notes ?? '');
    String category = editItem?.category ?? AppConstants.inflowCategories.first;
    String paymentMethod = editItem?.paymentMethod ?? 'Bank Transfer';
    DateTime selectedDate = editItem?.date ?? DateTime.now();
    String receiptHash = editItem?.receiptHash ?? '';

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
                          editItem == null ? 'Log Money Received' : 'Edit Inflow',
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
                      controller: titleCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Title / Description',
                        hintText: 'e.g. Monthly Salary, Freelance Gig',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Amount Received (\$)',
                        hintText: '0.00',
                        prefixIcon: Icon(Icons.attach_money, color: VaultTheme.emerald),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: category,
                      decoration: const InputDecoration(labelText: 'Category'),
                      dropdownColor: VaultTheme.surfaceElevated,
                      items: AppConstants.inflowCategories.map((c) {
                        return DropdownMenuItem(value: c, child: Text(c));
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) setDialogState(() => category = val);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: sourceCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Payer / Source',
                        hintText: 'e.g. Company Ltd, Client Name, Friend',
                      ),
                    ),
                    const SizedBox(height: 12),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Date Received', style: TextStyle(fontSize: 13, color: VaultTheme.textSecondary)),
                      subtitle: Text(dateFormat.format(selectedDate), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                      trailing: const Icon(Icons.calendar_today, size: 20, color: VaultTheme.emerald),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: selectedDate,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2030),
                        );
                        if (picked != null) {
                          setDialogState(() => selectedDate = picked);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    ImagePickerField(
                      initialHash: receiptHash,
                      label: 'Receipt / Payment Proof Photo',
                      onImageSelected: (hash) {
                        receiptHash = hash;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: notesCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Notes (Optional)',
                        hintText: 'Any extra remarks...',
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () async {
                              final title = titleCtrl.text.trim();
                              final amount = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                              if (title.isEmpty || amount <= 0) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Please enter a title and valid amount')),
                                );
                                return;
                              }

                              final now = DateTime.now();
                              final deviceId = DeviceIdentity.instance.deviceId;

                              if (editItem == null) {
                                final newItem = InflowItem(
                                  id: const Uuid().v4(),
                                  title: title,
                                  amount: amount,
                                  category: category,
                                  source: sourceCtrl.text.trim(),
                                  paymentMethod: paymentMethod,
                                  notes: notesCtrl.text.trim(),
                                  receiptHash: receiptHash,
                                  date: selectedDate,
                                  createdAt: now,
                                  updatedAt: now,
                                );
                                await DatabaseHelper.instance.insertInflow(newItem, deviceId);
                              } else {
                                final updated = editItem.copyWith(
                                  title: title,
                                  amount: amount,
                                  category: category,
                                  source: sourceCtrl.text.trim(),
                                  paymentMethod: paymentMethod,
                                  notes: notesCtrl.text.trim(),
                                  receiptHash: receiptHash,
                                  date: selectedDate,
                                  updatedAt: now,
                                );
                                await DatabaseHelper.instance.updateInflow(updated, deviceId);
                              }

                              SyncEngine.instance.syncWithAllOnlinePeers();
                              if (ctx.mounted) Navigator.of(ctx).pop();
                              _loadInflows();
                            },
                            child: Text(editItem == null ? 'Record Inflow' : 'Save Changes'),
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
        title: const Text('Inflows & Income'),
        actions: const [
          P2PSyncPill(),
          SizedBox(width: 16),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddInflowDialog(),
        icon: const Icon(Icons.add),
        label: const Text('Log Inflow'),
      ),
      body: Column(
        children: [
          // Total Inflows Header Banner
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            color: VaultTheme.surface,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('TOTAL INFLOWS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1.2, color: VaultTheme.textSecondary)),
                    const SizedBox(height: 4),
                    Text(
                      currencyFormat.format(_totalInflows),
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: VaultTheme.emerald),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: VaultTheme.emerald.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.arrow_downward, color: VaultTheme.emerald, size: 24),
                ),
              ],
            ),
          ),

          // Category Filter Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: ['All', ...AppConstants.inflowCategories].map((cat) {
                final isSelected = _selectedCategory == cat;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(cat),
                    selected: isSelected,
                    selectedColor: VaultTheme.emerald.withValues(alpha: 0.25),
                    checkmarkColor: VaultTheme.emerald,
                    labelStyle: TextStyle(
                      color: isSelected ? VaultTheme.emerald : VaultTheme.textSecondary,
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

          // Inflow List
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: VaultTheme.emerald))
                : _filteredInflows.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.savings_outlined, size: 48, color: VaultTheme.textMuted.withValues(alpha: 0.4)),
                            const SizedBox(height: 12),
                            Text('No inflows recorded yet', style: TextStyle(color: VaultTheme.textMuted)),
                            const SizedBox(height: 4),
                            Text('Tap "Log Inflow" below to track money you receive', style: TextStyle(fontSize: 12, color: VaultTheme.textMuted)),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _loadInflows,
                        color: VaultTheme.emerald,
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
                          itemCount: _filteredInflows.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final item = _filteredInflows[index];
                            return Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: VaultTheme.surface,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: VaultTheme.border),
                              ),
                              child: Row(
                                children: [
                                  if (item.receiptHash.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 12),
                                      child: BlobImageView(
                                        blobHash: item.receiptHash,
                                        width: 48,
                                        height: 48,
                                        borderRadius: 8,
                                      ),
                                    )
                                  else
                                    Container(
                                      width: 44,
                                      height: 44,
                                      margin: const EdgeInsets.only(right: 12),
                                      decoration: BoxDecoration(
                                        color: VaultTheme.emerald.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Icon(Icons.arrow_downward, color: VaultTheme.emerald, size: 20),
                                    ),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.title,
                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          '${item.category} • ${dateFormat.format(item.date)}${item.source.isNotEmpty ? " • from ${item.source}" : ""}',
                                          style: TextStyle(color: VaultTheme.textSecondary, fontSize: 11),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        '+${currencyFormat.format(item.amount)}',
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: VaultTheme.emerald),
                                      ),
                                      PopupMenuButton<String>(
                                        icon: Icon(Icons.more_vert, size: 18, color: VaultTheme.textMuted),
                                        color: VaultTheme.surfaceElevated,
                                        onSelected: (val) async {
                                          if (val == 'edit') {
                                            _showAddInflowDialog(item);
                                          } else if (val == 'delete') {
                                            await DatabaseHelper.instance.deleteInflow(item.id, DeviceIdentity.instance.deviceId);
                                            SyncEngine.instance.syncWithAllOnlinePeers();
                                            _loadInflows();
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
