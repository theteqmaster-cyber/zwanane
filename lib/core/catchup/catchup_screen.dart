import 'dart:async';
import 'package:flutter/material.dart';

import '../../main.dart';
import '../constants/constants.dart';
import '../models/peer_device.dart';
import '../p2p/catchup_service.dart';
import '../theme/theme.dart';

class CatchupScreen extends StatefulWidget {
  final PeerDevice? initialPeer;

  const CatchupScreen({
    super.key,
    this.initialPeer,
  });

  @override
  State<CatchupScreen> createState() => _CatchupScreenState();
}

class _CatchupScreenState extends State<CatchupScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _pulseScale;
  Timer? _autoProceedTimer;
  bool _hasNavigated = false;

  @override
  void initState() {
    super.initState();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);

    _pulseScale = Tween<double>(begin: 0.94, end: 1.06).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOutSine),
    );

    CatchupService.instance.addListener(_onProgressUpdated);

    // Launch catchup pipeline immediately
    WidgetsBinding.instance.addPostFrameCallback((_) {
      CatchupService.instance.startCatchup(preferredPeer: widget.initialPeer);
    });
  }

  @override
  void dispose() {
    _autoProceedTimer?.cancel();
    CatchupService.instance.removeListener(_onProgressUpdated);
    _pulseController.dispose();
    super.dispose();
  }

  void _onProgressUpdated() {
    if (!mounted) return;
    setState(() {});

    final progress = CatchupService.instance.progress;
    if (progress.phase == CatchupPhase.completed && !_hasNavigated && _autoProceedTimer == null) {
      // Auto proceed after 2.5 seconds on successful completion
      _autoProceedTimer = Timer(const Duration(milliseconds: 2500), () {
        _enterMainApp();
      });
    }
  }

  void _enterMainApp() {
    if (_hasNavigated || !mounted) return;
    _hasNavigated = true;

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 700),
        pageBuilder: (context, animation, secondaryAnimation) => const MainShell(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(parent: animation, curve: Curves.easeInOutCubic);
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  void _skipOffline() {
    CatchupService.instance.cancelCatchup();
    _enterMainApp();
  }

  @override
  Widget build(BuildContext context) {
    final progress = CatchupService.instance.progress;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0F172A) : AppColors.background,
      body: SafeArea(
        child: Stack(
          children: [
            // Ambient decorative background orbs
            Positioned(
              top: -80,
              right: -60,
              child: Container(
                width: 260,
                height: 260,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.okumPurple.withValues(alpha: 0.08),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.okumPurple.withValues(alpha: 0.12),
                      blurRadius: 100,
                      spreadRadius: 40,
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              bottom: -60,
              left: -50,
              child: Container(
                width: 220,
                height: 220,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.mint.withValues(alpha: 0.08),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.mint.withValues(alpha: 0.1),
                      blurRadius: 90,
                      spreadRadius: 30,
                    ),
                  ],
                ),
              ),
            ),

            // Main Content
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 580),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Top Pill & Skip button
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: AppColors.okumPurple.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: AppColors.okumPurple.withValues(alpha: 0.25),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.bolt_rounded,
                                  size: 14,
                                  color: AppColors.okumPurple,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'ZWANANE CATCHUP v${AppConstants.appVersion}+${AppConstants.appBuildNumber}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.8,
                                    color: AppColors.okumPurple,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (progress.phase != CatchupPhase.completed)
                            TextButton.icon(
                              onPressed: _skipOffline,
                              icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                              label: const Text(
                                'Skip Offline',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                              style: TextButton.styleFrom(
                                foregroundColor: AppColors.textMuted,
                              ),
                            ),
                        ],
                      ),

                      const Spacer(),

                      // Center Hero Illustration / Radar
                      _buildHeroOrb(progress),

                      const SizedBox(height: 32),

                      // Title & Subtitle
                      Text(
                        _getTitle(progress),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _getSubtitle(progress),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                          height: 1.4,
                        ),
                      ),

                      const SizedBox(height: 28),

                      // Progress Card
                      _buildProgressCard(progress),

                      const Spacer(),

                      // Bottom Action Buttons
                      _buildBottomActions(progress),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroOrb(CatchupProgress progress) {
    Color orbColor;
    IconData orbIcon;

    switch (progress.phase) {
      case CatchupPhase.completed:
        orbColor = AppColors.mint;
        orbIcon = Icons.check_circle_rounded;
        break;
      case CatchupPhase.failed:
        orbColor = AppColors.rose;
        orbIcon = Icons.error_outline_rounded;
        break;
      case CatchupPhase.noPeersFound:
        orbColor = AppColors.amber;
        orbIcon = Icons.wifi_find_rounded;
        break;
      case CatchupPhase.downloadingFiles:
        orbColor = AppColors.cyan;
        orbIcon = Icons.cloud_download_rounded;
        break;
      case CatchupPhase.syncingEvents:
      case CatchupPhase.auditingFiles:
      case CatchupPhase.searchingPeers:
      default:
        orbColor = AppColors.okumPurple;
        orbIcon = Icons.sync_rounded;
        break;
    }

    return ScaleTransition(
      scale: progress.phase == CatchupPhase.completed
          ? const AlwaysStoppedAnimation(1.0)
          : _pulseScale,
      child: Container(
        width: 110,
        height: 110,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: orbColor.withValues(alpha: 0.12),
          border: Border.all(
            color: orbColor.withValues(alpha: 0.35),
            width: 2.5,
          ),
          boxShadow: [
            BoxShadow(
              color: orbColor.withValues(alpha: 0.22),
              blurRadius: 32,
              spreadRadius: 6,
            ),
          ],
        ),
        child: Center(
          child: Icon(
            orbIcon,
            size: 50,
            color: orbColor,
          ),
        ),
      ),
    );
  }

  Widget _buildProgressCard(CatchupProgress progress) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header info row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                progress.statusMessage,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              Text(
                '${(progress.overallProgress * 100).toInt()}%',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: AppColors.okumPurple,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Main Progress Bar
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: progress.phase == CatchupPhase.searchingPeers
                  ? null
                  : progress.overallProgress,
              minHeight: 8,
              backgroundColor: AppColors.borderSubtle,
              valueColor: AlwaysStoppedAnimation<Color>(
                progress.phase == CatchupPhase.completed
                    ? AppColors.mint
                    : AppColors.okumPurple,
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Detail Badges
          Row(
            children: [
              _buildMetricBadge(
                icon: Icons.history_rounded,
                label: 'Events Synced',
                value: '${progress.eventsSynced}',
                color: AppColors.okumPurple,
              ),
              const SizedBox(width: 12),
              _buildMetricBadge(
                icon: Icons.folder_copy_rounded,
                label: 'Files Caught Up',
                value: progress.totalFiles > 0
                    ? '${progress.filesDownloaded}/${progress.totalFiles}'
                    : '${progress.filesDownloaded}',
                color: AppColors.cyan,
              ),
            ],
          ),

          // Active File Streaming Indicator (if downloading)
          if (progress.phase == CatchupPhase.downloadingFiles &&
              progress.currentFileName.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation(AppColors.cyan),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      progress.currentFileName,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  if (progress.currentFileProgress > 0)
                    Text(
                      '${(progress.currentFileProgress * 100).toStringAsFixed(0)}%',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.cyan,
                      ),
                    ),
                ],
              ),
            ),
          ],

          // Peer info row (if connected)
          if (progress.activePeer != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(
                  Icons.sensors_rounded,
                  size: 14,
                  color: AppColors.mint,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Peer: ${progress.activePeer!.name} (${progress.activePeer!.ip})',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textMuted,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMetricBadge({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.15)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 10,
                      color: AppColors.textMuted,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomActions(CatchupProgress progress) {
    if (progress.phase == CatchupPhase.completed) {
      return SizedBox(
        width: double.infinity,
        height: 50,
        child: ElevatedButton.icon(
          onPressed: _enterMainApp,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.mint,
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          icon: const Icon(Icons.arrow_forward_rounded),
          label: const Text(
            'Enter Zwanane',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
        ),
      );
    }

    if (progress.phase == CatchupPhase.noPeersFound ||
        progress.phase == CatchupPhase.failed) {
      return Column(
        children: [
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              onPressed: () {
                CatchupService.instance.startCatchup();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.okumPurple,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text(
                'Scan Again',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: OutlinedButton.icon(
              onPressed: _skipOffline,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.textPrimary,
                side: BorderSide(color: AppColors.border),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.offline_bolt_rounded, size: 16),
              label: const Text(
                'Continue to Zwanane Offline',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      );
    }

    // When syncing in progress: show subtle skip option
    return OutlinedButton.icon(
      onPressed: _skipOffline,
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.textSecondary,
        side: BorderSide(color: AppColors.border),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      icon: const Icon(Icons.exit_to_app_rounded, size: 16),
      label: const Text(
        'Continue to App (Background Sync)',
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }

  String _getTitle(CatchupProgress progress) {
    switch (progress.phase) {
      case CatchupPhase.completed:
        return 'Device is 100% Up to Date';
      case CatchupPhase.downloadingFiles:
        return 'Restoring Files & Media';
      case CatchupPhase.syncingEvents:
      case CatchupPhase.auditingFiles:
        return 'Catching Up Backlog';
      case CatchupPhase.noPeersFound:
        return 'No Mesh Peers Online';
      case CatchupPhase.failed:
        return 'Catchup Stalled';
      case CatchupPhase.searchingPeers:
      default:
        return 'Synchronizing Mesh State';
    }
  }

  String _getSubtitle(CatchupProgress progress) {
    if (progress.phase == CatchupPhase.completed) {
      return 'All documents, media, and records have been synchronized.';
    }

    if (progress.phase == CatchupPhase.noPeersFound) {
      return 'Ensure your other device with Zwanane is connected to the same Wi-Fi network, or continue offline.';
    }

    if (progress.daysBehind >= AppConstants.catchupThresholdDays) {
      return 'This device is ${progress.daysBehind} days behind the mesh network. Fast-forwarding records and missing library files before launch.';
    }

    return 'Restoring consistency across all notes, tasks, library files, and financial records.';
  }
}
