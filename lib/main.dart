import 'dart:io';
import 'package:flutter/material.dart';

import 'core/constants/constants.dart';
import 'core/models/course_model.dart';
import 'core/models/document_model.dart';
import 'core/models/peer_device.dart';
import 'core/p2p/device_identity.dart';
import 'core/p2p/discovery_service.dart';
import 'core/p2p/sync_engine.dart';
import 'core/p2p/zwanane_qr_sheet.dart';
import 'core/theme/theme.dart';
import 'services/focus_room/course_focus_workspace_screen.dart';
import 'services/focus_room/dashboard_focus_stage.dart';
import 'services/mshare/mshare_screen.dart';
import 'services/uplite/uplite_screen.dart';
import 'services/uplite/uplite_service.dart';
import 'services/reviews/app_review_screen.dart';
import 'services/notak/course_management_screen.dart';
import 'services/nust/nust_hub_screen.dart';
import 'services/ulwazi/ulwazi_screen.dart';
import 'services/printing/printcraft_screen.dart';
import 'services/receipts/mreceipt_screen.dart';
import 'services/timio/timio_service.dart';
import 'services/timio/widgets/timio_takeover_gate.dart';

import 'core/navigation/app_navigation.dart';
import 'core/splash/splash_screen.dart';
import 'core/theme/theme_controller.dart';
import 'core/widgets/zwanane_logo.dart';
import 'package:open_filex/open_filex.dart';
import 'core/p2p/background_service.dart';
import 'core/p2p/p2p_client.dart';
import 'core/p2p/update_manager.dart';
import 'core/storage/app_storage.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ThemeController.instance.init();
  runApp(const ZwananeApp());
}

class ZwananeApp extends StatelessWidget {
  const ZwananeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeController.instance,
      builder: (context, themeMode, _) {
        return MaterialApp(
          title: AppConstants.isTestingBuild
              ? 'Zwanane (Testing)'
              : 'Zwanane Ecosystem',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: themeMode,
          home: const SplashScreen(),
        );
      },
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  int _currentIndex = 0;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  String? _lastNotifiedStatus;
  int? _lastNotifiedPeerCount;

  final List<Widget> _screens = const [
    DashboardFocusStage(),
    NustHubScreen(),
    UpliteScreen(),
    PrintCraftScreen(),
    MShareScreen(),
    MReceiptScreen(),
  ];

  @override
  void initState() {
    super.initState();
    _currentIndex = AppNavigation.currentTab.value.clamp(0, _screens.length - 1);
    WidgetsBinding.instance.addObserver(this);
    AppNavigation.currentTab.addListener(_onNavTabChanged);
    DiscoveryService.instance.addListener(_onNetworkUpdate);
    SyncEngine.instance.addListener(_onNetworkUpdate);
    BackgroundService.instance.sharedFilesSignal.addListener(_checkSharedFiles);
    BackgroundService.instance.pendingReceiptsSignal.addListener(_checkPendingCapturedReceipts);
    TimioService.instance.init();
    UpliteService.instance.init();
    BackgroundService.instance.start(
      status: 'Mesh active',
      peerCount: DiscoveryService.instance.onlinePeers.length,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkSharedFiles();
      _checkPendingCapturedReceipts();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      TimioService.instance.reload();
      DiscoveryService.instance.probeCachedPeersNow();
    }
  }

