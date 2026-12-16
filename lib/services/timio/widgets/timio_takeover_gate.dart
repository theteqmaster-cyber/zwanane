import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/models/timio_model.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/theme_controller.dart';
import '../timio_service.dart';
import 'timio_block_sheet.dart';
import 'timio_hourglass_logo.dart';

/// Full-screen intrusive takeover overlay rendered above [MainShell] whenever
/// Timio Guard is enabled and the user has 0 active or upcoming blocks.
/// Unlocks Zwanane immediately as soon as 1 valid block (within 48h) is added.
class TimioTakeoverGate extends StatefulWidget {
  const TimioTakeoverGate({super.key});

  @override
  State<TimioTakeoverGate> createState() => _TimioTakeoverGateState();
}

class _TimioTakeoverGateState extends State<TimioTakeoverGate> {
  final TextEditingController _titleController = TextEditingController();
  String _category = 'study';
  int _startDelayMinutes = 0; // 0 = Now, 15 = +15m, 30 = +30m, -1 = custom
  DateTime? _customStart;
  int _durationMinutes = 60;
  String? _errorText;
  bool _submitting = false;

  static const List<String> _quickTemplates = [
    'Focused Study Session',
    'Build & Code Sprint',
    'Lecture Notes Review',
    'Assignment Deep Work',
    'Errands & Reset',
  ];

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  DateTime _resolveStart() {
    if (_startDelayMinutes == -1 && _customStart != null) {
      return _customStart!;
    }
    return DateTime.now().add(Duration(minutes: _startDelayMinutes));
  }

