import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/constants.dart';
import '../../core/database/database_helper.dart';
import '../../core/models/print_client_model.dart';
import '../../core/models/print_job_model.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/p2p/device_identity.dart';
import '../../core/p2p/sync_engine.dart';
import '../../core/theme/theme.dart';
import '../fr/widgets/p2p_sync_pill.dart';
import 'widgets/qprint_analytics_view.dart';
import 'widgets/qprint_cashbox_view.dart';
import 'widgets/qprint_clients_studio_view.dart';
import 'widgets/qprint_studio_modals.dart';

enum _QprintStudioTab { counter, clients, cashbox, analytics }

enum _JobLedgerFilter { all, active, debts, quotesLost, completed }

/// Qprint Studio — 0% Clean-Canvas Redesign.
/// - Serene 4-Pillar Studio Header (`Counter` · `Clients` · `Cashbox` · `Analytics`)
/// - Desktop 2-Column Print Desk Cockpit (sticky POS Counter + Pulse left, calm Job Ledger right)
/// - Modern Studio Modals (New/Edit Job, 4-Step Lifecycle Inspector, Studio Receipt, 2s Outage/Inquiry)
/// - 1-Tap `$5` Ink/Paper Restock Deck & Editorial 2-Column Analytics Bento Grid.
class PrintCraftScreen extends StatefulWidget {
  const PrintCraftScreen({super.key});

  @override
  State<PrintCraftScreen> createState() => _PrintCraftScreenState();
}

class _PrintCraftScreenState extends State<PrintCraftScreen> {
  static const String _prefBwReady = 'qprint_bw_ready_v1';
  static const String _prefColourReady = 'qprint_colour_ready_v1';
  static const String _prefPaperReady = 'qprint_paper_ready_v1';
  static const String _prefRateMigrated15 = 'qprint_rate_default_15_v1';

  List<PrintJob> _jobs = [];
  List<PrintClient> _clients = [];
  List<PrintResource> _resources = [];
  List<PrintWithdrawal> _withdrawals = [];
  bool _isLoading = true;

  _QprintStudioTab _activeTab = _QprintStudioTab.counter;
  _JobLedgerFilter _ledgerFilter = _JobLedgerFilter.all;
  double _exchangeRate = PrintJob.defaultExchangeRateZarPerUsd;

  bool _bwReady = true;
  bool _colourReady = true;
  bool _paperReady = true;

  PrintServiceType _counterService = PrintServiceType.blackPrint;
  int _counterQty = 1;
  final TextEditingController _counterCustomPriceCtrl = TextEditingController();
  final TextEditingController _jobSearchCtrl = TextEditingController();
  String _jobSearchQuery = '';

  @override
  void initState() {
    super.initState();
    SyncEngine.instance.remoteChangeVersion.addListener(_onExternalSync);
    _loadPrefs();
    _loadData(seedClients: true);
  }

  @override
  void dispose() {
    SyncEngine.instance.remoteChangeVersion.removeListener(_onExternalSync);
    _counterCustomPriceCtrl.dispose();
    _jobSearchCtrl.dispose();
    super.dispose();
  }