  Future<void> _checkPendingCapturedReceipts() async {
    final recovered = await MReceiptScreen.recoverPendingCapturedReceipts();
    if (recovered.isEmpty || !mounted) return;

    AppNavigation.toTab(context, 5);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '✓ Recovered & autosaved ${recovered.length} receipt photo(s) into mReceipt',
        ),
        backgroundColor: const Color(0xFF064E3B),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  Future<void> _checkSharedFiles() async {
    final sharedPaths = await BackgroundService.instance.consumeSharedFiles();
    if (sharedPaths.isEmpty || !mounted) return;

    final imported = await UlwaziScreen.importExternalFiles(sharedPaths);
    if (!mounted || imported.isEmpty) return;

    AppNavigation.toNust(context, subTab: 2);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '✓ Imported ${imported.length} shared file(s) into Ulwazi Library',
        ),
        backgroundColor: const Color(0xFF064E3B),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  void _onNavTabChanged() {
    final target = AppNavigation.currentTab.value.clamp(0, _screens.length - 1);
    if (mounted && _currentIndex != target) {
      setState(() {
        _currentIndex = target;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppNavigation.currentTab.removeListener(_onNavTabChanged);
    DiscoveryService.instance.removeListener(_onNetworkUpdate);
    SyncEngine.instance.removeListener(_onNetworkUpdate);
    BackgroundService.instance.sharedFilesSignal.removeListener(_checkSharedFiles);
    BackgroundService.instance.pendingReceiptsSignal.removeListener(_checkPendingCapturedReceipts);
    super.dispose();
  }

  void _onNetworkUpdate() {
    if (!mounted) return;
    final onlinePeers = DiscoveryService.instance.onlinePeers;
    final syncEngine = SyncEngine.instance;
    final statusStr = syncEngine.isSyncing
        ? 'Syncing...'
        : (onlinePeers.isNotEmpty ? 'Mesh online' : 'Standby');
    final peerCount = onlinePeers.length;

    setState(() {});
    if (_lastNotifiedStatus != statusStr || _lastNotifiedPeerCount != peerCount) {
      _lastNotifiedStatus = statusStr;
      _lastNotifiedPeerCount = peerCount;
      BackgroundService.instance.updateNotification(
        status: statusStr,
        peerCount: peerCount,
      );
    }
  }

  void _confirmExitApp(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Row(
          children: [
            Icon(Icons.power_settings_new_rounded, color: AppColors.error, size: 22),
            SizedBox(width: 10),
            Text('Exit Zwanane', style: TextStyle(fontSize: 16)),
          ],
        ),
        content: Text(
          'This will stop background mesh discovery, disconnect from local peers, and close the application. Are you sure?',
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              BackgroundService.instance.exitApp();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
            ),
            child: const Text('Exit Zwanane'),
          ),
        ],
      ),
    );
  }

  void _showPeerClusterDialog() {
    showDialog(
      context: context,
      builder: (ctx) => const PeerClusterDialog(),
    );
  }

  void _showUpdateCheckerDialog() {
    showDialog(
      context: context,
      builder: (ctx) => const P2PUpdateCheckerDialog(),
    );
  }

  void _showPortabilityInfoDialog() {
    showDialog(
      context: context,
      builder: (ctx) => const PortabilityInfoDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final onlinePeers = DiscoveryService.instance.onlinePeers;
    final syncEngine = SyncEngine.instance;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWideScreen = constraints.maxWidth >= 850;

        Widget content;
        if (isWideScreen) {
          // Desktop Dashboard Layout (matching Image 2)
          content = Scaffold(
            backgroundColor: Colors.transparent,
            body: Row(
              children: [
                // Left Desktop Sidebar
                _buildDesktopSidebar(),

                VerticalDivider(width: 1, color: AppColors.border),

                // Main Content Screen (No duplicate top header)
                Expanded(
                  child: _screens[_currentIndex],
                ),
              ],
            ),
          );
        } else {
          // Mobile Decoupled Navigation: Executive Landing Dashboard with clean side drawer
          content = Scaffold(
            key: _scaffoldKey,
            backgroundColor: Colors.transparent,
            drawer: _buildSideDrawer(context, onlinePeers, syncEngine),
            body: _screens[_currentIndex],
          );
        }

        return Stack(
          fit: StackFit.expand,
          children: [
            // 0-resource static ambient lofi wallpaper background with adaptive dark/light overlay
            Positioned.fill(
              child: Image.asset(
                'assets/images/splash_lofi_wallpaper.jpeg',
                fit: BoxFit.cover,
                cacheWidth: 1080,
                gaplessPlayback: true,
                filterQuality: FilterQuality.low,
                color: (ThemeController.instance.isDark
                        ? const Color(0xFF080C14)
                        : const Color(0xFFF1F5F9))
                    .withValues(
                  alpha: ThemeController.instance.isDark ? 0.92 : 0.90,
                ),
                colorBlendMode: BlendMode.srcOver,
              ),
            ),
            content,
            AnimatedBuilder(
              animation: UpliteService.instance,
              builder: (context, _) {
                final banner = UpliteService.instance.activeBanner;
                if (banner == null || _currentIndex == 2) {
                  return const SizedBox.shrink();
                }
                return Positioned(
                  top: MediaQuery.of(context).padding.top + 12,
                  right: 16,
                  left: isWideScreen ? 248 : 16,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () {
                            UpliteService.instance.dismissBanner();
                            AppNavigation.currentTab.value = 2;
                            setState(() => _currentIndex = 2);
                          },
                          borderRadius: BorderRadius.circular(16),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                            decoration: BoxDecoration(
                              color: AppColors.surface.withValues(alpha: 0.96),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: AppColors.emerald.withValues(alpha: 0.55), width: 1.3),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.35),
                                  blurRadius: 18,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(colors: [AppColors.emerald, AppColors.cyan]),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Icon(Icons.bolt_rounded, size: 18, color: Colors.black),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        banner.senderLabel,
                                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.emerald),
                                      ),
                                      Text(
                                        banner.title.isNotEmpty ? banner.title : banner.body,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                                      ),
                                      Text(
                                        banner.body,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(Icons.close_rounded, size: 16, color: AppColors.textMuted),
                                  onPressed: () => UpliteService.instance.dismissBanner(),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            AnimatedBuilder(
              animation: TimioService.instance,
              builder: (context, _) {
                if (!TimioService.instance.needsTakeover) {
                  return const SizedBox.shrink();
                }
                return Positioned.fill(
                  child: TimioTakeoverGate(
                    onQuickOpenBook: _openCourseStudioFromGate,
                    onQuickOpenCourse: (course, activeCourses) =>
                        _openCourseStudioFromGate(null, course, activeCourses),
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }

  void _openCourseStudioFromGate(
    DocumentModel? doc,
    CourseModel course,
    List<CourseModel> activeCourses,
  ) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => CourseFocusWorkspaceScreen(
            initialCourse: course,
            activeCourses: activeCourses,
            initialDocument: doc,
          ),
        ),
      );
    });
  }

  // =================== DESKTOP SIDEBAR (Image 2) ===================
  Widget _buildDesktopSidebar() {
    return Container(
      width: 220,
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(right: BorderSide(color: AppColors.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Brand (Click to Check for Updates)
          InkWell(
            onTap: () => _showUpdateCheckerDialog(),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  const ZwananeLogo(size: 26, style: ZwananeLogoStyle.mint),
                  const SizedBox(width: 8),
                  Text(
                    'Zwanane',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.mint.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'v${AppConstants.appVersion}+${AppConstants.appBuildNumber}',
                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.mint),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Assistant for mphatic',
            style: TextStyle(fontSize: 12, color: AppColors.cyan, fontWeight: FontWeight.w500),
          ),
          if (AppConstants.isTestingBuild) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.amber.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: AppColors.amber.withValues(alpha: 0.45)),
              ),
              child: const Text(
                'TEST VERSION · (testing)',
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                  color: AppColors.amber,
                ),
              ),
            ),
          ],

          const SizedBox(height: 28),

          // Nav Items
          _buildSidebarNavItem(0, 'Dashboard', Icons.dashboard_outlined, Icons.dashboard_rounded),
          _buildSidebarNavItem(1, 'NUST Academics', Icons.school_outlined, Icons.school_rounded),
          AnimatedBuilder(
            animation: UpliteService.instance,
            builder: (_, _) => _buildSidebarNavItem(
              2,
              'Uplite',
              Icons.bolt_outlined,
              Icons.bolt_rounded,
              badgeCount: UpliteService.instance.unreadCount,
            ),
          ),
          _buildSidebarNavItem(3, 'Qprint', Icons.print_outlined, Icons.print_rounded),
          _buildSidebarNavItem(4, 'MShare Radar', Icons.share_outlined, Icons.share_rounded),
          _buildSidebarNavItem(5, 'mReceipt', Icons.receipt_long_outlined, Icons.receipt_long_rounded),

          const SizedBox(height: 10),
          InkWell(
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AppReviewScreen()),
              );
            },
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.amber.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.amber.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.star_rounded, size: 15, color: AppColors.amber),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'App Review & Bugs',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 14, color: AppColors.textMuted),
                ],
              ),
            ),
          ),

          const SizedBox(height: 8),
          InkWell(
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const CourseManagementScreen()),
              );
            },
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Icon(Icons.tune_rounded, size: 15, color: AppColors.mint),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Course Settings',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 14, color: AppColors.textMuted),
                ],
              ),
            ),
          ),

          const Spacer(),

          // Check for Updates button on Desktop
          InkWell(
            onTap: () => _showUpdateCheckerDialog(),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Icon(Icons.system_update_alt_rounded, size: 15, color: AppColors.mint),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Check for Updates',
                      style: TextStyle(fontSize: 11, color: AppColors.textPrimary, fontWeight: FontWeight.w600),
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 14, color: AppColors.textMuted),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          // 100% Offline LLM / Mesh indicator — click to open QR Connect & Peer Sync
          InkWell(
            onTap: () => showZwananeMeshSheet(context),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.cardBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: const Row(
                children: [
                  Icon(Icons.qr_code_2_rounded, size: 15, color: AppColors.mint),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Offline Mesh • QR',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.mint),
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 14, color: AppColors.mint),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Exit App Button
          InkWell(
            onTap: () => _confirmExitApp(context),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.error.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.error.withValues(alpha: 0.25)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.power_settings_new_rounded, size: 15, color: AppColors.error),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Exit Zwanane',
                      style: TextStyle(fontSize: 11, color: AppColors.error, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // =================== MOBILE SIDE MENU (DRAWER) ===================
  Widget _buildSideDrawer(BuildContext context, List<PeerDevice> onlinePeers, SyncEngine syncEngine) {
    final identity = DeviceIdentity.instance;
    return Drawer(
      backgroundColor: AppColors.surface,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Drawer Header
            Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 18),
              decoration: BoxDecoration(
                color: AppColors.cardBg,
                border: Border(bottom: BorderSide(color: AppColors.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: AppColors.mint.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.mint.withValues(alpha: 0.25)),
                        ),
                        child: const ZwananeLogo(size: 26, style: ZwananeLogoStyle.mint),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Zwanane',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                                letterSpacing: 0.5,
                              ),
                            ),
                            Text(
                              'Decentralized Mesh OS',
                              style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.close, color: AppColors.textMuted, size: 20),
                        tooltip: 'Close Menu',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  // Device Identity & Version Badge
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              identity.platformName == 'android' ? Icons.phone_android : Icons.laptop_chromebook,
                              size: 16,
                              color: AppColors.mint,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                identity.deviceName,
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.mint.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                AppConstants.displayVersion,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: AppConstants.isTestingBuild
                                      ? AppColors.amber
                                      : AppColors.mint,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Cluster: ${identity.clusterId} • ${identity.platformName.toUpperCase()}',
                          style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Menu Items List
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                children: [
                  // Course & Lecturer Housekeeping Settings
                  _buildDrawerActionTile(
                    icon: Icons.tune_rounded,
                    iconColor: AppColors.mint,
                    title: 'Course Housekeeping',
                    subtitle: 'Manage courses & assign lecturers',
                    badge: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.mint.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'SETTINGS',
                        style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: AppColors.mint),
                      ),
                    ),
                    onTap: () {
                      Navigator.of(context).pop();
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const CourseManagementScreen()),
                      );
                    },
                  ),
                  const SizedBox(height: 8),

                  // Check for Updates (Primary Action requested by user)
                  _buildDrawerActionTile(
                    icon: Icons.system_update_alt_rounded,
                    iconColor: AppColors.mint,
                    title: 'Check for Updates',
                    subtitle: 'Scan mesh peers for new versions',
                    badge: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.mint.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'P2P SCAN',
                        style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: AppColors.mint),
                      ),
                    ),
                    onTap: () {
                      Navigator.of(context).pop();
                      _showUpdateCheckerDialog();
                    },
                  ),
                  const SizedBox(height: 8),

                  // Turbo Scan
                  _buildDrawerActionTile(
                    icon: Icons.radar_rounded,
                    iconColor: AppColors.cyan,
                    title: 'Turbo Mesh Scan',
                    subtitle: 'Find devices rapidly (5Hz broadcast)',
                    onTap: () {
                      DiscoveryService.instance.triggerTurboScan();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Turbo Scan activated — discovering mesh peers...'),
                          duration: Duration(seconds: 2),
                          backgroundColor: AppColors.surfaceElevated,
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 8),

                  // Uplite Proactive Study Messenger
                  AnimatedBuilder(
                    animation: UpliteService.instance,
                    builder: (_, _) {
                      final unread = UpliteService.instance.unreadCount;
                      return _buildDrawerActionTile(
                        icon: Icons.bolt_rounded,
                        iconColor: AppColors.emerald,
                        title: 'Uplite',
                        subtitle: 'Your notes, books & study pulse',
                        badge: unread > 0
                            ? Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppColors.emerald,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '$unread',
                                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.black),
                                ),
                              )
                            : null,
                        onTap: () {
                          Navigator.of(context).pop();
                          AppNavigation.currentTab.value = 2;
                          setState(() => _currentIndex = 2);
                        },
                      );
                    },
                  ),
                  const SizedBox(height: 8),

                  // App Review & Bugs Feedback
                  _buildDrawerActionTile(
                    icon: Icons.star_rounded,
                    iconColor: AppColors.amber,
                    title: 'App Review & Bugs',
                    subtitle: 'Rate Zwanane or report an issue',
                    onTap: () {
                      Navigator.of(context).pop();
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const AppReviewScreen()),
                      );
                    },
                  ),
                  const SizedBox(height: 8),

                  // mReceipt Camera Vault
                  _buildDrawerActionTile(
                    icon: Icons.receipt_long_rounded,
                    iconColor: AppColors.amber,
                    title: 'mReceipt Vault',
                    subtitle: 'Snap, group & share physical receipts',
                    onTap: () {
                      Navigator.of(context).pop();
                      AppNavigation.currentTab.value = 5;
                      setState(() => _currentIndex = 5);
                    },
                  ),
                  const SizedBox(height: 8),

                  // Peer Cluster Dialog
                  _buildDrawerActionTile(
                    icon: Icons.hub_outlined,
                    iconColor: AppColors.okumPurpleLight,
                    title: 'Peer Cluster',
                    subtitle: '${onlinePeers.length} peer(s) online in mesh',
                    onTap: () {
                      Navigator.of(context).pop();
                      _showPeerClusterDialog();
                    },
                  ),
                  const SizedBox(height: 8),

                  // Portability & Seamless Multi-device Info
                  _buildDrawerActionTile(
                    icon: Icons.offline_bolt_outlined,
                    iconColor: AppColors.amber,
                    title: 'Seamless Portability',
                    subtitle: 'Works 100% offline on any new device',
                    onTap: () {
                      Navigator.of(context).pop();
                      _showPortabilityInfoDialog();
                    },
                  ),
                  const SizedBox(height: 8),

                  // Exit Zwanane Action
                  _buildDrawerActionTile(
                    icon: Icons.power_settings_new_rounded,
                    iconColor: AppColors.error,
                    title: 'Exit Zwanane',
                    subtitle: 'Stop background service & close app',
                    onTap: () {
                      Navigator.of(context).pop();
                      _confirmExitApp(context);
                    },
                  ),
                ],
              ),
            ),

            // Footer
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: AppColors.mint,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '100% Offline & Decentralized',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                      ),
                      Text(
                        'Zero cloud • Zero tracking',
                        style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDrawerActionTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    Widget? badge,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: iconColor, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        title,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                      ),
                      if (badge != null) ...[
                        const SizedBox(width: 8),
                        badge,
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: AppColors.textMuted, size: 18),
          ],
        ),
      ),
    );
  }

  Widget _buildSidebarNavItem(
    int index,
    String title,
    IconData icon,
    IconData activeIcon, {
    int badgeCount = 0,
  }) {
    final isSelected = _currentIndex == index;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: () {
          if (index == 0) {
            AppNavigation.focusRoomOpen.value = false;
          } else if (index == 1) {
            // Clicking "NUST Academics" directly in the sidebar opens the main NUST Hub (Timio)
            AppNavigation.nustSubTab.value = 0;
          }
          AppNavigation.currentTab.value = index;
          setState(() => _currentIndex = index);
        },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.surfaceHighlight : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? AppColors.borderGlow : AppColors.borderSubtle,
              width: 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                isSelected ? activeIcon : icon,
                size: 18,
                color: isSelected
                    ? AppColors.okumPurpleLight
                    : (badgeCount > 0 ? AppColors.emerald : AppColors.textSecondary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                    color: isSelected ? AppColors.textPrimary : AppColors.textSecondary,
                  ),
                ),
              ),
              if (badgeCount > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.emerald,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    badgeCount > 9 ? '9+' : '$badgeCount',
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.black),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }


}

