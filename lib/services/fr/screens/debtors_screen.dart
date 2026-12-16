import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/models/debtor_model.dart';
import '../../../core/p2p/device_identity.dart';
import '../../../core/p2p/sync_engine.dart';
import '../../../core/theme/theme.dart';
import '../widgets/blob_image_view.dart';
import '../widgets/image_picker_button.dart';
import '../widgets/p2p_sync_pill.dart';

class DebtorsScreen extends StatefulWidget {
  const DebtorsScreen({super.key});

  @override
  State<DebtorsScreen> createState() => _DebtorsScreenState();
}

class _DebtorsScreenState extends State<DebtorsScreen> {
  List<Debtor> _debtors = [];
  final Map<String, double> _paidAmounts = {};
  bool _isLoading = true;
  final currencyFormat = NumberFormat.currency(symbol: '\$', decimalDigits: 2);
  final dateFormat = DateFormat('MMM dd, yyyy');

  @override
  void initState() {
    super.initState();
    _loadDebtors();
  }

  Future<void> _loadDebtors() async {
    setState(() => _isLoading = true);
    final items = await DatabaseHelper.instance.getAllDebtors();
    final Map<String, double> paidMap = {};
    for (final d in items) {
      paidMap[d.id] = await DatabaseHelper.instance.getDebtorPaidTotal(d.id);
    }

    if (mounted) {
      setState(() {
        _debtors = items;
        _paidAmounts.clear();
        _paidAmounts.addAll(paidMap);
        _isLoading = false;
      });
    }
  }

  double get _totalOutstanding {
    double total = 0.0;
    for (final d in _debtors) {
      final paid = _paidAmounts[d.id] ?? 0.0;
      total += (d.totalLent - paid).clamp(0.0, double.infinity);
    }
    return total;
  }

