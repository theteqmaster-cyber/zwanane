import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/constants.dart';
import '../../core/database/database_helper.dart';
import '../../core/models/app_review_model.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/p2p/device_identity.dart';
import '../../core/p2p/sync_engine.dart';
import '../../core/theme/theme.dart';
import '../fr/widgets/p2p_sync_pill.dart';

/// Offline-first Zwanane App Review & Bug Feedback Screen (mSpot-style).
/// Dual-track:
/// - `✨ Liked / Experience` (1–5 satisfaction stars)
/// - `🐛 Bug / Issue` (1–5 severity stars)
/// Stores in SQLite `app_reviews`, P2P-syncs across phone & laptop, and mirrors to `~/Zwanane/zwanane_reviews.json`.
class AppReviewScreen extends StatefulWidget {
  const AppReviewScreen({super.key});

  @override
  State<AppReviewScreen> createState() => _AppReviewScreenState();
}

class _AppReviewScreenState extends State<AppReviewScreen> {
  static const Duration _cooldownDuration = Duration(seconds: 60);

  final TextEditingController _msgCtrl = TextEditingController();
  String _feedbackType = 'like'; // 'like' or 'bug'
  int _selectedStars = 0;
  String _selectedArea = 'Overall App';
  bool _isSubmitting = false;
  List<AppReviewModel> _history = [];
  DateTime? _lastSubmittedAt;
  Duration _remainingCooldown = Duration.zero;
  Timer? _cooldownTimer;

  @override
  void initState() {
    super.initState();
    SyncEngine.instance.remoteChangeVersion.addListener(_loadReviews);
    _loadReviews();
  }

