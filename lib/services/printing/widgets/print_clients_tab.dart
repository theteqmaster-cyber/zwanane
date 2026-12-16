import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/models/print_client_model.dart';
import '../../../core/models/print_job_model.dart';
import '../../../core/p2p/device_identity.dart';
import '../../../core/p2p/sync_engine.dart';
import '../../../core/theme/theme.dart';

enum _ClientSortMode { visits, spend, debt, name }

class ClientServiceUsage {
  final PrintServiceType type;
  int orders = 0;
  int units = 0;
  double revenue = 0;

  ClientServiceUsage(this.type);
}

class ClientAggregate {
  final PrintClient client;
  final List<PrintJob> jobs;
  final int visits;
  final int visitsLast30Days;
  final int totalUnits;
  final double totalSpent;
  final double totalPaid;
  final double totalDebt;
  final DateTime? firstVisit;
  final DateTime? lastVisit;
  final List<ClientServiceUsage> serviceBreakdown;

  ClientAggregate({
    required this.client,
    required this.jobs,
    required this.visits,
    required this.visitsLast30Days,
    required this.totalUnits,
    required this.totalSpent,
    required this.totalPaid,
    required this.totalDebt,
    required this.firstVisit,
    required this.lastVisit,
    required this.serviceBreakdown,
  });

  PrintServiceType? get topService =>
      serviceBreakdown.isNotEmpty ? serviceBreakdown.first.type : null;
}

/// Dedicated Clients CRM & Print Trends section for Qprint.
class PrintClientsTab extends StatefulWidget {
  final List<PrintClient> clients;
  final List<PrintJob> jobs;
  final double exchangeRate;
  final VoidCallback onDataChanged;
  final void Function(String clientName, String? clientPhone) onNewJobForClient;
  final Color Function(PrintServiceType type) getServiceColor;

  const PrintClientsTab({
    super.key,
    required this.clients,
    required this.jobs,
    required this.exchangeRate,
    required this.onDataChanged,
    required this.onNewJobForClient,
    required this.getServiceColor,
  });

  @override
  State<PrintClientsTab> createState() => _PrintClientsTabState();
}

class _PrintClientsTabState extends State<PrintClientsTab> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  _ClientSortMode _sortMode = _ClientSortMode.visits;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<ClientAggregate> _buildAggregates() {
    final now = DateTime.now();
    final cutoff30 = now.subtract(const Duration(days: 30));

    final Map<String, PrintClient> clientByKey = {};
    for (final c in widget.clients) {
      clientByKey[c.normalizedKey] = c;
    }

    final Map<String, List<PrintJob>> jobsByKey = {};
    for (final job in widget.jobs) {
      if (job.status == PrintJobStatus.cancelled) continue;
      final key = PrintClient.normalizeKey(job.clientName);
      jobsByKey.putIfAbsent(key, () => []).add(job);
      if (!clientByKey.containsKey(key)) {
        final cleanName =
            job.clientName.trim().isEmpty ? 'Walk-in Client' : job.clientName.trim();
        clientByKey[key] = PrintClient(
          id: 'pc_${key.hashCode.toUnsigned(32)}',
          name: cleanName,
          phone: job.clientPhone,
          createdAt: job.createdAt,
          updatedAt: job.updatedAt,
        );
      } else {
        final existing = clientByKey[key]!;
        if ((existing.phone == null || existing.phone!.isEmpty) &&
            job.clientPhone != null &&
            job.clientPhone!.trim().isNotEmpty) {
          clientByKey[key] = existing.copyWith(phone: job.clientPhone!.trim());
        }
      }
    }