  void _showAddDebtorDialog([Debtor? editItem]) {
    final nameCtrl = TextEditingController(text: editItem?.name ?? '');
    final phoneCtrl = TextEditingController(text: editItem?.phone ?? '');
    final amountCtrl = TextEditingController(text: editItem != null ? editItem.totalLent.toStringAsFixed(2) : '');
    final notesCtrl = TextEditingController(text: editItem?.notes ?? '');
    DateTime dateLent = editItem?.dateLent ?? DateTime.now();
    DateTime? dueDate = editItem?.expectedDueDate;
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
                          editItem == null ? 'Track Person Who Owes You' : 'Edit Debtor',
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
                        labelText: 'Debtor Name',
                        hintText: 'e.g. John Doe, Cousin Sam',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: phoneCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Phone / Contact Info',
                        hintText: 'e.g. +263 77 123 4567',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Total Amount Lent (\$)',
                        prefixIcon: Icon(Icons.attach_money, color: VaultTheme.blue),
                      ),
                    ),
                    const SizedBox(height: 12),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Date Lent', style: TextStyle(fontSize: 13, color: VaultTheme.textSecondary)),
                      subtitle: Text(dateFormat.format(dateLent), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                      trailing: const Icon(Icons.calendar_today, size: 20, color: VaultTheme.blue),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: dateLent,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2030),
                        );
                        if (picked != null) setDialogState(() => dateLent = picked);
                      },
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Expected Repayment Due Date (Optional)', style: TextStyle(fontSize: 13, color: VaultTheme.textSecondary)),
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
                      label: 'Agreement / Receipt Photo (Optional)',
                      onImageSelected: (hash) {
                        agreementHash = hash;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: notesCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Notes / Reason',
                        hintText: 'e.g. Lent for car repair; promised to pay next payday',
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
                                  const SnackBar(content: Text('Please enter debtor name and amount')),
                                );
                                return;
                              }

                              final now = DateTime.now();
                              final deviceId = DeviceIdentity.instance.deviceId;

                              if (editItem == null) {
                                final newItem = Debtor(
                                  id: const Uuid().v4(),
                                  name: name,
                                  phone: phoneCtrl.text.trim(),
                                  totalLent: amount,
                                  dateLent: dateLent,
                                  expectedDueDate: dueDate,
                                  notes: notesCtrl.text.trim(),
                                  agreementHash: agreementHash,
                                  createdAt: now,
                                  updatedAt: now,
                                );
                                await DatabaseHelper.instance.insertDebtor(newItem, deviceId);
                              } else {
                                final updated = editItem.copyWith(
                                  name: name,
                                  phone: phoneCtrl.text.trim(),
                                  totalLent: amount,
                                  dateLent: dateLent,
                                  expectedDueDate: dueDate,
                                  notes: notesCtrl.text.trim(),
                                  agreementHash: agreementHash,
                                  updatedAt: now,
                                );
                                await DatabaseHelper.instance.updateDebtor(updated, deviceId);
                              }

                              SyncEngine.instance.syncWithAllOnlinePeers();
                              if (ctx.mounted) Navigator.of(ctx).pop();
                              _loadDebtors();
                            },
                            child: Text(editItem == null ? 'Record Debtor' : 'Save Changes'),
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

  void _showAddPaymentDialog(Debtor debtor) {
    final amountCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String paymentMethod = 'Cash';
    String receiptHash = '';
    final remaining = (debtor.totalLent - (_paidAmounts[debtor.id] ?? 0.0)).clamp(0.0, double.infinity);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            backgroundColor: VaultTheme.surface,
            title: Text('Record Repayment: ${debtor.name}', style: const TextStyle(fontSize: 16)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Remaining Balance: ${currencyFormat.format(remaining)}', style: const TextStyle(color: VaultTheme.blue, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amountCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Amount Paid (\$)',
                      hintText: '0.00',
                      prefixIcon: Icon(Icons.attach_money, color: VaultTheme.emerald),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: paymentMethod,
                    decoration: const InputDecoration(labelText: 'Payment Method'),
                    dropdownColor: VaultTheme.surfaceElevated,
                    items: ['Cash', 'Bank Transfer', 'Mobile Money / EcoCash', 'Card'].map((m) {
                      return DropdownMenuItem(value: m, child: Text(m));
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) setDialogState(() => paymentMethod = val);
                    },
                  ),
                  const SizedBox(height: 12),
                  ImagePickerField(
                    initialHash: receiptHash,
                    label: 'Repayment Proof / Receipt Photo',
                    onImageSelected: (hash) => receiptHash = hash,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: notesCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Notes',
                      hintText: 'e.g. Paid in full / installment 1 of 2',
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
                  final payment = DebtorPayment(
                    id: const Uuid().v4(),
                    debtorId: debtor.id,
                    amount: amount,
                    paymentDate: now,
                    paymentMethod: paymentMethod,
                    notes: notesCtrl.text.trim(),
                    receiptHash: receiptHash,
                    createdAt: now,
                    updatedAt: now,
                  );

                  await DatabaseHelper.instance.insertDebtorPayment(payment, DeviceIdentity.instance.deviceId);
                  SyncEngine.instance.syncWithAllOnlinePeers();
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  _loadDebtors();
                },
                child: const Text('Save Repayment'),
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
        title: const Text('Debtors (Money Owed to Me)'),
        actions: const [
          P2PSyncPill(),
          SizedBox(width: 16),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddDebtorDialog(),
        icon: const Icon(Icons.person_add_outlined),
        label: const Text('Record Debtor'),
      ),
      body: Column(
        children: [
          // Total Outstanding Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            color: VaultTheme.surface,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('OUTSTANDING RECEIVABLES', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 1.1, color: VaultTheme.textSecondary)),
                    const SizedBox(height: 4),
                    Text(
                      currencyFormat.format(_totalOutstanding),
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: VaultTheme.blue),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: VaultTheme.blue.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.handshake_outlined, color: VaultTheme.blue, size: 24),
                ),
              ],
            ),
          ),

          // Debtors List
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: VaultTheme.emerald))
                : _debtors.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.groups_outlined, size: 48, color: VaultTheme.textMuted.withValues(alpha: 0.4)),
                            const SizedBox(height: 12),
                            Text('No debtors tracked', style: TextStyle(color: VaultTheme.textMuted)),
                            const SizedBox(height: 4),
                            Text('Track money lent out so it never slips through your fingers', style: TextStyle(fontSize: 12, color: VaultTheme.textMuted)),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _loadDebtors,
                        color: VaultTheme.emerald,
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
                          itemCount: _debtors.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                            final debtor = _debtors[index];
                            final paid = _paidAmounts[debtor.id] ?? 0.0;
                            final remaining = (debtor.totalLent - paid).clamp(0.0, double.infinity);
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
                                            backgroundColor: (isSettled ? VaultTheme.emerald : VaultTheme.blue).withValues(alpha: 0.15),
                                            child: Icon(
                                              isSettled ? Icons.check_circle_outline : Icons.person_outline,
                                              color: isSettled ? VaultTheme.emerald : VaultTheme.blue,
                                              size: 18,
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(debtor.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                              if (debtor.phone.isNotEmpty)
                                                Text(debtor.phone, style: TextStyle(color: VaultTheme.textSecondary, fontSize: 11)),
                                            ],
                                          ),
                                        ],
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: (isSettled ? VaultTheme.emerald : VaultTheme.warning).withValues(alpha: 0.15),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          isSettled ? 'SETTLED' : 'ACTIVE',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: isSettled ? VaultTheme.emerald : VaultTheme.warning,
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
                                          Text('Lent Amount', style: TextStyle(fontSize: 11, color: VaultTheme.textSecondary)),
                                          Text(currencyFormat.format(debtor.totalLent), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                        ],
                                      ),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text('Paid Back', style: TextStyle(fontSize: 11, color: VaultTheme.textSecondary)),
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
                                  if (debtor.expectedDueDate != null) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                      'Due: ${dateFormat.format(debtor.expectedDueDate!)}',
                                      style: const TextStyle(fontSize: 11, color: VaultTheme.gold),
                                    ),
                                  ],
                                  if (debtor.agreementHash.isNotEmpty) ...[
                                    const SizedBox(height: 10),
                                    BlobImageView(
                                      blobHash: debtor.agreementHash,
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
                                          onPressed: () => _showAddPaymentDialog(debtor),
                                          icon: const Icon(Icons.payment, size: 14),
                                          label: const Text('Log Repayment'),
                                          style: ElevatedButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                            textStyle: const TextStyle(fontSize: 12),
                                          ),
                                        ),
                                      const SizedBox(width: 8),
                                      IconButton(
                                        icon: Icon(Icons.edit_outlined, size: 18, color: VaultTheme.textSecondary),
                                        onPressed: () => _showAddDebtorDialog(debtor),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.delete_outline, size: 18, color: VaultTheme.danger),
                                        onPressed: () async {
                                          await DatabaseHelper.instance.deleteDebtor(debtor.id, DeviceIdentity.instance.deviceId);
                                          SyncEngine.instance.syncWithAllOnlinePeers();
                                          _loadDebtors();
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
