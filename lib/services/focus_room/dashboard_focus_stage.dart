import 'package:flutter/material.dart';

import '../../core/database/database_helper.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/p2p/sync_engine.dart';
import '../okum/okum_screen.dart';
import 'focus_room_hub_screen.dart';

/// Clean two-view stage for Tab 0:
/// - Default view: Normal Okum Dashboard.
/// - Focus Room view: Opened explicitly via buttons (Dashboard `Focus Room` pill
///   beside `Notes` & `Ulwazi Focus`, NUST Focus icon, All Courses, etc.) and
///   closed explicitly via the header `Dashboard` button or `AppNavigation.toHome`.
///
/// All top/bottom scroll-pull and slide-drag enter/exit gestures are disabled
/// so normal scrolling never triggers accidental room switches.
class DashboardFocusStage extends StatefulWidget {
  const DashboardFocusStage({super.key});

  @override
  State<DashboardFocusStage> createState() => _DashboardFocusStageState();
}

class _DashboardFocusStageState extends State<DashboardFocusStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _stageController;
  final ScrollController _dashboardScrollController = ScrollController();
  final ScrollController _focusScrollController = ScrollController();

  bool _isRoomOpen = false;

  @override
  void initState() {
    super.initState();
    _isRoomOpen = AppNavigation.focusRoomOpen.value;
    _stageController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: _isRoomOpen ? 1.0 : 0.0,
    );
    AppNavigation.focusRoomOpen.addListener(_onExternalToggle);
  }

  @override
  void dispose() {
    AppNavigation.focusRoomOpen.removeListener(_onExternalToggle);
    _stageController.dispose();
    _dashboardScrollController.dispose();
    _focusScrollController.dispose();
    super.dispose();
  }

  void _onExternalToggle() {
    final target = AppNavigation.focusRoomOpen.value;
    if (target == _isRoomOpen) return;
    if (target) {
      _openFocusRoom(fromNotifier: true);
    } else {
      _closeFocusRoom(fromNotifier: true);
    }
  }

  Future<void> _openFocusRoom({bool fromNotifier = false}) async {
    setState(() => _isRoomOpen = true);

    if (_focusScrollController.hasClients && _focusScrollController.offset > 0) {
      _focusScrollController.jumpTo(0.0);
    }

    if (!fromNotifier && !AppNavigation.focusRoomOpen.value) {
      AppNavigation.focusRoomOpen.value = true;
    }

    _stageController.animateTo(
      1.0,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );

    // Track Focus Room open (60s debounced, zero schema change, P2P synced)
    final recorded = await DatabaseHelper.instance.recordFocusRoomOpen();
    if (recorded) {
      SyncEngine.instance.triggerQuickSync();
    }
  }

  void _closeFocusRoom({bool fromNotifier = false}) {
    setState(() => _isRoomOpen = false);

    if (!fromNotifier && AppNavigation.focusRoomOpen.value) {
      AppNavigation.focusRoomOpen.value = false;
    }

    _stageController.animateTo(
      0.0,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _stageController,
      builder: (context, _) {
        final t = _stageController.value;
        final curvedT = Curves.easeOutCubic.transform(t);

        return ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Normal Okum Dashboard (kept alive via Offstage when Focus Room is open)
              Offstage(
                offstage: t >= 0.995,
                child: Opacity(
                  opacity: (1.0 - curvedT).clamp(0.0, 1.0),
                  child: OkumScreen(
                    scrollController: _dashboardScrollController,
                  ),
                ),
              ),

              // Focus Room Lobby (smooth fade + gentle rise on button entry only)
              if (t > 0.005)
                Opacity(
                  opacity: curvedT.clamp(0.0, 1.0),
                  child: Transform.translate(
                    offset: Offset(0, (1.0 - curvedT) * 14),
                    child: FocusRoomHubScreen(
                      scrollController: _focusScrollController,
                      onRaiseDashboard: _closeFocusRoom,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
