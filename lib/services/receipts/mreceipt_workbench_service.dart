import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../../core/database/database_helper.dart';
import '../../core/models/receipt_model.dart';
import '../../core/p2p/sync_engine.dart';
import '../../core/storage/app_storage.dart';
import '../../core/storage/blob_storage.dart';

class MReceiptRefreshResult {
  final int updatedCount;
  final int deletedDuplicatesCount;
  final int totalReceipts;
  final MReceiptSpendingBlueprint? blueprint;
  final String workbenchPath;

  const MReceiptRefreshResult({
    required this.updatedCount,
    required this.deletedDuplicatesCount,
    required this.totalReceipts,
    this.blueprint,
    required this.workbenchPath,
  });
}

class MReceiptSpendingBlueprint {
  final String editionTitle;
  final String updatedAt;
  final double zarPerUsd;
  final double zwgPerUsd;
  final String headline;
  final List<String> insights;
  final List<String> alerts;

  const MReceiptSpendingBlueprint({
    required this.editionTitle,
    required this.updatedAt,
    this.zarPerUsd = 15.0,
    this.zwgPerUsd = 30.0,
    this.headline = '',
    this.insights = const [],
    this.alerts = const [],
  });

  factory MReceiptSpendingBlueprint.fromJson(Map<String, dynamic> j) {
    return MReceiptSpendingBlueprint(
      editionTitle: (j['edition_title'] as String?) ?? 'Curated Spending Edition',
      updatedAt: (j['updated_at'] as String?) ?? '',
      zarPerUsd: ((j['zar_per_usd'] as num?)?.toDouble() ?? 15.0).clamp(1.0, 500.0),
      zwgPerUsd: ((j['zwg_per_usd'] as num?)?.toDouble() ?? 30.0).clamp(1.0, 10000.0),
      headline: (j['headline'] as String?) ?? '',
      insights: (j['insights'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .where((e) => e.trim().isNotEmpty)
          .toList(),
      alerts: (j['alerts'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .where((e) => e.trim().isNotEmpty)
          .toList(),
    );
  }
}

/// Option 4 Fast Local Sanitization Workbench for mReceipt:
/// - Exports `raw_export.json` + editable `sanitized_receipts.csv` + `MRECEIPT_PLAYBOOK.md`
///   into `~/Zwanane/mreceipt_analytics/`
/// - Supports zero-rebuild 1-tap Refresh reading `sanitized_receipts.csv`,
///   `sanitized_overrides.json`, and `spending_blueprint.json` directly from disk
/// - Reconciles clean values back into SQLite & P2P-syncs them to Android.
class MReceiptWorkbenchService {
  static final MReceiptWorkbenchService instance = MReceiptWorkbenchService._();
  MReceiptWorkbenchService._();

  static const double defaultZarPerUsd = 15.0;
  static const double defaultZwgPerUsd = 30.0;

  /// Converts a receipt amount from its stored currency (`$`, `R`, `ZWG`) into [targetCurrency].
  static double convertAmount({
    required double amount,
    required String fromCurrency,
    required String targetCurrency,
    double zarPerUsd = defaultZarPerUsd,
    double zwgPerUsd = defaultZwgPerUsd,
  }) {
    if (amount == 0) return 0;
    final from = normalizeCurrency(fromCurrency);
    final to = normalizeCurrency(targetCurrency);
    if (from == to) return amount;

    // Step 1: convert source -> USD
    double usd;
    if (from == '\$') {
      usd = amount;
    } else if (from == 'ZWG') {
      usd = amount / (zwgPerUsd > 0 ? zwgPerUsd : defaultZwgPerUsd);
    } else {
      usd = amount / (zarPerUsd > 0 ? zarPerUsd : defaultZarPerUsd);
    }

    // Step 2: convert USD -> target
    if (to == '\$') return usd;
    if (to == 'ZWG') return usd * (zwgPerUsd > 0 ? zwgPerUsd : defaultZwgPerUsd);
    return usd * (zarPerUsd > 0 ? zarPerUsd : defaultZarPerUsd);
  }

  static String normalizeCurrency(String raw) {
    final c = raw.trim().toUpperCase();
    if (c == '\$' || c == 'USD' || c == 'US\$') return '\$';
    if (c == 'ZWG' || c == 'ZIG') return 'ZWG';
    return 'R';
  }

  static String formatMoney(double value, String currency) {
    final norm = normalizeCurrency(currency);
    if (norm == '\$') return '\$${value.toStringAsFixed(2)}';
    if (norm == 'ZWG') return 'ZWG ${value.toStringAsFixed(0)}';
    return 'R ${value.toStringAsFixed(2)}';
  }

  /// Ensures `MRECEIPT_PLAYBOOK.md` and exports `raw_export.json` + appends missing rows to `sanitized_receipts.csv`.
  Future<Directory> exportWorkbench(List<ReceiptModel> receipts) async {
    final dir = await AppStorage.instance.mReceiptAnalyticsDir;
    await _ensurePlaybook();

    final rawList = <Map<String, dynamic>>[];
    for (final r in receipts) {
      final blob = await BlobStorage.instance.getBlobFile(r.blobHash);
      rawList.add({
        'id': r.id,
        'title': r.title,
        'merchant': r.merchant,
        'group_name': r.groupName,
        'currency': normalizeCurrency(r.currency),
        'total_amount': r.totalAmount,
        'notes': r.notes,
        'purchased_at': r.purchasedAt.toIso8601String(),
        'blob_hash': r.blobHash,
        'mime_type': r.mimeType,
        'local_file_path': blob?.path ?? '',
        'needs_sanitization': r.totalAmount <= 0 || r.merchant.trim().isEmpty,
      });
    }

    final rawFile = await AppStorage.instance.mReceiptRawExportFile;
    await rawFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'exported_at': DateTime.now().toIso8601String(),
        'count': receipts.length,
        'default_fx': {
          'zar_per_usd': defaultZarPerUsd,
          'zwg_per_usd': defaultZwgPerUsd,
        },
        'receipts': rawList,
      }),
      flush: true,
    );

    // Ensure CSV exists and preserves existing user edits while adding any new receipt IDs
    final csvFile = await AppStorage.instance.mReceiptSanitizedCsvFile;
    final existingIds = <String>{};
    final existingLines = <String>[];
    if (await csvFile.exists()) {
      final rawCsv = await csvFile.readAsString();
      final lines = const LineSplitter().convert(rawCsv);
      for (int i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trim().isEmpty) continue;
        existingLines.add(line);
        if (i > 0) {
          final cols = parseCsvLine(line);
          if (cols.isNotEmpty) existingIds.add(cols.first.trim());
        }
      }
    }

    if (existingLines.isEmpty) {
      existingLines.add(
        'id,purchased_date,title,merchant,group_name,currency,total_amount,notes,delete_duplicate',
      );
    }

    bool appended = false;
    for (final r in receipts) {
      if (existingIds.contains(r.id)) continue;
      existingLines.add(
        [
          r.id,
          DateFormat('yyyy-MM-dd').format(r.purchasedAt),
          _csvEscape(r.title),
          _csvEscape(r.merchant),
          _csvEscape(r.groupName),
          normalizeCurrency(r.currency),
          r.totalAmount.toStringAsFixed(2),
          _csvEscape(r.notes),
          'false',
        ].join(','),
      );
      appended = true;
    }

    if (appended || !await csvFile.exists()) {
      await csvFile.writeAsString('${existingLines.join('\n')}\n', flush: true);
    }

    return dir;
  }