    final List<ClientAggregate> list = [];
    for (final entry in clientByKey.entries) {
      final client = entry.value;
      final clientJobs = List<PrintJob>.from(jobsByKey[entry.key] ?? const [])
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

      int visits30 = 0;
      int units = 0;
      double spent = 0;
      double paid = 0;
      double debt = 0;
      DateTime? firstVisit;
      DateTime? lastVisit;
      final Map<PrintServiceType, ClientServiceUsage> serviceMap = {};

      for (final j in clientJobs) {
        if (j.createdAt.isAfter(cutoff30)) visits30++;
        units += j.quantity;
        spent += j.totalPrice;
        paid += j.amountPaid;
        if (!j.isFullyPaid) debt += j.balance;
        if (firstVisit == null || j.createdAt.isBefore(firstVisit)) {
          firstVisit = j.createdAt;
        }
        if (lastVisit == null || j.createdAt.isAfter(lastVisit)) {
          lastVisit = j.createdAt;
        }
        final usage = serviceMap.putIfAbsent(
          j.serviceType,
          () => ClientServiceUsage(j.serviceType),
        );
        usage.orders += 1;
        usage.units += j.quantity;
        usage.revenue += j.totalPrice;
      }

      final breakdown = serviceMap.values.toList()
        ..sort((a, b) {
          final orderCmp = b.orders.compareTo(a.orders);
          return orderCmp != 0 ? orderCmp : b.revenue.compareTo(a.revenue);
        });

      list.add(ClientAggregate(
        client: client,
        jobs: clientJobs,
        visits: clientJobs.length,
        visitsLast30Days: visits30,
        totalUnits: units,
        totalSpent: spent,
        totalPaid: paid,
        totalDebt: debt,
        firstVisit: firstVisit,
        lastVisit: lastVisit,
        serviceBreakdown: breakdown,
      ));
    }

    // Search filter
    final q = _searchQuery.trim().toLowerCase();
    final filtered = q.isEmpty
        ? list
        : list.where((agg) {
            final name = agg.client.name.toLowerCase();
            final phone = (agg.client.phone ?? '').toLowerCase();
            final notes = (agg.client.notes ?? '').toLowerCase();
            return name.contains(q) || phone.contains(q) || notes.contains(q);
          }).toList();

