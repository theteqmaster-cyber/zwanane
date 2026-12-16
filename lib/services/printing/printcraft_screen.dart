import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/constants.dart';
import '../../core/database/database_helper.dart';
import '../../core/models/print_client_model.dart';
import '../../core/models/print_job_model.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/p2p/device_identity.dart';
import '../../core/p2p/sync_engine.dart';
import '../../core/theme/theme.dart';
import '../fr/widgets/p2p_sync_pill.dart';
import 'widgets/print_clients_tab.dart';

class PrintCraftScreen extends StatefulWidget {
  const PrintCraftScreen({super.key});

  @override
  State<PrintCraftScreen> createState() => _PrintCraftScreenState();
}

class _PrintCraftScreenState extends State<PrintCraftScreen> {
  List<PrintJob> _jobs = [];
  List<PrintClient> _clients = [];
  List<PrintResource> _resources = [];
  List<PrintWithdrawal> _withdrawals = [];
  bool _isLoading = true;
  int _activeFilter = 0; // 0: All, 1: Active, 2: Debts, 3: Completed, 4: Inventory, 5: Analytics, 6: Clients
  double _exchangeRate = 18.0; // 1 USD = 18 ZAR default

  @override
  void initState() {
    super.initState();
    SyncEngine.instance.remoteChangeVersion.addListener(_onExternalSync);
    _loadExchangeRate();
    _loadData(seedClients: true);
  }

  @override
  void dispose() {
    SyncEngine.instance.remoteChangeVersion.removeListener(_onExternalSync);
    super.dispose();
  }

  void _onExternalSync() {
    _loadData();
  }

  Future<void> _loadExchangeRate() async {
    final prefs = await SharedPreferences.getInstance();
    final rate = prefs.getDouble(AppConstants.prefPrintExchangeRate) ?? 18.0;
    if (mounted) setState(() => _exchangeRate = rate);
  }

