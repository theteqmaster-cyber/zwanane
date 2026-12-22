import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/models/print_client_model.dart';
import '../../../core/models/print_job_model.dart';
import '../../../core/p2p/background_service.dart';
import '../../../core/p2p/device_identity.dart';
import '../../../core/p2p/sync_engine.dart';
import '../../../core/theme/theme.dart';

/// Shared visual style helpers for Qprint Studio (refined in both Light & Dark themes).
class QprintStyle {
  QprintStyle._();

  static BoxDecoration studioCard(
    BuildContext context, {
    Color? accentBorder,
    Color? background,
    double radius = 20,
    bool elevated = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return BoxDecoration(
      color: background ?? AppColors.surface,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: accentBorder ??
            (isDark
                ? AppColors.border.withValues(alpha: 0.75)
                : AppColors.border.withValues(alpha: 0.55)),
        width: accentBorder != null ? 1.2 : 1.0,
      ),
      boxShadow: isDark
          ? [
              if (elevated)
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
            ]
          : [
              BoxShadow(
                color: const Color(0xFF0F172A).withValues(alpha: elevated ? 0.08 : 0.04),
                blurRadius: elevated ? 22 : 12,
                offset: Offset(0, elevated ? 8 : 3),
              ),
            ],
    );
  }

  static Color serviceColor(PrintServiceType type) {
    switch (type) {
      case PrintServiceType.blackPrint:
        return const Color(0xFF475569);
      case PrintServiceType.colourPrint:
        return const Color(0xFF0EA5E9);
      case PrintServiceType.typing:
        return const Color(0xFF10B981);
      case PrintServiceType.cvWriting:
        return const Color(0xFF8B5CF6);
      case PrintServiceType.picture:
        return const Color(0xFFF59E0B);
      case PrintServiceType.custom:
        return const Color(0xFFEC4899);
    }
  }

  static IconData serviceIcon(PrintServiceType type) {
    switch (type) {
      case PrintServiceType.blackPrint:
        return Icons.description_outlined;
      case PrintServiceType.colourPrint:
        return Icons.palette_outlined;
      case PrintServiceType.typing:
        return Icons.keyboard_alt_outlined;
      case PrintServiceType.cvWriting:
        return Icons.badge_outlined;
      case PrintServiceType.picture:
        return Icons.photo_outlined;
      case PrintServiceType.custom:
        return Icons.auto_awesome_outlined;
    }
  }

  static Color statusColor(PrintJobStatus status) {
    switch (status) {
      case PrintJobStatus.inquiry:
        return AppColors.cyan;
      case PrintJobStatus.printing:
        return AppColors.okumPurpleLight;
      case PrintJobStatus.collection:
        return AppColors.amber;
      case PrintJobStatus.completed:
        return AppColors.emerald;
      case PrintJobStatus.cancelled:
        return AppColors.rose;
    }
  }

  static String formatDual(double zar, double exchangeRate) {
    final safe = exchangeRate > 0 ? exchangeRate : PrintJob.defaultExchangeRateZarPerUsd;
    final usd = zar / safe;
    return 'R ${zar.toStringAsFixed(2)} · \$${usd.toStringAsFixed(2)}';
  }
}

/// Presents a responsive modern studio modal:
/// - Desktop (`>= 680px`): smooth scale+fade centered craft dialog (`maxWidth: 520px`)
/// - Mobile (`< 680px`): smooth rounded modal bottom sheet.
Future<T?> showQprintStudioModal<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  double maxWidth = 520,
}) {
  final isWide = MediaQuery.of(context).size.width >= 680;
  if (isWide) {
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.black.withValues(alpha: 0.45),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, _, _) => Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: maxWidth,
            maxHeight: MediaQuery.of(ctx).size.height * 0.88,
          ),
          child: Material(
            color: Colors.transparent,
            child: Container(
              margin: const EdgeInsets.all(20),
              decoration: QprintStyle.studioCard(ctx, radius: 24, elevated: true),
              clipBehavior: Clip.antiAlias,
              child: builder(ctx),
            ),
          ),
        ),
      ),
      transitionBuilder: (ctx, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.95, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * 0.9,
        ),
        child: builder(ctx),
      ),
    ),
  );
}

