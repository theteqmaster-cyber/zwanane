import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/models/timio_model.dart';
import '../../../core/p2p/background_service.dart';
import '../../../core/theme/theme.dart';
import '../timio_service.dart';
import 'timio_hourglass_logo.dart';

/// Opens the Add / Edit Timeline Block modal bottom sheet.
/// Enforces the strict <= 48h planning cap configured in [TimioService].
/// Optionally pre-fills [initialStartTime] and [initialDuration] (default 1 hour)
/// when created by tapping directly on the interactive 48h timeline.
Future<bool> showTimioBlockEditorSheet(
  BuildContext context, {
  TimioBlock? existing,
  DateTime? initialStartTime,
  Duration? initialDuration,
}) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _TimioBlockEditorSheet(
      existing: existing,
      initialStartTime: initialStartTime,
      initialDuration: initialDuration,
    ),
  );
  return result == true;
}

/// Opens the Timio Settings bottom sheet (intrusive guard, 48h cap, notifications, quiet hours).
Future<void> showTimioSettingsSheet(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => const _TimioSettingsSheet(),
  );
}

class _TimioBlockEditorSheet extends StatefulWidget {
  final TimioBlock? existing;
  final DateTime? initialStartTime;
  final Duration? initialDuration;

  const _TimioBlockEditorSheet({
    this.existing,
    this.initialStartTime,
    this.initialDuration,
  });

  @override
  State<_TimioBlockEditorSheet> createState() => _TimioBlockEditorSheetState();
}

