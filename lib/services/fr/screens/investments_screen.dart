import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/constants.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/models/investment_model.dart';
import '../../../core/p2p/device_identity.dart';
import '../../../core/p2p/sync_engine.dart';
import '../../../core/theme/theme.dart';
import '../widgets/blob_image_view.dart';
import '../widgets/image_picker_button.dart';
import '../widgets/p2p_sync_pill.dart';

class InvestmentsScreen extends StatefulWidget {
  const InvestmentsScreen({super.key});

  @override
  State<InvestmentsScreen> createState() => _InvestmentsScreenState();
}

class _InvestmentsScreenState extends State<InvestmentsScreen> {
  List<InvestmentAsset> _assets = [];
  bool _isLoading = true;
  String _selectedClass = 'All';
  final currencyFormat = NumberFormat.currency(symbol: '\$', decimalDigits: 2);
  final dateFormat = DateFormat('MMM dd, yyyy');

  @override
  void initState() {
    super.initState();
    _loadAssets();
  }

  Future<void> _loadAssets() async {
    setState(() => _isLoading = true);
    final items = await DatabaseHelper.instance.getAllInvestments();
    if (mounted) {
      setState(() {
        _assets = items;
        _isLoading = false;
      });
    }
  }

  double get _totalInitialCost => _filteredAssets.fold(0.0, (sum, a) => sum + a.initialCost);
  double get _totalCurrentValuation => _filteredAssets.fold(0.0, (sum, a) => sum + a.currentValue);
  double get _totalProfitOrLoss => _totalCurrentValuation - _totalInitialCost;
  double get _overallRoi => _totalInitialCost > 0 ? (_totalProfitOrLoss / _totalInitialCost) * 100 : 0.0;

  List<InvestmentAsset> get _filteredAssets {
    if (_selectedClass == 'All') return _assets;
    return _assets.where((a) => a.assetClass == _selectedClass).toList();
  }