// ═══════════════════════════════════════════════════════════════════════════════
//  1. NEW / EDIT PRINT JOB STUDIO MODAL
// ═══════════════════════════════════════════════════════════════════════════════
Future<bool?> showQprintJobModal(
  BuildContext context, {
  required List<PrintClient> clients,
  required List<PrintJob> allJobs,
  required double exchangeRate,
  PrintJob? existingJob,
  String? initialClientName,
  String? initialClientPhone,
  PrintServiceType? initialService,
  int? initialQuantity,
  double? initialUnitPrice,
}) async {
  final isEdit = existingJob != null;
  final nameCtrl =
      TextEditingController(text: existingJob?.clientName ?? initialClientName ?? '');
  final phoneCtrl =
      TextEditingController(text: existingJob?.clientPhone ?? initialClientPhone ?? '');
  PrintServiceType selectedService =
      existingJob?.serviceType ?? initialService ?? PrintServiceType.blackPrint;
  final qtyCtrl =
      TextEditingController(text: '${existingJob?.quantity ?? initialQuantity ?? 1}');
  final unitCtrl = TextEditingController(
    text: (existingJob?.pricePerUnit ??
            initialUnitPrice ??
            selectedService.defaultPriceZar)
        .toStringAsFixed(2),
  );
  bool paidInFull = isEdit ? existingJob.isFullyPaid : true;
  final paidCtrl = TextEditingController(
    text: isEdit ? existingJob.amountPaid.toStringAsFixed(2) : '',
  );
  final descCtrl = TextEditingController(text: existingJob?.notes ?? '');
  String docSource = existingJob?.docSource ?? 'phone';
  bool originalReturned = existingJob?.originalReturned ?? (docSource != 'physical');
  PrintJobStatus status = existingJob?.status ?? PrintJobStatus.printing;

  final knownClients = <String, PrintClient>{};
  for (final c in clients) {
    knownClients[c.normalizedKey] = c;
  }
  for (final j in allJobs) {
    final k = PrintClient.normalizeKey(j.clientName);
    knownClients.putIfAbsent(
      k,
      () => PrintClient(
        id: k,
        name: j.clientName,
        phone: j.clientPhone,
        createdAt: j.createdAt,
        updatedAt: j.updatedAt,
      ),
    );
  }

  final res = await showQprintStudioModal<bool>(
    context,
    maxWidth: 540,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        final qty = (int.tryParse(qtyCtrl.text.trim()) ?? 1).clamp(1, 99999);
        final unit = double.tryParse(unitCtrl.text.trim()) ?? 0.0;
        final total = qty * unit;
        final safeRate = exchangeRate > 0 ? exchangeRate : 15.0;
        final usd = total / safeRate;

        final typed = nameCtrl.text.trim().toLowerCase();
        final suggestions = typed.isEmpty
            ? const <PrintClient>[]
            : knownClients.values
                .where((c) =>
                    c.name.toLowerCase().contains(typed) &&
                    c.name.toLowerCase() != typed)
                .take(4)
                .toList();

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: AppColors.emerald.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      isEdit ? Icons.edit_rounded : Icons.print_rounded,
                      size: 18,
                      color: AppColors.emerald,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isEdit ? 'Edit Print Job' : 'New Qprint Job',
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Text(
                          '${selectedService.label} · Rate \$1 = R${safeRate.toStringAsFixed(0)}',
                          style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: AppColors.textMuted),
                    onPressed: () => Navigator.pop(ctx, false),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Live Price Hero Well
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      AppColors.emerald.withValues(alpha: 0.12),
                      AppColors.cyan.withValues(alpha: 0.08),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.emerald.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'TOTAL RECEIPT AMOUNT',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                              color: AppColors.textMuted,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$qty × R${unit.toStringAsFixed(2)} (${selectedService.label})',
                            style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 160),
                          child: Text(
                            'R ${total.toStringAsFixed(2)}',
                            key: ValueKey(total.toStringAsFixed(2)),
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: AppColors.emerald,
                            ),
                          ),
                        ),
                        Text(
                          '\$${usd.toStringAsFixed(2)} USD',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Client Inputs
              Row(
                children: [
                  Expanded(
                    flex: 6,
                    child: TextField(
                      controller: nameCtrl,
                      onChanged: (_) => setS(() {}),
                      decoration: InputDecoration(
                        labelText: 'Client Name *',
                        hintText: 'Returning or walk-in name',
                        prefixIcon: const Icon(Icons.person_outline_rounded, size: 18),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 5,
                    child: TextField(
                      controller: phoneCtrl,
                      decoration: InputDecoration(
                        labelText: 'Phone / WhatsApp',
                        hintText: 'Optional',
                        prefixIcon: const Icon(Icons.phone_outlined, size: 17),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
                      ),
                    ),
                  ),
                ],
              ),
              if (suggestions.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: suggestions.map((c) {
                    return ActionChip(
                      avatar: const Icon(Icons.history_rounded, size: 14, color: AppColors.cyan),
                      label: Text(
                        c.phone != null && c.phone!.isNotEmpty
                            ? '${c.name} · ${c.phone}'
                            : c.name,
                        style: const TextStyle(fontSize: 11),
                      ),
                      onPressed: () => setS(() {
                        nameCtrl.text = c.name;
                        if (c.phone != null && c.phone!.isNotEmpty) {
                          phoneCtrl.text = c.phone!;
                        }
                      }),
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 14),

              // Tactile Service Grid
              Text(
                'SERVICE TYPE',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: PrintServiceType.values.map((s) {
                  final sel = selectedService == s;
                  final col = QprintStyle.serviceColor(s);
                  return InkWell(
                    onTap: () => setS(() {
                      selectedService = s;
                      if (s != PrintServiceType.custom) {
                        unitCtrl.text = s.defaultPriceZar.toStringAsFixed(2);
                      }
                    }),
                    borderRadius: BorderRadius.circular(12),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                      decoration: BoxDecoration(
                        color: sel ? col.withValues(alpha: 0.16) : AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: sel ? col : AppColors.border,
                          width: sel ? 1.4 : 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(QprintStyle.serviceIcon(s), size: 14, color: sel ? col : AppColors.textMuted),
                          const SizedBox(width: 6),
                          Text(
                            s.shortLabel,
                            style: TextStyle(
                              fontSize: 11.5,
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
              const SizedBox(height: 12),

              // Quantity + Unit Price
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: qtyCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setS(() {}),
                      decoration: InputDecoration(
                        labelText: 'Copies / Qty',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: unitCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setS(() {}),
                      decoration: InputDecoration(
                        labelText: 'Price Each (ZAR)',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Document Source Segmented Control
              Text(
                'DOCUMENT INTAKE',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: 7),
              Row(
                children: [
                  Expanded(
                    child: _segmentBtn(
                      selected: docSource == 'phone',
                      icon: Icons.smartphone_rounded,
                      label: 'Phone / WhatsApp',
                      color: AppColors.cyan,
                      onTap: () => setS(() {
                        docSource = 'phone';
                        originalReturned = true;
                      }),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _segmentBtn(
                      selected: docSource == 'physical',
                      icon: Icons.description_rounded,
                      label: 'Physical Original',
                      color: AppColors.amber,
                      onTap: () => setS(() {
                        docSource = 'physical';
                        originalReturned = false;
                      }),
                    ),
                  ),
                ],
              ),
              if (docSource == 'physical') ...[
                const SizedBox(height: 6),
                Text(
                  'Qprint will flag this job with a Return Original reminder until released.',
                  style: TextStyle(fontSize: 11, color: AppColors.amber, fontWeight: FontWeight.w600),
                ),
              ],
              const SizedBox(height: 12),

              // Payment Segmented Control
              Row(
                children: [
                  Expanded(
                    child: _segmentBtn(
                      selected: paidInFull,
                      icon: Icons.check_circle_outline_rounded,
                      label: 'Paid in Full',
                      color: AppColors.emerald,
                      onTap: () => setS(() => paidInFull = true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _segmentBtn(
                      selected: !paidInFull,
                      icon: Icons.schedule_rounded,
                      label: 'Pay Later / Deposit',
                      color: AppColors.rose,
                      onTap: () => setS(() => paidInFull = false),
                    ),
                  ),
                ],
              ),
              if (!paidInFull) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: paidCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Deposit Paid Now (ZAR, leave 0 if unpaid)',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
                  ),
                ),
              ],
              const SizedBox(height: 12),

              // Work Description
              TextField(
                controller: descCtrl,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: 'Work Description (Digital Receipt)',
                  hintText: 'e.g. 3 copies birth certificate, CV typing & print',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
                ),
              ),
              if (isEdit) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<PrintJobStatus>(
                  initialValue: status,
                  decoration: InputDecoration(
                    labelText: 'Workflow Stage',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
                  ),
                  items: PrintJobStatus.values
                      .map((st) => DropdownMenuItem(value: st, child: Text(st.label)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setS(() => status = v);
                  },
                ),
              ],
              const SizedBox(height: 18),

              // Primary Save CTA
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.emerald,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () async {
                    final name = nameCtrl.text.trim();
                    if (name.isEmpty) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(content: Text('Please enter a client name.')),
                      );
                      return;
                    }
                    final paid = paidInFull
                        ? total
                        : (double.tryParse(paidCtrl.text.trim()) ?? 0.0);
                    final payStatus = paid >= total - 0.001
                        ? PrintPaymentStatus.paid
                        : (paid > 0
                            ? PrintPaymentStatus.partiallyPaid
                            : PrintPaymentStatus.unpaid);
                    final now = DateTime.now();

                    final job = isEdit
                        ? existingJob.copyWith(
                            clientName: name,
                            clientPhone: phoneCtrl.text.trim().isNotEmpty
                                ? phoneCtrl.text.trim()
                                : null,
                            serviceType: selectedService,
                            quantity: qty,
                            pricePerUnit: unit,
                            totalPrice: total,
                            status: status,
                            paymentStatus: payStatus,
                            amountPaid: paid,
                            notes: descCtrl.text.trim().isNotEmpty
                                ? descCtrl.text.trim()
                                : null,
                            docSource: docSource,
                            originalReturned: originalReturned,
                            updatedAt: now,
                          )
                        : PrintJob(
                            id: const Uuid().v4(),
                            clientName: name,
                            clientPhone: phoneCtrl.text.trim().isNotEmpty
                                ? phoneCtrl.text.trim()
                                : null,
                            serviceType: selectedService,
                            quantity: qty,
                            pricePerUnit: unit,
                            totalPrice: total,
                            status: (paidInFull && docSource == 'phone')
                                ? PrintJobStatus.completed
                                : PrintJobStatus.printing,
                            paymentStatus: payStatus,
                            amountPaid: paid,
                            notes: descCtrl.text.trim().isNotEmpty
                                ? descCtrl.text.trim()
                                : null,
                            docSource: docSource,
                            originalReturned: originalReturned,
                            createdAt: now,
                            updatedAt: now,
                          );

                    await DatabaseHelper.instance.upsertPrintJob(
                      job,
                      DeviceIdentity.instance.deviceId,
                    );
                    SyncEngine.instance.triggerQuickSync();
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  },
                  icon: Icon(isEdit ? Icons.check_rounded : Icons.print_rounded, size: 18),
                  label: Text(
                    isEdit ? 'Save Job Updates' : 'Create Job · R ${total.toStringAsFixed(0)}',
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );

  nameCtrl.dispose();
  phoneCtrl.dispose();
  qtyCtrl.dispose();
  unitCtrl.dispose();
  paidCtrl.dispose();
  descCtrl.dispose();
  return res;
}

Widget _segmentBtn({
  required bool selected,
  required IconData icon,
  required String label,
  required Color color,
  required VoidCallback onTap,
}) {
  return InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: selected ? color.withValues(alpha: 0.14) : AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: selected ? color : AppColors.border,
          width: selected ? 1.4 : 1,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 15, color: selected ? color : AppColors.textMuted),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: selected ? color : AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

// ═══════════════════════════════════════════════════════════════════════════════
//  2. JOB LIFECYCLE INSPECTOR MODAL (Tap any job card!)
// ═══════════════════════════════════════════════════════════════════════════════
Future<void> showQprintJobInspectorModal(
  BuildContext context, {
  required PrintJob job,
  required double exchangeRate,
  required Future<void> Function(PrintJob updated) onSaveJob,
  required Future<void> Function() onDeleteJob,
  required VoidCallback onEditJob,
  required VoidCallback onShowReceipt,
}) async {
  PrintJob live = job;
  const stages = [
    PrintJobStatus.inquiry,
    PrintJobStatus.printing,
    PrintJobStatus.collection,
    PrintJobStatus.completed,
  ];

  await showQprintStudioModal<void>(
    context,
    maxWidth: 500,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        final sCol = QprintStyle.serviceColor(live.serviceType);
        final stCol = QprintStyle.statusColor(live.status);
        final isDebt = !live.isFullyPaid &&
            live.status != PrintJobStatus.cancelled &&
            live.status != PrintJobStatus.inquiry;

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: sCol.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(QprintStyle.serviceIcon(live.serviceType), color: sCol, size: 21),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          live.clientName,
                          style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                        ),
                        Text(
                          '${live.serviceType.label} × ${live.quantity} · ${DateFormat('EEE, d MMM · HH:mm').format(live.createdAt)}',
                          style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: AppColors.textMuted),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // 4-Step Interactive Lifecycle Stepper (for non-cancelled jobs)
              if (live.status != PrintJobStatus.cancelled) ...[
                Text(
                  'WORKFLOW STAGE (TAP TO UPDATE)',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: stages.map((st) {
                    final idx = stages.indexOf(st);
                    final curIdx = stages.indexOf(live.status);
                    final reached = curIdx >= idx;
                    final isCurrent = live.status == st;
                    final col = QprintStyle.statusColor(st);
                    return Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(right: idx < stages.length - 1 ? 6 : 0),
                        child: InkWell(
                          onTap: () async {
                            final next = live.copyWith(
                              status: st,
                              originalReturned: st == PrintJobStatus.completed
                                  ? true
                                  : live.originalReturned,
                              updatedAt: DateTime.now(),
                            );
                            setS(() => live = next);
                            await onSaveJob(next);
                          },
                          borderRadius: BorderRadius.circular(11),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
                            decoration: BoxDecoration(
                              color: isCurrent
                                  ? col.withValues(alpha: 0.18)
                                  : (reached ? col.withValues(alpha: 0.08) : AppColors.surfaceElevated),
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: isCurrent ? col : (reached ? col.withValues(alpha: 0.35) : AppColors.border),
                                width: isCurrent ? 1.4 : 1,
                              ),
                            ),
                            child: Column(
                              children: [
                                Icon(
                                  reached ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
                                  size: 15,
                                  color: reached ? col : AppColors.textMuted,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  st == PrintJobStatus.inquiry
                                      ? 'Quote'
                                      : (st == PrintJobStatus.collection ? 'Ready' : st.label.split(' ').first),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w600,
                                    color: reached ? AppColors.textPrimary : AppColors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
              ] else ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: stCol.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: stCol.withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    'Unavailable / Missed Demand · Reason: ${live.lostReason ?? "Service unavailable"}',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: stCol),
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // Work Description & Payment Summary Card
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('Total Cost', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            QprintStyle.formatDual(live.totalPrice, exchangeRate),
                            textAlign: TextAlign.right,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900, color: AppColors.textPrimary),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text('Payment Status', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            isDebt
                                ? 'Balance Due: R ${live.balance.toStringAsFixed(2)}'
                                : (live.status == PrintJobStatus.cancelled ? 'Not Billed' : 'Paid in Full ✓'),
                            textAlign: TextAlign.right,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: isDebt ? AppColors.rose : AppColors.emerald,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (live.isPhysicalOriginal) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Text('Physical Original', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              live.originalReturned ? 'Returned ✓' : 'Held — Return to Client',
                              textAlign: TextAlign.right,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: live.originalReturned ? AppColors.emerald : AppColors.amber,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (live.notes != null && live.notes!.trim().isNotEmpty) ...[
                      Divider(height: 18, color: AppColors.border),
                      Text(
                        live.notes!.trim(),
                        style: TextStyle(fontSize: 12.5, color: AppColors.textPrimary, height: 1.4),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Primary 1-Tap Action Buttons
              if (live.status != PrintJobStatus.cancelled &&
                  (!live.isFullyPaid ||
                      live.status != PrintJobStatus.completed ||
                      live.needsOriginalReturn)) ...[
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.emerald,
                      foregroundColor: Colors.black,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                    ),
                    onPressed: () async {
                      final done = live.copyWith(
                        status: PrintJobStatus.completed,
                        amountPaid: live.totalPrice,
                        paymentStatus: PrintPaymentStatus.paid,
                        originalReturned: true,
                        updatedAt: DateTime.now(),
                      );
                      setS(() => live = done);
                      await onSaveJob(done);
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    icon: const Icon(Icons.task_alt_rounded, size: 18),
                    label: Text(
                      live.needsOriginalReturn
                          ? 'Complete & Return Original ✓'
                          : (isDebt
                              ? 'Settle R${live.balance.toStringAsFixed(0)} & Complete ✓'
                              : 'Mark Completed & Released ✓'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],

              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      onShowReceipt();
                    },
                    icon: const Icon(Icons.receipt_long_rounded, size: 16, color: AppColors.amber),
                    label: const Text('Studio Receipt'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      onEditJob();
                    },
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('Edit'),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await onDeleteJob();
                    },
                    icon: const Icon(Icons.delete_outline_rounded, size: 16, color: AppColors.rose),
                    label: const Text('Delete', style: TextStyle(color: AppColors.rose)),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    ),
  );
}

// ═══════════════════════════════════════════════════════════════════════════════
//  3. STUDIO DIGITAL RECEIPT MODAL (Crisp Thermal/Editorial Card)
// ═══════════════════════════════════════════════════════════════════════════════
Future<void> showQprintDigitalReceiptModal(
  BuildContext context, {
  required PrintJob job,
  required double exchangeRate,
}) async {
  final safeRate = exchangeRate > 0 ? exchangeRate : 15.0;
  final usd = job.totalPrice / safeRate;
  final rawText = job.buildDigitalReceipt(exchangeRate: safeRate);
  final workDesc = (job.notes != null && job.notes!.trim().isNotEmpty)
      ? job.notes!.trim()
      : job.serviceType.label;

  await showQprintStudioModal<void>(
    context,
    maxWidth: 440,
    builder: (ctx) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Emblem Header
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.amber.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(Icons.print_rounded, size: 18, color: AppColors.amber),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'QPRINT DIGITAL RECEIPT',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.0,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Text(
                      DateFormat('EEE, d MMM yyyy · HH:mm').format(job.createdAt),
                      style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: (job.isFullyPaid ? AppColors.emerald : AppColors.rose)
                      .withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  job.isFullyPaid ? 'PAID' : 'DUE',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                    color: job.isFullyPaid ? AppColors.emerald : AppColors.rose,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Crisp Ticket Body
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _receiptLine('Client', job.clientName, bold: true),
                if (job.clientPhone != null && job.clientPhone!.isNotEmpty)
                  _receiptLine('Phone', job.clientPhone!),
                _receiptLine('Service', '${job.serviceType.label} × ${job.quantity}'),
                _receiptLine('Unit Rate', 'R ${job.pricePerUnit.toStringAsFixed(2)}'),
                _receiptLine('Work Done', workDesc),
                if (job.isPhysicalOriginal)
                  _receiptLine(
                    'Original Doc',
                    job.originalReturned ? 'Returned ✓' : 'Held for Return',
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Divider(height: 1, color: AppColors.border),
                ),
                Row(
                  children: [
                    Text('TOTAL COST', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.textMuted)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            'R ${job.totalPrice.toStringAsFixed(2)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.amber),
                          ),
                          Text(
                            '\$${usd.toStringAsFixed(2)} USD (@ R${safeRate.toStringAsFixed(0)}/\$1)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10.5, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (!job.isFullyPaid) ...[
                  const SizedBox(height: 8),
                  _receiptLine('Paid Now', 'R ${job.amountPaid.toStringAsFixed(2)}'),
                  _receiptLine(
                    'Balance Due',
                    'R ${job.balance.toStringAsFixed(2)}',
                    valueColor: AppColors.rose,
                    bold: true,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),

          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: rawText));
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('✓ Receipt copied — paste straight to WhatsApp!')),
                      );
                    }
                  },
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Copy WhatsApp'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.amber,
                    foregroundColor: Colors.black,
                  ),
                  onPressed: () async {
                    final tmp = await getTemporaryDirectory();
                    final f = File(p.join(tmp.path, 'qprint_receipt_${job.id.substring(0, 6)}.txt'));
                    await f.writeAsString(rawText);
                    await BackgroundService.instance.shareFile(
                      sourcePath: f.path,
                      mimeType: 'text/plain',
                      subject: 'Qprint Receipt — ${job.clientName}',
                    );
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  icon: const Icon(Icons.share_rounded, size: 16),
                  label: const Text('Share', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

Widget _receiptLine(String label, String value, {bool bold = false, Color? valueColor}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 96,
          child: Text(label, style: TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
        ),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: valueColor ?? AppColors.textPrimary,
            ),
          ),
        ),
      ],
    ),
  );
}

// ═══════════════════════════════════════════════════════════════════════════════
//  4. 2-SECOND INQUIRY / UNAVAILABLE OUTAGE MODAL
// ═══════════════════════════════════════════════════════════════════════════════
Future<bool?> showQprintQuickOutcomeModal(
  BuildContext context, {
  required bool isUnavailable,
  required PrintServiceType service,
  required int quantity,
  required double unitPrice,
  required double exchangeRate,
  required bool colourReady,
  required bool paperReady,
}) async {
  final total = quantity * unitPrice;
  final nameCtrl = TextEditingController(
    text: isUnavailable ? 'Walk-in Client' : 'Curious Client',
  );
  final descCtrl = TextEditingController();
  String reason = (!colourReady && service == PrintServiceType.colourPrint)
      ? 'No Colour Ink'
      : (!paperReady ? 'Out of Paper' : 'No Colour Ink');
  const reasons = [
    'No Colour Ink',
    'No Black Ink',
    'Out of Paper',
    'Power / Printer Down',
    'Other',
  ];

  final res = await showQprintStudioModal<bool>(
    context,
    maxWidth: 460,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        final accent = isUnavailable ? AppColors.rose : AppColors.cyan;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      isUnavailable ? Icons.block_rounded : Icons.help_outline_rounded,
                      size: 18,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isUnavailable ? 'Log Service Unavailable' : 'Log Curious Inquiry',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                        ),
                        Text(
                          '${service.label} × $quantity = ${QprintStyle.formatDual(total, exchangeRate)}',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: accent),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: AppColors.textMuted),
                    onPressed: () => Navigator.pop(ctx, false),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (isUnavailable) ...[
                Text(
                  'SELECT OUTAGE REASON (1 TAP)',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: AppColors.textMuted),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: reasons.map((r) {
                    final sel = reason == r;
                    return InkWell(
                      onTap: () => setS(() => reason = r),
                      borderRadius: BorderRadius.circular(11),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                        decoration: BoxDecoration(
                          color: sel ? AppColors.rose.withValues(alpha: 0.16) : AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: sel ? AppColors.rose : AppColors.border, width: sel ? 1.4 : 1),
                        ),
                        child: Text(
                          r,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
                            color: sel ? AppColors.rose : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                  labelText: 'Client Label (Optional)',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: descCtrl,
                decoration: InputDecoration(
                  labelText: 'What did they ask for?',
                  hintText: 'e.g. 10 copies birth certificate',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: isUnavailable ? Colors.white : Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                  ),
                  onPressed: () async {
                    final now = DateTime.now();
                    final job = PrintJob(
                      id: const Uuid().v4(),
                      clientName: nameCtrl.text.trim().isEmpty
                          ? (isUnavailable ? 'Walk-in Client' : 'Curious Client')
                          : nameCtrl.text.trim(),
                      serviceType: service,
                      quantity: quantity,
                      pricePerUnit: unitPrice,
                      totalPrice: total,
                      status: isUnavailable ? PrintJobStatus.cancelled : PrintJobStatus.inquiry,
                      paymentStatus: PrintPaymentStatus.unpaid,
                      amountPaid: 0.0,
                      notes: descCtrl.text.trim().isEmpty ? null : descCtrl.text.trim(),
                      lostReason: isUnavailable ? reason : null,
                      createdAt: now,
                      updatedAt: now,
                    );
                    await DatabaseHelper.instance.upsertPrintJob(
                      job,
                      DeviceIdentity.instance.deviceId,
                    );
                    SyncEngine.instance.triggerQuickSync();
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  },
                  child: Text(
                    isUnavailable ? 'Log Missed Demand' : 'Save Price Inquiry',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
  nameCtrl.dispose();
  descCtrl.dispose();
  return res;
}
