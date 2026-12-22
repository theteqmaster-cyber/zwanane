import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/models/print_job_model.dart';
import '../../../core/p2p/device_identity.dart';
import '../../../core/p2p/sync_engine.dart';
import '../../../core/theme/theme.dart';
import 'qprint_studio_modals.dart';

/// Clean-Canvas Bento Cashbox View for Qprint Studio:
/// - Left: Live Shop Availability Board + 1-Tap `$5 (R75)` Ink & Paper Restock Deck
///   (Black, Red, Blue, Yellow 500ml Bottles + 500-sheet Paper Reams — zero fake sheet counting!)
/// - Right: Segmented Cash Ledger (Supplies | Owner Withdrawals) with quick add/delete.
class QprintCashboxView extends StatefulWidget {
  final List<PrintResource> resources;
  final List<PrintWithdrawal> withdrawals;
  final double exchangeRate;
  final bool bwReady;
  final bool colourReady;
  final bool paperReady;
  final void Function(String which, bool val) onToggleAvailability;
  final VoidCallback onDataChanged;

  const QprintCashboxView({
    super.key,
    required this.resources,
    required this.withdrawals,
    required this.exchangeRate,
    required this.bwReady,
    required this.colourReady,
    required this.paperReady,
    required this.onToggleAvailability,
    required this.onDataChanged,
  });

  @override
  State<QprintCashboxView> createState() => _QprintCashboxViewState();
}

class _QprintCashboxViewState extends State<QprintCashboxView> {
  int _ledgerTab = 0; // 0 = Supplies, 1 = Owner Withdrawals

  double get _unitZar => 5.0 * (widget.exchangeRate > 0 ? widget.exchangeRate : 15.0);