    filtered.sort((a, b) {
      switch (_sortMode) {
        case _ClientSortMode.visits:
          final vCmp = b.visits.compareTo(a.visits);
          return vCmp != 0 ? vCmp : b.totalSpent.compareTo(a.totalSpent);
        case _ClientSortMode.spend:
          return b.totalSpent.compareTo(a.totalSpent);
        case _ClientSortMode.debt:
          final dCmp = b.totalDebt.compareTo(a.totalDebt);
          return dCmp != 0 ? dCmp : b.totalSpent.compareTo(a.totalSpent);
        case _ClientSortMode.name:
          return a.client.name.toLowerCase().compareTo(b.client.name.toLowerCase());
      }
    });

    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    final aggregates = _buildAggregates();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Search + Add Client Row
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchController,
                onChanged: (v) => setState(() => _searchQuery = v),
                style: TextStyle(fontSize: 13, color: AppColors.textPrimary),
                decoration: InputDecoration(
                  hintText: 'Search clients by name, phone, or note...',
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 18,
                    color: AppColors.textMuted,
                  ),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: Icon(Icons.clear_rounded, size: 16, color: AppColors.textMuted),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Tooltip(
              message: 'Add Client Profile',
              child: ElevatedButton.icon(
                onPressed: () => _showClientEditorDialog(context),
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                label: const Text('Add'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.amber,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Sort Chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _buildSortChip(_ClientSortMode.visits, 'Most Visits'),
              _buildSortChip(_ClientSortMode.spend, 'Top Spend'),
              _buildSortChip(_ClientSortMode.debt, 'Unpaid Debt'),
              _buildSortChip(_ClientSortMode.name, 'A – Z'),
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (aggregates.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 36),
            alignment: Alignment.center,
            child: Column(
              children: [
                Icon(Icons.people_outline_rounded, size: 36, color: AppColors.textMuted),
                const SizedBox(height: 8),
                Text(
                  _searchQuery.isEmpty
                      ? 'No Qprint clients yet — add a client or log a job.'
                      : 'No clients match "$_searchQuery".',
                  style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                ),
              ],
            ),
          )
        else
          ...aggregates.map((agg) => _buildClientCard(context, agg)),
      ],
    );
  }

  Widget _buildSortChip(_ClientSortMode mode, String label) {
    final selected = _sortMode == mode;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: () => setState(() => _sortMode = mode),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.cyan.withValues(alpha: 0.14)
                : AppColors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? AppColors.cyan : AppColors.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? AppColors.cyan : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildClientCard(BuildContext context, ClientAggregate agg) {
    final client = agg.client;
    final initial =
        client.name.trim().isNotEmpty ? client.name.trim()[0].toUpperCase() : '?';
    final topSvc = agg.topService;
    final topColor = topSvc != null ? widget.getServiceColor(topSvc) : AppColors.cyan;

    return InkWell(
      onTap: () => _showClientDetailSheet(context, agg),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: agg.totalDebt > 0
                ? AppColors.rose.withValues(alpha: 0.32)
                : AppColors.border,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: topColor.withValues(alpha: 0.15),
                shape: BoxShape.circle,
                border: Border.all(color: topColor.withValues(alpha: 0.35)),
              ),
              child: Text(
                initial,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: topColor,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          client.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      if (client.phone != null && client.phone!.trim().isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Text(
                          '• ${client.phone}',
                          style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${agg.visits} ${agg.visits == 1 ? "visit" : "visits"} • ${agg.totalUnits} units',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.cyan,
                        ),
                      ),
                      if (topSvc != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: topColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            topSvc.label,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: topColor,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (client.notes != null && client.notes!.trim().isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      client.notes!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  'R ${agg.totalSpent.toStringAsFixed(0)}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                if (agg.totalDebt > 0)
                  Text(
                    'Debt R ${agg.totalDebt.toStringAsFixed(0)}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.rose,
                    ),
                  )
                else if (agg.lastVisit != null)
                  Text(
                    DateFormat.MMMd().format(agg.lastVisit!),
                    style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                  )
                else
                  const Text(
                    'New',
                    style: TextStyle(
                      fontSize: 10,
                      color: AppColors.mint,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }

  void _showClientDetailSheet(BuildContext context, ClientAggregate initialAgg) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.78,
          minChildSize: 0.50,
          maxChildSize: 0.94,
          expand: false,
          builder: (_, scrollController) {
            final client = initialAgg.client;
            final avgSpend =
                initialAgg.visits > 0 ? initialAgg.totalSpent / initialAgg.visits : 0.0;
            final avgUnits =
                initialAgg.visits > 0 ? initialAgg.totalUnits / initialAgg.visits : 0.0;

            return ListView(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: AppColors.border,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),

                // Client Header + Edit + New Job CTA
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: AppColors.cyan.withValues(alpha: 0.16),
                      child: Text(
                        client.name.isNotEmpty ? client.name[0].toUpperCase() : '?',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: AppColors.cyan,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            client.name,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          if (client.phone != null && client.phone!.trim().isNotEmpty)
                            Text(
                              client.phone!,
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          if (client.notes != null && client.notes!.trim().isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                client.notes!,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textMuted,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit_rounded, size: 19, color: AppColors.amber),
                      tooltip: 'Edit Client Details',
                      onPressed: () async {
                        final saved = await _showClientEditorDialog(
                          sheetCtx,
                          existingClient: client,
                        );
                        if (saved && sheetCtx.mounted) {
                          Navigator.pop(sheetCtx);
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Quick Action: Log New Job for this Client
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(sheetCtx);
                      widget.onNewJobForClient(client.name, client.phone);
                    },
                    icon: const Icon(Icons.add_circle_outline_rounded, size: 17),
                    label: Text('New Print Job for ${client.name}'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.amber,
                      foregroundColor: Colors.black,
                    ),
                  ),
                ),
                const SizedBox(height: 18),

                // Trends KPI Row
                Row(
                  children: [
                    Expanded(
                      child: _buildMiniTrendTile(
                        label: 'Visits',
                        value: '${initialAgg.visits}',
                        sub: '${initialAgg.visitsLast30Days} in last 30d',
                        color: AppColors.cyan,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildMiniTrendTile(
                        label: 'Printed Units',
                        value: '${initialAgg.totalUnits}',
                        sub: '~${avgUnits.toStringAsFixed(1)}/visit',
                        color: AppColors.mint,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildMiniTrendTile(
                        label: 'Total Spend',
                        value: 'R ${initialAgg.totalSpent.toStringAsFixed(0)}',
                        sub: 'Avg R ${avgSpend.toStringAsFixed(1)}',
                        color: AppColors.amber,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildMiniTrendTile(
                        label: 'Balance Due',
                        value: 'R ${initialAgg.totalDebt.toStringAsFixed(0)}',
                        sub: initialAgg.totalDebt > 0 ? 'Unpaid' : 'Cleared',
                        color: initialAgg.totalDebt > 0 ? AppColors.rose : AppColors.emerald,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // What They Print Breakdown
                Text(
                  'What They Print & Trends',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                if (initialAgg.serviceBreakdown.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'No print jobs recorded yet for this client.',
                      style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      children: [
                        if (initialAgg.totalUnits > 0)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: SizedBox(
                              height: 9,
                              child: Row(
                                children: initialAgg.serviceBreakdown.map((svc) {
                                  final flex = ((svc.units / initialAgg.totalUnits) * 1000)
                                      .toInt()
                                      .clamp(1, 1000);
                                  return Expanded(
                                    flex: flex,
                                    child: Container(color: widget.getServiceColor(svc.type)),
                                  );
                                }).toList(),
                              ),
                            ),
                          ),
                        const SizedBox(height: 12),
                        ...initialAgg.serviceBreakdown.map((svc) {
                          final color = widget.getServiceColor(svc.type);
                          final share = initialAgg.totalUnits > 0
                              ? (svc.units / initialAgg.totalUnits) * 100
                              : 0.0;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              children: [
                                Container(
                                  width: 9,
                                  height: 9,
                                  decoration: BoxDecoration(
                                    color: color,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    svc.type.label,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${svc.orders}x • ${svc.units} units (${share.toStringAsFixed(0)}%)',
                                  style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'R ${svc.revenue.toStringAsFixed(0)}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: color,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                        if (initialAgg.firstVisit != null && initialAgg.lastVisit != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'First visit: ${DateFormat.yMMMd().format(initialAgg.firstVisit!)}',
                                  style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                                ),
                                Text(
                                  'Latest: ${DateFormat.yMMMd().format(initialAgg.lastVisit!)}',
                                  style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 18),

                // Order History
                Text(
                  'Order History (${initialAgg.jobs.length})',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                ...initialAgg.jobs.map((job) {
                  final svcColor = widget.getServiceColor(job.serviceType);
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.borderSubtle),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 4,
                          height: 32,
                          decoration: BoxDecoration(
                            color: svcColor,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${job.serviceType.label} • ${job.quantity} units',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              Text(
                                '${DateFormat('d MMM yyyy, HH:mm').format(job.createdAt)} • ${job.status.label}',
                                style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              'R ${job.totalPrice.toStringAsFixed(2)}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            Text(
                              job.isFullyPaid
                                  ? 'Paid'
                                  : 'Due R ${job.balance.toStringAsFixed(2)}',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: job.isFullyPaid ? AppColors.emerald : AppColors.rose,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildMiniTrendTile({
    required String label,
    required String value,
    required String sub,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 9, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }

  Future<bool> _showClientEditorDialog(
    BuildContext context, {
    PrintClient? existingClient,
  }) async {
    final nameCtrl = TextEditingController(text: existingClient?.name ?? '');
    final phoneCtrl = TextEditingController(text: existingClient?.phone ?? '');
    final notesCtrl = TextEditingController(text: existingClient?.notes ?? '');

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(
          existingClient == null ? 'Add Client Profile' : 'Edit Client Details',
          style: TextStyle(fontSize: 16, color: AppColors.textPrimary),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Client Name *'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: phoneCtrl,
              decoration: const InputDecoration(
                labelText: 'Phone / WhatsApp',
                hintText: '+263 ...',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: notesCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Notes / Preferences',
                hintText: 'e.g. SCS Part 2, prefers double-sided',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final cleanName = nameCtrl.text.trim();
              if (cleanName.isEmpty) return;
              final cleanPhone =
                  phoneCtrl.text.trim().isNotEmpty ? phoneCtrl.text.trim() : null;
              final cleanNotes =
                  notesCtrl.text.trim().isNotEmpty ? notesCtrl.text.trim() : null;
              final devId = DeviceIdentity.instance.deviceId;
              final now = DateTime.now();

              if (existingClient == null) {
                final client = PrintClient(
                  id: const Uuid().v4(),
                  name: cleanName,
                  phone: cleanPhone,
                  notes: cleanNotes,
                  createdAt: now,
                  updatedAt: now,
                );
                await DatabaseHelper.instance.upsertPrintClient(client, devId);
              } else {
                final updated = existingClient.copyWith(
                  name: cleanName,
                  phone: cleanPhone,
                  notes: cleanNotes,
                  updatedAt: now,
                );
                await DatabaseHelper.instance.updatePrintClientAndPropagateJobs(
                  updated,
                  previousName: existingClient.name,
                  deviceId: devId,
                );
              }

              SyncEngine.instance.notifyLocalMutation();
              SyncEngine.instance.triggerQuickSync();
              widget.onDataChanged();

              if (ctx.mounted) Navigator.pop(ctx, true);
            },
            child: const Text('Save Client'),
          ),
        ],
      ),
    );

    nameCtrl.dispose();
    phoneCtrl.dispose();
    notesCtrl.dispose();
    return result == true;
  }
}
