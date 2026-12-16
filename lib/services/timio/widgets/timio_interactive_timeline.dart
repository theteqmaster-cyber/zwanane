import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../core/models/timio_model.dart';
import '../../../core/theme/theme.dart';
import 'timio_timeline_math.dart';

enum _DragMode { none, move, resizeStart, resizeEnd }

/// Interactive 48-hour visual timeline object for Timio.
/// - Large screens (`width >= 850px`): Slides horizontally Left → Right.
/// - Small screens (`width < 850px`): Slides vertically Top → Bottom.
///
/// Direct Manipulation:
/// - Click/tap open timeline space to add a 1-hour block (default) at that exact time.
/// - Drag blocks along the timeline to reschedule effortlessly (15-min snap + 48h cap).
/// - Drag start/end block edges to change duration (default 1h, min 15m).
/// - Clear live `NOW` beacon + 48h horizon wall + `Jump to Now` + zoom presets.
class TimioInteractiveTimeline extends StatefulWidget {
  final List<TimioBlock> blocks;
  final DateTime now;
  final int horizonHours;
  final void Function(DateTime start, DateTime end) onCreateBlockAt;
  final void Function(TimioBlock block) onTapBlock;
  final Future<void> Function(
    TimioBlock block,
    DateTime newStart,
    DateTime newEnd,
  ) onCommitBlockTime;
  final void Function(TimioBlock block) onMarkDone;

  const TimioInteractiveTimeline({
    super.key,
    required this.blocks,
    required this.now,
    required this.horizonHours,
    required this.onCreateBlockAt,
    required this.onTapBlock,
    required this.onCommitBlockTime,
    required this.onMarkDone,
  });

  @override
  State<TimioInteractiveTimeline> createState() =>
      _TimioInteractiveTimelineState();
}

class _TimioInteractiveTimelineState extends State<TimioInteractiveTimeline> {
  final ScrollController _scrollController = ScrollController();

  // Zoom levels (0 = Compact, 1 = Default, 2 = Detailed)
  int _zoomIndex = 1;
  static const List<double> _desktopPxPerHour = [92.0, 132.0, 184.0];
  static const List<double> _mobilePxPerHour = [68.0, 88.0, 118.0];
  static const List<String> _zoomLabels = ['Compact', '1x', 'Detail'];

  static const double _desktopRulerHeight = 46.0;
  static const double _desktopLaneHeight = 84.0;
  static const double _desktopLaneGap = 8.0;
  static const double _mobileGutterWidth = 58.0;

  bool _didInitialScrollToNow = false;
  bool? _lastWasHorizontal;

  // Hover ghost preview (desktop empty-slot add preview)
  DateTime? _hoverSlotStart;
  DateTime? _hoverSlotEnd;

  // Active direct manipulation state (move / resizeStart / resizeEnd)
  String? _draggingBlockId;
  _DragMode _dragMode = _DragMode.none;
  DateTime? _dragOrigStart;
  DateTime? _dragOrigEnd;
  DateTime? _previewStart;
  DateTime? _previewEnd;
  double _dragDeltaPx = 0.0;
  double _lastLongPressGlobalAxis = 0.0;

  // Edge auto-scroll timer during active drag
  Timer? _autoScrollTimer;
  double _autoScrollVelocity = 0.0;