  void _onExternalSync() => _loadData();

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    double? saved = prefs.getDouble(AppConstants.prefPrintExchangeRate);
    final migrated = prefs.getBool(_prefRateMigrated15) ?? false;
    if (!migrated && (saved == null || saved == 18.0)) {
      saved = PrintJob.defaultExchangeRateZarPerUsd;
      await prefs.setDouble(AppConstants.prefPrintExchangeRate, saved);
      await prefs.setBool(_prefRateMigrated15, true);
    }
    if (mounted) {
      setState(() {
        _exchangeRate = saved ?? PrintJob.defaultExchangeRateZarPerUsd;
        _bwReady = prefs.getBool(_prefBwReady) ?? true;
        _colourReady = prefs.getBool(_prefColourReady) ?? true;
        _paperReady = prefs.getBool(_prefPaperReady) ?? true;
      });
    }
  }

  Future<void> _saveExchangeRate(double newRate) async {
    final safe = newRate > 0 ? newRate : PrintJob.defaultExchangeRateZarPerUsd;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(AppConstants.prefPrintExchangeRate, safe);
    await prefs.setBool(_prefRateMigrated15, true);
    if (mounted) setState(() => _exchangeRate = safe);
  }

  Future<void> _toggleShopAvailability(String which, bool val) async {
    final prefs = await SharedPreferences.getInstance();
    final key = which == 'bw'
        ? _prefBwReady
        : (which == 'colour' ? _prefColourReady : _prefPaperReady);
    await prefs.setBool(key, val);
    if (!mounted) return;
    setState(() {
      if (which == 'bw') _bwReady = val;
      if (which == 'colour') _colourReady = val;
      if (which == 'paper') _paperReady = val;
    });
  }

  Future<void> _loadData({bool seedClients = false}) async {
    if (seedClients) {
      await DatabaseHelper.instance.seedPrintClientsFromJobsIfMissing(
        DeviceIdentity.instance.deviceId,
      );
    }
    final results = await Future.wait([
      DatabaseHelper.instance.getAllPrintJobs(),
      DatabaseHelper.instance.getAllPrintClients(),
      DatabaseHelper.instance.getAllPrintResources(),
      DatabaseHelper.instance.getAllPrintWithdrawals(),
    ]);
    if (mounted) {
      setState(() {
        _jobs = results[0] as List<PrintJob>;
        _clients = results[1] as List<PrintClient>;
        _resources = results[2] as List<PrintResource>;
        _withdrawals = results[3] as List<PrintWithdrawal>;
        _isLoading = false;
      });
    }
  }

  double get _counterUnitPrice {
    if (_counterService == PrintServiceType.custom) {
      return double.tryParse(_counterCustomPriceCtrl.text.trim()) ?? 0.0;
    }
    return _counterService.defaultPriceZar;
  }

  double get _counterTotalZar => _counterQty * _counterUnitPrice;

  List<PrintJob> get _filteredLedgerJobs {
    Iterable<PrintJob> list;
    switch (_ledgerFilter) {
      case _JobLedgerFilter.active:
        list = _jobs.where(
          (j) => j.status == PrintJobStatus.printing || j.status == PrintJobStatus.collection,
        );
        break;
      case _JobLedgerFilter.debts:
        list = _jobs.where(
          (j) =>
              !j.isFullyPaid &&
              j.status != PrintJobStatus.cancelled &&
              j.status != PrintJobStatus.inquiry,
        );
        break;
      case _JobLedgerFilter.quotesLost:
        list = _jobs.where(
          (j) => j.status == PrintJobStatus.inquiry || j.status == PrintJobStatus.cancelled,
        );
        break;
      case _JobLedgerFilter.completed:
        list = _jobs.where((j) => j.status == PrintJobStatus.completed);
        break;
      case _JobLedgerFilter.all:
        list = _jobs;
        break;
    }

    final q = _jobSearchQuery.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list.where((j) {
        final hay = '${j.clientName} ${j.clientPhone ?? ""} ${j.notes ?? ""} '
                '${j.lostReason ?? ""} ${j.serviceType.label} ${j.status.label}'
            .toLowerCase();
        return hay.contains(q);
      });
    }
    return list.toList();
  }

  Future<void> _openNewJob({
    PrintJob? existing,
    String? clientName,
    String? clientPhone,
    PrintServiceType? service,
    int? qty,
    double? unitPrice,
  }) async {
    final saved = await showQprintJobModal(
      context,
      clients: _clients,
      allJobs: _jobs,
      exchangeRate: _exchangeRate,
      existingJob: existing,
      initialClientName: clientName,
      initialClientPhone: clientPhone,
      initialService: service,
      initialQuantity: qty,
      initialUnitPrice: unitPrice,
    );
    if (saved == true) {
      setState(() => _counterQty = 1);
      await _loadData();
    }
  }

  Future<void> _openJobInspector(PrintJob job) async {
    await showQprintJobInspectorModal(
      context,
      job: job,
      exchangeRate: _exchangeRate,
      onSaveJob: (updated) async {
        await DatabaseHelper.instance.upsertPrintJob(
          updated,
          DeviceIdentity.instance.deviceId,
        );
        SyncEngine.instance.triggerQuickSync();
        await _loadData();
      },
      onDeleteJob: () async {
        await DatabaseHelper.instance.softDeletePrintJob(
          job.id,
          DeviceIdentity.instance.deviceId,
        );
        SyncEngine.instance.triggerQuickSync();
        await _loadData();
      },
      onEditJob: () => _openNewJob(existing: job),
      onShowReceipt: () => showQprintDigitalReceiptModal(
        context,
        job: job,
        exchangeRate: _exchangeRate,
      ),
    );
  }

  Future<void> _quickSettleJob(PrintJob job) async {
    final updated = job.copyWith(
      amountPaid: job.totalPrice,
      paymentStatus: PrintPaymentStatus.paid,
      status: job.status == PrintJobStatus.inquiry ? PrintJobStatus.completed : job.status,
      updatedAt: DateTime.now(),
    );
    await DatabaseHelper.instance.upsertPrintJob(updated, DeviceIdentity.instance.deviceId);
    SyncEngine.instance.triggerQuickSync();
    await _loadData();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('✓ Settled R${job.balance.toStringAsFixed(0)} for ${job.clientName}'),
          backgroundColor: AppColors.emerald,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _showExchangeRateModal() async {
    final ctrl = TextEditingController(text: _exchangeRate.toStringAsFixed(0));
    await showQprintStudioModal<void>(
      context,
      maxWidth: 380,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.currency_exchange_rounded, size: 19, color: AppColors.amber),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Exchange Rate (ZAR / USD)', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                ),
                IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(ctx)),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Qprint standard shop rate is \$1 = R15.',
              style: TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: '1 USD = ? ZAR',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 42,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.amber,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () {
                  final r = double.tryParse(ctrl.text.trim()) ?? 15.0;
                  _saveExchangeRate(r);
                  Navigator.pop(ctx);
                },
                child: const Text('Update Rate', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 900;
    final compactRate = _exchangeRate == _exchangeRate.roundToDouble()
        ? _exchangeRate.toStringAsFixed(0)
        : _exchangeRate.toStringAsFixed(1);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          // ── SERENE 4-PILLAR STUDIO HEADER ──
          Container(
            color: AppColors.surface,
            padding: EdgeInsets.only(
              top: MediaQuery.of(context).padding.top + 8,
              left: 12,
              right: 12,
              bottom: 10,
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      icon: Icon(Icons.home_rounded, size: 19, color: AppColors.textPrimary),
                      tooltip: 'Home Dashboard',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                      onPressed: () => AppNavigation.toHome(context),
                    ),
                    if (Navigator.canPop(context))
                      IconButton(
                        icon: Icon(Icons.arrow_back_rounded, size: 19, color: AppColors.textPrimary),
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                        onPressed: () => Navigator.pop(context),
                      ),
                    const SizedBox(width: 2),
                    Container(
                      padding: const EdgeInsets.all(6.5),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [AppColors.amber, Color(0xFFF97316)],
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.print_rounded, size: 16, color: Colors.black),
                    ),
                    const SizedBox(width: 7),
                    if (isWide) ...[
                      Text(
                        'Qprint',
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.4,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const Spacer(),
                      _buildStudioPillNav(),
                      const Spacer(),
                    ] else
                      Expanded(
                        child: Text(
                          'Qprint',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.3,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    // Exchange Rate Pill
                    InkWell(
                      onTap: _showExchangeRateModal,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: EdgeInsets.symmetric(horizontal: isWide ? 9 : 7, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppColors.amber.withValues(alpha: 0.13),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.amber.withValues(alpha: 0.35)),
                        ),
                        child: Text(
                          isWide ? '\$1=R$compactRate' : 'R$compactRate',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: AppColors.amber,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (isWide)
                      ElevatedButton.icon(
                        onPressed: () => _openNewJob(),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.emerald,
                          foregroundColor: Colors.black,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                        ),
                        icon: const Icon(Icons.add_rounded, size: 17),
                        label: const Text(
                          'New Job',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                        ),
                      )
                    else
                      ElevatedButton(
                        onPressed: () => _openNewJob(),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.emerald,
                          foregroundColor: Colors.black,
                          elevation: 0,
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.add_rounded, size: 15),
                            SizedBox(width: 2),
                            Text('Job', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                          ],
                        ),
                      ),
                    const SizedBox(width: 6),
                    const P2PSyncPill(),
                  ],
                ),
                if (!isWide) ...[
                  const SizedBox(height: 10),
                  _buildStudioPillNav(compactMobile: true),
                ],
              ],
            ),
          ),
          Divider(height: 1, color: AppColors.border.withValues(alpha: 0.7)),

          // ── SMOOTH ANIMATED STUDIO STAGE ──
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.015),
                          end: Offset.zero,
                        ).animate(anim),
                        child: child,
                      ),
                    ),
                    child: KeyedSubtree(
                      key: ValueKey(_activeTab),
                      child: _buildActiveStage(),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildStudioPillNav({bool compactMobile = false}) {
    const tabs = [
      (tab: _QprintStudioTab.counter, label: 'Counter', icon: Icons.point_of_sale_rounded),
      (tab: _QprintStudioTab.clients, label: 'Clients', icon: Icons.people_alt_rounded),
      (tab: _QprintStudioTab.cashbox, label: 'Cashbox', icon: Icons.inventory_2_rounded),
      (tab: _QprintStudioTab.analytics, label: 'Analytics', icon: Icons.insights_rounded),
    ];

    Widget buildTabItem(({_QprintStudioTab tab, String label, IconData icon}) item) {
      final sel = _activeTab == item.tab;
      final pill = InkWell(
        onTap: () => setState(() => _activeTab = item.tab),
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.symmetric(
            horizontal: compactMobile ? 6 : 13,
            vertical: 7,
          ),
          decoration: BoxDecoration(
            color: sel ? AppColors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            boxShadow: sel
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.07),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: compactMobile ? MainAxisSize.max : MainAxisSize.min,
            children: [
              Icon(
                item.icon,
                size: compactMobile ? 13.5 : 14.5,
                color: sel ? AppColors.amber : AppColors.textMuted,
              ),
              SizedBox(width: compactMobile ? 4 : 6),
              Flexible(
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compactMobile ? 11 : 12,
                    fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
                    color: sel ? AppColors.textPrimary : AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      return compactMobile ? Expanded(child: pill) : pill;
    }

    final bar = Container(
      width: compactMobile ? double.infinity : null,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: AppColors.border.withValues(alpha: 0.7)),
      ),
      child: Row(
        mainAxisSize: compactMobile ? MainAxisSize.max : MainAxisSize.min,
        children: tabs.map(buildTabItem).toList(),
      ),
    );

    if (compactMobile) return bar;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: bar,
    );
  }

  Widget _buildActiveStage() {
    switch (_activeTab) {
      case _QprintStudioTab.counter:
        return _buildCounterCockpit();
      case _QprintStudioTab.clients:
        return QprintClientsStudioView(
          clients: _clients,
          jobs: _jobs,
          exchangeRate: _exchangeRate,
          onNewJobForClient: (name, phone) => _openNewJob(
            clientName: name,
            clientPhone: phone,
          ),
          onInspectJob: _openJobInspector,
        );
      case _QprintStudioTab.cashbox:
        return QprintCashboxView(
          resources: _resources,
          withdrawals: _withdrawals,
          exchangeRate: _exchangeRate,
          bwReady: _bwReady,
          colourReady: _colourReady,
          paperReady: _paperReady,
          onToggleAvailability: _toggleShopAvailability,
          onDataChanged: _loadData,
        );
      case _QprintStudioTab.analytics:
        return QprintAnalyticsView(
          jobs: _jobs,
          resources: _resources,
          withdrawals: _withdrawals,
          exchangeRate: _exchangeRate,
          getServiceColor: QprintStyle.serviceColor,
          onClientTap: (clientName) {
            setState(() {
              _activeTab = _QprintStudioTab.counter;
              _ledgerFilter = _JobLedgerFilter.all;
              _jobSearchCtrl.text = clientName;
              _jobSearchQuery = clientName;
            });
          },
        );
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  //  PILLAR 1: DESKTOP 2-COLUMN PRINT DESK COCKPIT (`Counter`)
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _buildCounterCockpit() {
    double salesZar = 0;
    double collectedZar = 0;
    double debtZar = 0;
    int activeCount = 0;
    int returnOriginals = 0;
    int quotesLostCount = 0;

    final supplyZar = _resources.fold<double>(0, (s, r) => s + r.totalCost);
    final withdrawnZar = _withdrawals.fold<double>(0, (s, w) => s + w.amount);

    for (final j in _jobs) {
      if (j.status == PrintJobStatus.cancelled || j.status == PrintJobStatus.inquiry) {
        quotesLostCount++;
        continue;
      }
      salesZar += j.totalPrice;
      collectedZar += j.amountPaid;
      if (!j.isFullyPaid) debtZar += j.balance;
      if (j.status != PrintJobStatus.completed) activeCount++;
      if (j.needsOriginalReturn) returnOriginals++;
    }
    final netCashZar = collectedZar - supplyZar - withdrawnZar;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1320),
        child: LayoutBuilder(
          builder: (ctx, box) {
            final isDesktop = box.maxWidth >= 920;

            final leftDock = _buildLeftPosDock(
              netCashZar: netCashZar,
              salesZar: salesZar,
              debtZar: debtZar,
              activeCount: activeCount,
              returnOriginals: returnOriginals,
            );
            final rightLedger = _buildRightJobLedger(
              activeCount: activeCount,
              quotesLostCount: quotesLostCount,
              shrinkWrap: !isDesktop,
            );

            if (isDesktop) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 376,
                      child: SingleChildScrollView(child: leftDock),
                    ),
                    const SizedBox(width: 18),
                    Expanded(child: rightLedger),
                  ],
                ),
              );
            }

            return RefreshIndicator(
              onRefresh: _loadData,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
                child: Column(
                  children: [
                    leftDock,
                    const SizedBox(height: 16),
                    rightLedger,
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildLeftPosDock({
    required double netCashZar,
    required double salesZar,
    required double debtZar,
    required int activeCount,
    required int returnOriginals,
  }) {
    final safeRate = _exchangeRate > 0 ? _exchangeRate : 15.0;
    final quoteZar = _counterTotalZar;
    final quoteUsd = quoteZar / safeRate;
    final serviceBlocked =
        (_counterService == PrintServiceType.colourPrint && !_colourReady) || !_paperReady;

    return Column(
      children: [
        // 1. Unified Executive Cash Pulse Card
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: QprintStyle.studioCard(
            context,
            accentBorder: AppColors.emerald.withValues(alpha: 0.3),
            elevated: true,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'NET CASH PROFIT',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (returnOriginals > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: AppColors.amber.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '⚠ $returnOriginals orig.',
                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.amber),
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: AppColors.emerald.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '$activeCount in queue',
                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.emerald),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    'R ${netCashZar.toStringAsFixed(0)}',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.6,
                      color: netCashZar >= 0 ? AppColors.emerald : AppColors.rose,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '\$${(netCashZar / safeRate).toStringAsFixed(2)} USD',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _pulseMiniStat('Total Sales', 'R ${salesZar.toStringAsFixed(0)}', AppColors.textPrimary),
                  ),
                  Container(width: 1, height: 26, color: AppColors.border),
                  const SizedBox(width: 12),
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _ledgerFilter = _JobLedgerFilter.debts),
                      child: _pulseMiniStat(
                        'Client Debts',
                        'R ${debtZar.toStringAsFixed(0)}',
                        debtZar > 0 ? AppColors.rose : AppColors.emerald,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 2. Tactile Quick Counter Card
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: QprintStyle.studioCard(
            context,
            accentBorder: serviceBlocked ? AppColors.rose.withValues(alpha: 0.45) : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.calculate_rounded, size: 16, color: AppColors.amber),
                        const SizedBox(width: 6),
                        Text(
                          'Quick Counter',
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      children: [
                        _miniStatusDot('B&W', _bwReady, () => _toggleShopAvailability('bw', !_bwReady)),
                        _miniStatusDot('Col', _colourReady, () => _toggleShopAvailability('colour', !_colourReady)),
                        _miniStatusDot('Pap', _paperReady, () => _toggleShopAvailability('paper', !_paperReady)),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Compact Live Quote Well
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border.withValues(alpha: 0.6)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _counterService.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                          ),
                          Text(
                            '$_counterQty × R${_counterUnitPrice.toStringAsFixed(0)}',
                            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    ),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 160),
                      transitionBuilder: (child, anim) => ScaleTransition(
                        scale: Tween<double>(begin: 0.92, end: 1.0).animate(anim),
                        child: FadeTransition(opacity: anim, child: child),
                      ),
                      child: Column(
                        key: ValueKey('${quoteZar.toStringAsFixed(1)}_${_counterService.index}'),
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            'R ${quoteZar.toStringAsFixed(0)}',
                            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: AppColors.amber),
                          ),
                          Text(
                            '\$${quoteUsd.toStringAsFixed(2)} USD',
                            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 2×3 Visual Service Tile Grid
              GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 7,
                crossAxisSpacing: 7,
                childAspectRatio: 1.75,
                children: PrintServiceType.values.map((st) {
                  final sel = _counterService == st;
                  final col = QprintStyle.serviceColor(st);
                  return InkWell(
                    onTap: () => setState(() => _counterService = st),
                    borderRadius: BorderRadius.circular(11),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                      decoration: BoxDecoration(
                        color: sel ? col.withValues(alpha: 0.16) : AppColors.surfaceElevated.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: sel ? col : AppColors.border.withValues(alpha: 0.65),
                          width: sel ? 1.4 : 1,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(QprintStyle.serviceIcon(st), size: 14, color: sel ? col : AppColors.textMuted),
                          const SizedBox(height: 2),
                          Text(
                            st.shortLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
                              color: sel ? AppColors.textPrimary : AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
              if (_counterService == PrintServiceType.custom) ...[
                const SizedBox(height: 9),
                TextField(
                  controller: _counterCustomPriceCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(fontSize: 12.5, color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'Officer Quote per Unit (ZAR)',
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(11)),
                  ),
                ),
              ],
              const SizedBox(height: 10),

              // Quantity Stepper Row
              Row(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.remove_rounded, size: 16),
                          onPressed: _counterQty > 1 ? () => setState(() => _counterQty--) : null,
                        ),
                        SizedBox(
                          width: 30,
                          child: Text(
                            '$_counterQty',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.add_rounded, size: 16),
                          onPressed: () => setState(() => _counterQty++),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(child: _qtyPill('+5', () => setState(() => _counterQty += 5))),
                        const SizedBox(width: 5),
                        Expanded(child: _qtyPill('+10', () => setState(() => _counterQty += 10))),
                        const SizedBox(width: 5),
                        Expanded(child: _qtyPill('Reset', () => setState(() => _counterQty = 1))),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // 3-Path Shop Workflow Launchers
              SizedBox(
                width: double.infinity,
                height: 43,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.emerald,
                    foregroundColor: Colors.black,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                  ),
                  onPressed: () => _openNewJob(
                    service: _counterService,
                    qty: _counterQty,
                    unitPrice: _counterUnitPrice,
                  ),
                  icon: const Icon(Icons.print_rounded, size: 17),
                  label: Text(
                    'Start Print Job · R${quoteZar.toStringAsFixed(0)} →',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.cyan,
                        side: BorderSide(color: AppColors.cyan.withValues(alpha: 0.4)),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () async {
                        final saved = await showQprintQuickOutcomeModal(
                          context,
                          isUnavailable: false,
                          service: _counterService,
                          quantity: _counterQty,
                          unitPrice: _counterUnitPrice,
                          exchangeRate: _exchangeRate,
                          colourReady: _colourReady,
                          paperReady: _paperReady,
                        );
                        if (saved == true) {
                          setState(() => _counterQty = 1);
                          await _loadData();
                        }
                      },
                      icon: const Icon(Icons.help_outline_rounded, size: 15),
                      label: const Text('Inquiry', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.rose,
                        backgroundColor: serviceBlocked ? AppColors.rose.withValues(alpha: 0.1) : null,
                        side: BorderSide(
                          color: AppColors.rose.withValues(alpha: serviceBlocked ? 0.7 : 0.4),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () async {
                        final saved = await showQprintQuickOutcomeModal(
                          context,
                          isUnavailable: true,
                          service: _counterService,
                          quantity: _counterQty,
                          unitPrice: _counterUnitPrice,
                          exchangeRate: _exchangeRate,
                          colourReady: _colourReady,
                          paperReady: _paperReady,
                        );
                        if (saved == true) {
                          setState(() => _counterQty = 1);
                          await _loadData();
                        }
                      },
                      icon: const Icon(Icons.block_rounded, size: 15),
                      label: const Text('Unavailable', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _pulseMiniStat(String label, String val, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
        const SizedBox(height: 2),
        Text(val, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: color)),
      ],
    );
  }

  Widget _miniStatusDot(String label, bool ok, VoidCallback onTap) {
    final c = ok ? AppColors.emerald : AppColors.rose;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: c.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: c.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 6, height: 6, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: c)),
          ],
        ),
      ),
    );
  }

  Widget _qtyPill(String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: AppColors.border),
        ),
        child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
      ),
    );
  }

  // ── RIGHT COLUMN: CALM JOB LEDGER STREAM ──
  Widget _buildRightJobLedger({
    required int activeCount,
    required int quotesLostCount,
    required bool shrinkWrap,
  }) {
    final visible = _filteredLedgerJobs;

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        children: [
          TextField(
            controller: _jobSearchCtrl,
            onChanged: (v) => setState(() => _jobSearchQuery = v),
            style: TextStyle(fontSize: 13, color: AppColors.textPrimary),
            decoration: InputDecoration(
              hintText: 'Search client, phone, or work description...',
              prefixIcon: Icon(Icons.search_rounded, size: 18, color: AppColors.textMuted),
              suffixIcon: _jobSearchQuery.isNotEmpty
                  ? IconButton(
                      icon: Icon(Icons.clear_rounded, size: 16, color: AppColors.textMuted),
                      onPressed: () {
                        _jobSearchCtrl.clear();
                        setState(() => _jobSearchQuery = '');
                      },
                    )
                  : null,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _ledgerFilterPill(_JobLedgerFilter.all, 'All (${_jobs.length})'),
                _ledgerFilterPill(_JobLedgerFilter.active, 'Active ($activeCount)'),
                _ledgerFilterPill(_JobLedgerFilter.debts, 'Debts'),
                _ledgerFilterPill(_JobLedgerFilter.quotesLost, 'Quotes & Lost ($quotesLostCount)'),
                _ledgerFilterPill(_JobLedgerFilter.completed, 'Completed'),
              ],
            ),
          ),
        ],
      ),
    );

    final listContent = visible.isEmpty
        ? Padding(
            padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.print_disabled_rounded, size: 36, color: AppColors.textMuted),
                const SizedBox(height: 10),
                Text(
                  _jobSearchQuery.isNotEmpty
                      ? 'No print jobs matched "$_jobSearchQuery".'
                      : 'No print jobs in this filter yet.',
                  style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                ),
              ],
            ),
          )
        : ListView.separated(
            shrinkWrap: shrinkWrap,
            physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
            itemCount: visible.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (_, idx) => _buildStudioJobRow(visible[idx]),
          );

    return Container(
      decoration: QprintStyle.studioCard(context),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
        children: [
          header,
          Divider(height: 1, color: AppColors.border.withValues(alpha: 0.7)),
          if (shrinkWrap) listContent else Expanded(child: listContent),
        ],
      ),
    );
  }

  Widget _ledgerFilterPill(_JobLedgerFilter f, String label) {
    final sel = _ledgerFilter == f;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: () => setState(() => _ledgerFilter = f),
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: sel ? AppColors.amber.withValues(alpha: 0.16) : AppColors.surfaceElevated.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: sel ? AppColors.amber : AppColors.border.withValues(alpha: 0.65)),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
              color: sel ? AppColors.amber : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStudioJobRow(PrintJob job) {
    final sCol = QprintStyle.serviceColor(job.serviceType);
    final stCol = QprintStyle.statusColor(job.status);
    final isDebt = !job.isFullyPaid &&
        job.status != PrintJobStatus.cancelled &&
        job.status != PrintJobStatus.inquiry;
    final safeRate = _exchangeRate > 0 ? _exchangeRate : 15.0;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openJobInspector(job),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: job.needsOriginalReturn
                  ? AppColors.amber.withValues(alpha: 0.55)
                  : (isDebt
                      ? AppColors.rose.withValues(alpha: 0.35)
                      : AppColors.border.withValues(alpha: 0.5)),
            ),
          ),
          child: Row(
            children: [
              // Left: Service Icon Avatar
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: sCol.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(QprintStyle.serviceIcon(job.serviceType), size: 19, color: sCol),
              ),
              const SizedBox(width: 12),

              // Middle: Client + Description + Meta
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      job.clientName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      job.notes != null && job.notes!.trim().isNotEmpty
                          ? job.notes!.trim()
                          : (job.isUnavailableLoss
                              ? 'Lost: ${job.lostReason}'
                              : '${job.serviceType.label} × ${job.quantity}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 3,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: stCol.withValues(alpha: 0.13),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            job.status == PrintJobStatus.collection
                                ? 'Ready'
                                : (job.status == PrintJobStatus.inquiry ? 'Inquiry' : job.status.label.split(' ').first),
                            style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: stCol),
                          ),
                        ),
                        Text(
                          '${job.serviceType.shortLabel} × ${job.quantity} · ${DateFormat('d MMM, HH:mm').format(job.createdAt)}',
                          style: TextStyle(fontSize: 10.5, color: AppColors.textMuted),
                        ),
                        if (job.needsOriginalReturn)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: AppColors.amber.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: const Text(
                              'Return Original',
                              style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: AppColors.amber),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),

              // Right: Dual Price + 1-Tap Quick Actions
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'R ${job.totalPrice.toStringAsFixed(2)}',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: AppColors.textPrimary),
                  ),
                  Text(
                    '\$${(job.totalPrice / safeRate).toStringAsFixed(2)}',
                    style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isDebt)
                        InkWell(
                          onTap: () => _quickSettleJob(job),
                          borderRadius: BorderRadius.circular(7),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.rose.withValues(alpha: 0.13),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Text(
                              'Settle R${job.balance.toStringAsFixed(0)}',
                              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.rose),
                            ),
                          ),
                        )
                      else if (job.status != PrintJobStatus.cancelled && job.status != PrintJobStatus.inquiry)
                        const Text(
                          'Paid ✓',
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: AppColors.emerald),
                        ),
                      const SizedBox(width: 4),
                      InkWell(
                        onTap: () => showQprintDigitalReceiptModal(
                          context,
                          job: job,
                          exchangeRate: _exchangeRate,
                        ),
                        borderRadius: BorderRadius.circular(7),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(Icons.receipt_long_rounded, size: 16, color: AppColors.amber),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