  /// Zero-rebuild Refresh: reads `sanitized_receipts.csv`, `sanitized_overrides.json`,
  /// and `spending_blueprint.json` from `~/Zwanane/mreceipt_analytics/`, applies clean changes
  /// back into SQLite + P2P sync, and re-exports fresh raw metadata.
  Future<MReceiptRefreshResult> refreshAndReconcile(String deviceId) async {
    final dir = await AppStorage.instance.mReceiptAnalyticsDir;
    final currentReceipts = await DatabaseHelper.instance.getAllReceipts();
    final byId = {for (final r in currentReceipts) r.id: r};

    // Collect patches keyed by receipt ID (CSV first, then JSON overrides take priority)
    final patches = <String, Map<String, dynamic>>{};

    final csvFile = await AppStorage.instance.mReceiptSanitizedCsvFile;
    if (await csvFile.exists()) {
      try {
        final lines = const LineSplitter().convert(await csvFile.readAsString());
        if (lines.length > 1) {
          final headers = parseCsvLine(lines.first).map((h) => h.trim().toLowerCase()).toList();
          for (int i = 1; i < lines.length; i++) {
            final line = lines[i].trim();
            if (line.isEmpty) continue;
            final cols = parseCsvLine(line);
            if (cols.isEmpty) continue;
            final map = <String, dynamic>{};
            for (int c = 0; c < headers.length && c < cols.length; c++) {
              map[headers[c]] = cols[c].trim();
            }
            final id = (map['id'] as String? ?? '').trim();
            if (id.isNotEmpty) patches[id] = map;
          }
        }
      } catch (e) {
        debugPrint('mReceipt CSV parse warning: $e');
      }
    }

    final jsonFile = await AppStorage.instance.mReceiptSanitizedJsonFile;
    if (await jsonFile.exists()) {
      try {
        final decoded = jsonDecode(await jsonFile.readAsString());
        final List<dynamic> entries = decoded is List
            ? decoded
            : (decoded is Map<String, dynamic>
                ? (decoded['overrides'] as List<dynamic>? ??
                    decoded['receipts'] as List<dynamic>? ??
                    const [])
                : const []);
        for (final item in entries.whereType<Map<String, dynamic>>()) {
          final id = (item['id'] as String? ?? '').trim();
          if (id.isEmpty) continue;
          patches[id] = {...(patches[id] ?? const {}), ...item};
        }
      } catch (e) {
        debugPrint('mReceipt JSON overrides parse warning: $e');
      }
    }

    int updatedCount = 0;
    int deletedDupes = 0;

    for (final entry in patches.entries) {
      final existing = byId[entry.key];
      if (existing == null) continue;
      final p = entry.value;

      final delFlag = p['delete_duplicate'] == true ||
          '${p['delete_duplicate']}'.toLowerCase().trim() == 'true' ||
          '${p['delete_duplicate']}'.trim() == '1';
      if (delFlag) {
        await DatabaseHelper.instance.softDeleteReceipt(existing.id, deviceId);
        deletedDupes++;
        continue;
      }

      final nextTitle = (p['title']?.toString().trim() ?? '');
      final nextMerchant = (p['merchant']?.toString().trim() ?? '');
      final nextGroup = (p['group_name']?.toString().trim() ??
          p['category']?.toString().trim() ??
          '');
      final nextCurrencyRaw = (p['currency']?.toString().trim() ?? '');
      final nextCurrency = nextCurrencyRaw.isNotEmpty
          ? normalizeCurrency(nextCurrencyRaw)
          : normalizeCurrency(existing.currency);
      final parsedAmount = p['total_amount'] is num
          ? (p['total_amount'] as num).toDouble()
          : double.tryParse(
              (p['total_amount']?.toString() ?? '').replaceAll(',', '.').trim(),
            );
      final nextAmount = parsedAmount ?? existing.totalAmount;
      final nextNotes = p.containsKey('notes')
          ? (p['notes']?.toString().trim() ?? '')
          : existing.notes;

      final resolvedTitle = nextTitle.isNotEmpty ? nextTitle : existing.title;
      final resolvedMerchant =
          p.containsKey('merchant') ? nextMerchant : existing.merchant;
      final resolvedGroup =
          nextGroup.isNotEmpty ? nextGroup : existing.groupName;

      final changed = resolvedTitle != existing.title ||
          resolvedMerchant != existing.merchant ||
          resolvedGroup != existing.groupName ||
          nextCurrency != normalizeCurrency(existing.currency) ||
          (nextAmount - existing.totalAmount).abs() > 0.005 ||
          nextNotes != existing.notes;

      if (changed) {
        final updated = existing.copyWith(
          title: resolvedTitle,
          merchant: resolvedMerchant,
          groupName: resolvedGroup,
          currency: nextCurrency,
          totalAmount: nextAmount,
          notes: nextNotes,
          updatedAt: DateTime.now(),
        );
        await DatabaseHelper.instance.upsertReceipt(updated, deviceId);
        updatedCount++;
      }
    }

    if (updatedCount > 0 || deletedDupes > 0) {
      SyncEngine.instance.notifyLocalMutation();
      SyncEngine.instance.triggerQuickSync(includeBlobs: false);
    }

    final refreshed = await DatabaseHelper.instance.getAllReceipts();
    await exportWorkbench(refreshed);
    final blueprint = await loadBlueprint();

    return MReceiptRefreshResult(
      updatedCount: updatedCount,
      deletedDuplicatesCount: deletedDupes,
      totalReceipts: refreshed.length,
      blueprint: blueprint,
      workbenchPath: dir.path,
    );
  }

