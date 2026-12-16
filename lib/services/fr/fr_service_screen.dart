import 'package:flutter/material.dart';

import '../../core/navigation/app_navigation.dart';
import '../../core/theme/theme.dart';
import 'screens/ledger_screen.dart';
import 'widgets/p2p_sync_pill.dart';

class FrServiceScreen extends StatelessWidget {
  final int initialTab;

  const FrServiceScreen({super.key, this.initialTab = 0});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          // Streamlined Debts Header Strip
          Container(
            color: AppColors.surface,
            padding: EdgeInsets.only(
              top: MediaQuery.of(context).padding.top + 6,
              left: 14,
              right: 14,
              bottom: 10,
            ),
            child: Row(
              children: [
                // Home Button to Dashboard
                IconButton(
                  icon: Icon(Icons.home_rounded,
                      size: 20, color: AppColors.textPrimary),
                  tooltip: 'Home Dashboard',
                  onPressed: () => AppNavigation.toHome(context),
                ),
                if (Navigator.canPop(context)) ...[
                  IconButton(
                    icon: Icon(Icons.arrow_back_rounded,
                        size: 20, color: AppColors.textPrimary),
                    tooltip: 'Back',
                    onPressed: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 2),
                ],
                const Icon(Icons.balance_rounded,
                    size: 20, color: AppColors.mint),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Federal Reserve',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                        letterSpacing: -0.3,
                      ),
                    ),
                    Text(
                      'Debts Ledger • Who I Owe & Who Owes Me',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: AppColors.textMuted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                const P2PSyncPill(),
              ],
            ),
          ),
          Divider(height: 1, color: AppColors.border),

          // Direct Debts & Debtors Ledger Screen
          const Expanded(
            child: LedgerScreen(),
          ),
        ],
      ),
    );
  }
}
