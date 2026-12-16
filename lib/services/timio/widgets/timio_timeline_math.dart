import '../../../core/models/timio_model.dart';

/// Pure mathematical & layout helpers for Timio's interactive 48-hour timeline.
/// Supports both horizontal (large screen, left → right) and vertical
/// (small screen, top → bottom) orientations with 15-minute grid snapping,
/// strict <= 48h horizon clamping, and overlap swim-lane packing.
class TimioTimelineWindow {
  final DateTime origin;
  final DateTime now;
  final DateTime horizonEnd;
  final DateTime gridEnd;
  final int horizonHours;

  const TimioTimelineWindow._({
    required this.origin,
    required this.now,
    required this.horizonEnd,
    required this.gridEnd,
    required this.horizonHours,
  });

  /// Builds a rolling 48h (or configured <= 48h) window anchored cleanly around [now].
  /// Includes a [lookbackHours] buffer before the current hour so in-progress blocks
  /// remain completely visible.
  factory TimioTimelineWindow.around(
    DateTime now, {
    int horizonHours = TimioBlock.hardMaxHorizonHours,
    int lookbackHours = 1,
  }) {
    final clampedHorizon = horizonHours.clamp(1, TimioBlock.hardMaxHorizonHours);
    final currentHourFloor = DateTime(now.year, now.month, now.day, now.hour);
    final origin = currentHourFloor.subtract(Duration(hours: lookbackHours.clamp(0, 4)));
    final horizonEnd = now.add(Duration(hours: clampedHorizon));

    // Ceil gridEnd to the next clean whole hour boundary at or after horizonEnd
    final horizonHourFloor = DateTime(
      horizonEnd.year,
      horizonEnd.month,
      horizonEnd.day,
      horizonEnd.hour,
    );
    final gridEnd = horizonEnd.isAfter(horizonHourFloor)
        ? horizonHourFloor.add(const Duration(hours: 1))
        : horizonHourFloor;

    return TimioTimelineWindow._(
      origin: origin,
      now: now,
      horizonEnd: horizonEnd,
      gridEnd: gridEnd,
      horizonHours: clampedHorizon,
    );
  }

  int get totalHours => gridEnd.difference(origin).inHours.clamp(2, 56);
  int get totalMinutes => gridEnd.difference(origin).inMinutes.clamp(120, 3360);

  double totalExtent(double pixelsPerHour) => (totalMinutes / 60.0) * pixelsPerHour;

  /// Converts a [DateTime] into a pixel coordinate along the primary timeline axis.
  double offsetFor(DateTime dt, double pixelsPerHour) {
    final diffSeconds = dt.difference(origin).inSeconds;
    return (diffSeconds / 3600.0) * pixelsPerHour;
  }

  /// Converts a pixel coordinate along the primary timeline axis into a [DateTime].
  DateTime timeForOffset(double offsetPx, double pixelsPerHour) {
    if (pixelsPerHour <= 0) return origin;
    final seconds = ((offsetPx / pixelsPerHour) * 3600.0).round();
    return origin.add(Duration(seconds: seconds));
  }

  /// Snaps [dt] to the nearest [snapMinutes] grid step (default 15 minutes).
  static DateTime snapToGrid(DateTime dt, {int snapMinutes = 15}) {
    final step = snapMinutes.clamp(5, 60);
    final totalMin = dt.hour * 60 + dt.minute + (dt.second >= 30 ? 1 : 0);
    final snappedMin = ((totalMin / step).round()) * step;
    final dayBase = DateTime(dt.year, dt.month, dt.day);
    return dayBase.add(Duration(minutes: snappedMin));
  }

  /// Computes a valid default new block (default 1 hour) when the user taps/clicks
  /// on an open timeline slot at [tappedTime].
  ({DateTime start, DateTime end}) defaultNewBlockAt(
    DateTime tappedTime, {
    int defaultMinutes = 60,
    int snapMinutes = 15,
    int minMinutes = 15,
  }) {
    final dur = Duration(minutes: defaultMinutes.clamp(minMinutes, horizonHours * 60));
    var start = snapToGrid(tappedTime, snapMinutes: snapMinutes);

    // Ensure the new block ends in the future
    if (!start.add(dur).isAfter(now)) {
      start = snapToGrid(now, snapMinutes: snapMinutes);
      if (!start.add(dur).isAfter(now)) {
        start = start.add(Duration(minutes: snapMinutes));
      }
    }

    var end = start.add(dur);
    if (end.isAfter(horizonEnd)) {
      end = horizonEnd;
      start = end.subtract(dur);
      if (start.isBefore(now)) {
        start = snapToGrid(now, snapMinutes: snapMinutes);
      }
      if (end.difference(start).inMinutes < minMinutes) {
        start = end.subtract(Duration(minutes: minMinutes));
      }
    }

    return (start: start, end: end);
  }