class PeerClusterDialog extends StatefulWidget {
  const PeerClusterDialog({super.key});

  @override
  State<PeerClusterDialog> createState() => _PeerClusterDialogState();
}

class _PeerClusterDialogState extends State<PeerClusterDialog> {
  late final TextEditingController _nameController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: DeviceIdentity.instance.deviceName);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final identity = DeviceIdentity.instance;
    final onlinePeers = DiscoveryService.instance.onlinePeers;
    final syncEngine = SyncEngine.instance;

    return AlertDialog(
      backgroundColor: AppColors.surface,
      title: Row(
        children: [
          const ZwananeLogo(size: 22, style: ZwananeLogoStyle.mint),
          const SizedBox(width: 10),
          const Text('Zwanane P2P Mesh', style: TextStyle(fontSize: 16)),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.sync, color: AppColors.mint, size: 20),
            tooltip: 'Sync Now with all peers',
            onPressed: () {
              syncEngine.syncWithAllOnlinePeers();
            },
          ),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'THIS NODE',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.okumPurpleLight),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _nameController,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                            decoration: const InputDecoration(
                              labelText: 'Device Name',
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: () async {
                            final newName = _nameController.text.trim();
                            if (newName.isNotEmpty) {
                              await DeviceIdentity.instance.updateDeviceName(newName);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Device name updated')),
                                );
                              }
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.okumPurple,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          ),
                          child: const Text('Save', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'ID: ${identity.deviceId.substring(0, 16)}... • Platform: ${identity.platformName.toUpperCase()}',
                      style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.cardBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.folder_outlined, color: AppColors.mint, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('STORAGE FOLDER', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: AppColors.mint)),
                                Text('~/Zwanane (notes, library, db)', style: TextStyle(fontSize: 11, color: AppColors.textPrimary)),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.open_in_new, size: 16, color: AppColors.mint),
                            tooltip: 'Open Folder',
                            onPressed: () {
                              final home = Platform.environment['HOME'];
                              if (home != null) {
                                Process.run('xdg-open', ['$home/Zwanane']);
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'CONNECTED PEERS (4-5 DEVICES)',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 8),
              if (onlinePeers.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Center(
                    child: Text(
                      'Searching for your other devices...\nKeep them on the same Wi-Fi or hotspot.',
                      style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else
                ...onlinePeers.map((peer) {
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          peer.platform == 'android' ? Icons.phone_android : Icons.laptop,
                          color: AppColors.mint,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(peer.name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                              Text('${peer.ip}:${peer.port}', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.sync, size: 18, color: AppColors.mint),
                          onPressed: () => syncEngine.syncWithPeer(peer),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

// =================== P2P UPDATE CHECKER DIALOG ===================
class P2PUpdateCheckerDialog extends StatefulWidget {
  const P2PUpdateCheckerDialog({super.key});

  @override
  State<P2PUpdateCheckerDialog> createState() => _P2PUpdateCheckerDialogState();
}

class _P2PUpdateCheckerDialogState extends State<P2PUpdateCheckerDialog> {
  bool _isScanning = false;
  bool _isLoadingPackages = false;
  List<AppUpdateInfo> _localPackages = [];
  Map<String, List<AppUpdateInfo>> _peerPackages = {};
  final Map<String, double> _downloadProgress = {};
  final Map<String, String> _downloadStatus = {};
  final Map<String, bool> _isDownloading = {};
  final Map<String, String> _downloadedFilePaths = {};

  @override
  void initState() {
    super.initState();
    DiscoveryService.instance.addListener(_refresh);
    _scanMeshForUpdates();
  }

  @override
  void dispose() {
    DiscoveryService.instance.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _scanMeshForUpdates() async {
    if (_isLoadingPackages) return;
    setState(() {
      _isLoadingPackages = true;
      _isScanning = true;
    });

    DiscoveryService.instance.triggerTurboScan();

    // 1. Scan local ~/Zwanane/updates/ folder
    final locals = await UpdateManager.instance.getLocalAvailableUpdates();
    final updatesDir = await AppStorage.instance.updatesDir;

    final Map<String, String> paths = {};
    for (final loc in locals) {
      if (loc.localPath != null) {
        paths[loc.fileName] = loc.localPath!;
      }
    }

    // 2. Query each online peer for available updates
    final onlinePeers = DiscoveryService.instance.onlinePeers;
    final Map<String, List<AppUpdateInfo>> peerUpdates = {};

    for (final peer in onlinePeers) {
      final updates = await P2PClient.instance.fetchAvailableUpdates(peer);
      if (updates.isNotEmpty) {
        peerUpdates[peer.id] = updates;
      }
      for (final u in updates) {
        final localFile = File('${updatesDir.path}/${u.fileName}');
        if (await localFile.exists()) {
          paths[u.fileName] = localFile.path;
        }
      }
    }

    if (mounted) {
      setState(() {
        _localPackages = locals;
        _peerPackages = peerUpdates;
        _downloadedFilePaths.addAll(paths);
        _isLoadingPackages = false;
        _isScanning = false;
      });
    }
  }

  Future<void> _downloadUpdate(PeerDevice peer, AppUpdateInfo update) async {
    setState(() {
      _isDownloading[update.fileName] = true;
      _downloadProgress[update.fileName] = 0.0;
      _downloadStatus[update.fileName] = 'Connecting to peer...';
    });

    final file = await P2PClient.instance.downloadUpdateFile(
      peer,
      update,
      onProgress: (progress, received, total, speed) {
        if (mounted) {
          final speedMb = (speed / (1024 * 1024)).toStringAsFixed(1);
          final receivedMb = (received / (1024 * 1024)).toStringAsFixed(1);
          final totalMb = (total / (1024 * 1024)).toStringAsFixed(1);
          setState(() {
            _downloadProgress[update.fileName] = progress;
            _downloadStatus[update.fileName] = '$receivedMb / $totalMb MB ($speedMb MB/s)';
          });
        }
      },
    );

    if (mounted) {
      setState(() {
        _isDownloading[update.fileName] = false;
        if (file != null) {
          _downloadedFilePaths[update.fileName] = file.path;
          _downloadStatus[update.fileName] = 'Ready to install';
        } else {
          _downloadStatus[update.fileName] = 'Download failed';
        }
      });

      if (file != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Downloaded ${update.fileName}! Ready for installation.'),
            backgroundColor: AppColors.success,
          ),
        );
        _scanMeshForUpdates();
      }
    }
  }

  Future<void> _installUpdate(String filePath) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Update file not found on disk'), backgroundColor: AppColors.error),
          );
        }
        return;
      }

      final ext = filePath.toLowerCase();
      if (Platform.isAndroid || ext.endsWith('.apk')) {
        final result = await OpenFilex.open(
          filePath,
          type: 'application/vnd.android.package-archive',
        );
        if (result.type != ResultType.done && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Installation launched: ${result.message}'),
              backgroundColor: AppColors.surfaceElevated,
            ),
          );
        }
      } else {
        await OpenFilex.open(filePath);
      }
    } catch (e) {
      debugPrint('Error triggering update install: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to launch installer: $e'), backgroundColor: AppColors.error),
        );
      }
    }
  }

  Future<void> _openUpdatesFolder() async {
    final dir = await AppStorage.instance.updatesDir;
    if (Platform.isLinux) {
      Process.run('xdg-open', [dir.path]);
    } else {
      OpenFilex.open(dir.path);
    }
  }

  bool _isPeerVersionHigher(String peerVer, int peerBuild, String localVer, int localBuild) {
    return UpdateManager.isVersionHigher(peerVer, peerBuild, localVer, localBuild);
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final onlinePeers = DiscoveryService.instance.onlinePeers;
    final localVer = AppConstants.appVersion;
    final localBuild = AppConstants.appBuildNumber;

    PeerDevice? highestPeer;
    String highestVer = localVer;
    int highestBuild = localBuild;

    for (final peer in onlinePeers) {
      if (_isPeerVersionHigher(peer.appVersion, peer.buildNumber, highestVer, highestBuild)) {
        highestVer = peer.appVersion;
        highestBuild = peer.buildNumber;
        highestPeer = peer;
      }
    }

    final hasVersionUpdate = highestPeer != null;
    final hasPeerPackages = _peerPackages.values.any((list) => list.isNotEmpty);
    final hasNewerLocal = _localPackages.any((p) => UpdateManager.isVersionHigher(p.version, p.buildNumber, localVer, localBuild));
    final hasNewerPeer = _peerPackages.values.expand((l) => l).any((p) => UpdateManager.isVersionHigher(p.version, p.buildNumber, localVer, localBuild));
    final isUpdateAvailable = hasVersionUpdate || hasNewerLocal || hasNewerPeer;

    // Resolve featured update ONLY if strictly newer than this device
    final List<AppUpdateInfo> newerCandidateUpdates = [
      ..._peerPackages.values.expand((l) => l).where((p) => UpdateManager.isVersionHigher(p.version, p.buildNumber, localVer, localBuild)),
      ..._localPackages.where((p) => UpdateManager.isVersionHigher(p.version, p.buildNumber, localVer, localBuild)),
    ];
    newerCandidateUpdates.sort((a, b) => UpdateManager.isVersionHigher(a.version, a.buildNumber, b.version, b.buildNumber) ? -1 : 1);
    final AppUpdateInfo? featuredUpdate = newerCandidateUpdates.isNotEmpty ? newerCandidateUpdates.first : null;

    return Dialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Container(
        width: 520,
        constraints: const BoxConstraints(maxHeight: 700),
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: (isUpdateAvailable || hasPeerPackages ? AppColors.amber : AppColors.mint).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    isUpdateAvailable || hasPeerPackages ? Icons.system_update_rounded : Icons.verified_rounded,
                    color: isUpdateAvailable || hasPeerPackages ? AppColors.amber : AppColors.mint,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'P2P Update & Distribution',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                      ),
                      Text(
                        'Decentralized MShare update distribution',
                        style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close, size: 20, color: AppColors.textMuted),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 16),

            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Local Version Summary Card
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.cardBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Platform.isAndroid ? Icons.phone_android : Icons.laptop_chromebook,
                            size: 20,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text('This Device Version', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Text(
                              'v$localVer+$localBuild',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.mint),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Highlighted Update Banner (Strict: Only when a newer version exists)
                    if (featuredUpdate != null && isUpdateAvailable) ...[
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              AppColors.mint.withValues(alpha: 0.16),
                              AppColors.cyan.withValues(alpha: 0.08),
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.mint.withValues(alpha: 0.45)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: AppColors.mint,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    'UPDATE AVAILABLE',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    featuredUpdate.updateName ?? 'v${featuredUpdate.version}+${featuredUpdate.buildNumber}',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.textPrimary,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            if (featuredUpdate.changelog.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Text(
                                "What was added / changed (Top 3 changes):",
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              ...featuredUpdate.changelog.take(3).toList().asMap().entries.map((entry) {
                                final index = entry.key + 1;
                                final changeText = entry.value;
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        margin: const EdgeInsets.only(top: 2, right: 8),
                                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: AppColors.mint.withValues(alpha: 0.2),
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          '$index',
                                          style: const TextStyle(
                                            fontSize: 9,
                                            fontWeight: FontWeight.bold,
                                            color: AppColors.mint,
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        child: Text(
                                          changeText,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: AppColors.textPrimary,
                                            height: 1.3,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ] else ...[
                      // System Up to Date Card
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.cardBg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.mint.withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: AppColors.mint.withValues(alpha: 0.15),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.check_circle_outline, color: AppColors.mint, size: 20),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'You are on the latest version',
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'v$localVer+$localBuild is up to date. Mesh seeds are broadcasting this version.',
                                    style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    // Available Packages from Mesh Peers (DOWNLOAD ON DEMAND VIA MSHARE)
                    if (hasPeerPackages) ...[
                      const Text(
                        'AVAILABLE PACKAGES IN MESH (DOWNLOAD ON DEMAND)',
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.mint, letterSpacing: 0.5),
                      ),
                      const SizedBox(height: 8),
                      ..._peerPackages.entries.expand((entry) {
                        final peerId = entry.key;
                        final packages = entry.value;
                        final peer = onlinePeers.firstWhere((p) => p.id == peerId, orElse: () => PeerDevice(
                          id: peerId,
                          name: 'Mesh Peer',
                          platform: 'unknown',
                          ip: '127.0.0.1',
                          port: 41821,
                          clusterId: '',
                          lastSeen: DateTime.now(),
                        ));

                        return packages.map((pkg) {
                          final isDownloading = _isDownloading[pkg.fileName] ?? false;
                          final progress = _downloadProgress[pkg.fileName] ?? 0.0;
                          final statusText = _downloadStatus[pkg.fileName] ?? '';
                          final localPath = _downloadedFilePaths[pkg.fileName];
                          final isReadyToInstall = localPath != null && File(localPath).existsSync();

                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isReadyToInstall ? AppColors.mint : AppColors.border,
                                width: isReadyToInstall ? 1.5 : 1.0,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(7),
                                      decoration: BoxDecoration(
                                        color: (isReadyToInstall ? AppColors.mint : AppColors.amber).withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Icon(
                                        pkg.platform == 'android' ? Icons.android_rounded : Icons.computer_rounded,
                                        color: isReadyToInstall ? AppColors.mint : AppColors.amber,
                                        size: 20,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            pkg.fileName,
                                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'From ${peer.name} (${peer.ip}) • ${_formatBytes(pkg.fileSize)}',
                                            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppColors.cardBg,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        'v${pkg.version}+${pkg.buildNumber}',
                                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.mint),
                                      ),
                                    ),
                                  ],
                                ),
                                if (pkg.updateName != null && pkg.updateName!.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: AppColors.cyan.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: AppColors.cyan.withValues(alpha: 0.3)),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.new_releases_outlined, size: 13, color: AppColors.cyan),
                                        const SizedBox(width: 5),
                                        Text(
                                          pkg.updateName!,
                                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.cyan),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                                if (pkg.changelog.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: AppColors.cardBg,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        ...pkg.changelog.asMap().entries.map((e) => Padding(
                                          padding: const EdgeInsets.only(bottom: 2),
                                          child: Row(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text('${e.key + 1}- ', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.mint)),
                                              Expanded(
                                                child: Text(
                                                  e.value,
                                                  style: TextStyle(fontSize: 11, color: AppColors.textPrimary, height: 1.2),
                                                ),
                                              ),
                                            ],
                                          ),
                                        )),
                                      ],
                                    ),
                                  ),
                                ],
                                if (isDownloading) ...[
                                  const SizedBox(height: 10),
                                  LinearProgressIndicator(
                                    value: progress > 0 ? progress : null,
                                    backgroundColor: AppColors.cardBg,
                                    color: AppColors.mint,
                                    minHeight: 6,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    statusText,
                                    style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                                  ),
                                ],
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    if (isReadyToInstall) ...[
                                      Expanded(
                                        child: ElevatedButton.icon(
                                          onPressed: () => _installUpdate(localPath),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: AppColors.mint,
                                            foregroundColor: AppColors.background,
                                            padding: const EdgeInsets.symmetric(vertical: 10),
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                          ),
                                          icon: const Icon(Icons.system_update_alt_rounded, size: 16),
                                          label: const Text('Install Update Now', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      IconButton(
                                        icon: Icon(Icons.refresh, size: 18, color: AppColors.textMuted),
                                        tooltip: 'Re-download',
                                        onPressed: () => _downloadUpdate(peer, pkg),
                                      ),
                                    ] else ...[
                                      Expanded(
                                        child: ElevatedButton.icon(
                                          onPressed: isDownloading ? null : () => _downloadUpdate(peer, pkg),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: AppColors.surfaceHighlight,
                                            foregroundColor: AppColors.mint,
                                            padding: const EdgeInsets.symmetric(vertical: 10),
                                            shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(8),
                                              side: const BorderSide(color: AppColors.mint),
                                            ),
                                          ),
                                          icon: const Icon(Icons.download_rounded, size: 16),
                                          label: Text(
                                            isDownloading ? 'Downloading...' : (pkg.platform == 'android' ? 'Download APK (via MShare)' : 'Download via MShare'),
                                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          );
                        });
                      }),
                      const SizedBox(height: 10),
                    ],

                    // Local Hosted Packages (Seeds for mesh)
                    if (_localPackages.isNotEmpty) ...[
                      Row(
                        children: [
                          Text(
                            'HOSTED ON THIS DEVICE (MESH SEED)',
                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textSecondary, letterSpacing: 0.5),
                          ),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: _openUpdatesFolder,
                            icon: const Icon(Icons.folder_open, size: 14, color: AppColors.mint),
                            label: const Text('Updates Folder', style: TextStyle(fontSize: 11, color: AppColors.mint)),
                            style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ..._localPackages.map((pkg) {
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: AppColors.cardBg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    pkg.platform == 'android' ? Icons.android : Icons.laptop,
                                    size: 18,
                                    color: AppColors.mint,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                pkg.fileName,
                                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            if (pkg.updateName != null && pkg.updateName!.isNotEmpty) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: AppColors.mint.withValues(alpha: 0.15),
                                                  borderRadius: BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  pkg.updateName!,
                                                  style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: AppColors.mint),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        Text(
                                          '${_formatBytes(pkg.fileSize)} • v${pkg.version}+${pkg.buildNumber}',
                                          style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (pkg.localPath != null)
                                    OutlinedButton(
                                      onPressed: () => _installUpdate(pkg.localPath!),
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                        side: const BorderSide(color: AppColors.mint),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                      ),
                                      child: const Text('Install', style: TextStyle(fontSize: 11, color: AppColors.mint)),
                                    ),
                                ],
                              ),
                              if (pkg.changelog.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceElevated,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      ...pkg.changelog.asMap().entries.map((e) => Padding(
                                        padding: const EdgeInsets.only(bottom: 2),
                                        child: Row(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text('${e.key + 1}- ', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.mint)),
                                            Expanded(
                                              child: Text(
                                                e.value,
                                                style: TextStyle(fontSize: 11, color: AppColors.textPrimary, height: 1.2),
                                              ),
                                            ),
                                          ],
                                        ),
                                      )),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      }),
                      const SizedBox(height: 12),
                    ],

                    // Peers Version Table
                    if (onlinePeers.isEmpty) ...[
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          children: [
                            Icon(Icons.wifi_find_rounded, color: AppColors.textMuted, size: 36),
                            SizedBox(height: 8),
                            Text(
                              'No Local Peers Online',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                            ),
                            SizedBox(height: 6),
                            Text(
                              'Zwanane does not rely on central cloud servers. Version checks scan available peers broadcasting on your local Wi-Fi or hotspot. Connect another device to check against its version.',
                              style: TextStyle(fontSize: 12, color: AppColors.textMuted, height: 1.4),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ] else ...[
                      Text(
                        'CLUSTER PEERS BROADCASTED VERSIONS',
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textMuted, letterSpacing: 0.5),
                      ),
                      const SizedBox(height: 8),
                      ...onlinePeers.map((p) {
                        final isPeerNewer = _isPeerVersionHigher(p.appVersion, p.buildNumber, localVer, localBuild);
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceElevated,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            children: [
                              Icon(p.platform == 'android' ? Icons.phone_android : Icons.laptop, size: 16, color: AppColors.textMuted),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${p.name} (${p.ip})',
                                  style: TextStyle(fontSize: 11, color: AppColors.textPrimary),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: isPeerNewer ? AppColors.amber.withValues(alpha: 0.2) : AppColors.cardBg,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  'v${p.appVersion}+${p.buildNumber}',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: isPeerNewer ? AppColors.amber : AppColors.textMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // Action Buttons
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isScanning ? null : _scanMeshForUpdates,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      side: BorderSide(color: AppColors.border),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: _isScanning
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.mint),
                          )
                        : const Icon(Icons.radar, size: 16, color: AppColors.mint),
                    label: Text(
                      _isScanning ? 'Scanning...' : 'Turbo Scan',
                      style: TextStyle(fontSize: 12, color: AppColors.textPrimary),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(context),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.mint,
                      foregroundColor: AppColors.background,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Text('Done', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// =================== PORTABILITY INFO DIALOG ===================
class PortabilityInfoDialog extends StatelessWidget {
  const PortabilityInfoDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Container(
        width: 480,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.mint.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.offline_bolt_rounded, color: AppColors.mint, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Device Portability',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                      ),
                      Text(
                        'Zero cloud • 100% Autonomous',
                        style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close, size: 20, color: AppColors.textMuted),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _buildFeatureRow(
              Icons.phonelink_setup_rounded,
              'Instant Autonomous Setup',
              'When installed on any new device (phone or PC), Zwanane auto-generates a unique device UUID and initializes a local SQLite WAL database with zero login required.',
            ),
            const SizedBox(height: 12),
            _buildFeatureRow(
              Icons.cell_tower_rounded,
              'Zero-Config Mesh Discovery',
              'Devices automatically discover each other over UDP broadcast/multicast (port 41820) without needing an active internet connection or router configuration.',
            ),
            const SizedBox(height: 12),
            _buildFeatureRow(
              Icons.folder_copy_rounded,
              'Local Storage & Cross-Device Sync',
              'All notes, documents, and library materials are stored locally on the device file system and synced peer-to-peer at full Wi-Fi speed.',
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: () => Navigator.pop(context),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.mint,
                foregroundColor: AppColors.background,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text('Got It', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _buildFeatureRow(IconData icon, String title, String desc) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: AppColors.mint, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
              const SizedBox(height: 2),
              Text(desc, style: TextStyle(fontSize: 11, color: AppColors.textMuted, height: 1.3)),
            ],
          ),
        ),
      ],
    );
  }
}