  @override
  void dispose() {
    SyncEngine.instance.remoteChangeVersion.removeListener(_loadReviews);
    _cooldownTimer?.cancel();
    _msgCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadReviews() async {
    final items = await DatabaseHelper.instance.getAllAppReviews();
    DateTime? latest;
    if (items.isNotEmpty) latest = items.first.createdAt;
    if (!mounted) return;
    setState(() {
      _history = items;
      _lastSubmittedAt = latest;
      _remainingCooldown = _calcRemaining(latest);
    });
    _startCooldownTickerIfNeeded();
  }

  Duration _calcRemaining(DateTime? last) {
    if (last == null) return Duration.zero;
    final elapsed = DateTime.now().difference(last);
    if (elapsed >= _cooldownDuration) return Duration.zero;
    return _cooldownDuration - elapsed;
  }

  void _startCooldownTickerIfNeeded() {
    _cooldownTimer?.cancel();
    if (_remainingCooldown <= Duration.zero) return;
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      final left = _calcRemaining(_lastSubmittedAt);
      setState(() => _remainingCooldown = left);
      if (left <= Duration.zero) t.cancel();
    });
  }

  String _starLabel(int stars) {
    if (_feedbackType == 'bug') {
      switch (stars) {
        case 1:
          return 'Tiny Cosmetic Glitch';
        case 2:
          return 'Minor Annoyance';
        case 3:
          return 'Noticeable Bug';
        case 4:
          return 'Major Functional Issue';
        case 5:
          return 'Critical Blocker!';
        default:
          return 'Select bug impact (1–5 ★)';
      }
    }
    switch (stars) {
      case 1:
        return 'Needs Urgent Work';
      case 2:
        return 'Rough Experience';
      case 3:
        return 'Good, Room to Polish';
      case 4:
        return 'Great Experience';
      case 5:
        return 'Loving Zwanane!';
      default:
        return 'Tap stars to rate what you liked';
    }
  }

  Color _starColor(int stars) {
    if (_feedbackType == 'bug') {
      switch (stars) {
        case 1:
          return AppColors.cyan;
        case 2:
          return AppColors.amber;
        case 3:
          return const Color(0xFFF97316);
        case 4:
        case 5:
          return AppColors.rose;
        default:
          return AppColors.textMuted;
      }
    }
    switch (stars) {
      case 1:
        return AppColors.rose;
      case 2:
        return const Color(0xFFF97316);
      case 3:
        return AppColors.amber;
      case 4:
        return AppColors.emerald;
      case 5:
        return AppColors.okumPurpleLight;
      default:
        return AppColors.textMuted;
    }
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    if (_remainingCooldown > Duration.zero) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Please wait ${_remainingCooldown.inSeconds}s before submitting another review.')),
      );
      return;
    }
    if (_selectedStars < 1 || _selectedStars > 5) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _feedbackType == 'bug'
                ? 'Please select 1–5 stars for bug severity.'
                : 'Please tap 1–5 stars to rate your experience.',
          ),
        ),
      );
      return;
    }
    final msg = _msgCtrl.text.trim();
    if (msg.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please leave a short note describing what you liked or the bug.')),
      );
      return;
    }

    setState(() => _isSubmitting = true);
    HapticFeedback.mediumImpact();

    try {
      final now = DateTime.now();
      final review = AppReviewModel(
        id: const Uuid().v4(),
        feedbackType: _feedbackType,
        rating: _selectedStars,
        area: _selectedArea,
        message: msg,
        appVersion: AppConstants.displayVersion,
        deviceName: DeviceIdentity.instance.deviceName,
        platform: Platform.operatingSystem,
        createdAt: now,
        updatedAt: now,
      );
      await DatabaseHelper.instance.upsertAppReview(
        review,
        DeviceIdentity.instance.deviceId,
      );
      SyncEngine.instance.notifyLocalMutation();
      SyncEngine.instance.triggerQuickSync();

      _msgCtrl.clear();
      if (mounted) FocusScope.of(context).unfocus();
      await _loadReviews();
      if (!mounted) return;
      setState(() => _selectedStars = 0);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _feedbackType == 'bug'
                ? '🐛 Bug report saved & synced to ~/Zwanane/zwanane_reviews.json!'
                : '⭐ Review saved & synced to ~/Zwanane/zwanane_reviews.json!',
          ),
          backgroundColor: AppColors.emerald,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final likes = _history.where((r) => !r.isBug).toList();
    final bugs = _history.where((r) => r.isBug).toList();
    final avgLike = likes.isEmpty
        ? 0.0
        : likes.fold<int>(0, (s, r) => s + r.rating) / likes.length;
    final inCooldown = _remainingCooldown > Duration.zero;
    final activeAccent = _feedbackType == 'bug' ? AppColors.rose : AppColors.amber;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        leadingWidth: 90,
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: Icon(Icons.home_rounded, size: 20, color: AppColors.textPrimary),
              onPressed: () => AppNavigation.toHome(context),
            ),
            if (Navigator.canPop(context))
              IconButton(
                icon: Icon(Icons.arrow_back_rounded, size: 20, color: AppColors.textPrimary),
                onPressed: () => Navigator.pop(context),
              ),
          ],
        ),
        title: Row(
          children: [
            const Icon(Icons.star_rounded, size: 20, color: AppColors.amber),
            const SizedBox(width: 8),
            Text(
              'Zwanane Feedback & Bugs',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
            ),
          ],
        ),
        actions: const [
          P2PSyncPill(),
          SizedBox(width: 10),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
        children: [
          // Summary Banner
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        likes.isEmpty
                            ? 'Share Your Zwanane Feedback'
                            : '${avgLike.toStringAsFixed(1)} ★ Average Experience',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${likes.length} review(s) · ${bugs.length} bug report(s) · ${AppConstants.displayVersion}',
                        style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.mint.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    'P2P Synced',
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.mint),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Feedback Composer Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: activeAccent.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Dual-Track Toggle: What I Liked vs Bug / Issue
                Row(
                  children: [
                    Expanded(
                      child: _typeToggle(
                        type: 'like',
                        icon: Icons.auto_awesome_rounded,
                        label: 'What I Liked ★',
                        color: AppColors.amber,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _typeToggle(
                        type: 'bug',
                        icon: Icons.bug_report_rounded,
                        label: 'Report a Bug ★',
                        color: AppColors.rose,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Interactive 1–5 Star Selector
                Center(
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(5, (i) {
                          final star = i + 1;
                          final lit = star <= _selectedStars;
                          return IconButton(
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              setState(() => _selectedStars = star);
                            },
                            iconSize: 36,
                            icon: Icon(
                              lit ? Icons.star_rounded : Icons.star_outline_rounded,
                              color: lit ? _starColor(_selectedStars) : AppColors.textMuted,
                            ),
                          );
                        }),
                      ),
                      Text(
                        _starLabel(_selectedStars),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: _starColor(_selectedStars),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // Area Chips
                Text(
                  'Which Zwanane area?',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: AppReviewModel.areas.map((area) {
                    final sel = _selectedArea == area;
                    return InkWell(
                      onTap: () => setState(() => _selectedArea = area),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: sel ? activeAccent.withValues(alpha: 0.16) : AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: sel ? activeAccent : AppColors.border),
                        ),
                        child: Text(
                          area,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: sel ? FontWeight.w800 : FontWeight.w500,
                            color: sel ? activeAccent : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),

                TextField(
                  controller: _msgCtrl,
                  minLines: 3,
                  maxLines: 5,
                  style: TextStyle(fontSize: 13.5, color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    labelText: _feedbackType == 'bug'
                        ? 'Describe the bug & how to reproduce it'
                        : 'What did you enjoy or want improved?',
                    hintText: _feedbackType == 'bug'
                        ? 'e.g. On Android, tapping ... froze or showed ...'
                        : 'e.g. Uplite nudges and Qprint quick counter feel super smooth!',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 14),

                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: (_isSubmitting || inCooldown) ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: activeAccent,
                      foregroundColor: _feedbackType == 'bug' ? Colors.white : Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: _isSubmitting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(_feedbackType == 'bug' ? Icons.bug_report_rounded : Icons.send_rounded, size: 18),
                    label: Text(
                      inCooldown
                          ? 'Cooldown (${_remainingCooldown.inSeconds}s)...'
                          : (_feedbackType == 'bug' ? 'Submit Bug Report' : 'Submit App Review'),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // History Header
          Text(
            'RECENT FEEDBACK & BUGS (${_history.length})',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(height: 10),

          if (_history.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 30),
              alignment: Alignment.center,
              child: Text(
                'No reviews or bugs logged yet — your first entry appears here & exports to ~/Zwanane/zwanane_reviews.json.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
            )
          else
            ..._history.map((r) {
              final badgeColor = r.isBug ? AppColors.rose : AppColors.amber;
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: badgeColor.withValues(alpha: 0.3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            r.isBug ? 'BUG' : 'REVIEW',
                            style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: badgeColor),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Text(
                          r.area,
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                        ),
                        const Spacer(),
                        Text(
                          '${'★' * r.rating}${'☆' * (5 - r.rating)}',
                          style: TextStyle(fontSize: 13, color: badgeColor, letterSpacing: 1),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Text(
                      r.message,
                      style: TextStyle(fontSize: 12.5, height: 1.4, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${DateFormat('d MMM yyyy · HH:mm').format(r.createdAt)} · ${r.appVersion} · ${r.deviceName} (${r.platform})',
                      style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _typeToggle({
    required String type,
    required IconData icon,
    required String label,
    required Color color,
  }) {
    final active = _feedbackType == type;
    return InkWell(
      onTap: () => setState(() {
        _feedbackType = type;
        _selectedStars = 0;
      }),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        decoration: BoxDecoration(
          color: active ? color.withValues(alpha: 0.16) : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: active ? color : AppColors.border, width: active ? 1.5 : 1),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: active ? color : AppColors.textMuted),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                color: active ? color : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