  void _showAddInvestmentDialog([InvestmentAsset? editItem]) {
    final nameCtrl = TextEditingController(text: editItem?.name ?? '');
    final costCtrl = TextEditingController(text: editItem != null ? editItem.initialCost.toStringAsFixed(2) : '');
    final valCtrl = TextEditingController(text: editItem != null ? editItem.currentValue.toStringAsFixed(2) : '');
    final notesCtrl = TextEditingController(text: editItem?.notes ?? '');
    String assetClass = editItem?.assetClass ?? AppConstants.investmentAssetClasses.first;
    DateTime purchaseDate = editItem?.purchaseDate ?? DateTime.now();
    String docHash = editItem?.documentHash ?? '';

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
                          editItem == null ? 'Record Investment Asset' : 'Edit Asset',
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
                        labelText: 'Asset Name',
                        hintText: 'e.g. S&P 500 Index, Residential Plot, Bitcoin, Cattle',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: assetClass,
                      decoration: const InputDecoration(labelText: 'Asset Class'),
                      dropdownColor: VaultTheme.surfaceElevated,
                      items: AppConstants.investmentAssetClasses.map((c) {
                        return DropdownMenuItem(value: c, child: Text(c));
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) setDialogState(() => assetClass = val);
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: costCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Initial Cost (\$)',
                              hintText: '0.00',
                              prefixIcon: Icon(Icons.attach_money, color: VaultTheme.gold),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: valCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Current Value (\$)',
                              hintText: '0.00',
                              prefixIcon: Icon(Icons.trending_up, color: VaultTheme.emerald),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Acquisition Date', style: TextStyle(fontSize: 13, color: VaultTheme.textSecondary)),
                      subtitle: Text(dateFormat.format(purchaseDate), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                      trailing: const Icon(Icons.calendar_today, size: 20, color: VaultTheme.emerald),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: purchaseDate,
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2030),
                        );
                        if (picked != null) setDialogState(() => purchaseDate = picked);
                      },
                    ),
                    const SizedBox(height: 12),
                    ImagePickerField(
                      initialHash: docHash,
                      label: 'Deed / Certificate / Screenshot Proof',
                      onImageSelected: (hash) => docHash = hash,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Notes',
                        hintText: 'e.g. Purchased 0.05 BTC; self-custodied',
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () async {
                              final name = nameCtrl.text.trim();
                              final cost = double.tryParse(costCtrl.text.trim()) ?? 0.0;
                              final val = double.tryParse(valCtrl.text.trim()) ?? cost;

                              if (name.isEmpty || cost < 0) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Please enter asset name and initial cost')),
                                );
                                return;
                              }

                              final now = DateTime.now();
                              final deviceId = DeviceIdentity.instance.deviceId;

                              if (editItem == null) {
                                final newItem = InvestmentAsset(
                                  id: const Uuid().v4(),
                                  name: name,
                                  assetClass: assetClass,
                                  initialCost: cost,
                                  currentValue: val,
                                  purchaseDate: purchaseDate,
                                  documentHash: docHash,
                                  notes: notesCtrl.text.trim(),
                                  createdAt: now,
                                  updatedAt: now,
                                );
                                await DatabaseHelper.instance.insertInvestment(newItem, deviceId);
                              } else {
                                final updated = editItem.copyWith(
                                  name: name,
                                  assetClass: assetClass,
                                  initialCost: cost,
                                  currentValue: val,
                                  purchaseDate: purchaseDate,
                                  documentHash: docHash,
                                  notes: notesCtrl.text.trim(),
                                  updatedAt: now,
                                );
                                await DatabaseHelper.instance.updateInvestment(updated, deviceId);
                              }

                              SyncEngine.instance.syncWithAllOnlinePeers();
                              if (ctx.mounted) Navigator.of(ctx).pop();
                              _loadAssets();
                            },
                            child: Text(editItem == null ? 'Save Investment' : 'Save Changes'),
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

  void _showUpdateValuationDialog(InvestmentAsset asset) {
    final valCtrl = TextEditingController(text: asset.currentValue.toStringAsFixed(2));

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: VaultTheme.surface,
        title: Text('Update Valuation: ${asset.name}', style: const TextStyle(fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Initial Cost: ${currencyFormat.format(asset.initialCost)}', style: TextStyle(fontSize: 12, color: VaultTheme.textSecondary)),
            const SizedBox(height: 12),
            TextField(
              controller: valCtrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Current Market Valuation (\$)',
                prefixIcon: Icon(Icons.trending_up, color: VaultTheme.emerald),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final val = double.tryParse(valCtrl.text.trim()) ?? asset.currentValue;
              await DatabaseHelper.instance.updateInvestmentValuation(
                asset.id,
                val,
                DeviceIdentity.instance.deviceId,
              );
              SyncEngine.instance.syncWithAllOnlinePeers();
              if (ctx.mounted) Navigator.of(ctx).pop();
              _loadAssets();
            },
            child: const Text('Update'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isProfit = _totalProfitOrLoss >= 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Investment Portfolio'),
        actions: const [
          P2PSyncPill(),
          SizedBox(width: 16),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddInvestmentDialog(),
        icon: const Icon(Icons.add_chart),
        label: const Text('Add Investment'),
      ),
      body: Column(
        children: [
          // Portfolio Valuation Banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            color: VaultTheme.surface,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('TOTAL PORTFOLIO VALUATION', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 1.1, color: VaultTheme.textSecondary)),
                    const SizedBox(height: 4),
                    Text(
                      currencyFormat.format(_totalCurrentValuation),
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: VaultTheme.gold),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          '${isProfit ? "+" : ""}${currencyFormat.format(_totalProfitOrLoss)} (${isProfit ? "+" : ""}${_overallRoi.toStringAsFixed(1)}% ROI)',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: isProfit ? VaultTheme.emerald : VaultTheme.danger,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: (isProfit ? VaultTheme.emerald : VaultTheme.danger).withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isProfit ? Icons.trending_up : Icons.trending_down,
                    color: isProfit ? VaultTheme.emerald : VaultTheme.danger,
                    size: 24,
                  ),
                ),
              ],
            ),
          ),

          // Asset Class Filter Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: ['All', ...AppConstants.investmentAssetClasses].map((cls) {
                final isSelected = _selectedClass == cls;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(cls),
                    selected: isSelected,
                    selectedColor: VaultTheme.gold.withValues(alpha: 0.2),
                    checkmarkColor: VaultTheme.gold,
                    labelStyle: TextStyle(
                      color: isSelected ? VaultTheme.gold : VaultTheme.textSecondary,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                      fontSize: 12,
                    ),
                    backgroundColor: VaultTheme.surfaceElevated,
                    onSelected: (_) {
                      setState(() => _selectedClass = cls);
                    },
                  ),
                );
              }).toList(),
            ),
          ),

          // Investment Assets List
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: VaultTheme.emerald))
                : _filteredAssets.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.show_chart_outlined, size: 48, color: VaultTheme.textMuted.withValues(alpha: 0.4)),
                            const SizedBox(height: 12),
                            Text('No investments recorded', style: TextStyle(color: VaultTheme.textMuted)),
                            const SizedBox(height: 4),
                            Text('Track stocks, crypto, real estate, and assets with live ROI', style: TextStyle(fontSize: 12, color: VaultTheme.textMuted)),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _loadAssets,
                        color: VaultTheme.emerald,
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
                          itemCount: _filteredAssets.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                            final asset = _filteredAssets[index];
                            final isAssetProfit = asset.isProfitable;

                            return Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: VaultTheme.surface,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: VaultTheme.border),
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
                                            backgroundColor: VaultTheme.gold.withValues(alpha: 0.15),
                                            child: const Icon(Icons.account_balance_wallet_outlined, color: VaultTheme.gold, size: 18),
                                          ),
                                          const SizedBox(width: 10),
                                          Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(asset.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                              Text(asset.assetClass, style: TextStyle(color: VaultTheme.textSecondary, fontSize: 11)),
                                            ],
                                          ),
                                        ],
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: (isAssetProfit ? VaultTheme.emerald : VaultTheme.danger).withValues(alpha: 0.15),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          '${isAssetProfit ? "+" : ""}${asset.roiPercentage.toStringAsFixed(1)}% ROI',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: isAssetProfit ? VaultTheme.emerald : VaultTheme.danger,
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
                                          Text('Invested Capital', style: TextStyle(fontSize: 11, color: VaultTheme.textSecondary)),
                                          Text(currencyFormat.format(asset.initialCost), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                        ],
                                      ),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text('Current Valuation', style: TextStyle(fontSize: 11, color: VaultTheme.textSecondary)),
                                          Text(currencyFormat.format(asset.currentValue), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: VaultTheme.gold)),
                                        ],
                                      ),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        children: [
                                          Text('Profit / Loss', style: TextStyle(fontSize: 11, color: VaultTheme.textSecondary)),
                                          Text(
                                            '${isAssetProfit ? "+" : ""}${currencyFormat.format(asset.profitOrLoss)}',
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13,
                                              color: isAssetProfit ? VaultTheme.emerald : VaultTheme.danger,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                  if (asset.documentHash.isNotEmpty) ...[
                                    const SizedBox(height: 10),
                                    BlobImageView(
                                      blobHash: asset.documentHash,
                                      height: 60,
                                      borderRadius: 8,
                                    ),
                                  ],
                                  const SizedBox(height: 10),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      ElevatedButton.icon(
                                        onPressed: () => _showUpdateValuationDialog(asset),
                                        icon: const Icon(Icons.edit_note, size: 14),
                                        label: const Text('Update Value'),
                                        style: ElevatedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                          textStyle: const TextStyle(fontSize: 11),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      IconButton(
                                        icon: Icon(Icons.edit_outlined, size: 18, color: VaultTheme.textSecondary),
                                        onPressed: () => _showAddInvestmentDialog(asset),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.delete_outline, size: 18, color: VaultTheme.danger),
                                        onPressed: () async {
                                          await DatabaseHelper.instance.deleteInvestment(asset.id, DeviceIdentity.instance.deviceId);
                                          SyncEngine.instance.syncWithAllOnlinePeers();
                                          _loadAssets();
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
