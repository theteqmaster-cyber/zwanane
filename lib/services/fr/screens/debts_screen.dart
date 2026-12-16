import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/constants.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/models/debt_model.dart';
import '../../../core/p2p/device_identity.dart';
import '../../../core/p2p/sync_engine.dart';
import '../../../core/theme/theme.dart';
import '../widgets/blob_image_view.dart';
import '../widgets/image_picker_button.dart';
import '../widgets/p2p_sync_pill.dart';

class DebtsScreen extends StatefulWidget {
  const DebtsScreen({super.key});

  @override
  State<DebtsScreen> createState() => _DebtsScreenState();
}

class _DebtsScreenState extends State<DebtsScreen> {
  List<CreditorDebt> _debts = [];
  final Map<String, double> _paidAmounts = {};
  bool _isLoading = true;
  final currencyFormat = NumberFormat.currency(symbol: '\$', decimalDigits: 2);
  final dateFormat = DateFormat('MMM dd, yyyy');

  @override
  void initState() {
    super.initState();
    _loadDebts();
  }

  Future<void> _loadDebts() async {
    setState(() => _isLoading = true);
    final items = await DatabaseHelper.instance.getAllDebts();
    final Map<String, double> paidMap = {};
    for (final d in items) {
      paidMap[d.id] = await DatabaseHelper.instance.getDebtPaidTotal(d.id);
    }

    if (mounted) {
      setState(() {
        _debts = items;
        _paidAmounts.clear();
        _paidAmounts.addAll(paidMap);
        _isLoading = false;
      });
    }
  }

  double get _totalLiabilities {
    double total = 0.0;
    for (final d in _debts) {
      final paid = _paidAmounts[d.id] ?? 0.0;
      total += (d.totalBorrowed - paid).clamp(0.0, double.infinity);
    }
    return total;
  }

