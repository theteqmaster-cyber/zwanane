import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/models/debt_model.dart';
import '../../../core/models/debtor_model.dart';
import '../../../core/p2p/device_identity.dart';
import '../../../core/theme/theme.dart';

class LedgerScreen extends StatefulWidget {
  const LedgerScreen({super.key});

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  bool _showWhoOwesMe = true; // true = Debtors, false = CreditorDebts
  List<Debtor> _debtors = [];
  Map<String, double> _debtorPaid = {};

  List<CreditorDebt> _debts = [];
  Map<String, double> _debtPaid = {};

  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  String get _deviceId => DeviceIdentity.instance.deviceId;

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final db = DatabaseHelper.instance;

    final debtorsList = await db.getAllDebtors();
    final Map<String, double> debtorMap = {};
    for (final d in debtorsList) {
      debtorMap[d.id] = await db.getDebtorPaidTotal(d.id);
    }

    final debtsList = await db.getAllDebts();
    final Map<String, double> debtMap = {};
    for (final d in debtsList) {
      debtMap[d.id] = await db.getDebtPaidTotal(d.id);
    }

    if (mounted) {
      setState(() {
        _debtors = debtorsList;
        _debtorPaid = debtorMap;
        _debts = debtsList;
        _debtPaid = debtMap;
        _isLoading = false;
      });
    }
  }

  double get _totalToCollect {
    double sum = 0.0;
    for (final d in _debtors) {
      if (d.status != 'settled') {
        final paid = _debtorPaid[d.id] ?? 0.0;
        final rem = (d.totalLent - paid).clamp(0.0, double.infinity);
        sum += rem;
      }
    }
    return sum;
  }

  double get _totalIOwe {
    double sum = 0.0;
    for (final d in _debts) {
      if (d.status != 'settled') {
        final paid = _debtPaid[d.id] ?? 0.0;
        final rem = (d.totalBorrowed - paid).clamp(0.0, double.infinity);
        sum += rem;
      }
    }
    return sum;
  }

  void _showAddDialog() {
    final nameController = TextEditingController();
    final amountController = TextEditingController();
    final notesController = TextEditingController();
    final phoneController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          _showWhoOwesMe ? 'Record Someone Who Owes Me' : 'Record Someone I Owe',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: InputDecoration(
                labelText: _showWhoOwesMe ? 'Person Name (Borrower)' : 'Creditor Name (Lender)',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Amount (USD)', prefixText: '\$ ', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: phoneController,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone / Contact (Optional)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: notesController,
              decoration: const InputDecoration(labelText: 'Notes / Reason (e.g. Lunch, Taxi)', border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final name = nameController.text.trim();
              final amt = double.tryParse(amountController.text.trim()) ?? 0.0;
              final notes = notesController.text.trim();
              final phone = phoneController.text.trim();
              if (name.isEmpty || amt <= 0) return;

              const uuid = Uuid();
              final now = DateTime.now();

              if (_showWhoOwesMe) {
                final debtor = Debtor(
                  id: uuid.v4(),
                  name: name,
                  phone: phone,
                  totalLent: amt,
                  dateLent: now,
                  notes: notes,
                  status: 'active',
                  createdAt: now,
                  updatedAt: now,
                );
                Navigator.pop(ctx);
                await DatabaseHelper.instance.insertDebtor(debtor, _deviceId);
              } else {
                final debt = CreditorDebt(
                  id: uuid.v4(),
                  creditorName: name,
                  totalBorrowed: amt,
                  borrowDate: now,
                  notes: notes,
                  status: 'active',
                  createdAt: now,
                  updatedAt: now,
                );
                Navigator.pop(ctx);
                await DatabaseHelper.instance.insertDebt(debt, _deviceId);
              }
              _loadData();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: _showWhoOwesMe ? VaultTheme.emerald : VaultTheme.danger,
              foregroundColor: Colors.white,
            ),
            child: const Text('Save Record'),
          ),
        ],
      ),
    );
  }

  void _showLogPaymentDialog({required String id, required String name, required double remaining, required bool isDebtor}) {
    final amountController = TextEditingController();
    final noteController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Log Repayment: $name', style: const TextStyle(fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Current Remaining Balance: \$${remaining.toStringAsFixed(2)}',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Payment Amount (USD)', prefixText: '\$ ', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: noteController,
              decoration: const InputDecoration(labelText: 'Note (e.g. Cash, EcoCash)', border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final amt = double.tryParse(amountController.text.trim()) ?? 0.0;
              if (amt <= 0) return;

              const uuid = Uuid();
              final now = DateTime.now();

              if (isDebtor) {
                final payment = DebtorPayment(
                  id: uuid.v4(),
                  debtorId: id,
                  amount: amt,
                  paymentDate: now,
                  notes: noteController.text.trim(),
                  createdAt: now,
                  updatedAt: now,
                );
                Navigator.pop(ctx);
                await DatabaseHelper.instance.insertDebtorPayment(payment, _deviceId);
                if (amt >= remaining) {
                  final d = _debtors.firstWhere((x) => x.id == id);
                  await DatabaseHelper.instance.updateDebtor(Debtor(
                    id: d.id,
                    name: d.name,
                    phone: d.phone,
                    totalLent: d.totalLent,
                    dateLent: d.dateLent,
                    notes: d.notes,
                    status: 'settled',
                    createdAt: d.createdAt,
                    updatedAt: now,
                  ), _deviceId);
                }
              } else {
                final payment = DebtPayment(
                  id: uuid.v4(),
                  debtId: id,
                  amount: amt,
                  paymentDate: now,
                  notes: noteController.text.trim(),
                  createdAt: now,
                  updatedAt: now,
                );
                Navigator.pop(ctx);
                await DatabaseHelper.instance.insertDebtPayment(payment, _deviceId);
                if (amt >= remaining) {
                  final d = _debts.firstWhere((x) => x.id == id);
                  await DatabaseHelper.instance.updateDebt(CreditorDebt(
                    id: d.id,
                    creditorName: d.creditorName,
                    totalBorrowed: d.totalBorrowed,
                    borrowDate: d.borrowDate,
                    notes: d.notes,
                    status: 'settled',
                    createdAt: d.createdAt,
                    updatedAt: now,
                  ), _deviceId);
                }
              }
              _loadData();
            },
            style: ElevatedButton.styleFrom(backgroundColor: VaultTheme.emerald, foregroundColor: Colors.white),
            child: const Text('Log Payment'),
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
            // Top Bar
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Debts & Debtors',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Who owes me & who I owe • Clear 2-way ledger',
                      style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                    ),
                  ],
                ),
                ElevatedButton.icon(
                  onPressed: _showAddDialog,
                  icon: const Icon(Icons.add, size: 16),
                  label: Text(_showWhoOwesMe ? 'Add Debtor' : 'Add Debt'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _showWhoOwesMe ? VaultTheme.emerald : VaultTheme.danger,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 16),

            // Segmented 2-Way Switch
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _showWhoOwesMe = true),
                      borderRadius: BorderRadius.circular(9),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: _showWhoOwesMe ? Colors.white : Colors.transparent,
                          borderRadius: BorderRadius.circular(9),
                          boxShadow: _showWhoOwesMe
                              ? [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4, offset: const Offset(0, 2))]
                              : null,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.arrow_circle_down_rounded, size: 17, color: _showWhoOwesMe ? VaultTheme.emerald : AppColors.textMuted),
                            const SizedBox(width: 8),
                            Text(
                              'Who Owes Me (${_debtors.where((d) => d.status != "settled").length})',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: _showWhoOwesMe ? AppColors.textPrimary : AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _showWhoOwesMe = false),
                      borderRadius: BorderRadius.circular(9),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: !_showWhoOwesMe ? Colors.white : Colors.transparent,
                          borderRadius: BorderRadius.circular(9),
                          boxShadow: !_showWhoOwesMe
                              ? [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4, offset: const Offset(0, 2))]
                              : null,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.arrow_circle_up_rounded, size: 17, color: !_showWhoOwesMe ? VaultTheme.danger : AppColors.textMuted),
                            const SizedBox(width: 8),
                            Text(
                              'Who I Owe (${_debts.where((d) => d.status != "settled").length})',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: !_showWhoOwesMe ? AppColors.textPrimary : AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // High Level Total Card
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: BoxDecoration(
                color: _showWhoOwesMe ? VaultTheme.emerald.withValues(alpha: 0.08) : VaultTheme.danger.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _showWhoOwesMe ? VaultTheme.emerald.withValues(alpha: 0.25) : VaultTheme.danger.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _showWhoOwesMe ? 'TOTAL MONEY TO COLLECT' : 'TOTAL MONEY I OWE',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          color: _showWhoOwesMe ? VaultTheme.emeraldDark : VaultTheme.danger,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '\$${(_showWhoOwesMe ? _totalToCollect : _totalIOwe).toStringAsFixed(2)}',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                          color: _showWhoOwesMe ? VaultTheme.emeraldDark : VaultTheme.danger,
                          letterSpacing: -0.5,
                        ),
                      ),
                    ],
                  ),
                  Icon(
                    _showWhoOwesMe ? Icons.account_balance_wallet_rounded : Icons.credit_card_off_rounded,
                    size: 32,
                    color: (_showWhoOwesMe ? VaultTheme.emerald : VaultTheme.danger).withValues(alpha: 0.5),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            // Records List
            Expanded(
              child: _showWhoOwesMe ? _buildDebtorsList() : _buildDebtsList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDebtorsList() {
    if (_debtors.isEmpty) {
      return Center(child: Text('No debtors recorded.', style: TextStyle(color: AppColors.textMuted)));
    }

    return ListView.separated(
      itemCount: _debtors.length,
      separatorBuilder: (c, i) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final d = _debtors[index];
        final paid = _debtorPaid[d.id] ?? 0.0;
        final remaining = (d.totalLent - paid).clamp(0.0, double.infinity);
        final isSettled = d.status == 'settled' || remaining <= 0;

        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isSettled ? Colors.white.withValues(alpha: 0.7) : AppColors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: isSettled ? AppColors.border : VaultTheme.emerald.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(d.name, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
                        if (isSettled) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: VaultTheme.emerald.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text('SETTLED', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: VaultTheme.emerald)),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${d.notes.isNotEmpty ? d.notes : 'Loan'} • Lent on ${DateFormat('d MMM yyyy').format(d.dateLent)}',
                      style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                    ),
                    if (paid > 0 && !isSettled)
                      Text(
                        'Total lent: \$${d.totalLent.toStringAsFixed(2)} • Paid: \$${paid.toStringAsFixed(2)}',
                        style: const TextStyle(fontSize: 11, color: VaultTheme.emerald),
                      ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '\$${remaining.toStringAsFixed(2)}',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: isSettled ? AppColors.textMuted : VaultTheme.emeraldDark,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (!isSettled)
                    Row(
                      children: [
                        OutlinedButton(
                          onPressed: () => _showLogPaymentDialog(id: d.id, name: d.name, remaining: remaining, isDebtor: true),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            foregroundColor: VaultTheme.emerald,
                            side: const BorderSide(color: VaultTheme.emerald),
                          ),
                          child: const Text('Repayment', style: TextStyle(fontSize: 11)),
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(width: 6),
              IconButton(
                icon: Icon(Icons.close, size: 16, color: AppColors.textMuted),
                onPressed: () async {
                  await DatabaseHelper.instance.deleteDebtor(d.id, _deviceId);
                  _loadData();
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDebtsList() {
    if (_debts.isEmpty) {
      return Center(child: Text('No debts recorded.', style: TextStyle(color: AppColors.textMuted)));
    }

    return ListView.separated(
      itemCount: _debts.length,
      separatorBuilder: (c, i) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final d = _debts[index];
        final paid = _debtPaid[d.id] ?? 0.0;
        final remaining = (d.totalBorrowed - paid).clamp(0.0, double.infinity);
        final isSettled = d.status == 'settled' || remaining <= 0;

        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isSettled ? Colors.white.withValues(alpha: 0.7) : AppColors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: isSettled ? AppColors.border : VaultTheme.danger.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(d.creditorName, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
                        if (isSettled) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: VaultTheme.emerald.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text('SETTLED', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: VaultTheme.emerald)),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${d.notes.isNotEmpty ? d.notes : 'Borrowed'} • Date: ${DateFormat('d MMM yyyy').format(d.borrowDate)}',
                      style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                    ),
                    if (paid > 0 && !isSettled)
                      Text(
                        'Total borrowed: \$${d.totalBorrowed.toStringAsFixed(2)} • Paid: \$${paid.toStringAsFixed(2)}',
                        style: const TextStyle(fontSize: 11, color: VaultTheme.danger),
                      ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '\$${remaining.toStringAsFixed(2)}',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: isSettled ? AppColors.textMuted : VaultTheme.danger,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (!isSettled)
                    Row(
                      children: [
                        OutlinedButton(
                          onPressed: () => _showLogPaymentDialog(id: d.id, name: d.creditorName, remaining: remaining, isDebtor: false),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            foregroundColor: VaultTheme.danger,
                            side: const BorderSide(color: VaultTheme.danger),
                          ),
                          child: const Text('Repayment', style: TextStyle(fontSize: 11)),
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(width: 6),
              IconButton(
                icon: Icon(Icons.close, size: 16, color: AppColors.textMuted),
                onPressed: () async {
                  await DatabaseHelper.instance.deleteDebt(d.id, _deviceId);
                  _loadData();
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
