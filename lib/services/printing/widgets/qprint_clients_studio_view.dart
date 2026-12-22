import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/models/print_client_model.dart';
import '../../../core/models/print_job_model.dart';
import '../../../core/theme/theme.dart';
import 'qprint_studio_modals.dart';

enum _ClientSort { visits, spend, debt, name }

class _ClientDossier {
  final PrintClient client;
  final List<PrintJob> jobs;
  final int visits;
  final int copies;
  final double totalSpend;
  final double totalDebt;
  final PrintServiceType? topService;
  final DateTime? lastVisit;

  const _ClientDossier({
    required this.client,
    required this.jobs,
    required this.visits,
    required this.copies,
    required this.totalSpend,
    required this.totalDebt,
    this.topService,
    this.lastVisit,
  });
}

/// Master-Detail Studio Client CRM View for Qprint Studio.
class QprintClientsStudioView extends StatefulWidget {
  final List<PrintClient> clients;
  final List<PrintJob> jobs;
  final double exchangeRate;
  final void Function(String name, String? phone) onNewJobForClient;
  final void Function(PrintJob job) onInspectJob;

  const QprintClientsStudioView({
    super.key,
    required this.clients,
    required this.jobs,
    required this.exchangeRate,
    required this.onNewJobForClient,
    required this.onInspectJob,
  });

  @override
  State<QprintClientsStudioView> createState() => _QprintClientsStudioViewState();
}

