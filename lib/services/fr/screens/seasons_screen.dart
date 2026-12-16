import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/models/season_model.dart';
import '../../../core/theme/theme.dart';

class SeasonsScreen extends StatefulWidget {
  const SeasonsScreen({super.key});

  @override
  State<SeasonsScreen> createState() => _SeasonsScreenState();
}

class _SeasonsScreenState extends State<SeasonsScreen> {
  IncomeSeason? _activeSeason;
  List<SeasonExpense> _expenses = [];
  List<SeasonTopUp> _topUps = [];
  List<IncomeSeason> _pastSeasons = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final active = await DatabaseHelper.instance.getActiveSeason();
    List<SeasonExpense> expenses = [];
    List<SeasonTopUp> topUps = [];
    if (active != null) {
      expenses = await DatabaseHelper.instance.getSeasonExpenses(active.id);
      topUps = await DatabaseHelper.instance.getSeasonTopUps(active.id);
    }
    final all = await DatabaseHelper.instance.getAllSeasons();
    final past = all.where((s) => !s.isActive).toList();

    if (mounted) {
      setState(() {
        _activeSeason = active;
        _expenses = expenses;
        _topUps = topUps;
        _pastSeasons = past;
        _isLoading = false;
      });
    }
  }

  double get _totalSpent => _expenses.fold(0.0, (sum, e) => sum + e.amount);
  double get _totalTopUps => _topUps.fold(0.0, (sum, t) => sum + t.amount);

  void _showNewSeasonDialog() {
    final titleController = TextEditingController();
    final balanceController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Start New Income Season', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Each season is a self-contained financial cycle. Past balances will not bleed into this pool.',
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: titleController,
              decoration: const InputDecoration(
                labelText: 'Season Title (e.g. October Allowance)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: balanceController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Starting Pool (USD)',
                prefixText: '\$ ',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final title = titleController.text.trim();
              final bal = double.tryParse(balanceController.text.trim()) ?? 0.0;
              if (title.isEmpty || bal <= 0) return;

              const uuid = Uuid();
              final now = DateTime.now();
              final newSeason = IncomeSeason(
                id: uuid.v4(),
                title: title,
                startingBalance: bal,
                currentBalance: bal,
                startDate: now,
                isActive: true,
                createdAt: now,
                updatedAt: now,
              );
              Navigator.pop(ctx);
              await DatabaseHelper.instance.insertSeason(newSeason);
              _loadData();
            },
            style: ElevatedButton.styleFrom(backgroundColor: VaultTheme.emerald, foregroundColor: Colors.white),
            child: const Text('Start Season'),
          ),
        ],
      ),
    );
  }

  void _showAddExpenseDialog() {
    if (_activeSeason == null) return;
    final descController = TextEditingController();
    final amountController = TextEditingController();
    String category = 'Food & Groceries';
    final categories = ['Food & Groceries', 'Transport', 'Wi-Fi / Airtime', 'Academic / Books', 'Health', 'Personal'];

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Log Expense from Season', style: TextStyle(fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: descController,
                decoration: const InputDecoration(labelText: 'Description / Item', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amountController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Amount (USD)', prefixText: '\$ ', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: category,
                decoration: const InputDecoration(labelText: 'Category', border: OutlineInputBorder()),
                items: categories.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                onChanged: (val) {
                  if (val != null) setDialogState(() => category = val);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                final desc = descController.text.trim();
                final amt = double.tryParse(amountController.text.trim()) ?? 0.0;
                if (amt <= 0) return;

                const uuid = Uuid();
                final now = DateTime.now();
                final exp = SeasonExpense(
                  id: uuid.v4(),
                  seasonId: _activeSeason!.id,
                  category: category,
                  amount: amt,
                  description: desc,
                  date: now,
                  createdAt: now,
                  updatedAt: now,
                );
                Navigator.pop(ctx);
                await DatabaseHelper.instance.insertSeasonExpense(exp);
                _loadData();
              },
              style: ElevatedButton.styleFrom(backgroundColor: VaultTheme.danger, foregroundColor: Colors.white),
              child: const Text('Log Expense'),
            ),
          ],
        ),
      ),
    );
  }

  void _showAddTopUpDialog() {
    if (_activeSeason == null) return;
    final sourceController = TextEditingController();
    final amountController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Mid-Season Top-Up', style: TextStyle(fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Add extra money to this active season pool without creating a new season.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: sourceController,
              decoration: const InputDecoration(labelText: 'Source (e.g. Gig, Gift)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Amount (USD)', prefixText: '\$ ', border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final src = sourceController.text.trim();
              final amt = double.tryParse(amountController.text.trim()) ?? 0.0;
              if (amt <= 0) return;

              const uuid = Uuid();
              final now = DateTime.now();
              final top = SeasonTopUp(
                id: uuid.v4(),
                seasonId: _activeSeason!.id,
                amount: amt,
                source: src,
                date: now,
                createdAt: now,
                updatedAt: now,
              );
              Navigator.pop(ctx);
              await DatabaseHelper.instance.insertSeasonTopUp(top);
              _loadData();
            },
            style: ElevatedButton.styleFrom(backgroundColor: VaultTheme.emerald, foregroundColor: Colors.white),
            child: const Text('Add to Pool'),
          ),
        ],
      ),
    );
  }

  void _closeActiveSeason() {
    if (_activeSeason == null) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Seal Current Season?'),
        content: Text(
          'This will close "${_activeSeason!.title}". It will be saved in your historical records, and will not bleed into your next season.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Keep Active')),
          ElevatedButton(
            onPressed: () async {
              final sId = _activeSeason!.id;
              Navigator.pop(ctx);
              await DatabaseHelper.instance.closeSeason(sId);
              _loadData();
            },
            style: ElevatedButton.styleFrom(backgroundColor: VaultTheme.emerald, foregroundColor: Colors.white),
            child: const Text('Seal Season'),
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
      body: SingleChildScrollView(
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
                      'Income Seasons',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Isolated money cycles • Zero bleed between seasons',
                      style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                    ),
                  ],
                ),
                ElevatedButton.icon(
                  onPressed: _showNewSeasonDialog,
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('New Season'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: VaultTheme.emerald,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 20),

            // Active Season Card
            if (_activeSeason == null)
              _buildNoActiveSeasonCard()
            else
              _buildActiveSeasonCard(),

            const SizedBox(height: 24),

            // Expense History
            if (_activeSeason != null) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Expenses in Season (${_expenses.length})',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                  ),
                  Text(
                    'Total Spent: \$${_totalSpent.toStringAsFixed(2)}',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: VaultTheme.danger),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_expenses.isEmpty)
                Container(
                  padding: const EdgeInsets.all(20),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Text('No expenses logged in this season yet.', style: TextStyle(color: AppColors.textMuted)),
                )
              else
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _expenses.length,
                  separatorBuilder: (c, i) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final exp = _expenses[index];
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: VaultTheme.danger.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(Icons.arrow_downward_rounded, size: 16, color: VaultTheme.danger),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  exp.description.isNotEmpty ? exp.description : exp.category,
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${exp.category} • ${DateFormat('d MMM, HH:mm').format(exp.date)}',
                                  style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '-\$${exp.amount.toStringAsFixed(2)}',
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: VaultTheme.danger),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            icon: Icon(Icons.close, size: 16, color: AppColors.textMuted),
                            onPressed: () async {
                              await DatabaseHelper.instance.deleteSeasonExpense(exp.id, exp.seasonId, exp.amount);
                              _loadData();
                            },
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],

            const SizedBox(height: 28),

            // Past Seasons Section (Zero Bleed archive)
            if (_pastSeasons.isNotEmpty) ...[
              Text(
                'Archived Past Seasons',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
              ),
              const SizedBox(height: 10),
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _pastSeasons.length,
                separatorBuilder: (c, i) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final s = _pastSeasons[index];
                  return Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                            const SizedBox(height: 2),
                            Text(
                              'Started ${DateFormat('d MMM yyyy').format(s.startDate)} • Initial: \$${s.startingBalance.toStringAsFixed(2)}',
                              style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                            ),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Text(
                            'Ended with \$${s.currentBalance.toStringAsFixed(2)}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: s.currentBalance >= 0 ? VaultTheme.emeraldDark : VaultTheme.danger,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildNoActiveSeasonCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Icon(Icons.calendar_month_outlined, size: 48, color: VaultTheme.emerald.withValues(alpha: 0.6)),
          const SizedBox(height: 12),
          Text(
            'No Active Income Season',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 6),
          Text(
            'Start a new season with your latest cash inflow (e.g. 200 USD). Previous balances will not affect it.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _showNewSeasonDialog,
            icon: const Icon(Icons.add),
            label: const Text('Start Season Now'),
            style: ElevatedButton.styleFrom(
              backgroundColor: VaultTheme.emerald,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveSeasonCard() {
    final s = _activeSeason!;
    final totalPool = s.startingBalance + _totalTopUps;
    final remaining = s.currentBalance;
    final burnPercent = totalPool > 0 ? (_totalSpent / totalPool).clamp(0.0, 1.0) : 0.0;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: VaultTheme.emerald.withValues(alpha: 0.3), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: VaultTheme.emerald.withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: VaultTheme.emerald.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.bolt_rounded, size: 14, color: VaultTheme.emerald),
                    SizedBox(width: 4),
                    Text(
                      'ACTIVE SEASON',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: VaultTheme.emerald),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(Icons.archive_outlined, size: 20, color: AppColors.textSecondary),
                tooltip: 'Seal / Close Season',
                onPressed: _closeActiveSeason,
              ),
            ],
          ),

          const SizedBox(height: 12),
          Text(s.title, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          Text(
            'Started on ${DateFormat('d MMMM yyyy').format(s.startDate)} • Initial Pool: \$${s.startingBalance.toStringAsFixed(2)}',
            style: TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),

          const SizedBox(height: 20),

          // Balance Display
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('REMAINING POOL', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.textSecondary)),
                  const SizedBox(height: 4),
                  Text(
                    '\$${remaining.toStringAsFixed(2)}',
                    style: TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w900,
                      color: remaining >= 0 ? AppColors.textPrimary : VaultTheme.danger,
                      letterSpacing: -1,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('Total Pool: \$${totalPool.toStringAsFixed(2)}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
                  if (_totalTopUps > 0)
                    Text('+ \$${_totalTopUps.toStringAsFixed(2)} top-ups', style: const TextStyle(fontSize: 11, color: VaultTheme.emerald)),
                ],
              ),
            ],
          ),

          const SizedBox(height: 14),

          // Burn Progress Bar
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: burnPercent,
              minHeight: 8,
              backgroundColor: AppColors.surfaceElevated,
              valueColor: AlwaysStoppedAnimation<Color>(
                burnPercent > 0.85 ? VaultTheme.danger : (burnPercent > 0.6 ? VaultTheme.gold : VaultTheme.emerald),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('${(burnPercent * 100).toStringAsFixed(0)}% spent', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
              Text('\$${_totalSpent.toStringAsFixed(2)} spent of \$${totalPool.toStringAsFixed(2)}', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
            ],
          ),

          const SizedBox(height: 20),

          // Quick Action Buttons
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _showAddExpenseDialog,
                  icon: const Icon(Icons.remove, size: 16),
                  label: const Text('Log Expense'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: VaultTheme.danger,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _showAddTopUpDialog,
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Top Up Pool'),
                  style: ElevatedButton.styleFrom(
                    foregroundColor: VaultTheme.emerald,
                    side: const BorderSide(color: VaultTheme.emerald),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
