import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/theme/theme.dart';
import '../widgets/p2p_sync_pill.dart';

class DashboardScreen extends StatefulWidget {
  final Function(int tabIndex) onNavigateToTab;

  const DashboardScreen({super.key, required this.onNavigateToTab});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  NetWorthSummary? _summary;
  bool _isLoading = true;
  final currencyFormat = NumberFormat.currency(symbol: '\$', decimalDigits: 2);

  @override
  void initState() {
    super.initState();
    _loadSummary();
  }

  Future<void> _loadSummary() async {
    setState(() => _isLoading = true);
    final summary = await DatabaseHelper.instance.calculateNetWorth();
    if (mounted) {
      setState(() {
        _summary = summary;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: VaultTheme.emerald.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.account_balance, color: VaultTheme.emerald, size: 20),
            ),
            const SizedBox(width: 10),
            const Text('Federal Reserve'),
          ],
        ),
        actions: const [
          P2PSyncPill(),
          SizedBox(width: 16),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: VaultTheme.emerald))
          : RefreshIndicator(
              onRefresh: _loadSummary,
              color: VaultTheme.emerald,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Net Worth Hero Card
                    _buildNetWorthHero(),
                    const SizedBox(height: 20),

                    // Quick Domain Metrics Grid
                    _buildMetricsGrid(),
                    const SizedBox(height: 24),

                    // Quick Jump Actions
                    Text(
                      'Vault Modules',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: VaultTheme.textPrimary),
                    ),
                    const SizedBox(height: 12),
                    _buildQuickActionCards(),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildNetWorthHero() {
    final netWorth = _summary?.netWorth ?? 0.0;
    final isPositive = netWorth >= 0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          colors: [Color(0xFF0F2027), Color(0xFF203A43), Color(0xFF2C5364)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: VaultTheme.emerald.withValues(alpha: 0.3)),
        boxShadow: [
          BoxShadow(
            color: VaultTheme.emerald.withValues(alpha: 0.08),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'TOTAL VAULT NET WORTH',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.5,
                  color: VaultTheme.textSecondary,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: (isPositive ? VaultTheme.emerald : VaultTheme.danger).withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  isPositive ? 'SOLVENT' : 'DEFICIT',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: isPositive ? VaultTheme.emerald : VaultTheme.danger,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            currencyFormat.format(netWorth),
            style: const TextStyle(
              fontSize: 34,
              fontWeight: FontWeight.bold,
              color: Colors.white,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 16),
          const Divider(color: Colors.white12),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildHeroSubStat(
                'Money Lent Out',
                currencyFormat.format(_summary?.totalReceivables ?? 0.0),
                VaultTheme.blue,
              ),
              _buildHeroSubStat(
                'Investments',
                currencyFormat.format(_summary?.totalInvestments ?? 0.0),
                VaultTheme.gold,
              ),
              _buildHeroSubStat(
                'Money I Owe',
                currencyFormat.format(_summary?.totalLiabilities ?? 0.0),
                VaultTheme.danger,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeroSubStat(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11, color: VaultTheme.textSecondary),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: color),
        ),
      ],
    );
  }

  Widget _buildMetricsGrid() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth > 600;
        return GridView.count(
          crossAxisCount: isWide ? 4 : 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: isWide ? 1.4 : 1.3,
          children: [
            _buildMetricCard(
              title: 'Total Inflows',
              amount: currencyFormat.format(_summary?.totalInflows ?? 0.0),
              icon: Icons.arrow_downward,
              iconColor: VaultTheme.emerald,
              onTap: () => widget.onNavigateToTab(1), // Inflows
            ),
            _buildMetricCard(
              title: 'Debtors (Owed)',
              amount: currencyFormat.format(_summary?.totalReceivables ?? 0.0),
              icon: Icons.person_search_outlined,
              iconColor: VaultTheme.blue,
              onTap: () => widget.onNavigateToTab(3), // Debtors
            ),
            _buildMetricCard(
              title: 'Debts to Pay',
              amount: currencyFormat.format(_summary?.totalLiabilities ?? 0.0),
              icon: Icons.credit_card_off,
              iconColor: VaultTheme.danger,
              onTap: () => widget.onNavigateToTab(4), // Debts
            ),
            _buildMetricCard(
              title: 'Investments',
              amount: currencyFormat.format(_summary?.totalInvestments ?? 0.0),
              icon: Icons.trending_up,
              iconColor: VaultTheme.gold,
              onTap: () => widget.onNavigateToTab(7), // Investments
            ),
          ],
        );
      },
    );
  }

  Widget _buildMetricCard({
    required String title,
    required String amount,
    required IconData icon,
    required Color iconColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: VaultTheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: VaultTheme.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: iconColor.withValues(alpha: 0.15),
              child: Icon(icon, color: iconColor, size: 16),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(fontSize: 12, color: VaultTheme.textSecondary),
                ),
                const SizedBox(height: 2),
                Text(
                  amount,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: VaultTheme.textPrimary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickActionCards() {
    final modules = [
      {'title': 'Inflows Tracker', 'desc': 'Track all money received', 'icon': Icons.savings_outlined, 'tab': 1, 'color': VaultTheme.emerald},
      {'title': 'Grocery Planner', 'desc': 'Shopping checklist with running cost', 'icon': Icons.shopping_cart_outlined, 'tab': 2, 'color': VaultTheme.gold},
      {'title': 'Debtors (Owed to Me)', 'desc': 'Keep track of people who owe you', 'icon': Icons.groups_outlined, 'tab': 3, 'color': VaultTheme.blue},
      {'title': 'Creditors (I Owe)', 'desc': 'Systematically pay off your debts', 'icon': Icons.receipt_long_outlined, 'tab': 4, 'color': VaultTheme.danger},
      {'title': 'Wardrobe & Clothes', 'desc': 'Track clothes bought & cost-per-wear', 'icon': Icons.checkroom_outlined, 'tab': 5, 'color': VaultTheme.purple},
      {'title': 'Wishlist & Targets', 'desc': 'Curb impulse spending & save up', 'icon': Icons.favorite_border_outlined, 'tab': 6, 'color': VaultTheme.goldLight},
      {'title': 'Investments', 'desc': 'Monitor assets, valuations & ROI', 'icon': Icons.show_chart_outlined, 'tab': 7, 'color': VaultTheme.emeraldLight},
    ];

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: modules.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final m = modules[index];
        final color = m['color'] as Color;
        return InkWell(
          onTap: () => widget.onNavigateToTab(m['tab'] as int),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: VaultTheme.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: VaultTheme.border),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: color.withValues(alpha: 0.15),
                  child: Icon(m['icon'] as IconData, color: color, size: 20),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        m['title'] as String,
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: VaultTheme.textPrimary),
                      ),
                      Text(
                        m['desc'] as String,
                        style: TextStyle(fontSize: 12, color: VaultTheme.textSecondary),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.arrow_forward_ios, size: 14, color: VaultTheme.textMuted),
              ],
            ),
          ),
        );
      },
    );
  }
}
