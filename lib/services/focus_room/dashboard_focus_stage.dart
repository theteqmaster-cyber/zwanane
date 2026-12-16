import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/database/database_helper.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/p2p/sync_engine.dart';
import '../../core/theme/theme.dart';
import '../okum/okum_screen.dart';
import 'focus_room_hub_screen.dart';

/// Two-floor vertical curtain stage for Tab 0:
/// - Ground Floor (default): Normal Okum Dashboard.
/// - Hidden Upstairs Floor: Focus Room Lobby tucked directly above the viewport.
///
/// Smooth multi-input transitions:
/// - Mouse wheel (`PointerScrollEvent`), Linux/macOS precision trackpad
///   (`PointerPanZoomUpdateEvent`), touch overscroll (`ScrollNotification`),
///   AND subtle interactive top/bottom edge pull grips (click or drag).
/// - Live curtain peek follows pull progress directly with forgiving commit
///   thresholds and a brief post-transition inertia cooldown so momentum never
///   bounces the curtain back accidentally.
class DashboardFocusStage extends StatefulWidget {
  const DashboardFocusStage({super.key});

  @override
  State<DashboardFocusStage> createState() => _DashboardFocusStageState();
}

class _DashboardFocusStageState extends State<DashboardFocusStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _curtainController;
  final ScrollController _dashboardScrollController = ScrollController();
  final ScrollController _focusScrollController = ScrollController();

  double _pullDownProgress = 0.0; // 0..1 while pulling from Dashboard top
  double _raiseUpProgress = 0.0; // 0..1 while scrolling/dragging from Focus Room bottom
  Timer? _gestureDecayTimer;
  DateTime? _cooldownUntil;
  bool _isRoomOpen = false;
  bool _hoverTopGrip = false;
  bool _hoverBottomGrip = false;

  // Forgiving, responsive thresholds tuned for mouse wheel, trackpad & touch
  static const double _wheelTriggerPixels = 95.0;
  static const double _wheelCommitThreshold = 0.55;
  static const double _touchTriggerPixels = 56.0;
  static const double _releaseCommitThreshold = 0.42;
  static const double _handleDragPixels = 64.0;
  static const Duration _transitionCooldown = Duration(milliseconds: 420);

  @override
  void initState() {
    super.initState();
    _isRoomOpen = AppNavigation.focusRoomOpen.value;
    _curtainController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      value: _isRoomOpen ? 1.0 : 0.0,
    );
    AppNavigation.focusRoomOpen.addListener(_onExternalToggle);
  }

  @override
  void dispose() {
    _gestureDecayTimer?.cancel();
    AppNavigation.focusRoomOpen.removeListener(_onExternalToggle);
    _curtainController.dispose();
    _dashboardScrollController.dispose();
    _focusScrollController.dispose();
    super.dispose();
  }

  bool get _inCooldown {
    final until = _cooldownUntil;
    return until != null && DateTime.now().isBefore(until);
  }

  bool get _dashboardAtTop =>
      !_dashboardScrollController.hasClients ||
      _dashboardScrollController.offset <= 1.5;

  bool get _focusAtBottom =>
      !_focusScrollController.hasClients ||
      _focusScrollController.offset >=
          (_focusScrollController.position.maxScrollExtent - 2.5);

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
    _gestureDecayTimer?.cancel();
    _cooldownUntil = DateTime.now().add(_transitionCooldown);
    final startValue = (_curtainController.value + (_pullDownProgress * 0.28))
        .clamp(0.0, 1.0);
    _curtainController.value = startValue;

    setState(() {
      _isRoomOpen = true;
      _pullDownProgress = 0.0;
      _raiseUpProgress = 0.0;
      _hoverTopGrip = false;
    });

    if (_focusScrollController.hasClients && _focusScrollController.offset > 0) {
      _focusScrollController.jumpTo(0.0);
    }

    if (!fromNotifier && !AppNavigation.focusRoomOpen.value) {
      AppNavigation.focusRoomOpen.value = true;
    }

    _curtainController.animateTo(
      1.0,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );

    // Track Focus Room open (60s debounced, zero schema change, P2P synced)
    final recorded = await DatabaseHelper.instance.recordFocusRoomOpen();
    if (recorded) {
      SyncEngine.instance.triggerQuickSync();
    }
  }

  void _closeFocusRoom({bool fromNotifier = false}) {
    _gestureDecayTimer?.cancel();
    _cooldownUntil = DateTime.now().add(_transitionCooldown);
    final startValue = (_curtainController.value - (_raiseUpProgress * 0.28))
        .clamp(0.0, 1.0);
    _curtainController.value = startValue;

    setState(() {
      _isRoomOpen = false;
      _pullDownProgress = 0.0;
      _raiseUpProgress = 0.0;
      _hoverBottomGrip = false;
    });

    if (!fromNotifier && AppNavigation.focusRoomOpen.value) {
      AppNavigation.focusRoomOpen.value = false;
    }

    _curtainController.animateTo(
      0.0,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  void _scheduleDecay() {
    _gestureDecayTimer?.cancel();
    _gestureDecayTimer = Timer(const Duration(milliseconds: 1100), () {
      if (!mounted) return;
      if (_pullDownProgress > 0 || _raiseUpProgress > 0) {
        setState(() {
          _pullDownProgress = 0.0;
          _raiseUpProgress = 0.0;
        });
      }
    });
  }

  // Handles Desktop mouse wheel / X11 trackpad PointerScrollEvent at scroll edges
  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (_curtainController.isAnimating || _inCooldown) return;

    final dy = event.scrollDelta.dy;
    if (dy.abs() < 0.5) return;

    if (!_isRoomOpen) {
      // On Normal Dashboard: scrolling UP (dy < 0) while at top opens Focus Room
      if (_dashboardAtTop && dy < 0) {
        final next =
            (_pullDownProgress + (-dy / _wheelTriggerPixels)).clamp(0.0, 1.0);
        if (next >= _wheelCommitThreshold) {
          _openFocusRoom();
        } else {
          setState(() => _pullDownProgress = next);
          _scheduleDecay();
        }
      } else if (_pullDownProgress > 0 && dy > 0) {
        setState(() => _pullDownProgress = 0.0);
      }
    } else {
      // In Focus Room Lobby: scrolling DOWN (dy > 0) while at bottom raises Dashboard
      if (_focusAtBottom && dy > 0) {
        final next =
            (_raiseUpProgress + (dy / _wheelTriggerPixels)).clamp(0.0, 1.0);
        if (next >= _wheelCommitThreshold) {
          _closeFocusRoom();
        } else {
          setState(() => _raiseUpProgress = next);
          _scheduleDecay();
        }
      } else if (_raiseUpProgress > 0 && dy < 0) {
        setState(() => _raiseUpProgress = 0.0);
      }
    }
  }

  // Handles precision two-finger trackpad gestures on Linux/macOS laptops
  void _handlePanZoomUpdate(PointerPanZoomUpdateEvent event) {
    if (_curtainController.isAnimating || _inCooldown) return;
    final dy = event.panDelta.dy;
    if (dy.abs() < 0.5) return;

    if (!_isRoomOpen) {
      // Two fingers sliding down (dy > 0) while at top pulls Focus Room down
      if (_dashboardAtTop && dy > 0) {
        final next =
            (_pullDownProgress + (dy / _wheelTriggerPixels)).clamp(0.0, 1.0);
        if (next >= 0.85) {
          _openFocusRoom();
        } else {
          setState(() => _pullDownProgress = next);
          _scheduleDecay();
        }
      } else if (_pullDownProgress > 0 && dy < 0) {
        setState(() {
          _pullDownProgress =
              (_pullDownProgress + (dy / _wheelTriggerPixels)).clamp(0.0, 1.0);
        });
      }
    } else {
      // Two fingers sliding up (dy < 0) while at bottom raises Dashboard
      if (_focusAtBottom && dy < 0) {
        final next =
            (_raiseUpProgress + (-dy / _wheelTriggerPixels)).clamp(0.0, 1.0);
        if (next >= 0.85) {
          _closeFocusRoom();
        } else {
          setState(() => _raiseUpProgress = next);
          _scheduleDecay();
        }
      } else if (_raiseUpProgress > 0 && dy > 0) {
        setState(() {
          _raiseUpProgress =
              (_raiseUpProgress - (dy / _wheelTriggerPixels)).clamp(0.0, 1.0);
        });
      }
    }
  }

  void _handlePanZoomEnd(PointerPanZoomEndEvent event) {
    if (_curtainController.isAnimating || _inCooldown) return;
    if (!_isRoomOpen) {
      if (_pullDownProgress >= _releaseCommitThreshold) {
        _openFocusRoom();
      } else if (_pullDownProgress > 0) {
        setState(() => _pullDownProgress = 0.0);
      }
    } else {
      if (_raiseUpProgress >= _releaseCommitThreshold) {
        _closeFocusRoom();
      } else if (_raiseUpProgress > 0) {
        setState(() => _raiseUpProgress = 0.0);
      }
    }
  }

  // Handles touch / drag overscroll on Mobile & Desktop
  bool _handleDashboardScrollNotification(ScrollNotification notification) {
    if (_isRoomOpen || _curtainController.isAnimating || _inCooldown) {
      return false;
    }
    if (notification.metrics.axis != Axis.vertical) return false;

    if (notification is ScrollUpdateNotification) {
      final px = notification.metrics.pixels;
      if (px < -3.0) {
        final next = ((-px) / _touchTriggerPixels).clamp(0.0, 1.0);
        if (next >= 1.0) {
          _openFocusRoom();
        } else if ((next - _pullDownProgress).abs() > 0.01) {
          setState(() => _pullDownProgress = next);
        }
      } else if (_pullDownProgress > 0 && px >= 0) {
        setState(() => _pullDownProgress = 0.0);
      }
    } else if (notification is OverscrollNotification) {
      if (notification.overscroll < 0 && notification.metrics.pixels <= 1.0) {
        final next =
            (_pullDownProgress + (-notification.overscroll / _touchTriggerPixels))
                .clamp(0.0, 1.0);
        if (next >= 1.0) {
          _openFocusRoom();
        } else {
          setState(() => _pullDownProgress = next);
        }
      }
    } else if (notification is ScrollEndNotification) {
      if (_pullDownProgress >= _releaseCommitThreshold) {
        _openFocusRoom();
      } else if (_pullDownProgress > 0) {
        setState(() => _pullDownProgress = 0.0);
      }
    }
    return false;
  }

  bool _handleFocusScrollNotification(ScrollNotification notification) {
    if (!_isRoomOpen || _curtainController.isAnimating || _inCooldown) {
      return false;
    }
    if (notification.metrics.axis != Axis.vertical) return false;

    final maxExtent = notification.metrics.maxScrollExtent;
    if (notification is ScrollUpdateNotification) {
      final overBottom = notification.metrics.pixels - maxExtent;
      if (overBottom > 3.0) {
        final next = (overBottom / _touchTriggerPixels).clamp(0.0, 1.0);
        if (next >= 1.0) {
          _closeFocusRoom();
        } else if ((next - _raiseUpProgress).abs() > 0.01) {
          setState(() => _raiseUpProgress = next);
        }
      } else if (_raiseUpProgress > 0 && overBottom <= 0) {
        setState(() => _raiseUpProgress = 0.0);
      }
    } else if (notification is OverscrollNotification) {
      if (notification.overscroll > 0 &&
          notification.metrics.pixels >= maxExtent - 2.0) {
        final next =
            (_raiseUpProgress + (notification.overscroll / _touchTriggerPixels))
                .clamp(0.0, 1.0);
        if (next >= 1.0) {
          _closeFocusRoom();
        } else {
          setState(() => _raiseUpProgress = next);
        }
      }
    } else if (notification is ScrollEndNotification) {
      if (_raiseUpProgress >= _releaseCommitThreshold) {
        _closeFocusRoom();
      } else if (_raiseUpProgress > 0) {
        setState(() => _raiseUpProgress = 0.0);
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: _handlePointerSignal,
      onPointerPanZoomUpdate: _handlePanZoomUpdate,
      onPointerPanZoomEnd: _handlePanZoomEnd,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final h = constraints.maxHeight;
          return AnimatedBuilder(
            animation: _curtainController,
            builder: (context, _) {
              final rawT = _curtainController.value;
              final peekDelta = !_isRoomOpen
                  ? (_pullDownProgress * 0.24)
                  : -(_raiseUpProgress * 0.24);
              final effectiveT = (rawT + peekDelta).clamp(0.0, 1.0);

              return ClipRect(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // FLOOR 1 (Ground Floor): Normal Okum Dashboard (kept alive via Offstage)
                    Offstage(
                      offstage: effectiveT >= 0.995,
                      child: Transform.translate(
                        offset: Offset(0, effectiveT * h),
                        child: Opacity(
                          opacity: (1.0 - (effectiveT * 0.30)).clamp(0.0, 1.0),
                          child: NotificationListener<ScrollNotification>(
                            onNotification: _handleDashboardScrollNotification,
                            child: OkumScreen(
                              scrollController: _dashboardScrollController,
                            ),
                          ),
                        ),
                      ),
                    ),

                    // FLOOR 0 (Hidden Upstairs): Focus Room Lobby — live-peeks as you pull!
                    if (effectiveT > 0.005)
                      Transform.translate(
                        offset: Offset(0, (effectiveT - 1.0) * h),
                        child: NotificationListener<ScrollNotification>(
                          onNotification: _handleFocusScrollNotification,
                          child: FocusRoomHubScreen(
                            scrollController: _focusScrollController,
                            onRaiseDashboard: _closeFocusRoom,
                          ),
                        ),
                      ),

                    // Subtle top-edge pull grip on Normal Dashboard (drag down or tap to enter)
                    if (!_isRoomOpen && !_curtainController.isAnimating)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: _buildTopPullHandle(),
                        ),
                      ),

                    // Always-reachable bottom pull grip in Focus Room (drag up or tap to exit)
                    if (_isRoomOpen && !_curtainController.isAnimating)
                      Positioned(
                        bottom: 8,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: _buildBottomRaiseHandle(),
                        ),
                      ),

                    // Calm elastic top reveal cue ONLY while actively pulling down
                    if (!_isRoomOpen && _pullDownProgress > 0.04)
                      Positioned(
                        top: 22,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          child: Center(
                            child: _buildPullIndicatorPill(
                              progress: _pullDownProgress,
                              icon: Icons.spa_rounded,
                              readyLabel: 'Release to enter Focus Room',
                              pullLabel: 'Pull / scroll up for Focus Room',
                              accent: AppColors.mint,
                            ),
                          ),
                        ),
                      ),

                    // Calm elastic bottom reveal cue ONLY while actively raising Dashboard
                    if (_isRoomOpen && _raiseUpProgress > 0.04)
                      Positioned(
                        bottom: 48,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          child: Center(
                            child: _buildPullIndicatorPill(
                              progress: _raiseUpProgress,
                              icon: Icons.keyboard_arrow_up_rounded,
                              readyLabel: 'Release to raise Dashboard',
                              pullLabel: 'Keep pulling up for Dashboard',
                              accent: AppColors.okumPurpleLight,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildTopPullHandle() {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hoverTopGrip = true),
      onExit: (_) => setState(() => _hoverTopGrip = false),
      child: GestureDetector(
        key: const Key('dashboard_top_focus_pull_handle'),
        behavior: HitTestBehavior.opaque,
        onTap: _openFocusRoom,
        onVerticalDragUpdate: (details) {
          final dy = details.delta.dy;
          if (dy > 0 || _pullDownProgress > 0) {
            final next =
                (_pullDownProgress + (dy / _handleDragPixels)).clamp(0.0, 1.0);
            if (next >= 1.0) {
              _openFocusRoom();
            } else {
              setState(() => _pullDownProgress = next);
            }
          }
        },
        onVerticalDragEnd: (details) {
          final vel = details.primaryVelocity ?? 0.0;
          if (_pullDownProgress >= _releaseCommitThreshold || vel > 260) {
            _openFocusRoom();
          } else {
            setState(() => _pullDownProgress = 0.0);
          }
        },
        child: Tooltip(
          message: 'Drag down or click to open Focus Room',
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.symmetric(
              horizontal: _hoverTopGrip ? 14 : 26,
              vertical: _hoverTopGrip ? 5 : 6,
            ),
            decoration: BoxDecoration(
              color: _hoverTopGrip
                  ? AppColors.surface.withValues(alpha: 0.92)
                  : Colors.transparent,
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(12),
              ),
              border: _hoverTopGrip
                  ? Border(
                      left: BorderSide(color: AppColors.mint.withValues(alpha: 0.4)),
                      right: BorderSide(color: AppColors.mint.withValues(alpha: 0.4)),
                      bottom: BorderSide(color: AppColors.mint.withValues(alpha: 0.4)),
                    )
                  : null,
            ),
            child: _hoverTopGrip
                ? const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.spa_rounded, size: 12, color: AppColors.mint),
                      SizedBox(width: 5),
                      Text(
                        'Focus Room',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.mint,
                        ),
                      ),
                      SizedBox(width: 3),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 13,
                        color: AppColors.mint,
                      ),
                    ],
                  )
                : Container(
                    width: 44,
                    height: 3.5,
                    decoration: BoxDecoration(
                      color: AppColors.mint.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomRaiseHandle() {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hoverBottomGrip = true),
      onExit: (_) => setState(() => _hoverBottomGrip = false),
      child: GestureDetector(
        key: const Key('focus_room_bottom_raise_handle'),
        behavior: HitTestBehavior.opaque,
        onTap: _closeFocusRoom,
        onVerticalDragUpdate: (details) {
          final dy = details.delta.dy;
          if (dy < 0 || _raiseUpProgress > 0) {
            final next =
                (_raiseUpProgress + (-dy / _handleDragPixels)).clamp(0.0, 1.0);
            if (next >= 1.0) {
              _closeFocusRoom();
            } else {
              setState(() => _raiseUpProgress = next);
            }
          }
        },
        onVerticalDragEnd: (details) {
          final vel = details.primaryVelocity ?? 0.0;
          if (_raiseUpProgress >= _releaseCommitThreshold || vel < -260) {
            _closeFocusRoom();
          } else {
            setState(() => _raiseUpProgress = 0.0);
          }
        },
        child: Tooltip(
          message: 'Drag up or click to return to Dashboard',
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.surface.withValues(
                alpha: _hoverBottomGrip ? 0.96 : 0.82,
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: _hoverBottomGrip
                    ? AppColors.okumPurpleLight.withValues(alpha: 0.65)
                    : AppColors.borderSubtle,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.16),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.keyboard_arrow_up_rounded,
                  size: 15,
                  color: _hoverBottomGrip
                      ? AppColors.okumPurpleLight
                      : AppColors.textSecondary,
                ),
                const SizedBox(width: 4),
                Text(
                  'Dashboard',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: _hoverBottomGrip
                        ? AppColors.okumPurpleLight
                        : AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPullIndicatorPill({
    required double progress,
    required IconData icon,
    required String readyLabel,
    required String pullLabel,
    required Color accent,
  }) {
    final isReady = progress >= _releaseCommitThreshold;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 100),
      opacity: (progress * 1.6).clamp(0.0, 1.0),
      child: FrostedGlass(
        useBlur: false,
        borderRadius: BorderRadius.circular(18),
        color: AppColors.surface.withValues(alpha: 0.94),
        border: Border.all(
          color: accent.withValues(alpha: isReady ? 0.8 : 0.4),
          width: isReady ? 1.4 : 1.0,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: accent),
                const SizedBox(width: 7),
                Text(
                  isReady ? readyLabel : pullLabel,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: isReady ? accent : AppColors.textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            SizedBox(
              width: 170,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 3,
                  backgroundColor: AppColors.surfaceElevated,
                  color: accent,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