class _TimioBlockEditorSheetState extends State<_TimioBlockEditorSheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _notesController;
  late String _category;
  late DateTime _startTime;
  late DateTime _endTime;
  String? _errorText;
  bool _isSaving = false;

  static const List<({String label, int minutes})> _durationPresets = [
    (label: '15m', minutes: 15),
    (label: '30m', minutes: 30),
    (label: '45m', minutes: 45),
    (label: '1h', minutes: 60),
    (label: '1.5h', minutes: 90),
    (label: '2h', minutes: 120),
    (label: '3h', minutes: 180),
  ];

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      _titleController = TextEditingController(text: existing.title);
      _notesController = TextEditingController(text: existing.notes);
      _category = existing.category;
      _startTime = existing.startTime;
      _endTime = existing.endTime;
    } else {
      _titleController = TextEditingController();
      _notesController = TextEditingController();
      _category = 'study';
      _startTime =
          widget.initialStartTime ?? TimioService.instance.suggestedNextStartTime();
      final horizonEnd = DateTime.now().add(
        Duration(hours: TimioService.instance.settings.clampedHorizonHours),
      );
      final defaultDur = widget.initialDuration ?? const Duration(minutes: 60);
      final proposedEnd = _startTime.add(defaultDur);
      _endTime = proposedEnd.isAfter(horizonEnd) ? horizonEnd : proposedEnd;
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _applyStartPreset(DateTime target) {
    final dur = _endTime.difference(_startTime);
    final safeDur = dur.inMinutes >= 10 ? dur : const Duration(minutes: 60);
    setState(() {
      _startTime = target;
      _endTime = target.add(safeDur);
      _errorText = TimioService.instance.validateBlockRange(_startTime, _endTime);
    });
  }

  void _applyDurationMinutes(int minutes) {
    setState(() {
      _endTime = _startTime.add(Duration(minutes: minutes));
      _errorText = TimioService.instance.validateBlockRange(_startTime, _endTime);
    });
  }

  void _shiftBlockByMinutes(int deltaMinutes) {
    final dur = _endTime.difference(_startTime);
    final safeDur = dur.inMinutes >= 15 ? dur : const Duration(minutes: 60);
    final nextStart = _startTime.add(Duration(minutes: deltaMinutes));
    setState(() {
      _startTime = nextStart;
      _endTime = nextStart.add(safeDur);
      _errorText = TimioService.instance.validateBlockRange(_startTime, _endTime);
    });
  }

  Future<void> _pickTime({required bool isStart}) async {
    final base = isStart ? _startTime : _endTime;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (picked == null || !mounted) return;

    final updated = DateTime(
      base.year,
      base.month,
      base.day,
      picked.hour,
      picked.minute,
    );
    setState(() {
      if (isStart) {
        final dur = _endTime.difference(_startTime);
        final safeDur = dur.inMinutes >= 10 ? dur : const Duration(minutes: 60);
        _startTime = updated;
        _endTime = updated.add(safeDur);
      } else {
        _endTime = updated;
        if (!_endTime.isAfter(_startTime)) {
          _endTime = _endTime.add(const Duration(days: 1));
        }
      }
      _errorText = TimioService.instance.validateBlockRange(_startTime, _endTime);
    });
  }

  void _setDayOffset(int dayOffset) {
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day).add(Duration(days: dayOffset));
    final dur = _endTime.difference(_startTime);
    final safeDur = dur.inMinutes >= 10 ? dur : const Duration(minutes: 60);
    final shiftedStart = DateTime(
      day.year,
      day.month,
      day.day,
      _startTime.hour,
      _startTime.minute,
    );
    setState(() {
      _startTime = shiftedStart;
      _endTime = shiftedStart.add(safeDur);
      _errorText = TimioService.instance.validateBlockRange(_startTime, _endTime);
    });
  }

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() {
      _isSaving = true;
      _errorText = null;
    });

    final String? err;
    if (widget.existing != null) {
      err = await TimioService.instance.updateBlock(
        widget.existing!.copyWith(
          title: _titleController.text.trim(),
          category: _category,
          notes: _notesController.text.trim(),
          startTime: _startTime,
          endTime: _endTime,
        ),
      );
    } else {
      err = await TimioService.instance.addBlock(
        title: _titleController.text,
        category: _category,
        notes: _notesController.text,
        startTime: _startTime,
        endTime: _endTime,
      );
    }

    if (!mounted) return;
    if (err != null) {
      setState(() {
        _isSaving = false;
        _errorText = err;
      });
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final startDay = DateTime(_startTime.year, _startTime.month, _startTime.day);
    final dayOffset = startDay.difference(today).inDays;
    final timeFmt = DateFormat('HH:mm');
    final dayFmt = DateFormat('EEE, MMM d');
    final durationMins = _endTime.difference(_startTime).inMinutes;
    final validationErr =
        _errorText ?? TimioService.instance.validateBlockRange(_startTime, _endTime);
    final meta = TimioBlock.categoryMeta(_category);

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                TimioHourglassLogo(
                  size: 32,
                  progress: 0.3,
                  accentColor: meta.color,
                  isActive: true,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.existing == null
                            ? 'Schedule Timio Block'
                            : 'Edit Timeline Block',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        'Strictly within ${TimioService.instance.settings.clampedHorizonHours}h horizon (max 48h)',
                        style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
                if (widget.existing != null)
                  IconButton(
                    tooltip: 'Delete block',
                    icon: const Icon(Icons.delete_outline_rounded, color: AppColors.rose),
                    onPressed: () async {
                      await TimioService.instance.deleteBlock(widget.existing!.id);
                      if (context.mounted) Navigator.of(context).pop(true);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),

            TextField(
              controller: _titleController,
              autofocus: widget.existing == null,
              textCapitalization: TextCapitalization.sentences,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
              decoration: const InputDecoration(
                labelText: 'What must you be doing?',
                hintText: 'e.g. Revise Operating Systems Ch. 4',
                prefixIcon: Icon(Icons.hourglass_top_rounded, size: 19),
              ),
            ),
            const SizedBox(height: 14),

            // Category chips
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: TimioBlock.categories.map((cat) {
                final selected = _category == cat.id;
                return InkWell(
                  onTap: () => setState(() => _category = cat.id),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: selected
                          ? cat.color.withValues(alpha: 0.18)
                          : AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: selected ? cat.color : AppColors.border,
                        width: selected ? 1.3 : 1.0,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(cat.icon, size: 15, color: cat.color),
                        const SizedBox(width: 6),
                        Text(
                          cat.label,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                            color: selected ? cat.color : AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),

            // Day & Quick Start shortcuts
            Row(
              children: [
                _DayChip(
                  label: 'Today',
                  selected: dayOffset == 0,
                  onTap: () => _setDayOffset(0),
                ),
                const SizedBox(width: 8),
                _DayChip(
                  label: 'Tomorrow',
                  selected: dayOffset == 1,
                  onTap: () => _setDayOffset(1),
                ),
                if (TimioService.instance.settings.clampedHorizonHours > 24) ...[
                  const SizedBox(width: 8),
                  _DayChip(
                    label: '+2 Days',
                    selected: dayOffset == 2,
                    onTap: () => _setDayOffset(2),
                  ),
                ],
                const Spacer(),
                TextButton.icon(
                  onPressed: () => _applyStartPreset(DateTime.now()),
                  icon: const Icon(Icons.play_arrow_rounded, size: 16),
                  label: const Text('Now', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Start & End time selectors
            Row(
              children: [
                Expanded(
                  child: _TimeBox(
                    label: 'Start • ${dayFmt.format(_startTime)}',
                    value: timeFmt.format(_startTime),
                    accent: meta.color,
                    onTap: () => _pickTime(isStart: true),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Icon(Icons.arrow_forward_rounded, size: 18, color: AppColors.textMuted),
                ),
                Expanded(
                  child: _TimeBox(
                    label: 'End • ${dayFmt.format(_endTime)}',
                    value: timeFmt.format(_endTime),
                    accent: meta.color,
                    onTap: () => _pickTime(isStart: false),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Quick Move / Shift pills (for effortless 1-tap rescheduling)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  Text(
                    'Move:',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(width: 8),
                  for (final shift in const [
                    (label: '-1h', mins: -60),
                    (label: '-30m', mins: -30),
                    (label: '+15m', mins: 15),
                    (label: '+30m', mins: 30),
                    (label: '+1h', mins: 60),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InkWell(
                        onTap: () => _shiftBlockByMinutes(shift.mins),
                        borderRadius: BorderRadius.circular(9),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceElevated,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Text(
                            shift.label,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // Quick duration pills
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _durationPresets.map((preset) {
                  final active = durationMins == preset.minutes;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: InkWell(
                      onTap: () => _applyDurationMinutes(preset.minutes),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                        decoration: BoxDecoration(
                          color: active
                              ? meta.color.withValues(alpha: 0.18)
                              : AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: active ? meta.color : AppColors.border,
                          ),
                        ),
                        child: Text(
                          preset.label,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                            color: active ? meta.color : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 14),

            TextField(
              controller: _notesController,
              maxLines: 2,
              textCapitalization: TextCapitalization.sentences,
              style: TextStyle(fontSize: 13, color: AppColors.textPrimary),
              decoration: const InputDecoration(
                labelText: 'Focus notes / deliverable (optional)',
                hintText: 'Key chapter, goal, or output for this block...',
              ),
            ),
            const SizedBox(height: 12),

            // Horizon validation banner
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: (validationErr != null ? AppColors.rose : AppColors.mint)
                    .withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: (validationErr != null ? AppColors.rose : AppColors.mint)
                      .withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    validationErr != null
                        ? Icons.warning_amber_rounded
                        : Icons.verified_rounded,
                    size: 16,
                    color: validationErr != null ? AppColors.rose : AppColors.mint,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      validationErr ??
                          'Duration: ${durationMins >= 60 ? "${durationMins ~/ 60}h ${durationMins % 60}m" : "${durationMins}m"} • Valid inside 48h Timio cap',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: validationErr != null ? AppColors.rose : AppColors.mint,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            ElevatedButton.icon(
              onPressed: _isSaving ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: meta.color,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(Icons.check_rounded, size: 18),
              label: Text(
                widget.existing == null ? 'Lock Into Timeline' : 'Save Block Changes',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DayChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _DayChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.amber.withValues(alpha: 0.18)
              : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? AppColors.amber : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? AppColors.amber : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _TimeBox extends StatelessWidget {
  final String label;
  final String value;
  final Color accent;
  final VoidCallback onTap;

  const _TimeBox({
    required this.label,
    required this.value,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 10.5, color: AppColors.textMuted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 3),
            Row(
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                const Spacer(),
                Icon(Icons.schedule_rounded, size: 16, color: accent),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TimioSettingsSheet extends StatefulWidget {
  const _TimioSettingsSheet();

  @override
  State<_TimioSettingsSheet> createState() => _TimioSettingsSheetState();
}

class _TimioSettingsSheetState extends State<_TimioSettingsSheet> {
  late TimioSettings _draft;

  @override
  void initState() {
    super.initState();
    _draft = TimioService.instance.settings;
  }

  Future<void> _apply(TimioSettings updated) async {
    setState(() => _draft = updated);
    await TimioService.instance.updateSettings(updated);
  }

  String _fmtHm(int h, int m) =>
      '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';

  Future<void> _pickQuietTime({required bool isStart}) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: isStart ? _draft.quietStartHour : _draft.quietEndHour,
        minute: isStart ? _draft.quietStartMinute : _draft.quietEndMinute,
      ),
    );
    if (picked == null || !mounted) return;
    await _apply(
      isStart
          ? _draft.copyWith(
              quietStartHour: picked.hour,
              quietStartMinute: picked.minute,
            )
          : _draft.copyWith(
              quietEndHour: picked.hour,
              quietEndMinute: picked.minute,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const TimioHourglassLogo(
                  size: 32,
                  progress: 0.5,
                  accentColor: AppColors.amber,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Timio Settings',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        'Configure intrusive guard, 48h horizon & notifications',
                        style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: AppColors.textMuted),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // 1. Intrusive App Takeover
            _SettingToggleCard(
              icon: Icons.lock_clock_rounded,
              accent: AppColors.rose,
              title: 'Intrusive App Takeover',
              subtitle:
                  'Take over Zwanane whenever 0 active/upcoming blocks exist (1 block unlocks).',
              value: _draft.intrusiveTakeoverEnabled,
              onChanged: (v) => _apply(_draft.copyWith(intrusiveTakeoverEnabled: v)),
            ),
            const SizedBox(height: 10),

            // 2. Max Timeline Horizon (strictly <= 48h)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.timelapse_rounded, size: 17, color: AppColors.amber),
                      const SizedBox(width: 8),
                      Text(
                        'Timeline Horizon Cap (Max 48h)',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [12, 24, 36, 48].map((hrs) {
                      final active = _draft.clampedHorizonHours == hrs;
                      return ChoiceChip(
                        label: Text(hrs == 48 ? '48h (2 days)' : '${hrs}h'),
                        selected: active,
                        onSelected: (_) =>
                            _apply(_draft.copyWith(maxHorizonHours: hrs)),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // 3. Persistent Ongoing Notification
            _SettingToggleCard(
              icon: Icons.notifications_active_rounded,
              accent: AppColors.amber,
              title: 'Persistent Lockscreen Status',
              subtitle:
                  'Pinned notification always tells you what you must be doing right now.',
              value: _draft.persistentNotificationEnabled,
              onChanged: (v) =>
                  _apply(_draft.copyWith(persistentNotificationEnabled: v)),
            ),
            const SizedBox(height: 10),

            // 4. Exact Start Time Alerts
            _SettingToggleCard(
              icon: Icons.alarm_on_rounded,
              accent: AppColors.mint,
              title: 'Block Start Heads-Up Alerts',
              subtitle: 'Buzz with a high-priority alert the instant a block begins.',
              value: _draft.startAlertsEnabled,
              onChanged: (v) => _apply(_draft.copyWith(startAlertsEnabled: v)),
            ),
            const SizedBox(height: 10),

            // 5. Intrusive Nudge Cadence
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.campaign_rounded, size: 17, color: AppColors.okumPurple),
                      const SizedBox(width: 8),
                      Text(
                        'Intrusive Nudge Cadence',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Periodic reminders keeping you locked onto your current block.',
                    style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [0, 15, 20, 30, 45, 60].map((mins) {
                      final active = _draft.nudgeIntervalMinutes == mins;
                      return ChoiceChip(
                        label: Text(mins == 0 ? 'Off' : 'Every ${mins}m'),
                        selected: active,
                        onSelected: (_) =>
                            _apply(_draft.copyWith(nudgeIntervalMinutes: mins)),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // 6. Low-Timeline Warning Threshold
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.battery_alert_rounded, size: 17, color: AppColors.cyan),
                      const SizedBox(width: 8),
                      Text(
                        'Running-Out Warning Threshold',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [1, 2, 3].map((count) {
                      final active = _draft.lowTimelineThresholdBlocks == count;
                      return ChoiceChip(
                        label: Text('≤ $count block${count == 1 ? "" : "s"} left'),
                        selected: active,
                        onSelected: (_) => _apply(
                          _draft.copyWith(lowTimelineThresholdBlocks: count),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // 7. Overnight Quiet Hours
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.bedtime_rounded, size: 17, color: AppColors.indigo),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Overnight Quiet Hours',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            Text(
                              'Silences push buzz overnight; takeover still checks when opening Zwanane.',
                              style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: _draft.quietHoursEnabled,
                        onChanged: (v) =>
                            _apply(_draft.copyWith(quietHoursEnabled: v)),
                      ),
                    ],
                  ),
                  if (_draft.quietHoursEnabled) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _pickQuietTime(isStart: true),
                            icon: const Icon(Icons.nightlight_round, size: 15),
                            label: Text(
                              'Start ${_fmtHm(_draft.quietStartHour, _draft.quietStartMinute)}',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _pickQuietTime(isStart: false),
                            icon: const Icon(Icons.wb_sunny_rounded, size: 15),
                            label: Text(
                              'End ${_fmtHm(_draft.quietEndHour, _draft.quietEndMinute)}',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Test notification button
            OutlinedButton.icon(
              onPressed: () async {
                final anchor = TimioService.instance.buildAnchorCopy();
                await BackgroundService.instance.showTimioAlert(
                  title: anchor.title,
                  body: anchor.body,
                  notificationId: 41899,
                );
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Timio test notification dispatched.'),
                      duration: Duration(seconds: 2),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.notifications_outlined, size: 17),
              label: const Text('Send Test Notification'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingToggleCard extends StatelessWidget {
  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SettingToggleCard({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

