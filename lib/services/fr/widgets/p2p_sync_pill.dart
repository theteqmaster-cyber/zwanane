import 'package:flutter/material.dart';

import '../../../core/p2p/discovery_service.dart';
import '../../../core/p2p/sync_engine.dart';
import '../../../core/p2p/zwanane_qr_sheet.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/theme_controller.dart';

/// Compact Sun/Moon icon pill that toggles between Dark and Light mode app-wide.
class ThemeToggleButton extends StatelessWidget {
  const ThemeToggleButton({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeController.instance,
      builder: (context, mode, _) {
        final isDark = mode != ThemeMode.light;
        final color = isDark ? AppColors.amber : AppColors.okumPurple;
        return Tooltip(
          message: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
          child: InkWell(
            onTap: () => ThemeController.instance.toggleTheme(),
            borderRadius: BorderRadius.circular(18),
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: color.withValues(alpha: 0.30),
                  width: 1,
                ),
              ),
              child: Icon(
                isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                size: 16,
                color: color,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Compact icon-only P2P mesh status pill (tap: Turbo Scan + sync, long-press: full rewind)
/// paired with the app-wide [ThemeToggleButton].
class P2PSyncPill extends StatelessWidget {
  final bool showThemeToggle;

  const P2PSyncPill({
    super.key,
    this.showThemeToggle = true,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        DiscoveryService.instance,
        SyncEngine.instance,
        ThemeController.instance,
      ]),
      builder: (context, _) {
        final onlinePeers = DiscoveryService.instance.onlinePeers;
        final isSyncing = SyncEngine.instance.isSyncing;
        final isTurbo = DiscoveryService.instance.isTurboScanning;

        Color pillColor;
        Color iconColor;
        IconData icon;
        String tooltip;

        if (isSyncing) {
          pillColor = VaultTheme.blue.withValues(alpha: 0.15);
          iconColor = VaultTheme.blue;
          icon = Icons.sync;
          tooltip = 'Syncing mesh...';
        } else if (onlinePeers.isNotEmpty) {
          pillColor = VaultTheme.emerald.withValues(alpha: 0.15);
          iconColor = VaultTheme.emerald;
          icon = Icons.wifi_tethering_rounded;
          tooltip =
              '${onlinePeers.length} peer${onlinePeers.length > 1 ? "s" : ""} online — tap for QR & Sync, hold for full re-sync';
        } else if (isTurbo) {
          pillColor = VaultTheme.gold.withValues(alpha: 0.15);
          iconColor = VaultTheme.gold;
          icon = Icons.radar_rounded;
          tooltip = 'Scanning local mesh...';
        } else {
          pillColor = VaultTheme.surfaceElevated;
          iconColor = VaultTheme.textMuted;
          icon = Icons.cloud_off_outlined;
          tooltip = 'Mesh standby — tap for QR Connect & Scan, hold for full re-sync';
        }

        final syncPill = Tooltip(
          message: tooltip,
          child: InkWell(
            onTap: () => showZwananeMeshSheet(context),
            onLongPress: () async {
              final confirm = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  backgroundColor: VaultTheme.surfaceElevated,
                  title: Row(
                    children: [
                      const Icon(
                        Icons.history_toggle_off_rounded,
                        color: VaultTheme.gold,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Full Mesh Re-sync',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                  content: Text(
                    'This rewinds all peer sync watermarks to 0 and re-evaluates all historical notes, tasks, monthly buys, and focus workbenches safely without data loss.\n\nUse this to pull any records from peers that were missed during earlier updates.',
                    style: TextStyle(
                      color: VaultTheme.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Cancel'),
                    ),
                    ElevatedButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: VaultTheme.gold,
                        foregroundColor: Colors.black,
                      ),
                      child: const Text('Re-sync All History'),
                    ),
                  ],
                ),
              );
              if (confirm == true) {
                await SyncEngine.instance.resetAllWatermarks();
                DiscoveryService.instance.triggerTurboScan();
                SyncEngine.instance.syncWithAllOnlinePeers();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Sync watermarks rewound — re-evaluating full mesh history!',
                      ),
                      backgroundColor: VaultTheme.emeraldDark,
                    ),
                  );
                }
              }
            },
            borderRadius: BorderRadius.circular(18),
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: pillColor,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: iconColor.withValues(alpha: 0.30),
                  width: 1,
                ),
              ),
              child: isSyncing
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: iconColor,
                      ),
                    )
                  : Icon(icon, size: 16, color: iconColor),
            ),
          ),
        );

        if (!showThemeToggle) return syncPill;

        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ThemeToggleButton(),
            const SizedBox(width: 6),
            syncPill,
          ],
        );
      },
    );
  }
}