  Future<void> _saveExchangeRate(double newRate) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(AppConstants.prefPrintExchangeRate, newRate);
    if (mounted) setState(() => _exchangeRate = newRate);
  }

  Future<void> _loadData({bool seedClients = false}) async {
    if (seedClients) {
      await DatabaseHelper.instance.seedPrintClientsFromJobsIfMissing(
        DeviceIdentity.instance.deviceId,
      );
    }
    final jobs = await DatabaseHelper.instance.getAllPrintJobs();
    final clients = await DatabaseHelper.instance.getAllPrintClients();
    final resources = await DatabaseHelper.instance.getAllPrintResources();
    final withdrawals = await DatabaseHelper.instance.getAllPrintWithdrawals();
    if (mounted) {
      setState(() {
        _jobs = jobs;
        _clients = clients;
        _resources = resources;
        _withdrawals = withdrawals;
        _isLoading = false;
      });
    }
  }

  String _formatDualCurrency(double zar) {
    final usd = zar / (_exchangeRate > 0 ? _exchangeRate : 18.0);
    return 'R ${zar.toStringAsFixed(2)} (~\$${usd.toStringAsFixed(2)})';
  }

  List<PrintJob> get _filteredJobs {
    switch (_activeFilter) {
      case 1: // Active Queue
        return _jobs.where((j) => j.status != PrintJobStatus.completed && j.status != PrintJobStatus.cancelled).toList();
      case 2: // Unpaid Debts
        return _jobs.where((j) => !j.isFullyPaid && j.status != PrintJobStatus.cancelled).toList();
      case 3: // Completed
        return _jobs.where((j) => j.status == PrintJobStatus.completed).toList();
      case 0:
      default:
        return _jobs;
    }
  }

  @override
  Widget build(BuildContext context) {
    double totalRevenueZar = 0;
    double totalUnpaidZar = 0;
    int pendingCount = 0;
    double totalWithdrawalsZar = 0;

    for (final w in _withdrawals) {
      totalWithdrawalsZar += w.amount;
    }

    for (final j in _jobs) {
      if (j.status != PrintJobStatus.cancelled) {
        totalRevenueZar += j.totalPrice;
        if (!j.isFullyPaid) {
          totalUnpaidZar += j.balance;
        }
        if (j.status != PrintJobStatus.completed) {
          pendingCount++;
        }
      }
    }

    final compactRateLabel = _exchangeRate == _exchangeRate.roundToDouble()
        ? _exchangeRate.toStringAsFixed(0)
        : _exchangeRate.toStringAsFixed(1);

    final uniqueClientCount = {
      ..._clients.map((c) => c.normalizedKey),
      ..._jobs
          .where((j) => j.status != PrintJobStatus.cancelled)
          .map((j) => PrintClient.normalizeKey(j.clientName)),
    }.length;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          'Qprint Management',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
        ),
        leadingWidth: 90,
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: Icon(Icons.home_rounded, size: 20, color: AppColors.textPrimary),
              tooltip: 'Home Dashboard',
              onPressed: () => AppNavigation.toHome(context),
            ),
            if (Navigator.canPop(context))
              IconButton(
                icon: Icon(Icons.arrow_back_rounded, size: 20, color: AppColors.textPrimary),
                tooltip: 'Back',
                onPressed: () => Navigator.pop(context),
              ),
          ],
        ),
        actions: [
          // Compact Exchange Rate Pill Button (icon + number only)
          Tooltip(
            message: 'Exchange Rate: \$1 = R${_exchangeRate.toStringAsFixed(1)} — tap to edit',
            child: InkWell(
              onTap: _showExchangeRateDialog,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                margin: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.amber.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.amber.withValues(alpha: 0.3)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.attach_money_rounded, size: 14, color: AppColors.amber),
                    Text(
                      compactRateLabel,
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.amber),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            icon: Icon(Icons.add_rounded, size: 22, color: AppColors.textPrimary),
            tooltip: 'New Print Job',
            onPressed: () => _showAddJobSheet(context),
          ),
          const P2PSyncPill(),
          const SizedBox(width: 8),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadData,
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                children: [
                  // KPI Cards
                  Row(
                    children: [
                      Expanded(
                        child: _buildKpiCard(
                          title: 'Total Sales',
                          primaryValue: 'R ${totalRevenueZar.toStringAsFixed(0)}',
                          secondaryValue: totalWithdrawalsZar > 0
                              ? 'Net: R ${(totalRevenueZar - totalWithdrawalsZar).toStringAsFixed(0)}'
                              : '~\$${(totalRevenueZar / (_exchangeRate > 0 ? _exchangeRate : 18.0)).toStringAsFixed(1)}',
                          icon: Icons.point_of_sale_rounded,
                          accentColor: AppColors.amber,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _buildKpiCard(
                          title: 'Client Debts',
                          primaryValue: 'R ${totalUnpaidZar.toStringAsFixed(0)}',
                          secondaryValue: '~\$${(totalUnpaidZar / _exchangeRate).toStringAsFixed(1)}',
                          icon: Icons.balance_rounded,
                          accentColor: AppColors.rose,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _buildKpiCard(
                          title: 'Active Queue',
                          primaryValue: '$pendingCount Jobs',
                          secondaryValue: 'In progress',
                          icon: Icons.precision_manufacturing_rounded,
                          accentColor: AppColors.cyan,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Segmented Filter Tabs
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _buildFilterChip(0, 'All Jobs (${_jobs.length})', Icons.receipt_long_rounded),
                        _buildFilterChip(1, 'Active ($pendingCount)', Icons.hourglass_top_rounded),
                        _buildFilterChip(2, 'Unpaid Debts', Icons.warning_amber_rounded),
                        _buildFilterChip(3, 'Completed', Icons.task_alt_rounded),
                        _buildFilterChip(6, 'Clients ($uniqueClientCount)', Icons.people_alt_rounded),
                        _buildFilterChip(4, 'Inventory', Icons.inventory_2_rounded),
                        _buildFilterChip(5, 'Analytics', Icons.insights_rounded),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Tab Content: Clients, Analytics, Inventory, or Jobs
                  if (_activeFilter == 6)
                    PrintClientsTab(
                      clients: _clients,
                      jobs: _jobs,
                      exchangeRate: _exchangeRate,
                      onDataChanged: _loadData,
                      onNewJobForClient: (name, phone) => _showAddJobSheet(
                        context,
                        initialClientName: name,
                        initialClientPhone: phone,
                      ),
                      getServiceColor: _getServiceColor,
                    )
                  else if (_activeFilter == 5)
                    _buildAnalyticsSection()
                  else if (_activeFilter == 4)
                    _buildInventorySection()
                  else if (_filteredJobs.isEmpty)
                    _buildEmptyState()
                  else
                    ..._filteredJobs.map((job) => _buildJobCard(job)),
                  const SizedBox(height: 40),
                ],
              ),
            ),
    );
  }

  Widget _buildKpiCard({
    required String title,
    required String primaryValue,
    required String secondaryValue,
    required IconData icon,
    required Color accentColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: accentColor),
              const Spacer(),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            primaryValue,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 2),
          Text(
            secondaryValue,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: accentColor),
          ),
          const SizedBox(height: 2),
          Text(
            title,
            style: TextStyle(fontSize: 10, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(int index, String label, IconData icon) {
    final isSelected = _activeFilter == index;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: () => setState(() => _activeFilter = index),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.amber.withValues(alpha: 0.15) : AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? AppColors.amber : AppColors.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: isSelected ? AppColors.amber : AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? AppColors.amber : AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildJobCard(PrintJob job) {
    final isDebt = !job.isFullyPaid;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isDebt ? AppColors.rose.withValues(alpha: 0.3) : AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  job.clientName,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                ),
              ),
              _buildStatusBadge(job.status),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Text(
                job.serviceType.label,
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              Text(' • ', style: TextStyle(color: AppColors.textMuted)),
              Text(
                '${job.quantity} copies',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
              ),
              if (job.clientPhone != null && job.clientPhone!.isNotEmpty) ...[
                Text(' • ', style: TextStyle(color: AppColors.textMuted)),
                Text(
                  job.clientPhone!,
                  style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                ),
              ],
            ],
          ),
          Divider(height: 16, color: AppColors.border),
          Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Total Price', style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
                  Text(
                    _formatDualCurrency(job.totalPrice),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                  ),
                ],
              ),
              const Spacer(),
              if (isDebt)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Text('Balance Due', style: TextStyle(fontSize: 10, color: AppColors.rose)),
                    Text(
                      'R ${job.balance.toStringAsFixed(2)}',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.rose),
                    ),
                  ],
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.emerald.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check_circle_rounded, size: 12, color: AppColors.emerald),
                      SizedBox(width: 4),
                      Text(
                        'Paid',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.emerald),
                      ),
                    ],
                  ),
                ),
              const SizedBox(width: 8),
              PopupMenuButton<String>(
                icon: Icon(Icons.more_vert_rounded, size: 18, color: AppColors.textSecondary),
                onSelected: (action) => _handleJobAction(job, action),
                itemBuilder: (ctx) => [
                  if (job.status != PrintJobStatus.completed)
                    const PopupMenuItem(value: 'mark_completed', child: Text('Mark as Completed')),
                  if (job.status != PrintJobStatus.collection)
                    const PopupMenuItem(value: 'mark_collection', child: Text('Ready for Collection')),
                  if (!job.isFullyPaid)
                    const PopupMenuItem(value: 'record_payment', child: Text('Record Payment')),
                  const PopupMenuItem(value: 'delete', child: Text('Delete Job', style: TextStyle(color: AppColors.rose))),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBadge(PrintJobStatus status) {
    Color color;
    IconData icon;
    switch (status) {
      case PrintJobStatus.inquiry:
        color = AppColors.textMuted;
        icon = Icons.help_outline_rounded;
        break;
      case PrintJobStatus.printing:
        color = AppColors.cyan;
        icon = Icons.print_rounded;
        break;
      case PrintJobStatus.collection:
        color = AppColors.amber;
        icon = Icons.inventory_rounded;
        break;
      case PrintJobStatus.completed:
        color = AppColors.emerald;
        icon = Icons.check_circle_rounded;
        break;
      case PrintJobStatus.cancelled:
        color = AppColors.rose;
        icon = Icons.cancel_rounded;
        break;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            status.label,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }

  Widget _buildInventorySection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Paper & Ink Supplies',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
            ),
            IconButton(
              icon: const Icon(Icons.add_rounded, size: 20, color: AppColors.amber),
              tooltip: 'Add Supply Purchase',
              onPressed: _showAddResourceDialog,
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_resources.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: Text(
                'No supply purchases recorded yet.',
                style: TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
            ),
          )
        else
          ..._resources.map((res) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.inventory_2_rounded, size: 18, color: AppColors.amber),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            res.resourceType.label,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                          ),
                          Text(
                            '${res.quantity} units • ${DateFormat.yMMMd().format(res.purchasedAt)}',
                            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      'R ${res.totalCost.toStringAsFixed(2)}',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                    ),
                  ],
                ),
              )),
      ],
    );
  }

  Widget _buildEmptyState() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 40),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.print_disabled_rounded, size: 36, color: AppColors.textMuted),
          SizedBox(height: 10),
          Text(
            'No print jobs in this category.',
            style: TextStyle(fontSize: 13, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }

  void _handleJobAction(PrintJob job, String action) async {
    final devId = DeviceIdentity.instance.deviceId;
    if (action == 'mark_completed') {
      final updated = job.copyWith(
        status: PrintJobStatus.completed,
        updatedAt: DateTime.now(),
      );
      await DatabaseHelper.instance.upsertPrintJob(updated, devId);
      SyncEngine.instance.triggerQuickSync();
      _loadData();
    } else if (action == 'mark_collection') {
      final updated = job.copyWith(
        status: PrintJobStatus.collection,
        updatedAt: DateTime.now(),
      );
      await DatabaseHelper.instance.upsertPrintJob(updated, devId);
      SyncEngine.instance.triggerQuickSync();
      _loadData();
    } else if (action == 'record_payment') {
      _showRecordPaymentDialog(job);
    } else if (action == 'delete') {
      await DatabaseHelper.instance.softDeletePrintJob(job.id, devId);
      SyncEngine.instance.triggerQuickSync();
      _loadData();
    }
  }

  void _showRecordPaymentDialog(PrintJob job) {
    final controller = TextEditingController(text: job.balance.toStringAsFixed(2));
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Record Payment', style: TextStyle(fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Client: ${job.clientName}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('Current Balance: R ${job.balance.toStringAsFixed(2)}', style: const TextStyle(fontSize: 12, color: AppColors.rose)),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Amount Paid (ZAR)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final paid = double.tryParse(controller.text) ?? 0.0;
              final newPaid = job.amountPaid + paid;
              final newPaymentStatus = newPaid >= job.totalPrice ? PrintPaymentStatus.paid : PrintPaymentStatus.partiallyPaid;
              final updated = job.copyWith(
                amountPaid: newPaid,
                paymentStatus: newPaymentStatus,
                updatedAt: DateTime.now(),
              );
              await DatabaseHelper.instance.upsertPrintJob(updated, DeviceIdentity.instance.deviceId);
              SyncEngine.instance.triggerQuickSync();
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              _loadData();
            },
            child: const Text('Save Payment'),
          ),
        ],
      ),
    );
  }

  void _showExchangeRateDialog() {
    final controller = TextEditingController(text: _exchangeRate.toString());
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Exchange Rate (ZAR/USD)', style: TextStyle(fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Enter how many South African Rands equal 1 US Dollar:', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            const SizedBox(height: 10),
            TextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: '1 USD = ? ZAR'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              final rate = double.tryParse(controller.text) ?? 18.0;
              _saveExchangeRate(rate);
              Navigator.pop(ctx);
            },
            child: const Text('Save Rate'),
          ),
        ],
      ),
    );
  }

  void _showAddResourceDialog() {
    PrintResourceType selectedType = PrintResourceType.paper;
    final qtyController = TextEditingController(text: '1');
    final costController = TextEditingController(text: '75.00');

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Add Supply Purchase', style: TextStyle(fontSize: 16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<PrintResourceType>(
                initialValue: selectedType,
                decoration: const InputDecoration(labelText: 'Supply Type'),
                items: PrintResourceType.values.map((t) => DropdownMenuItem(value: t, child: Text(t.label))).toList(),
                onChanged: (val) {
                  if (val != null) {
                    setDialogState(() {
                      selectedType = val;
                      costController.text = val.defaultCostZar.toStringAsFixed(2);
                    });
                  }
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: qtyController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Quantity'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: costController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Unit Cost (ZAR)'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                final qty = int.tryParse(qtyController.text) ?? 1;
                final unitCost = double.tryParse(costController.text) ?? 0.0;
                const uuid = Uuid();
                final resource = PrintResource(
                  id: uuid.v4(),
                  resourceType: selectedType,
                  quantity: qty,
                  unitCost: unitCost,
                  totalCost: qty * unitCost,
                  purchasedAt: DateTime.now(),
                  createdAt: DateTime.now(),
                  updatedAt: DateTime.now(),
                );
                await DatabaseHelper.instance.upsertPrintResource(resource, DeviceIdentity.instance.deviceId);
                SyncEngine.instance.triggerQuickSync();
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                _loadData();
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  void _showAddJobSheet(
    BuildContext context, {
    String? initialClientName,
    String? initialClientPhone,
  }) {
    final clientNameController =
        TextEditingController(text: initialClientName ?? '');
    final clientPhoneController =
        TextEditingController(text: initialClientPhone ?? '');
    final qtyController = TextEditingController(text: '1');
    PrintServiceType selectedService = PrintServiceType.blackPrint;
    final unitPriceController = TextEditingController(text: '2.00');
    final amountPaidController = TextEditingController(text: '0.00');
    final notesController = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final qty = int.tryParse(qtyController.text) ?? 1;
          final unitPrice = double.tryParse(unitPriceController.text) ?? 0.0;
          final totalPrice = qty * unitPrice;

          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
              left: 16,
              right: 16,
              top: 16,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('New Print Job', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      IconButton(icon: const Icon(Icons.close_rounded, size: 20), onPressed: () => Navigator.pop(ctx)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: clientNameController,
                    decoration: const InputDecoration(labelText: 'Client Name *', hintText: 'e.g. Tinashe NUST'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: clientPhoneController,
                    decoration: const InputDecoration(labelText: 'Client Phone / WhatsApp', hintText: '+263 ...'),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<PrintServiceType>(
                    initialValue: selectedService,
                    decoration: const InputDecoration(labelText: 'Service Type'),
                    items: PrintServiceType.values.map((s) => DropdownMenuItem(value: s, child: Text(s.label))).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setSheetState(() {
                          selectedService = val;
                          unitPriceController.text = val.defaultPriceZar.toStringAsFixed(2);
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: qtyController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Copies / Items'),
                          onChanged: (_) => setSheetState(() {}),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: unitPriceController,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'Unit Price (ZAR)'),
                          onChanged: (_) => setSheetState(() {}),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Total Price:', style: TextStyle(fontWeight: FontWeight.w600)),
                        Text(
                          _formatDualCurrency(totalPrice),
                          style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.amber),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: amountPaidController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Amount Paid Now (ZAR)'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesController,
                    decoration: const InputDecoration(labelText: 'Notes / Details (Optional)'),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () async {
                        final name = clientNameController.text.trim();
                        if (name.isEmpty) return;
                        final amountPaid = double.tryParse(amountPaidController.text) ?? 0.0;
                        const uuid = Uuid();
                        final newJob = PrintJob(
                          id: uuid.v4(),
                          clientName: name,
                          clientPhone: clientPhoneController.text.trim().isNotEmpty ? clientPhoneController.text.trim() : null,
                          serviceType: selectedService,
                          quantity: qty,
                          pricePerUnit: unitPrice,
                          totalPrice: totalPrice,
                          status: PrintJobStatus.printing,
                          paymentStatus: amountPaid >= totalPrice
                              ? PrintPaymentStatus.paid
                              : (amountPaid > 0 ? PrintPaymentStatus.partiallyPaid : PrintPaymentStatus.unpaid),
                          amountPaid: amountPaid,
                          notes: notesController.text.trim().isNotEmpty ? notesController.text.trim() : null,
                          createdAt: DateTime.now(),
                          updatedAt: DateTime.now(),
                        );
                        await DatabaseHelper.instance.upsertPrintJob(newJob, DeviceIdentity.instance.deviceId);
                        SyncEngine.instance.triggerQuickSync();
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        _loadData();
                      },
                      child: const Text('Create & Queue Job'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // =================== CUSTOMER & SERVICE ANALYTICS ===================
  Widget _buildAnalyticsSection() {
    final activeJobs = _jobs.where((j) => j.status != PrintJobStatus.cancelled).toList();
    if (activeJobs.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(28),
        alignment: Alignment.center,
        child: Text('No print jobs logged yet for analytics.', style: TextStyle(color: AppColors.textMuted)),
      );
    }

    // 1. Group by client
    final Map<String, _ClientStat> clientStats = {};
    for (final j in activeJobs) {
      final name = j.clientName.trim().isEmpty ? 'Walk-in Client' : j.clientName.trim();
      final key = name.toLowerCase();
      if (!clientStats.containsKey(key)) {
        clientStats[key] = _ClientStat(name: name, phone: j.clientPhone);
      }
      final stat = clientStats[key]!;
      stat.jobCount += 1;
      stat.totalSpent += j.totalPrice;
      stat.totalPaid += j.amountPaid;
      if (!j.isFullyPaid) {
        stat.totalDebt += j.balance;
      }
      if (j.createdAt.isAfter(stat.lastVisit)) {
        stat.lastVisit = j.createdAt;
      }
    }

    final sortedClients = clientStats.values.toList()
      ..sort((a, b) => b.totalSpent.compareTo(a.totalSpent));
    final repeatClientsCount = sortedClients.where((c) => c.jobCount > 1).length;

    // 2. Service Breakdown
    final Map<PrintServiceType, _ServiceStat> serviceStats = {
      for (final type in PrintServiceType.values)
        type: _ServiceStat(type: type),
    };

    double totalRevenueAllServices = 0;
    int totalPagesOrUnits = 0;

    for (final j in activeJobs) {
      final stat = serviceStats[j.serviceType]!;
      stat.jobCount += 1;
      stat.totalRevenue += j.totalPrice;
      stat.totalQuantity += j.quantity;
      totalRevenueAllServices += j.totalPrice;
      totalPagesOrUnits += j.quantity;
    }

    final sortedServices = serviceStats.values.where((s) => s.jobCount > 0).toList()
      ..sort((a, b) => b.totalRevenue.compareTo(a.totalRevenue));

    final totalClientsCount = sortedClients.length;
    final avgOrderVal = totalRevenueAllServices / (activeJobs.isEmpty ? 1 : activeJobs.length);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Analytics KPI Summary
        Row(
          children: [
            Expanded(
              child: _buildAnalyticsMetricCard(
                label: 'Unique Clients',
                value: '$totalClientsCount',
                sublabel: '$repeatClientsCount repeat (${totalClientsCount > 0 ? ((repeatClientsCount / totalClientsCount) * 100).toStringAsFixed(0) : 0}%)',
                icon: Icons.people_alt_rounded,
                color: AppColors.cyan,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildAnalyticsMetricCard(
                label: 'Total Units/Pages',
                value: '$totalPagesOrUnits',
                sublabel: '${activeJobs.length} total orders',
                icon: Icons.layers_rounded,
                color: AppColors.mint,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildAnalyticsMetricCard(
                label: 'Avg Job Value',
                value: 'R ${avgOrderVal.toStringAsFixed(1)}',
                sublabel: 'per order ticket',
                icon: Icons.trending_up_rounded,
                color: AppColors.amber,
              ),
            ),
          ],
        ),

        const SizedBox(height: 20),

        // Section: Service Distribution
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(Icons.pie_chart_rounded, size: 16, color: AppColors.amber),
                      SizedBox(width: 8),
                      Text(
                        'Service Distribution & Revenue',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                      ),
                    ],
                  ),
                  Text(
                    '${sortedServices.length} active service types',
                    style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Visual Segmented Proportional Bar
              if (totalRevenueAllServices > 0)
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    height: 10,
                    child: Row(
                      children: sortedServices.map((svc) {
                        final flex = ((svc.totalRevenue / totalRevenueAllServices) * 1000).toInt().clamp(1, 1000);
                        return Expanded(
                          flex: flex,
                          child: Container(color: _getServiceColor(svc.type)),
                        );
                      }).toList(),
                    ),
                  ),
                ),

              const SizedBox(height: 16),

              // Service items list
              ...sortedServices.map((svc) {
                final pct = totalRevenueAllServices > 0
                    ? (svc.totalRevenue / totalRevenueAllServices) * 100
                    : 0.0;
                final svcColor = _getServiceColor(svc.type);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: svcColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              svc.type.label,
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                            ),
                            Text(
                              '${svc.jobCount} orders • ${svc.totalQuantity} units',
                              style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            'R ${svc.totalRevenue.toStringAsFixed(2)}',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                          ),
                          Text(
                            '${pct.toStringAsFixed(1)}% of sales',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: svcColor),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),

        const SizedBox(height: 20),

        // Section: Client Analytics & Leaderboard
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(Icons.leaderboard_rounded, size: 16, color: AppColors.cyan),
                      SizedBox(width: 8),
                      Text(
                        'Client Leaderboard & Debts',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                      ),
                    ],
                  ),
                  Text(
                    'Ranked by total spend',
                    style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              ...List.generate(sortedClients.length, (idx) {
                final client = sortedClients[idx];
                final isTop3 = idx < 3;
                final badgeColor = idx == 0
                    ? const Color(0xFFFFD700)
                    : idx == 1
                        ? const Color(0xFFC0C0C0)
                        : idx == 2
                            ? const Color(0xFFCD7F32)
                            : AppColors.textMuted;

                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isTop3 ? badgeColor.withValues(alpha: 0.3) : AppColors.borderSubtle,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: badgeColor.withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '#${idx + 1}',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: badgeColor),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              client.name,
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                Text(
                                  '${client.jobCount} ${client.jobCount == 1 ? "visit" : "visits"}',
                                  style: const TextStyle(fontSize: 11, color: AppColors.cyan, fontWeight: FontWeight.w500),
                                ),
                                if (client.phone != null && client.phone!.isNotEmpty) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    '• ${client.phone}',
                                    style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            'R ${client.totalSpent.toStringAsFixed(2)}',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                          ),
                          if (client.totalDebt > 0)
                            Text(
                              'Debt: R ${client.totalDebt.toStringAsFixed(2)}',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.rose),
                            )
                          else
                            const Text(
                              'Cleared',
                              style: TextStyle(fontSize: 11, color: AppColors.mint, fontWeight: FontWeight.w500),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAnalyticsMetricCard({
    required String label,
    required String value,
    required String sublabel,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: color),
              const Spacer(),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
          ),
          Text(
            sublabel,
            style: TextStyle(fontSize: 10, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }

  Color _getServiceColor(PrintServiceType type) {
    switch (type) {
      case PrintServiceType.blackPrint:
        return const Color(0xFF64748B);
      case PrintServiceType.colourPrint:
        return AppColors.cyan;
      case PrintServiceType.typing:
        return AppColors.mint;
      case PrintServiceType.cvWriting:
        return AppColors.okumPurple;
      case PrintServiceType.picture:
        return AppColors.amber;
      case PrintServiceType.custom:
        return AppColors.rose;
    }
  }
}

class _ClientStat {
  final String name;
  final String? phone;
  int jobCount = 0;
  double totalSpent = 0;
  double totalPaid = 0;
  double totalDebt = 0;
  DateTime lastVisit = DateTime.fromMillisecondsSinceEpoch(0);

  _ClientStat({required this.name, this.phone});
}

class _ServiceStat {
  final PrintServiceType type;
  int jobCount = 0;
  double totalRevenue = 0;
  int totalQuantity = 0;

  _ServiceStat({required this.type});
}