  void _showAddDebtDialog([CreditorDebt? editItem]) {
    final nameCtrl = TextEditingController(text: editItem?.creditorName ?? '');
    final amountCtrl = TextEditingController(text: editItem != null ? editItem.totalBorrowed.toStringAsFixed(2) : '');
    final notesCtrl = TextEditingController(text: editItem?.notes ?? '');
    DateTime borrowDate = editItem?.borrowDate ?? DateTime.now();
    DateTime? dueDate = editItem?.dueDate;
    String priority = editItem?.priority ?? 'Medium Priority';
    String agreementHash = editItem?.agreementHash ?? '';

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
                          editItem == null ? 'Track Debt (Person / Entity I Owe)' : 'Edit Debt',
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
                        labelText: 'Creditor Name / Entity',
                        hintText: 'e.g. Uncle Sam, Hardware Store, Bank Loan',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Total Borrowed Amount (\$)',
                        prefixIcon: Icon(Icons.attach_money, color: VaultTheme.danger),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: priority,
                      decoration: const InputDecoration(labelText: 'Payoff Priority'),
                      dropdownColor: VaultTheme.surfaceElevated,
                      items: AppConstants.debtPriorities.map((p) {
                        return DropdownMenuItem(value: p, child: Text(p));
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) setDialogState(() => priority = val);
                      },
                    ),
                    const SizedBox(height: 12),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Date Borrowed', style: TextStyle(fontSize: 13, color: VaultTheme.textSecondary)),
                      subtitle: Text(dateFormat.format(borrowDate), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                      trailing: const Icon(Icons.calendar_today, size: 20, color: VaultTheme.danger),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: borrowDate,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2030),
                        );
                        if (picked != null) setDialogState(() => borrowDate = picked);
                      },
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Due Date (Optional)', style: TextStyle(fontSize: 13, color: VaultTheme.textSecondary)),
                      subtitle: Text(dueDate != null ? dateFormat.format(dueDate!) : 'None set', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                      trailing: const Icon(Icons.event_available, size: 20, color: VaultTheme.gold),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: dueDate ?? DateTime.now().add(const Duration(days: 30)),
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2035),
                        );
                        if (picked != null) setDialogState(() => dueDate = picked);
                      },
                    ),
                    const SizedBox(height: 12),
                    ImagePickerField(
                      initialHash: agreementHash,
                      label: 'Agreement / Loan Statement Photo (Optional)',
                      onImageSelected: (hash) => agreementHash = hash,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: notesCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Notes',
                        hintText: 'e.g. 5% monthly interest, pay before end of month',
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () async {
                              final name = nameCtrl.text.trim();
                              final amount = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                              if (name.isEmpty || amount <= 0) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Please enter creditor name and amount')),
                                );
                                return;
                              }

                              final now = DateTime.now();
                              final deviceId = DeviceIdentity.instance.deviceId;

                              if (editItem == null) {
                                final newItem = CreditorDebt(
                                  id: const Uuid().v4(),
                                  creditorName: name,
                                  totalBorrowed: amount,
                                  borrowDate: borrowDate,
                                  dueDate: dueDate,
                                  priority: priority,
                                  notes: notesCtrl.text.trim(),
                                  agreementHash: agreementHash,
                                  createdAt: now,
                                  updatedAt: now,
                                );
                                await DatabaseHelper.instance.insertDebt(newItem, deviceId);
                              } else {
                                final updated = editItem.copyWith(
                                  creditorName: name,
                                  totalBorrowed: amount,
                                  borrowDate: borrowDate,
                                  dueDate: dueDate,
                                  priority: priority,
                                  notes: notesCtrl.text.trim(),
                                  agreementHash: agreementHash,
                                  updatedAt: now,
                                );
                                await DatabaseHelper.instance.updateDebt(updated, deviceId);
                              }

                              SyncEngine.instance.syncWithAllOnlinePeers();
                              if (ctx.mounted) Navigator.of(ctx).pop();
                              _loadDebts();
                            },
                            child: Text(editItem == null ? 'Record Debt' : 'Save Changes'),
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

  void _showAddPaymentDialog(CreditorDebt debt) {
    final amountCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String paymentMethod = 'Bank Transfer';
    String receiptHash = '';
    final remaining = (debt.totalBorrowed - (_paidAmounts[debt.id] ?? 0.0)).clamp(0.0, double.infinity);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            backgroundColor: VaultTheme.surface,
            title: Text('Pay Debt: ${debt.creditorName}', style: const TextStyle(fontSize: 16)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Remaining Debt: ${currencyFormat.format(remaining)}', style: const TextStyle(color: VaultTheme.danger, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amountCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Installment Amount (\$)',
                      hintText: '0.00',
                      prefixIcon: Icon(Icons.attach_money, color: VaultTheme.emerald),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: paymentMethod,
                    decoration: const InputDecoration(labelText: 'Payment Method'),
                    dropdownColor: VaultTheme.surfaceElevated,
                    items: ['Bank Transfer', 'Cash', 'Mobile Money / EcoCash', 'Card'].map((m) {
                      return DropdownMenuItem(value: m, child: Text(m));
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) setDialogState(() => paymentMethod = val);
                    },
                  ),
                  const SizedBox(height: 12),
                  ImagePickerField(
                    initialHash: receiptHash,
                    label: 'Payment Receipt / Transfer Proof',
                    onImageSelected: (hash) => receiptHash = hash,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: notesCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Notes',
                      hintText: 'e.g. Paid part 1',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
              ElevatedButton(
                onPressed: () async {
                  final amount = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                  if (amount <= 0) return;

                  final now = DateTime.now();
                  final payment = DebtPayment(
                    id: const Uuid().v4(),
                    debtId: debt.id,
                    amount: amount,
                    paymentDate: now,
                    paymentMethod: paymentMethod,
                    notes: notesCtrl.text.trim(),
                    receiptHash: receiptHash,
                    createdAt: now,
                    updatedAt: now,
                  );

                  await DatabaseHelper.instance.insertDebtPayment(payment, DeviceIdentity.instance.deviceId);
                  SyncEngine.instance.syncWithAllOnlinePeers();
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  _loadDebts();
                },
                child: const Text('Record Payment'),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('People I Owe (Debts)'),
        actions: const [
          P2PSyncPill(),
          SizedBox(width: 16),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddDebtDialog(),
        icon: const Icon(Icons.add_card),
        label: const Text('Record Debt'),
      ),
      body: Column(
        children: [
          // Total Liabilities Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            color: VaultTheme.surface,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('TOTAL DEBTS OUTSTANDING', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 1.1, color: VaultTheme.textSecondary)),
                    const SizedBox(height: 4),
                    Text(
                      currencyFormat.format(_totalLiabilities),
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: VaultTheme.danger),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: VaultTheme.danger.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.credit_card_off, color: VaultTheme.danger, size: 24),
                ),
              ],
            ),
          ),

          // Debts List
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: VaultTheme.emerald))
                : _debts.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.check_circle_outline, size: 48, color: VaultTheme.emerald.withValues(alpha: 0.5)),
                            const SizedBox(height: 12),
                            Text('No debts recorded', style: TextStyle(color: VaultTheme.textPrimary, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 4),
                            Text('You are debt-free or haven\'t logged any obligations yet', style: TextStyle(fontSize: 12, color: VaultTheme.textMuted)),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _loadDebts,
                        color: VaultTheme.emerald,
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
                          itemCount: _debts.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                            final debt = _debts[index];
                            final paid = _paidAmounts[debt.id] ?? 0.0;
                            final remaining = (debt.totalBorrowed - paid).clamp(0.0, double.infinity);
                            final isSettled = remaining <= 0;

                            return Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: VaultTheme.surface,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: isSettled ? VaultTheme.emerald.withValues(alpha: 0.4) : VaultTheme.border,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          CircleAvatar(
                                            radius: 18,
                                            backgroundColor: (isSettled ? VaultTheme.emerald : VaultTheme.danger).withValues(alpha: 0.15),
                                            child: Icon(
                                              isSettled ? Icons.check_circle_outline : Icons.receipt_long_outlined,
                                              color: isSettled ? VaultTheme.emerald : VaultTheme.danger,
                                              size: 18,
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(debt.creditorName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                              Text(debt.priority, style: const TextStyle(color: VaultTheme.gold, fontSize: 11)),
                                            ],
                                          ),
                                        ],
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: (isSettled ? VaultTheme.emerald : VaultTheme.danger).withValues(alpha: 0.15),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          isSettled ? 'PAID OFF' : 'UNPAID',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: isSettled ? VaultTheme.emerald : VaultTheme.danger,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text('Total Debt', style: TextStyle(fontSize: 11, color: VaultTheme.textSecondary)),
                                          Text(currencyFormat.format(debt.totalBorrowed), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                        ],
                                      ),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text('Paid Off', style: TextStyle(fontSize: 11, color: VaultTheme.textSecondary)),
                                          Text(currencyFormat.format(paid), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: VaultTheme.emerald)),
                                        ],
                                      ),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        children: [
                                          Text('Remaining', style: TextStyle(fontSize: 11, color: VaultTheme.textSecondary)),
                                          Text(
                                            currencyFormat.format(remaining),
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 15,
                                              color: isSettled ? VaultTheme.emerald : VaultTheme.danger,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                  if (debt.dueDate != null) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                      'Due Date: ${dateFormat.format(debt.dueDate!)}',
                                      style: const TextStyle(fontSize: 11, color: VaultTheme.warning),
                                    ),
                                  ],
                                  if (debt.agreementHash.isNotEmpty) ...[
                                    const SizedBox(height: 10),
                                    BlobImageView(
                                      blobHash: debt.agreementHash,
                                      height: 60,
                                      borderRadius: 8,
                                    ),
                                  ],
                                  const SizedBox(height: 12),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      if (!isSettled)
                                        ElevatedButton.icon(
                                          onPressed: () => _showAddPaymentDialog(debt),
                                          icon: const Icon(Icons.price_check, size: 14),
                                          label: const Text('Log Installment'),
                                          style: ElevatedButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                            textStyle: const TextStyle(fontSize: 12),
                                          ),
                                        ),
                                      const SizedBox(width: 8),
                                      IconButton(
                                        icon: Icon(Icons.edit_outlined, size: 18, color: VaultTheme.textSecondary),
                                        onPressed: () => _showAddDebtDialog(debt),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.delete_outline, size: 18, color: VaultTheme.danger),
                                        onPressed: () async {
                                          await DatabaseHelper.instance.deleteDebt(debt.id, DeviceIdentity.instance.deviceId);
                                          SyncEngine.instance.syncWithAllOnlinePeers();
                                          _loadDebts();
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