  @override
  void dispose() {
    _autoScrollTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  double _pxPerHour(bool isHorizontal) => isHorizontal
      ? _desktopPxPerHour[_zoomIndex]
      : _mobilePxPerHour[_zoomIndex];

  TimioTimelineWindow _buildWindow() => TimioTimelineWindow.around(
        widget.now,
        horizonHours: widget.horizonHours,
        lookbackHours: 1,
      );

  void _scrollToNow({required bool isHorizontal, bool animate = true}) {
    if (!_scrollController.hasClients) return;
    final window = _buildWindow();
    final pxHr = _pxPerHour(isHorizontal);
    final nowPx = window.offsetFor(widget.now, pxHr);
    final leadBuffer = isHorizontal ? 105.0 : 72.0;
    final maxScroll = _scrollController.position.maxScrollExtent;
    final target = (nowPx - leadBuffer).clamp(0.0, maxScroll);
    if (animate) {
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 340),
        curve: Curves.easeOutCubic,
      );
    } else {
      _scrollController.jumpTo(target);
    }
  }

  void _setZoom(int nextIndex, bool isHorizontal) {
    final clamped = nextIndex.clamp(0, 2);
    if (clamped == _zoomIndex) return;
    setState(() => _zoomIndex = clamped);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollToNow(isHorizontal: isHorizontal, animate: true);
    });
  }

  void _startAutoScrollCheck(double viewportRatio) {
    if (viewportRatio < 0.12) {
      _autoScrollVelocity = -14.0;
    } else if (viewportRatio > 0.88) {
      _autoScrollVelocity = 14.0;
    } else {
      _autoScrollVelocity = 0.0;
    }
    if (_autoScrollVelocity != 0.0 && _autoScrollTimer == null) {
      _autoScrollTimer = Timer.periodic(const Duration(milliseconds: 24), (_) {
        if (!_scrollController.hasClients || _autoScrollVelocity == 0.0) return;
        final pos = _scrollController.position;
        final next = (pos.pixels + _autoScrollVelocity)
            .clamp(0.0, pos.maxScrollExtent);
        if ((next - pos.pixels).abs() > 0.5) {
          _scrollController.jumpTo(next);
        }
      });
    } else if (_autoScrollVelocity == 0.0) {
      _stopAutoScroll();
    }
  }

  void _stopAutoScroll() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    _autoScrollVelocity = 0.0;
  }

  void _beginDrag(TimioBlock block, _DragMode mode) {
    if (!block.isScheduled) return;
    HapticFeedback.selectionClick();
    setState(() {
      _draggingBlockId = block.id;
      _dragMode = mode;
      _dragOrigStart = block.startTime;
      _dragOrigEnd = block.endTime;
      _previewStart = block.startTime;
      _previewEnd = block.endTime;
      _dragDeltaPx = 0.0;
      _hoverSlotStart = null;
      _hoverSlotEnd = null;
    });
  }

  void _updateDragDelta(double deltaPx, bool isHorizontal) {
    if (_draggingBlockId == null ||
        _dragOrigStart == null ||
        _dragOrigEnd == null) {
      return;
    }
    _dragDeltaPx += deltaPx;
    final window = _buildWindow();
    final pxHr = _pxPerHour(isHorizontal);
    final deltaSeconds = ((_dragDeltaPx / pxHr) * 3600.0).round();
    final deltaDur = Duration(seconds: deltaSeconds);

    late ({DateTime start, DateTime end}) clamped;
    if (_dragMode == _DragMode.move) {
      clamped = window.clampMovedBlock(
        proposedStart: _dragOrigStart!.add(deltaDur),
        duration: _dragOrigEnd!.difference(_dragOrigStart!),
        snapMinutes: 15,
      );
    } else if (_dragMode == _DragMode.resizeStart) {
      clamped = window.clampResizedBlock(
        originalStart: _dragOrigStart!,
        originalEnd: _dragOrigEnd!,
        resizingStart: true,
        proposedEdge: _dragOrigStart!.add(deltaDur),
        snapMinutes: 15,
      );
    } else if (_dragMode == _DragMode.resizeEnd) {
      clamped = window.clampResizedBlock(
        originalStart: _dragOrigStart!,
        originalEnd: _dragOrigEnd!,
        resizingStart: false,
        proposedEdge: _dragOrigEnd!.add(deltaDur),
        snapMinutes: 15,
      );
    } else {
      return;
    }

    if (clamped.start != _previewStart || clamped.end != _previewEnd) {
      HapticFeedback.selectionClick();
      setState(() {
        _previewStart = clamped.start;
        _previewEnd = clamped.end;
      });
    }
  }

  Future<void> _endDrag(TimioBlock block) async {
    _stopAutoScroll();
    final nextStart = _previewStart;
    final nextEnd = _previewEnd;
    final origStart = _dragOrigStart;
    final origEnd = _dragOrigEnd;

    setState(() {
      _draggingBlockId = null;
      _dragMode = _DragMode.none;
      _dragOrigStart = null;
      _dragOrigEnd = null;
      _previewStart = null;
      _previewEnd = null;
      _dragDeltaPx = 0.0;
    });

    if (nextStart == null ||
        nextEnd == null ||
        origStart == null ||
        origEnd == null) {
      return;
    }
    if (nextStart == origStart && nextEnd == origEnd) return;
    await widget.onCommitBlockTime(block, nextStart, nextEnd);
  }

  void _cancelDrag() {
    _stopAutoScroll();
    setState(() {
      _draggingBlockId = null;
      _dragMode = _DragMode.none;
      _dragOrigStart = null;
      _dragOrigEnd = null;
      _previewStart = null;
      _previewEnd = null;
      _dragDeltaPx = 0.0;
    });
  }

  String _formatDuration(Duration d) {
    final mins = d.inMinutes.clamp(1, 2880);
    if (mins < 60) return '${mins}m';
    final h = mins ~/ 60;
    final m = mins % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  @override
  Widget build(BuildContext context) {
    final window = _buildWindow();

    return LayoutBuilder(
      builder: (context, constraints) {
        final screenWide = MediaQuery.of(context).size.width >= 850;
        final isHorizontal =
            constraints.maxWidth >= 640 || (screenWide && constraints.maxWidth >= 540);
        final pxHr = _pxPerHour(isHorizontal);

        // Auto-center near NOW on first render or when switching desktop <-> mobile orientation
        if (!_didInitialScrollToNow || _lastWasHorizontal != isHorizontal) {
          _didInitialScrollToNow = true;
          _lastWasHorizontal = isHorizontal;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _scrollToNow(isHorizontal: isHorizontal, animate: false);
          });
        }

        // Apply live preview times to the block currently being dragged for smooth layout
        final effectiveBlocks = widget.blocks.map((b) {
          if (b.id == _draggingBlockId &&
              _previewStart != null &&
              _previewEnd != null) {
            return b.copyWith(startTime: _previewStart!, endTime: _previewEnd!);
          }
          return b;
        }).toList();

        final packed = packTimioLanes(effectiveBlocks);
        final laneCount = packed.laneCount;

        return FrostedGlass(
          useBlur: false,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.border),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Interactive Canvas Control Bar
              _buildCanvasToolbar(isHorizontal: isHorizontal, window: window),
              Divider(height: 1, color: AppColors.borderSubtle),

              // Responsive Timeline Canvas: Horizontal (Left->Right) vs Vertical (Top->Bottom)
              if (isHorizontal)
                _buildHorizontalCanvas(
                  window: window,
                  pxHr: pxHr,
                  placements: packed.placements,
                  laneCount: laneCount,
                  viewportWidth: constraints.maxWidth,
                )
              else
                _buildVerticalCanvas(
                  window: window,
                  pxHr: pxHr,
                  placements: packed.placements,
                  laneCount: laneCount,
                  viewportWidth: constraints.maxWidth,
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCanvasToolbar({
    required bool isHorizontal,
    required TimioTimelineWindow window,
  }) {
    final nowStr = DateFormat('HH:mm').format(widget.now);
    final zoomLabels = isHorizontal ? _zoomLabels : const ['-', '1x', '+'];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.amber.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: AppColors.amber.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isHorizontal
                          ? Icons.swap_horiz_rounded
                          : Icons.swap_vert_rounded,
                      size: 13,
                      color: AppColors.amber,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      isHorizontal
                          ? '${window.horizonHours}h · Left → Right'
                          : '${window.horizonHours}h · Top → Bottom',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.amber,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                isHorizontal
                    ? 'Click slot for 1h block · Drag to move · Drag edges to resize'
                    : 'Tap slot for 1h · Drag grip to move',
                style: TextStyle(
                  fontSize: 11,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Jump to live NOW button
                InkWell(
                  key: const Key('timio_jump_now_btn'),
                  onTap: () => _scrollToNow(isHorizontal: isHorizontal),
                  borderRadius: BorderRadius.circular(9),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppColors.rose.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: AppColors.rose.withValues(alpha: 0.42),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.my_location_rounded,
                          size: 13,
                          color: AppColors.rose,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Now · $nowStr',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: AppColors.rose,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),

                // Zoom scale switcher
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated.withValues(alpha: 0.8),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: AppColors.borderSubtle),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (int i = 0; i < zoomLabels.length; i++)
                        InkWell(
                          onTap: () => _setZoom(i, isHorizontal),
                          borderRadius: BorderRadius.circular(7),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3.5,
                            ),
                            decoration: BoxDecoration(
                              color: _zoomIndex == i
                                  ? AppColors.amber.withValues(alpha: 0.18)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Text(
                              zoomLabels[i],
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: _zoomIndex == i
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                                color: _zoomIndex == i
                                    ? AppColors.amber
                                    : AppColors.textMuted,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // DESKTOP: HORIZONTAL LEFT → RIGHT 48-HOUR INTERACTIVE CANVAS
  // ===========================================================================
  Widget _buildHorizontalCanvas({
    required TimioTimelineWindow window,
    required double pxHr,
    required List<TimioBlockPlacement> placements,
    required int laneCount,
    required double viewportWidth,
  }) {
    final totalW = window.totalExtent(pxHr).clamp(viewportWidth, 14000.0);
    final visibleLanes = laneCount.clamp(2, 4);
    final trackHeight = (visibleLanes * _desktopLaneHeight) +
        ((visibleLanes + 1) * _desktopLaneGap) +
        14.0;
    final totalH = _desktopRulerHeight + trackHeight;
    final nowX = window.offsetFor(widget.now, pxHr);
    final horizonX = window.offsetFor(window.horizonEnd, pxHr);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fmt = DateFormat('HH:mm');

    return SizedBox(
      key: const Key('timio_interactive_horizontal'),
      height: totalH + 10,
      child: Listener(
        // Convert mouse wheel vertical scroll into smooth horizontal sliding over the 48h timeline
        onPointerSignal: (event) {
          if (event is PointerScrollEvent && _scrollController.hasClients) {
            final primaryDelta = event.scrollDelta.dx.abs() > 0.5
                ? event.scrollDelta.dx
                : event.scrollDelta.dy;
            if (primaryDelta.abs() > 0.5) {
              final pos = _scrollController.position;
              final target =
                  (pos.pixels + primaryDelta * 1.15).clamp(0.0, pos.maxScrollExtent);
              if ((target - pos.pixels).abs() > 0.5) {
                _scrollController.jumpTo(target);
              }
            }
          }
        },
        child: Scrollbar(
          controller: _scrollController,
          thumbVisibility: true,
          thickness: 6,
          radius: const Radius.circular(6),
          child: SingleChildScrollView(
            controller: _scrollController,
            scrollDirection: Axis.horizontal,
            physics: const ClampingScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 10),
            child: SizedBox(
              width: totalW,
              height: totalH,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // 1. Grid lines, past shading, 48h horizon wall, & hour/day ruler
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _HorizontalTimelinePainter(
                        window: window,
                        pxPerHour: pxHr,
                        rulerHeight: _desktopRulerHeight,
                        isDark: isDark,
                      ),
                    ),
                  ),

                  // 2. Interactive Empty Track (Hover 1h ghost + Click to add 1h block!)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: _desktopRulerHeight,
                    bottom: 0,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.cell,
                      onHover: (event) {
                        if (_draggingBlockId != null) return;
                        final tappedTime =
                            window.timeForOffset(event.localPosition.dx, pxHr);
                        final slot = window.defaultNewBlockAt(tappedTime);
                        if (_hoverSlotStart != slot.start ||
                            _hoverSlotEnd != slot.end) {
                          setState(() {
                            _hoverSlotStart = slot.start;
                            _hoverSlotEnd = slot.end;
                          });
                        }
                      },
                      onExit: (_) {
                        if (_hoverSlotStart != null) {
                          setState(() {
                            _hoverSlotStart = null;
                            _hoverSlotEnd = null;
                          });
                        }
                      },
                      child: GestureDetector(
                        key: const Key('timio_empty_track'),
                        behavior: HitTestBehavior.translucent,
                        onTapUp: (details) {
                          final tappedTime = window.timeForOffset(
                            details.localPosition.dx,
                            pxHr,
                          );
                          final slot = window.defaultNewBlockAt(tappedTime);
                          widget.onCreateBlockAt(slot.start, slot.end);
                        },
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),

                  // 3. Hover Ghost Preview (1h default add block hint)
                  if (_hoverSlotStart != null &&
                      _hoverSlotEnd != null &&
                      _draggingBlockId == null)
                    Positioned(
                      left: window.offsetFor(_hoverSlotStart!, pxHr),
                      width: (window.offsetFor(_hoverSlotEnd!, pxHr) -
                              window.offsetFor(_hoverSlotStart!, pxHr))
                          .clamp(40.0, totalW),
                      top: _desktopRulerHeight + _desktopLaneGap,
                      height: _desktopLaneHeight,
                      child: IgnorePointer(
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppColors.amber.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: AppColors.amber.withValues(alpha: 0.42),
                              width: 1.2,
                            ),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.add_circle_outline_rounded,
                                    size: 13,
                                    color: AppColors.amber,
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    '+ 1h Block',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.amber,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${fmt.format(_hoverSlotStart!)} – ${fmt.format(_hoverSlotEnd!)}',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // 4. 48h Horizon Cap Label
                  Positioned(
                    left: (horizonX - 46).clamp(0.0, totalW - 86),
                    top: _desktopRulerHeight + 4,
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.rose.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: AppColors.rose.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          '${window.horizonHours}H CAP',
                          style: const TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.6,
                            color: AppColors.rose,
                          ),
                        ),
                      ),
                    ),
                  ),

                  // 5. Interactive Draggable & Resizable Timio Blocks
                  for (final placed in placements)
                    _buildHorizontalBlockCard(
                      placed: placed,
                      window: window,
                      pxHr: pxHr,
                      totalW: totalW,
                      viewportWidth: viewportWidth,
                    ),

                  // 6. Glowing Live NOW Vertical Beacon (always on top, IgnorePointer)
                  Positioned(
                    left: nowX - 1.2,
                    top: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            width: 2.4,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  AppColors.rose,
                                  AppColors.amber,
                                  AppColors.amber.withValues(alpha: 0.25),
                                ],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.rose.withValues(alpha: 0.55),
                                  blurRadius: 8,
                                ),
                              ],
                            ),
                          ),
                          Positioned(
                            top: 4,
                            left: -26,
                            child: Container(
                              key: const Key('timio_now_indicator'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.rose,
                                borderRadius: BorderRadius.circular(7),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.rose.withValues(alpha: 0.45),
                                    blurRadius: 6,
                                  ),
                                ],
                              ),
                              child: Text(
                                'NOW ${fmt.format(widget.now)}',
                                style: const TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                  letterSpacing: 0.3,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHorizontalBlockCard({
    required TimioBlockPlacement placed,
    required TimioTimelineWindow window,
    required double pxHr,
    required double totalW,
    required double viewportWidth,
  }) {
    final block = placed.block;
    final isDragging = _draggingBlockId == block.id;
    final meta = TimioBlock.categoryMeta(block.category);
    final isActive = block.isActiveAt(widget.now);
    final isDone = block.isDone;
    final isSkipped = block.isSkipped;
    final fmt = DateFormat('HH:mm');

    final rawLeft = window.offsetFor(block.startTime, pxHr);
    final rawRight = window.offsetFor(block.endTime, pxHr);
    final left = rawLeft.clamp(0.0, totalW - 34.0);
    final width = (rawRight - left).clamp(38.0, totalW - left);
    final top = _desktopRulerHeight +
        _desktopLaneGap +
        (placed.lane * (_desktopLaneHeight + _desktopLaneGap));

    final cardColor = isDone
        ? AppColors.mint
        : (isSkipped ? AppColors.textMuted : meta.color);

    return Positioned(
      left: left,
      top: top,
      width: width,
      height: _desktopLaneHeight,
      child: MouseRegion(
        cursor: block.isScheduled
            ? (isDragging
                ? SystemMouseCursors.grabbing
                : SystemMouseCursors.grab)
            : SystemMouseCursors.click,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // Main draggable body
            Positioned.fill(
              child: GestureDetector(
                key: Key('timio_block_${block.id}'),
                onTap: () => widget.onTapBlock(block),
                onHorizontalDragStart: block.isScheduled
                    ? (_) => _beginDrag(block, _DragMode.move)
                    : null,
                onHorizontalDragUpdate: block.isScheduled
                    ? (details) {
                        _updateDragDelta(details.delta.dx, true);
                        final rel = details.globalPosition.dx /
                            viewportWidth.clamp(1.0, 10000.0);
                        _startAutoScrollCheck(rel);
                      }
                    : null,
                onHorizontalDragEnd:
                    block.isScheduled ? (_) => _endDrag(block) : null,
                onHorizontalDragCancel: block.isScheduled ? _cancelDrag : null,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 110),
                  decoration: BoxDecoration(
                    color: cardColor.withValues(
                      alpha: isDragging
                          ? 0.28
                          : (isActive ? 0.22 : (isDone || isSkipped ? 0.10 : 0.16)),
                    ),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isDragging
                          ? AppColors.amber
                          : cardColor.withValues(
                              alpha: isActive ? 0.85 : 0.48,
                            ),
                      width: isDragging || isActive ? 1.7 : 1.1,
                    ),
                    boxShadow: isDragging || isActive
                        ? [
                            BoxShadow(
                              color: (isDragging ? AppColors.amber : cardColor)
                                  .withValues(alpha: 0.28),
                              blurRadius: isDragging ? 14 : 8,
                              offset: const Offset(0, 3),
                            ),
                          ]
                        : null,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(13),
                    child: Stack(
                      children: [
                        // Left color accent bar
                        Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          width: 4,
                          child: Container(color: cardColor),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(11, 7, 11, 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    meta.icon,
                                    size: 13,
                                    color: cardColor,
                                  ),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      block.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                        color: isDone || isSkipped
                                            ? AppColors.textMuted
                                            : AppColors.textPrimary,
                                        decoration: isDone
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                  ),
                                  if (width > 125 && block.isScheduled)
                                    InkWell(
                                      onTap: () => widget.onMarkDone(block),
                                      borderRadius: BorderRadius.circular(6),
                                      child: const Padding(
                                        padding: EdgeInsets.all(2),
                                        child: Icon(
                                          Icons.check_circle_outline_rounded,
                                          size: 15,
                                          color: AppColors.mint,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${fmt.format(block.startTime)} – ${fmt.format(block.endTime)} · ${_formatDuration(block.duration)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: isDragging
                                      ? AppColors.amber
                                      : AppColors.textSecondary,
                                ),
                              ),
                              const Spacer(),
                              if (width > 95)
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: cardColor.withValues(alpha: 0.18),
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      child: Text(
                                        isDragging
                                            ? (_dragMode == _DragMode.move
                                                ? 'MOVING'
                                                : 'RESIZING')
                                            : (isActive
                                                ? 'LIVE'
                                                : (isDone
                                                    ? 'DONE'
                                                    : (isSkipped
                                                        ? 'SKIPPED'
                                                        : meta.label
                                                            .toUpperCase()))),
                                        style: TextStyle(
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 0.4,
                                          color: cardColor,
                                        ),
                                      ),
                                    ),
                                    if (block.notes.isNotEmpty && width > 175) ...[
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          block.notes,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: AppColors.textMuted,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Left Resize Handle (Adjust Start Time)
            if (block.isScheduled)
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: 11,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeColumn,
                  child: GestureDetector(
                    key: Key('timio_block_resize_start_${block.id}'),
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragStart: (_) =>
                        _beginDrag(block, _DragMode.resizeStart),
                    onHorizontalDragUpdate: (d) =>
                        _updateDragDelta(d.delta.dx, true),
                    onHorizontalDragEnd: (_) => _endDrag(block),
                    onHorizontalDragCancel: _cancelDrag,
                    child: Center(
                      child: Container(
                        width: 2.5,
                        height: 22,
                        decoration: BoxDecoration(
                          color: cardColor.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            // Right Resize Handle (Adjust End Time / Duration)
            if (block.isScheduled)
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: 12,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeColumn,
                  child: GestureDetector(
                    key: Key('timio_block_resize_end_${block.id}'),
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragStart: (_) =>
                        _beginDrag(block, _DragMode.resizeEnd),
                    onHorizontalDragUpdate: (d) =>
                        _updateDragDelta(d.delta.dx, true),
                    onHorizontalDragEnd: (_) => _endDrag(block),
                    onHorizontalDragCancel: _cancelDrag,
                    child: Center(
                      child: Container(
                        width: 3,
                        height: 26,
                        decoration: BoxDecoration(
                          color: cardColor.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // MOBILE: VERTICAL TOP → BOTTOM 48-HOUR INTERACTIVE CANVAS
  // ===========================================================================
  Widget _buildVerticalCanvas({
    required TimioTimelineWindow window,
    required double pxHr,
    required List<TimioBlockPlacement> placements,
    required int laneCount,
    required double viewportWidth,
  }) {
    final totalH = window.totalExtent(pxHr).clamp(480.0, 10000.0);
    final nowY = window.offsetFor(widget.now, pxHr);
    final horizonY = window.offsetFor(window.horizonEnd, pxHr);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fmt = DateFormat('HH:mm');
    final trackWidth = (viewportWidth - _mobileGutterWidth - 14).clamp(160.0, 900.0);
    final colWidth = trackWidth / laneCount;

    return SizedBox(
      key: const Key('timio_interactive_vertical'),
      height: 460,
      child: Scrollbar(
        controller: _scrollController,
        thumbVisibility: true,
        thickness: 5,
        radius: const Radius.circular(5),
        child: SingleChildScrollView(
          controller: _scrollController,
          scrollDirection: Axis.vertical,
          physics: const ClampingScrollPhysics(),
          child: SizedBox(
            height: totalH,
            width: double.infinity,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // 1. Vertical time gutter + horizontal hour lines + past tint + 48h cap wall
                Positioned.fill(
                  child: CustomPaint(
                    painter: _VerticalTimelinePainter(
                      window: window,
                      pxPerHour: pxHr,
                      gutterWidth: _mobileGutterWidth,
                      isDark: isDark,
                    ),
                  ),
                ),

                // 2. Tappable empty track to add a 1-hour block at that time
                Positioned(
                  left: _mobileGutterWidth,
                  right: 0,
                  top: 0,
                  bottom: 0,
                  child: GestureDetector(
                    key: const Key('timio_empty_track'),
                    behavior: HitTestBehavior.translucent,
                    onTapUp: (details) {
                      final tappedTime =
                          window.timeForOffset(details.localPosition.dy, pxHr);
                      final slot = window.defaultNewBlockAt(tappedTime);
                      widget.onCreateBlockAt(slot.start, slot.end);
                    },
                    child: const SizedBox.expand(),
                  ),
                ),

                // 3. 48h Cap Marker
                Positioned(
                  left: _mobileGutterWidth + 8,
                  top: (horizonY - 22).clamp(0.0, totalH - 22),
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.rose.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: AppColors.rose.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        '${window.horizonHours}H HORIZON CAP',
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.6,
                          color: AppColors.rose,
                        ),
                      ),
                    ),
                  ),
                ),

                // 4. Vertical Interactive Blocks (long-press OR grip-drag to move + bottom handle to resize)
                for (final placed in placements)
                  _buildVerticalBlockCard(
                    placed: placed,
                    window: window,
                    pxHr: pxHr,
                    totalH: totalH,
                    colWidth: colWidth,
                  ),

                // 5. Glowing Horizontal NOW Beacon
                Positioned(
                  left: 4,
                  right: 0,
                  top: nowY - 10,
                  child: IgnorePointer(
                    child: Row(
                      children: [
                        Container(
                          key: const Key('timio_now_indicator'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.rose,
                            borderRadius: BorderRadius.circular(6),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.rose.withValues(alpha: 0.45),
                                blurRadius: 6,
                              ),
                            ],
                          ),
                          child: Text(
                            fmt.format(widget.now),
                            style: const TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Container(
                            height: 2.2,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  AppColors.rose,
                                  AppColors.amber,
                                  AppColors.amber.withValues(alpha: 0.25),
                                ],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.rose.withValues(alpha: 0.5),
                                  blurRadius: 6,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVerticalBlockCard({
    required TimioBlockPlacement placed,
    required TimioTimelineWindow window,
    required double pxHr,
    required double totalH,
    required double colWidth,
  }) {
    final block = placed.block;
    final isDragging = _draggingBlockId == block.id;
    final meta = TimioBlock.categoryMeta(block.category);
    final isActive = block.isActiveAt(widget.now);
    final isDone = block.isDone;
    final isSkipped = block.isSkipped;
    final fmt = DateFormat('HH:mm');

    final rawTop = window.offsetFor(block.startTime, pxHr);
    final rawBottom = window.offsetFor(block.endTime, pxHr);
    final top = rawTop.clamp(0.0, totalH - 36.0);
    final height = (rawBottom - top).clamp(44.0, totalH - top);
    final left = _mobileGutterWidth + 6 + (placed.lane * colWidth);
    final cardWidth = (colWidth - 8).clamp(80.0, 900.0);

    final cardColor = isDone
        ? AppColors.mint
        : (isSkipped ? AppColors.textMuted : meta.color);

    return Positioned(
      left: left,
      top: top,
      width: cardWidth,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Main body: tap to edit, long-press drag to move smoothly without fighting scroll
          Positioned.fill(
            child: GestureDetector(
              key: Key('timio_block_${block.id}'),
              onTap: () => widget.onTapBlock(block),
              onLongPressStart: block.isScheduled
                  ? (details) {
                      _lastLongPressGlobalAxis = details.globalPosition.dy;
                      _beginDrag(block, _DragMode.move);
                    }
                  : null,
              onLongPressMoveUpdate: block.isScheduled
                  ? (details) {
                      final dy =
                          details.globalPosition.dy - _lastLongPressGlobalAxis;
                      _lastLongPressGlobalAxis = details.globalPosition.dy;
                      _updateDragDelta(dy, false);
                    }
                  : null,
              onLongPressEnd:
                  block.isScheduled ? (_) => _endDrag(block) : null,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 110),
                decoration: BoxDecoration(
                  color: cardColor.withValues(
                    alpha: isDragging
                        ? 0.28
                        : (isActive ? 0.22 : (isDone || isSkipped ? 0.10 : 0.16)),
                  ),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: isDragging
                        ? AppColors.amber
                        : cardColor.withValues(alpha: isActive ? 0.85 : 0.48),
                    width: isDragging || isActive ? 1.6 : 1.0,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(
                    children: [
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        width: 4,
                        child: Container(color: cardColor),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 6, 8, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                // Immediate drag grip (lets user drag vertically without waiting for long-press)
                                if (block.isScheduled)
                                  GestureDetector(
                                    key: Key('timio_block_drag_grip_${block.id}'),
                                    behavior: HitTestBehavior.opaque,
                                    onVerticalDragStart: (_) =>
                                        _beginDrag(block, _DragMode.move),
                                    onVerticalDragUpdate: (d) =>
                                        _updateDragDelta(d.delta.dy, false),
                                    onVerticalDragEnd: (_) => _endDrag(block),
                                    onVerticalDragCancel: _cancelDrag,
                                    child: Padding(
                                      padding: const EdgeInsets.only(right: 5),
                                      child: Icon(
                                        Icons.drag_indicator_rounded,
                                        size: 16,
                                        color: cardColor.withValues(alpha: 0.85),
                                      ),
                                    ),
                                  ),
                                Expanded(
                                  child: Text(
                                    block.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: isDone || isSkipped
                                          ? AppColors.textMuted
                                          : AppColors.textPrimary,
                                      decoration: isDone
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                                  ),
                                ),
                                if (block.isScheduled)
                                  InkWell(
                                    onTap: () => widget.onMarkDone(block),
                                    borderRadius: BorderRadius.circular(6),
                                    child: const Padding(
                                      padding: EdgeInsets.all(2),
                                      child: Icon(
                                        Icons.check_circle_outline_rounded,
                                        size: 15,
                                        color: AppColors.mint,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${fmt.format(block.startTime)} – ${fmt.format(block.endTime)} · ${_formatDuration(block.duration)}${isDragging ? "  (${_dragMode == _DragMode.move ? "MOVING" : "RESIZING"})" : ""}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: isDragging
                                    ? AppColors.amber
                                    : AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Bottom Edge Resize Handle (Adjust Duration Vertically)
          if (block.isScheduled)
            Positioned(
              left: 16,
              right: 16,
              bottom: 0,
              height: 14,
              child: GestureDetector(
                key: Key('timio_block_resize_end_${block.id}'),
                behavior: HitTestBehavior.opaque,
                onVerticalDragStart: (_) =>
                    _beginDrag(block, _DragMode.resizeEnd),
                onVerticalDragUpdate: (d) =>
                    _updateDragDelta(d.delta.dy, false),
                onVerticalDragEnd: (_) => _endDrag(block),
                onVerticalDragCancel: _cancelDrag,
                child: Center(
                  child: Container(
                    width: 32,
                    height: 3.5,
                    decoration: BoxDecoration(
                      color: cardColor.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// =============================================================================
// CUSTOM GRID & RULER PAINTERS
// =============================================================================

class _HorizontalTimelinePainter extends CustomPainter {
  final TimioTimelineWindow window;
  final double pxPerHour;
  final double rulerHeight;
  final bool isDark;

  const _HorizontalTimelinePainter({
    required this.window,
    required this.pxPerHour,
    required this.rulerHeight,
    required this.isDark,
  });

  String _dayLabel(DateTime dt, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(dt.year, dt.month, dt.day);
    final diff = d.difference(today).inDays;
    final short = DateFormat('EEE d MMM').format(dt).toUpperCase();
    if (diff == 0) return 'TODAY · $short';
    if (diff == 1) return 'TOMORROW · $short';
    return short;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final hourLinePaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08)
      ..strokeWidth = 1.0;
    final halfHourPaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.035)
      ..strokeWidth = 1.0;
    final dayDividerPaint = Paint()
      ..color = AppColors.amber.withValues(alpha: 0.35)
      ..strokeWidth = 1.4;
    final rulerBgPaint = Paint()
      ..color = (isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9))
          .withValues(alpha: 0.72);
    final pastPaint = Paint()
      ..color = (isDark ? Colors.black : const Color(0xFF64748B))
          .withValues(alpha: isDark ? 0.22 : 0.06);
    final beyondCapPaint = Paint()
      ..color = AppColors.rose.withValues(alpha: 0.06);

    // Ruler background band
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, rulerHeight), rulerBgPaint);
    canvas.drawLine(
      Offset(0, rulerHeight),
      Offset(size.width, rulerHeight),
      hourLinePaint,
    );

    // Shaded past zone left of NOW
    final nowX = window.offsetFor(window.now, pxPerHour).clamp(0.0, size.width);
    canvas.drawRect(
      Rect.fromLTWH(0, rulerHeight, nowX, size.height - rulerHeight),
      pastPaint,
    );

    // Shaded zone beyond 48h cap
    final capX =
        window.offsetFor(window.horizonEnd, pxPerHour).clamp(0.0, size.width);
    if (capX < size.width) {
      canvas.drawRect(
        Rect.fromLTWH(
          capX,
          rulerHeight,
          size.width - capX,
          size.height - rulerHeight,
        ),
        beyondCapPaint,
      );
      final capLinePaint = Paint()
        ..color = AppColors.rose.withValues(alpha: 0.55)
        ..strokeWidth = 1.6;
      canvas.drawLine(Offset(capX, 0), Offset(capX, size.height), capLinePaint);
    }

    final totalHours = window.totalHours;
    final timeFmt = DateFormat('HH:mm');
    final labelColor = isDark
        ? const Color(0xFF94A3B8)
        : const Color(0xFF475569);

    for (int h = 0; h <= totalHours; h++) {
      final tickTime = window.origin.add(Duration(hours: h));
      final x = h * pxPerHour;
      final isMidnight = tickTime.hour == 0;

      // Vertical hour line
      canvas.drawLine(
        Offset(x, isMidnight ? 0 : rulerHeight),
        Offset(x, size.height),
        isMidnight ? dayDividerPaint : hourLinePaint,
      );

      // Half-hour subtle hairline
      if (h < totalHours && pxPerHour >= 100) {
        final halfX = x + (pxPerHour * 0.5);
        canvas.drawLine(
          Offset(halfX, rulerHeight),
          Offset(halfX, size.height),
          halfHourPaint,
        );
      }

      // Day badge at origin and every midnight
      if (h == 0 || isMidnight) {
        final dayTp = TextPainter(
          text: TextSpan(
            text: _dayLabel(tickTime, window.now),
            style: const TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.6,
              color: AppColors.amber,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        dayTp.paint(canvas, Offset(x + 8, 6));
      }

      // Hour label along bottom half of ruler
      final tp = TextPainter(
        text: TextSpan(
          text: timeFmt.format(tickTime),
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: isMidnight ? FontWeight.w800 : FontWeight.w600,
            color: isMidnight ? AppColors.amber : labelColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x + 6, rulerHeight - 18));
    }
  }

  @override
  bool shouldRepaint(covariant _HorizontalTimelinePainter oldDelegate) {
    return oldDelegate.pxPerHour != pxPerHour ||
        oldDelegate.isDark != isDark ||
        oldDelegate.window.now.minute != window.now.minute ||
        oldDelegate.window.horizonHours != window.horizonHours;
  }
}

class _VerticalTimelinePainter extends CustomPainter {
  final TimioTimelineWindow window;
  final double pxPerHour;
  final double gutterWidth;
  final bool isDark;

  const _VerticalTimelinePainter({
    required this.window,
    required this.pxPerHour,
    required this.gutterWidth,
    required this.isDark,
  });

  String _shortDay(DateTime dt, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(dt.year, dt.month, dt.day);
    final diff = d.difference(today).inDays;
    if (diff == 0) return 'TODAY';
    if (diff == 1) return 'TMRW';
    return DateFormat('EEE').format(dt).toUpperCase();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08)
      ..strokeWidth = 1.0;
    final halfPaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.035)
      ..strokeWidth = 1.0;
    final dayPaint = Paint()
      ..color = AppColors.amber.withValues(alpha: 0.4)
      ..strokeWidth = 1.4;
    final gutterBg = Paint()
      ..color = (isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9))
          .withValues(alpha: 0.65);
    final pastPaint = Paint()
      ..color = (isDark ? Colors.black : const Color(0xFF64748B))
          .withValues(alpha: isDark ? 0.22 : 0.06);

    // Left time gutter
    canvas.drawRect(Rect.fromLTWH(0, 0, gutterWidth, size.height), gutterBg);
    canvas.drawLine(
      Offset(gutterWidth, 0),
      Offset(gutterWidth, size.height),
      linePaint,
    );

    // Shaded past zone above NOW
    final nowY = window.offsetFor(window.now, pxPerHour).clamp(0.0, size.height);
    canvas.drawRect(
      Rect.fromLTWH(gutterWidth, 0, size.width - gutterWidth, nowY),
      pastPaint,
    );

    // 48h cap boundary line
    final capY =
        window.offsetFor(window.horizonEnd, pxPerHour).clamp(0.0, size.height);
    if (capY < size.height) {
      canvas.drawRect(
        Rect.fromLTWH(
          gutterWidth,
          capY,
          size.width - gutterWidth,
          size.height - capY,
        ),
        Paint()..color = AppColors.rose.withValues(alpha: 0.06),
      );
      canvas.drawLine(
        Offset(gutterWidth, capY),
        Offset(size.width, capY),
        Paint()
          ..color = AppColors.rose.withValues(alpha: 0.55)
          ..strokeWidth = 1.5,
      );
    }

    final totalHours = window.totalHours;
    final timeFmt = DateFormat('HH:mm');
    final labelColor = isDark
        ? const Color(0xFF94A3B8)
        : const Color(0xFF475569);

    for (int h = 0; h <= totalHours; h++) {
      final tickTime = window.origin.add(Duration(hours: h));
      final y = h * pxPerHour;
      final isMidnight = tickTime.hour == 0;

      canvas.drawLine(
        Offset(gutterWidth, y),
        Offset(size.width, y),
        isMidnight ? dayPaint : linePaint,
      );

      if (h < totalHours) {
        final halfY = y + (pxPerHour * 0.5);
        canvas.drawLine(
          Offset(gutterWidth, halfY),
          Offset(size.width, halfY),
          halfPaint,
        );
      }

      if (h == 0 || isMidnight) {
        final dtp = TextPainter(
          text: TextSpan(
            text: _shortDay(tickTime, window.now),
            style: const TextStyle(
              fontSize: 8.5,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.5,
              color: AppColors.amber,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        dtp.paint(canvas, Offset(6, y + 4));
      }

      final tp = TextPainter(
        text: TextSpan(
          text: timeFmt.format(tickTime),
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: isMidnight ? FontWeight.w800 : FontWeight.w600,
            color: isMidnight ? AppColors.amber : labelColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(8, y + ((h == 0 || isMidnight) ? 16 : 5)));
    }
  }

  @override
  bool shouldRepaint(covariant _VerticalTimelinePainter oldDelegate) {
    return oldDelegate.pxPerHour != pxPerHour ||
        oldDelegate.isDark != isDark ||
        oldDelegate.window.now.minute != window.now.minute ||
        oldDelegate.window.horizonHours != window.horizonHours;
  }
}