  Future<void> _quickRestockOne(PrintResourceType type) async {
    final now = DateTime.now();
    final cost = _unitZar;
    final res = PrintResource(
      id: const Uuid().v4(),
      resourceType: type,
      quantity: 1,
      unitCost: cost,
      totalCost: cost,
      notes: 'Quick \$5 restock',
      purchasedAt: now,
      createdAt: now,
      updatedAt: now,
    );
    await DatabaseHelper.instance.upsertPrintResource(res, DeviceIdentity.instance.deviceId);
    SyncEngine.instance.triggerQuickSync();
    widget.onDataChanged();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('✓ Logged 1× ${type.label} (R${cost.toStringAsFixed(0)} / \$5)'),
          backgroundColor: AppColors.emerald,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _showCustomSupplyModal() async {
    PrintResourceType selected = PrintResourceType.paper;
    final qtyCtrl = TextEditingController(text: '1');
    final costCtrl = TextEditingController(text: _unitZar.toStringAsFixed(2));
    final notesCtrl = TextEditingController();

    await showQprintStudioModal<void>(
      context,
      maxWidth: 460,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.inventory_2_rounded, color: AppColors.amber, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('Custom Supply Purchase', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  ),
                  IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(ctx)),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<PrintResourceType>(
                initialValue: selected,
                decoration: InputDecoration(
                  labelText: 'Supply Item',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
                ),
                items: PrintResourceTypeExt.shopSupplyTypes
                    .map((t) => DropdownMenuItem(value: t, child: Text(t.label)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) {
                    setS(() {
                      selected = v;
                      costCtrl.text = v == PrintResourceType.other ? '0.00' : _unitZar.toStringAsFixed(2);
                    });
                  }
                },
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: qtyCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Quantity',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: costCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Unit Cost (ZAR)',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notesCtrl,
                decoration: InputDecoration(
                  labelText: 'Notes / Supplier (Optional)',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.amber,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                  ),
                  onPressed: () async {
                    final qty = (int.tryParse(qtyCtrl.text.trim()) ?? 1).clamp(1, 999);
                    final unit = double.tryParse(costCtrl.text.trim()) ?? 0.0;
                    if (unit <= 0) return;
                    final now = DateTime.now();
                    await DatabaseHelper.instance.upsertPrintResource(
                      PrintResource(
                        id: const Uuid().v4(),
                        resourceType: selected,
                        quantity: qty,
                        unitCost: unit,
                        totalCost: qty * unit,
                        notes: notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
                        purchasedAt: now,
                        createdAt: now,
                        updatedAt: now,
                      ),
                      DeviceIdentity.instance.deviceId,
                    );
                    SyncEngine.instance.triggerQuickSync();
                    if (ctx.mounted) Navigator.pop(ctx);
                    widget.onDataChanged();
                  },
                  child: const Text('Save Supply Purchase', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    qtyCtrl.dispose();
    costCtrl.dispose();
    notesCtrl.dispose();
  }

  Future<void> _showAddWithdrawalModal() async {
    final amtCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();

    await showQprintStudioModal<void>(
      context,
      maxWidth: 440,
      builder: (ctx) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.outbox_rounded, color: AppColors.okumPurpleLight, size: 20),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Log Owner Withdrawal', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                ),
                IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(ctx)),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: amtCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Amount Withdrawn (ZAR)',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: reasonCtrl,
              decoration: InputDecoration(
                labelText: 'Reason / Use',
                hintText: 'e.g. Personal draw, Transport',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.okumPurple,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                ),
                onPressed: () async {
                  final amt = double.tryParse(amtCtrl.text.trim()) ?? 0.0;
                  if (amt <= 0) return;
                  final now = DateTime.now();
                  await DatabaseHelper.instance.upsertPrintWithdrawal(
                    PrintWithdrawal(
                      id: const Uuid().v4(),
                      amount: amt,
                      reason: reasonCtrl.text.trim().isEmpty ? 'Owner Withdrawal' : reasonCtrl.text.trim(),
                      withdrawnAt: now,
                      createdAt: now,
                      updatedAt: now,
                    ),
                    DeviceIdentity.instance.deviceId,
                  );
                  SyncEngine.instance.triggerQuickSync();
                  if (ctx.mounted) Navigator.pop(ctx);
                  widget.onDataChanged();
                },
                child: const Text('Save Withdrawal', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
      ),
    );
    amtCtrl.dispose();
    reasonCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final totalSupplies = widget.resources.fold<double>(0, (s, r) => s + r.totalCost);
    final totalWithdrawn = widget.withdrawals.fold<double>(0, (s, w) => s + w.amount);
    final lastBought = <PrintResourceType, DateTime>{};
    for (final r in widget.resources) {
      final prev = lastBought[r.resourceType];
      if (prev == null || r.purchasedAt.isAfter(prev)) lastBought[r.resourceType] = r.purchasedAt;
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1320),
        child: LayoutBuilder(
          builder: (ctx, constraints) {
            final isWide = constraints.maxWidth >= 900;
            final leftDeck = _buildLeftRestockDeck(context, lastBought);
            final rightLedger = _buildRightLedger(context, totalSupplies, totalWithdrawn);

            if (isWide) {
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 36),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 460, child: leftDeck),
                    const SizedBox(width: 18),
                    Expanded(child: rightLedger),
                  ],
                ),
              );
            }

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
              child: Column(
                children: [
                  leftDeck,
                  const SizedBox(height: 16),
                  rightLedger,
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildLeftRestockDeck(BuildContext context, Map<PrintResourceType, DateTime> lastBought) {
    final supplyItems = [
      (type: PrintResourceType.paper, label: 'Paper Ream', sub: '500 sheets', dot: const Color(0xFF94A3B8)),
      (type: PrintResourceType.blackCartridge, label: 'Black Ink', sub: '500ml bottle', dot: const Color(0xFF1E293B)),
      (type: PrintResourceType.redInk, label: 'Red Ink', sub: '500ml bottle', dot: const Color(0xFFEF4444)),
      (type: PrintResourceType.blueInk, label: 'Blue Ink', sub: '500ml bottle', dot: const Color(0xFF0EA5E9)),
      (type: PrintResourceType.yellowInk, label: 'Yellow Ink', sub: '500ml bottle', dot: const Color(0xFFEAB308)),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Shop Availability Board
        Container(
          padding: const EdgeInsets.all(16),
          decoration: QprintStyle.studioCard(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.sensors_rounded, size: 17, color: AppColors.emerald),
                  const SizedBox(width: 8),
                  Text(
                    'Shop Live Readiness',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Flip off whenever ink or paper runs out — Counter warns you immediately.',
                style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _readinessTile('B&W', widget.bwReady, () => widget.onToggleAvailability('bw', !widget.bwReady))),
                  const SizedBox(width: 8),
                  Expanded(child: _readinessTile('Colour', widget.colourReady, () => widget.onToggleAvailability('colour', !widget.colourReady))),
                  const SizedBox(width: 8),
                  Expanded(child: _readinessTile('Paper', widget.paperReady, () => widget.onToggleAvailability('paper', !widget.paperReady))),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 1-Tap $5 Restock Deck
        Container(
          padding: const EdgeInsets.all(16),
          decoration: QprintStyle.studioCard(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.water_drop_rounded, size: 17, color: AppColors.amber),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '1-Tap \$5 Restock Deck',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                        ),
                        Text(
                          'Each bottle (500ml) or ream (500s) = \$5 (R${_unitZar.toStringAsFixed(0)})',
                          style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _showCustomSupplyModal,
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Custom', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ...supplyItems.map((item) {
                final last = lastBought[item.type];
                final daysAgo = last != null ? DateTime.now().difference(last).inDays : null;
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.border.withValues(alpha: 0.65)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: item.dot,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white.withValues(alpha: 0.5), width: 1.5),
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.label,
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                            ),
                            Text(
                              '${item.sub} · ${daysAgo == null ? "Not logged yet" : (daysAgo == 0 ? "Bought today" : "Last bought ${daysAgo}d ago")}',
                              style: TextStyle(fontSize: 10.5, color: AppColors.textMuted),
                            ),
                          ],
                        ),
                      ),
                      ElevatedButton(
                        onPressed: () => _quickRestockOne(item.type),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.amber.withValues(alpha: 0.16),
                          foregroundColor: AppColors.amber,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text(
                          '+ \$5 (R${_unitZar.toStringAsFixed(0)})',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                        ),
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

  Widget _readinessTile(String label, bool online, VoidCallback onTap) {
    final c = online ? AppColors.emerald : AppColors.rose;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(13),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
        decoration: BoxDecoration(
          color: c.withValues(alpha: 0.11),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: c.withValues(alpha: 0.4)),
        ),
        child: Column(
          children: [
            Icon(online ? Icons.check_circle_rounded : Icons.error_outline_rounded, size: 18, color: c),
            const SizedBox(height: 4),
            Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
            Text(online ? 'Ready' : 'Out', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: c)),
          ],
        ),
      ),
    );
  }

  Widget _buildRightLedger(BuildContext context, double totalSupplies, double totalWithdrawn) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: QprintStyle.studioCard(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _ledgerPill(0, 'Supplies (${widget.resources.length})', AppColors.amber),
                    _ledgerPill(1, 'Withdrawals (${widget.withdrawals.length})', AppColors.okumPurpleLight),
                  ],
                ),
                ElevatedButton.icon(
                  onPressed: _ledgerTab == 0 ? _showCustomSupplyModal : _showAddWithdrawalModal,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _ledgerTab == 0 ? AppColors.amber : AppColors.okumPurple,
                    foregroundColor: _ledgerTab == 0 ? Colors.black : Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: Text(
                    _ledgerTab == 0 ? 'Add Supply' : 'Log Withdrawal',
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _ledgerTab == 0 ? 'Total Ink & Paper Spend' : 'Total Owner Cash Withdrawn',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  QprintStyle.formatDual(
                    _ledgerTab == 0 ? totalSupplies : totalWithdrawn,
                    widget.exchangeRate,
                  ),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: _ledgerTab == 0 ? AppColors.amber : AppColors.okumPurpleLight,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (_ledgerTab == 0) ...[
            if (widget.resources.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 34),
                child: Center(
                  child: Text(
                    'No supplies logged yet — tap any + \$5 tile on the left to record a purchase in 1 tap.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                  ),
                ),
              )
            else
              ...widget.resources.map((r) => Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: AppColors.border.withValues(alpha: 0.6)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.inventory_2_outlined, size: 18, color: AppColors.amber),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(r.resourceType.label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                              Text(
                                '${r.quantity} × R${r.unitCost.toStringAsFixed(0)} · ${DateFormat('d MMM yyyy').format(r.purchasedAt)}',
                                style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          'R ${r.totalCost.toStringAsFixed(0)}',
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.amber),
                        ),
                        IconButton(
                          icon: Icon(Icons.delete_outline_rounded, size: 17, color: AppColors.textMuted),
                          onPressed: () async {
                            await DatabaseHelper.instance.softDeletePrintResource(
                              r.id,
                              DeviceIdentity.instance.deviceId,
                            );
                            SyncEngine.instance.triggerQuickSync();
                            widget.onDataChanged();
                          },
                        ),
                      ],
                    ),
                  )),
          ] else ...[
            if (widget.withdrawals.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 34),
                child: Center(
                  child: Text(
                    'No owner withdrawals recorded yet.',
                    style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                  ),
                ),
              )
            else
              ...widget.withdrawals.map((w) => Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: AppColors.border.withValues(alpha: 0.6)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.outbox_rounded, size: 18, color: AppColors.okumPurpleLight),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(w.reason, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                              Text(DateFormat('d MMM yyyy').format(w.withdrawnAt),
                                  style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                            ],
                          ),
                        ),
                        Text(
                          'R ${w.amount.toStringAsFixed(0)}',
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.okumPurpleLight),
                        ),
                        IconButton(
                          icon: Icon(Icons.delete_outline_rounded, size: 17, color: AppColors.textMuted),
                          onPressed: () async {
                            await DatabaseHelper.instance.softDeletePrintWithdrawal(
                              w.id,
                              DeviceIdentity.instance.deviceId,
                            );
                            SyncEngine.instance.triggerQuickSync();
                            widget.onDataChanged();
                          },
                        ),
                      ],
                    ),
                  )),
          ],
        ],
      ),
    );
  }

  Widget _ledgerPill(int idx, String label, Color color) {
    final active = _ledgerTab == idx;
    return InkWell(
      onTap: () => setState(() => _ledgerTab = idx),
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: active ? color.withValues(alpha: 0.16) : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: active ? color : AppColors.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: active ? FontWeight.w800 : FontWeight.w600,
            color: active ? color : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