  Future<void> _pickCustomStart() async {
    final now = DateTime.now();
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_customStart ?? now),
    );
    if (picked == null || !mounted) return;
    var candidate = DateTime(now.year, now.month, now.day, picked.hour, picked.minute);
    if (candidate.isBefore(now.subtract(const Duration(minutes: 2)))) {
      candidate = candidate.add(const Duration(days: 1));
    }
    setState(() {
      _customStart = candidate;
      _startDelayMinutes = -1;
      _errorText = null;
    });
  }

  Future<void> _lockInAndUnlock() async {
    if (_submitting) return;
    final start = _resolveStart();
    final end = start.add(Duration(minutes: _durationMinutes));

    setState(() {
      _submitting = true;
      _errorText = null;
    });

    final err = await TimioService.instance.addBlock(
      title: _titleController.text,
      category: _category,
      startTime: start,
      endTime: end,
    );

    if (!mounted) return;
    if (err != null) {
      setState(() {
        _submitting = false;
        _errorText = err;
      });
    }
  }

  Future<void> _triggerMomentOfMadness(String reasonTag) async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _errorText = null;
    });
    await TimioService.instance.triggerMomentOfMadness(
      reasonTag: reasonTag,
      source: 'takeover_gate',
    );
    if (!mounted) return;
    setState(() => _submitting = false);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = ThemeController.instance.isDark;
    final start = _resolveStart();
    final end = start.add(Duration(minutes: _durationMinutes));
    final fmt = DateFormat('HH:mm');
    final meta = TimioBlock.categoryMeta(_category);
    final maxH = TimioService.instance.settings.clampedHorizonHours;

    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? const [Color(0xFF070B14), Color(0xFF131126), Color(0xFF090F1D)]
                : const [Color(0xFFF8FAFC), Color(0xFFFEF3C7), Color(0xFFF1F5F9)],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // Top Guard Status Header
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 12, 6),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: AppColors.rose.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: AppColors.rose.withValues(alpha: 0.4)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.lock_clock_rounded, size: 14, color: AppColors.rose),
                          SizedBox(width: 6),
                          Text(
                            'TIMIO GUARD ACTIVE',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                              color: AppColors.rose,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Timio Settings',
                      icon: Icon(Icons.tune_rounded, color: AppColors.textSecondary),
                      onPressed: () => showTimioSettingsSheet(context),
                    ),
                  ],
                ),
              ),

              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Column(
                        children: [
                          const TimioHourglassLogo(
                            size: 84,
                            progress: 0.92,
                            accentColor: AppColors.amber,
                            isUrgent: true,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'What Must You Be Doing?',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 25,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Your ${maxH}h Timio timeline is empty. Lock in at least 1 active or upcoming block to unlock Zwanane.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.4,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 22),

                          // Fast Takeover Claim Card
                          FrostedGlass(
                            useBlur: false,
                            padding: const EdgeInsets.all(18),
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(
                              color: meta.color.withValues(alpha: 0.35),
                              width: 1.2,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextField(
                                  controller: _titleController,
                                  textCapitalization: TextCapitalization.sentences,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary,
                                  ),
                                  decoration: const InputDecoration(
                                    labelText: 'Your next time-anchored block',
                                    hintText: 'e.g. Finish Algorithms lab report',
                                    prefixIcon: Icon(Icons.hourglass_bottom_rounded, size: 19),
                                  ),
                                ),
                                const SizedBox(height: 10),

                                // One-tap quick fill chips
                                SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: _quickTemplates.map((tpl) {
                                      return Padding(
                                        padding: const EdgeInsets.only(right: 6),
                                        child: ActionChip(
                                          label: Text(
                                            tpl,
                                            style: const TextStyle(fontSize: 11),
                                          ),
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () {
                                            _titleController.text = tpl;
                                            setState(() => _errorText = null);
                                          },
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ),
                                const SizedBox(height: 14),

                                // Category row
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: TimioBlock.categories.map((cat) {
                                    final selected = _category == cat.id;
                                    return InkWell(
                                      onTap: () => setState(() => _category = cat.id),
                                      borderRadius: BorderRadius.circular(10),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: selected
                                              ? cat.color.withValues(alpha: 0.18)
                                              : AppColors.surfaceElevated,
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(
                                            color: selected ? cat.color : AppColors.border,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(cat.icon, size: 14, color: cat.color),
                                            const SizedBox(width: 5),
                                            Text(
                                              cat.label,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: selected
                                                    ? FontWeight.w700
                                                    : FontWeight.w500,
                                                color: selected
                                                    ? cat.color
                                                    : AppColors.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                                const SizedBox(height: 14),

                                // Start Time Selector
                                Text(
                                  'START TIME',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.9,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    ChoiceChip(
                                      label: const Text('Right Now'),
                                      selected: _startDelayMinutes == 0,
                                      onSelected: (_) =>
                                          setState(() => _startDelayMinutes = 0),
                                    ),
                                    ChoiceChip(
                                      label: const Text('+15m'),
                                      selected: _startDelayMinutes == 15,
                                      onSelected: (_) =>
                                          setState(() => _startDelayMinutes = 15),
                                    ),
                                    ChoiceChip(
                                      label: const Text('+30m'),
                                      selected: _startDelayMinutes == 30,
                                      onSelected: (_) =>
                                          setState(() => _startDelayMinutes = 30),
                                    ),
                                    ChoiceChip(
                                      label: Text(
                                        _startDelayMinutes == -1 && _customStart != null
                                            ? fmt.format(_customStart!)
                                            : 'Pick Time',
                                      ),
                                      selected: _startDelayMinutes == -1,
                                      onSelected: (_) => _pickCustomStart(),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),

                                // Duration Selector
                                Text(
                                  'DURATION',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.9,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [30, 45, 60, 90, 120].map((mins) {
                                    final label = mins >= 60
                                        ? (mins % 60 == 0
                                            ? '${mins ~/ 60}h'
                                            : '${mins ~/ 60}.5h')
                                        : '${mins}m';
                                    return ChoiceChip(
                                      label: Text(label),
                                      selected: _durationMinutes == mins,
                                      onSelected: (_) =>
                                          setState(() => _durationMinutes = mins),
                                    );
                                  }).toList(),
                                ),
                                const SizedBox(height: 14),

                                // Live schedule summary pill
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceElevated,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: AppColors.border),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(Icons.schedule_rounded, size: 16, color: meta.color),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '${fmt.format(start)} – ${fmt.format(end)} • ${_durationMinutes >= 60 ? "${_durationMinutes ~/ 60}h ${_durationMinutes % 60}m" : "${_durationMinutes}m"}',
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.textPrimary,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        'Max ${maxH}h',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),

                                if (_errorText != null) ...[
                                  const SizedBox(height: 10),
                                  Text(
                                    _errorText!,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.rose,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 16),

                                ElevatedButton.icon(
                                  onPressed: _submitting ? null : _lockInAndUnlock,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: meta.color,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 15),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  icon: const Icon(Icons.lock_open_rounded, size: 19),
                                  label: const Text(
                                    'Lock In & Unlock Zwanane',
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),

                          // Honest 5-minute Bypass Strip: Moment of Madness
                          Container(
                            key: const Key('moment_of_madness_strip'),
                            padding: const EdgeInsets.fromLTRB(16, 13, 16, 14),
                            decoration: BoxDecoration(
                              color: AppColors.rose.withValues(alpha: isDark ? 0.09 : 0.06),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: AppColors.rose.withValues(alpha: 0.30),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(6),
                                      decoration: BoxDecoration(
                                        color: AppColors.rose.withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                      child: const Icon(
                                        Icons.local_fire_department_rounded,
                                        size: 16,
                                        color: AppColors.rose,
                                      ),
                                    ),
                                    const SizedBox(width: 9),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Moment of Madness · 5-Min Bypass',
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w800,
                                              color: AppColors.textPrimary,
                                            ),
                                          ),
                                          Text(
                                            'Need Zwanane real quick? Pick an honest tag instead of faking a block — logged for lost-time analytics.',
                                            style: TextStyle(
                                              fontSize: 11,
                                              height: 1.3,
                                              color: AppColors.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: TimioBlock.momentOfMadnessReasonTags.map((tag) {
                                    return ActionChip(
                                      key: Key('moment_of_madness_tag_$tag'),
                                      avatar: const Icon(
                                        Icons.bolt_rounded,
                                        size: 15,
                                        color: AppColors.rose,
                                      ),
                                      label: Text(
                                        '$tag (5m)',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.rose,
                                        ),
                                      ),
                                      backgroundColor:
                                          AppColors.rose.withValues(alpha: 0.12),
                                      side: BorderSide(
                                        color: AppColors.rose.withValues(alpha: 0.42),
                                      ),
                                      onPressed: _submitting
                                          ? null
                                          : () => _triggerMomentOfMadness(tag),
                                    );
                                  }).toList(),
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
            ],
          ),
        ),
      ),
    );
  }
}