class _QprintClientsStudioViewState extends State<QprintClientsStudioView> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  _ClientSort _sort = _ClientSort.spend;
  String? _selectedKey;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<_ClientDossier> _buildDossiers() {
    final map = <String, PrintClient>{};
    for (final c in widget.clients) {
      map[c.normalizedKey] = c;
    }
    final jobsByKey = <String, List<PrintJob>>{};
    for (final j in widget.jobs) {
      if (j.status == PrintJobStatus.cancelled) continue;
      final k = PrintClient.normalizeKey(j.clientName);
      jobsByKey.putIfAbsent(k, () => []).add(j);
      map.putIfAbsent(
        k,
        () => PrintClient(
          id: 'pc_${k.hashCode.toUnsigned(32)}',
          name: j.clientName.trim().isEmpty ? 'Walk-in Client' : j.clientName.trim(),
          phone: j.clientPhone,
          createdAt: j.createdAt,
          updatedAt: j.updatedAt,
        ),
      );
    }

    final list = <_ClientDossier>[];
    for (final e in map.entries) {
      final cJobs = List<PrintJob>.from(jobsByKey[e.key] ?? const [])
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      final billedJobs = cJobs.where((j) => j.status != PrintJobStatus.inquiry).toList();
      final spend = billedJobs.fold<double>(0, (s, j) => s + j.totalPrice);
      final debt = billedJobs.fold<double>(0, (s, j) => s + j.balance);
      final copies = billedJobs.fold<int>(0, (s, j) => s + j.quantity);

      final svcCount = <PrintServiceType, int>{};
      for (final j in billedJobs) {
        svcCount[j.serviceType] = (svcCount[j.serviceType] ?? 0) + 1;
      }
      PrintServiceType? topSvc;
      if (svcCount.isNotEmpty) {
        final sortedSvc = svcCount.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
        topSvc = sortedSvc.first.key;
      }

      list.add(_ClientDossier(
        client: e.value,
        jobs: cJobs,
        visits: billedJobs.length,
        copies: copies,
        totalSpend: spend,
        totalDebt: debt,
        topService: topSvc,
        lastVisit: cJobs.isNotEmpty ? cJobs.first.createdAt : null,
      ));
    }

    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? list
        : list.where((d) {
            return d.client.name.toLowerCase().contains(q) ||
                (d.client.phone ?? '').toLowerCase().contains(q);
          }).toList();

    filtered.sort((a, b) {
      switch (_sort) {
        case _ClientSort.visits:
          final v = b.visits.compareTo(a.visits);
          return v != 0 ? v : b.totalSpend.compareTo(a.totalSpend);
        case _ClientSort.spend:
          return b.totalSpend.compareTo(a.totalSpend);
        case _ClientSort.debt:
          final d = b.totalDebt.compareTo(a.totalDebt);
          return d != 0 ? d : b.totalSpend.compareTo(a.totalSpend);
        case _ClientSort.name:
          return a.client.name.toLowerCase().compareTo(b.client.name.toLowerCase());
      }
    });
    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    final dossiers = _buildDossiers();
    final selected = dossiers
            .where((d) => d.client.normalizedKey == _selectedKey)
            .firstOrNull ??
        dossiers.firstOrNull;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1320),
        child: LayoutBuilder(
          builder: (ctx, constraints) {
            final isWide = constraints.maxWidth >= 900;
            final listPane = _buildClientListPane(context, dossiers, selected, isWide);

            if (isWide) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 400, child: listPane),
                    const SizedBox(width: 18),
                    Expanded(
                      child: selected != null
                          ? AnimatedSwitcher(
                              duration: const Duration(milliseconds: 200),
                              child: _buildClientDetailCard(context, selected, key: ValueKey(selected.client.normalizedKey)),
                            )
                          : Center(
                              child: Text('No clients recorded yet.', style: TextStyle(color: AppColors.textMuted)),
                            ),
                    ),
                  ],
                ),
              );
            }

            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: listPane,
            );
          },
        ),
      ),
    );
  }

  Widget _buildClientListPane(
    BuildContext context,
    List<_ClientDossier> dossiers,
    _ClientDossier? selected,
    bool isWide,
  ) {
    return Container(
      decoration: QprintStyle.studioCard(context),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Column(
              children: [
                TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  style: TextStyle(fontSize: 13, color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    hintText: 'Search ${dossiers.length} clients...',
                    prefixIcon: Icon(Icons.search_rounded, size: 18, color: AppColors.textMuted),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _sortChip(_ClientSort.spend, 'Top Spend'),
                      _sortChip(_ClientSort.visits, 'Most Visits'),
                      _sortChip(_ClientSort.debt, 'Debtors'),
                      _sortChip(_ClientSort.name, 'A–Z'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: AppColors.border),
          Expanded(
            child: dossiers.isEmpty
                ? Center(child: Text('No matching clients.', style: TextStyle(color: AppColors.textMuted)))
                : ListView.separated(
                    padding: const EdgeInsets.all(10),
                    itemCount: dossiers.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (_, idx) {
                      final d = dossiers[idx];
                      final isSel = isWide && selected?.client.normalizedKey == d.client.normalizedKey;
                      final initial = d.client.name.trim().isNotEmpty
                          ? d.client.name.trim()[0].toUpperCase()
                          : '?';
                      return InkWell(
                        onTap: () {
                          if (isWide) {
                            setState(() => _selectedKey = d.client.normalizedKey);
                          } else {
                            showQprintStudioModal(
                              context,
                              builder: (ctx) => _buildClientDetailCard(ctx, d, embeddedInModal: true),
                            );
                          }
                        },
                        borderRadius: BorderRadius.circular(13),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
                          decoration: BoxDecoration(
                            color: isSel
                                ? AppColors.emerald.withValues(alpha: 0.12)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: isSel
                                  ? AppColors.emerald.withValues(alpha: 0.45)
                                  : Colors.transparent,
                            ),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 18,
                                backgroundColor: (d.totalDebt > 0 ? AppColors.rose : AppColors.cyan)
                                    .withValues(alpha: 0.16),
                                child: Text(
                                  initial,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: d.totalDebt > 0 ? AppColors.rose : AppColors.cyan,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 11),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      d.client.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                                    ),
                                    Text(
                                      '${d.visits} job${d.visits == 1 ? "" : "s"} · ${d.copies} copies',
                                      style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    'R${d.totalSpend.toStringAsFixed(0)}',
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                                  ),
                                  if (d.totalDebt > 0)
                                    Text(
                                      'Owes R${d.totalDebt.toStringAsFixed(0)}',
                                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.rose),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _sortChip(_ClientSort mode, String label) {
    final active = _sort == mode;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: () => setState(() => _sort = mode),
        borderRadius: BorderRadius.circular(9),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: active ? AppColors.cyan.withValues(alpha: 0.16) : AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: active ? AppColors.cyan : AppColors.border),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              color: active ? AppColors.cyan : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildClientDetailCard(
    BuildContext context,
    _ClientDossier d, {
    Key? key,
    bool embeddedInModal = false,
  }) {
    final content = SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: AppColors.emerald.withValues(alpha: 0.16),
                child: Text(
                  d.client.name.isNotEmpty ? d.client.name[0].toUpperCase() : '?',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.emerald),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.client.name,
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.textPrimary),
                    ),
                    Text(
                      [
                        if (d.client.phone != null && d.client.phone!.isNotEmpty) d.client.phone!,
                        if (d.lastVisit != null) 'Last visit ${DateFormat('d MMM yyyy').format(d.lastVisit!)}',
                      ].join(' · '),
                      style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  if (embeddedInModal) Navigator.pop(context);
                  widget.onNewJobForClient(d.client.name, d.client.phone);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.emerald,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('New Job', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Dossier KPI Pills
          Row(
            children: [
              Expanded(child: _dossierStat('Lifetime Spend', 'R${d.totalSpend.toStringAsFixed(0)}', AppColors.amber)),
              const SizedBox(width: 10),
              Expanded(child: _dossierStat('Visits · Copies', '${d.visits} · ${d.copies}', AppColors.cyan)),
              const SizedBox(width: 10),
              Expanded(
                child: _dossierStat(
                  'Balance Due',
                  d.totalDebt > 0 ? 'R${d.totalDebt.toStringAsFixed(0)}' : 'Clear ✓',
                  d.totalDebt > 0 ? AppColors.rose : AppColors.emerald,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          Text(
            'PRINT HISTORY (${d.jobs.length})',
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: AppColors.textMuted),
          ),
          const SizedBox(height: 10),
          ...d.jobs.map((j) => InkWell(
                onTap: () {
                  if (embeddedInModal) Navigator.pop(context);
                  widget.onInspectJob(j);
                },
                borderRadius: BorderRadius.circular(13),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: AppColors.border.withValues(alpha: 0.6)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        QprintStyle.serviceIcon(j.serviceType),
                        size: 17,
                        color: QprintStyle.serviceColor(j.serviceType),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              j.notes != null && j.notes!.trim().isNotEmpty
                                  ? j.notes!.trim()
                                  : '${j.serviceType.label} × ${j.quantity}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                            ),
                            Text(
                              '${j.serviceType.label} × ${j.quantity} · ${DateFormat('d MMM, HH:mm').format(j.createdAt)}',
                              style: TextStyle(fontSize: 10.5, color: AppColors.textMuted),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        'R${j.totalPrice.toStringAsFixed(0)}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: j.isFullyPaid ? AppColors.emerald : AppColors.rose,
                        ),
                      ),
                    ],
                  ),
                ),
              )),
        ],
      ),
    );

    if (embeddedInModal) return content;
    return Container(
      key: key,
      decoration: QprintStyle.studioCard(context),
      child: content,
    );
  }

  Widget _dossierStat(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
          const SizedBox(height: 3),
          Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: color)),
        ],
      ),
    );
  }
}