  Future<MReceiptSpendingBlueprint?> loadBlueprint() async {
    try {
      final file = await AppStorage.instance.mReceiptBlueprintFile;
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map<String, dynamic>) {
        return MReceiptSpendingBlueprint.fromJson(decoded);
      }
    } catch (e) {
      debugPrint('mReceipt loadBlueprint warning: $e');
    }
    return null;
  }

  Future<void> _ensurePlaybook() async {
    final file = await AppStorage.instance.mReceiptPlaybookFile;
    if (await file.exists()) return;
    await file.writeAsString('''# mReceipt Local Sanitization Workbench Playbook

Zero-rebuild receipt cleanup & spending analytics for Zwanane.

## Files in this Folder (`~/Zwanane/mreceipt_analytics/`)
1. `raw_export.json` — Auto-dumped by Zwanane with every receipt ID, metadata, and exact photo path (`local_file_path`).
2. `sanitized_receipts.csv` — Open in LibreOffice Calc, fill in `merchant`, `group_name`, `currency` (`\$`, `R`, `ZWG`), `total_amount`, `notes`, or set `delete_duplicate=true` on duplicate rows.
3. `sanitized_overrides.json` — Optional JSON overrides (takes priority over CSV; ideal for AI Vision OCR passes).
   ```json
   {
     "overrides": [
       {
         "id": "receipt-uuid",
         "title": "OK Mart Weekly Groceries",
         "merchant": "OK Mart",
         "group_name": "Groceries",
         "currency": "\$",
         "total_amount": 18.50,
         "notes": "Apples, milk, bread",
         "delete_duplicate": false
       }
     ]
   }
   ```
4. `spending_blueprint.json` — Optional curated spending commentary & custom FX rates:
   ```json
   {
     "edition_title": "Edition #01 · December Audit",
     "updated_at": "2026-12-22",
     "zar_per_usd": 15.0,
     "zwg_per_usd": 30.0,
     "headline": "Groceries lead spend; 2 duplicate receipts cleaned.",
     "insights": ["..."],
     "alerts": ["..."]
   }
   ```

## How to Apply With Zero App Rebuild
1. Edit `sanitized_receipts.csv` OR ask Antigravity to vision-OCR the photos listed in `raw_export.json` and write `sanitized_overrides.json` + `spending_blueprint.json`.
2. Open **mReceipt** in Zwanane and tap the **↻ Refresh Workbench** button.
3. Zwanane reconciles the clean fields directly into SQLite, P2P-syncs them to your Android phone, and updates all spending charts instantly!
''', flush: true);
  }

  static String _csvEscape(String input) {
    final clean = input.replaceAll('\r', ' ').replaceAll('\n', ' ');
    if (clean.contains(',') || clean.contains('"')) {
      return '"${clean.replaceAll('"', '""')}"';
    }
    return clean;
  }

  static List<String> parseCsvLine(String line) {
    final out = <String>[];
    final buf = StringBuffer();
    bool inQuotes = false;
    for (int i = 0; i < line.length; i++) {
      final ch = line[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < line.length && line[i + 1] == '"') {
            buf.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          buf.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == ',') {
          out.add(buf.toString());
          buf.clear();
        } else {
          buf.write(ch);
        }
      }
    }
    out.add(buf.toString());
    return out;
  }
}