  /// Clamps and snaps a dragged/moved block to keep its duration intact and
  /// strictly valid within the Timio <= 48h planning window.
  ({DateTime start, DateTime end}) clampMovedBlock({
    required DateTime proposedStart,
    required Duration duration,
    int snapMinutes = 15,
  }) {
    final safeDuration = duration.inMinutes < 15
        ? const Duration(minutes: 15)
        : duration;
    var start = snapToGrid(proposedStart, snapMinutes: snapMinutes);
    var end = start.add(safeDuration);

    // Keep end strictly within the <= 48h cap
    if (end.isAfter(horizonEnd)) {
      final rawLatestStart = horizonEnd.subtract(safeDuration);
      // Snap downward so end never overshoots horizonEnd
      final stepMs = snapMinutes * 60000;
      final flooredMs =
          (rawLatestStart.millisecondsSinceEpoch ~/ stepMs) * stepMs;
      start = DateTime.fromMillisecondsSinceEpoch(flooredMs);
      end = start.add(safeDuration);
      if (end.isAfter(horizonEnd)) {
        end = horizonEnd;
        start = end.subtract(safeDuration);
      }
    }

    // Keep end in the future and start not before timeline origin
    if (start.isBefore(origin)) {
      start = origin;
      end = start.add(safeDuration);
    }
    if (!end.isAfter(now)) {
      final minEnd = now.add(const Duration(minutes: 5));
      start = snapToGrid(
        minEnd.subtract(safeDuration),
        snapMinutes: snapMinutes,
      );
      end = start.add(safeDuration);
      if (!end.isAfter(now)) {
        start = start.add(Duration(minutes: snapMinutes));
        end = start.add(safeDuration);
      }
    }

    // Final safety clamp against horizonEnd
    if (end.isAfter(horizonEnd)) {
      end = horizonEnd;
      start = end.subtract(safeDuration);
      if (!end.isAfter(start)) {
        start = end.subtract(const Duration(minutes: 15));
      }
    }

    return (start: start, end: end);
  }

  /// Clamps and snaps a block when dragging either its start edge or end edge.
  ({DateTime start, DateTime end}) clampResizedBlock({
    required DateTime originalStart,
    required DateTime originalEnd,
    required bool resizingStart,
    required DateTime proposedEdge,
    int snapMinutes = 15,
    int minDurationMinutes = 15,
  }) {
    final minDur = Duration(minutes: minDurationMinutes.clamp(10, 60));
    final snapped = snapToGrid(proposedEdge, snapMinutes: snapMinutes);

    if (resizingStart) {
      var newStart = snapped;
      final latestStart = originalEnd.subtract(minDur);
      if (newStart.isAfter(latestStart)) newStart = latestStart;
      if (newStart.isBefore(origin)) newStart = origin;
      return (start: newStart, end: originalEnd);
    } else {
      var newEnd = snapped;
      final earliestEndByDuration = originalStart.add(minDur);
      var earliestEnd = earliestEndByDuration;
      if (!earliestEnd.isAfter(now)) {
        final nextGridAfterNow = snapToGrid(
          now.add(Duration(minutes: snapMinutes)),
          snapMinutes: snapMinutes,
        );
        if (nextGridAfterNow.isAfter(earliestEnd)) {
          earliestEnd = nextGridAfterNow;
        }
      }
      if (newEnd.isBefore(earliestEnd)) newEnd = earliestEnd;
      if (newEnd.isAfter(horizonEnd)) {
        // Floor to snapMinutes inside horizonEnd
        final stepMs = snapMinutes * 60000;
        final flooredMs = (horizonEnd.millisecondsSinceEpoch ~/ stepMs) * stepMs;
        final floored = DateTime.fromMillisecondsSinceEpoch(flooredMs);
        newEnd = floored.isAfter(originalStart.add(minDur)) ? floored : horizonEnd;
      }
      if (!newEnd.isAfter(originalStart)) {
        newEnd = originalStart.add(minDur);
      }
      return (start: originalStart, end: newEnd);
    }
  }
}

/// Swim-lane placement for a [TimioBlock] so overlapping blocks never obscure each other.
class TimioBlockPlacement {
  final TimioBlock block;
  final int lane;

  const TimioBlockPlacement({
    required this.block,
    required this.lane,
  });
}

/// Packs blocks into minimal non-overlapping lanes (rows on horizontal timeline,
/// columns on vertical timeline).
({List<TimioBlockPlacement> placements, int laneCount}) packTimioLanes(
  List<TimioBlock> blocks,
) {
  if (blocks.isEmpty) {
    return (placements: const [], laneCount: 1);
  }

  final sorted = List<TimioBlock>.from(blocks)
    ..sort((a, b) {
      final c = a.startTime.compareTo(b.startTime);
      if (c != 0) return c;
      return b.endTime.compareTo(a.endTime);
    });

  final laneEndTimes = <DateTime>[];
  final placements = <TimioBlockPlacement>[];

  for (final block in sorted) {
    int assignedLane = -1;
    for (int i = 0; i < laneEndTimes.length; i++) {
      // Half-open interval [start, end): adjacent back-to-back blocks share the same lane!
      if (!block.startTime.isBefore(laneEndTimes[i])) {
        assignedLane = i;
        laneEndTimes[i] = block.endTime;
        break;
      }
    }
    if (assignedLane == -1) {
      assignedLane = laneEndTimes.length;
      laneEndTimes.add(block.endTime);
    }
    placements.add(TimioBlockPlacement(block: block, lane: assignedLane));
  }

  return (
    placements: placements,
    laneCount: laneEndTimes.length.clamp(1, 8),
  );
}

