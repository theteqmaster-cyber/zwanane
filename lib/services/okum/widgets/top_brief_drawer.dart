import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../core/news/morning_press_service.dart';
import '../../../core/p2p/background_service.dart';
import '../../../core/telemetry/survey_engine.dart';
import '../../../core/theme/theme.dart';

/// Collapsible doorway drawer housing the Gateway-grade Morning Press broadsheet
/// (4 Groq-briefed stories + Card 5 Study Bridge) and telemetry-driven Poetic Micro-Surveys.
class TopBriefDrawer extends StatefulWidget {
  final VoidCallback? onOpenNotes;
  final VoidCallback? onOpenLibrary;
  final VoidCallback? onOpenQuickQuiz;
  final VoidCallback? onOpenStudyTracker;
  final VoidCallback? onOpenFocusRoom;

  const TopBriefDrawer({
    super.key,
    this.onOpenNotes,
    this.onOpenLibrary,
    this.onOpenQuickQuiz,
    this.onOpenStudyTracker,
    this.onOpenFocusRoom,
  });

  @override
  State<TopBriefDrawer> createState() => _TopBriefDrawerState();
}

class _TopBriefDrawerState extends State<TopBriefDrawer> {
  bool _isExpanded = false;
  DailyEdition? _edition;
  PoeticPrompt? _prompt;
  bool _isLoading = true;
  bool _isRefreshingNews = false;
  int _currentPage = 0;

  // Gateway-style auto-advance carousel state
  bool _isPaused = false;
  bool _isHovered = false;
  Timer? _autoAdvanceTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadBriefData());
  }

  @override
  void dispose() {
    _autoAdvanceTimer?.cancel();
    super.dispose();
  }

  void _syncAutoAdvanceTimer() {
    _autoAdvanceTimer?.cancel();
    if (!_isExpanded || _isPaused) return;
    _autoAdvanceTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!mounted || !_isExpanded || _isPaused || _isHovered) return;
      final cards = _cards;
      if (cards.length <= 1) return;
      setState(() {
        _currentPage = (_currentPage + 1) % cards.length;
      });
    });
  }

  List<PressCard> get _cards =>
      _edition?.cards.isNotEmpty == true
          ? _edition!.cards
          : const [MorningPressService.closingCard];

  Future<void> _loadBriefData() async {
    final results = await Future.wait([
      MorningPressService.instance.getDailyEdition(),
      SurveyEngine.instance.pickPrompt(),
    ]);

    if (!mounted) return;
    setState(() {
      _edition = results[0] as DailyEdition?;
      _prompt = results[1] as PoeticPrompt?;
      _isLoading = false;
      if (_currentPage >= _cards.length) _currentPage = 0;
    });
  }

  Future<void> _fetchFreshFourCards() async {
    if (_isRefreshingNews) return;
    setState(() => _isRefreshingNews = true);
    try {
      final fresh = await MorningPressService.instance.getDailyEdition(
        forceRefresh: true,
      );
      if (!mounted) return;
      setState(() {
        _edition = fresh;
        _currentPage = 0;
        _isRefreshingNews = false;
      });
      _syncAutoAdvanceTimer();
    } catch (_) {
      if (mounted) setState(() => _isRefreshingNews = false);
    }
  }

  void _selectPage(int index) {
    final cards = _cards;
    if (cards.isEmpty) return;
    final clamped = index.clamp(0, cards.length - 1);
    setState(() => _currentPage = clamped);
    _syncAutoAdvanceTimer();
  }

  void _stepPage(int delta) {
    final cards = _cards;
    if (cards.isEmpty) return;
    setState(() {
      _currentPage = (_currentPage + delta + cards.length) % cards.length;
    });
    _syncAutoAdvanceTimer();
  }

  Future<void> _handleSurveyChoice(int idx) async {
    final prompt = _prompt;
    if (prompt == null) return;
    final choice = prompt.choices[idx];

    await SurveyEngine.instance.recordResponse(
      prompt: prompt,
      choiceIndex: idx,
    );
    if (!mounted) return;

    setState(() {
      _prompt = null;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Noted: "${choice.label}"'),
        backgroundColor: AppColors.surfaceElevated,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );

    switch (choice.action) {
      case SurveyActionType.openNotes:
        widget.onOpenNotes?.call();
        break;
      case SurveyActionType.openLibrary:
        widget.onOpenLibrary?.call();
        break;
      case SurveyActionType.openQuickQuiz:
        widget.onOpenQuickQuiz?.call();
        break;
      case SurveyActionType.openStudyTracker:
        widget.onOpenStudyTracker?.call();
        break;
      case SurveyActionType.none:
        break;
    }
  }

  Color _accentForSlot(String slotId) {
    switch (slotId) {
      case 'systems':
        return AppColors.cyan;
      case 'ai_frontier':
        return AppColors.okumPurpleLight;
      case 'regional':
        return AppColors.mint;
      case 'wildcard':
        return AppColors.amber;
      case 'closing':
        return AppColors.mint;
      default:
        return AppColors.cyan;
    }
  }

  String _humanEditionDate() {
    final key = _edition?.dateKey;
    if (key != null && key.isNotEmpty) {
      final parsed = DateTime.tryParse(key);
      if (parsed != null) {
        return DateFormat('EEEE, MMM dd, yyyy').format(parsed);
      }
    }
    return DateFormat('EEEE, MMM dd, yyyy').format(DateTime.now());
  }

  @override
  Widget build(BuildContext context) {
    final hasPrompt = _prompt != null;
    final headlineCount =
        _edition?.cards.where((c) => !c.isClosingCard).length ?? 4;
    final hasGroq = _edition?.usedGroqDigest ?? false;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Slim collapsible doorway trigger pill (stays folded by default)
        InkWell(
          onTap: () {
            final next = !_isExpanded;
            setState(() => _isExpanded = next);
            _syncAutoAdvanceTimer();
            if (next &&
                (_edition == null ||
                    !_edition!.usedGroqDigest ||
                    _edition!.cards.any((c) => c.sourceName == 'Local Cache'))) {
              _loadBriefData();
            }
          },
          borderRadius: BorderRadius.circular(18),
          child: FrostedGlass(
            useBlur: false,
            borderRadius: BorderRadius.circular(18),
            color: AppColors.surfaceElevated.withValues(alpha: 0.58),
            border: Border.all(
              color: _isExpanded || hasPrompt
                  ? AppColors.amber.withValues(alpha: 0.45)
                  : AppColors.border,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                const Icon(
                  Icons.local_cafe_rounded,
                  size: 16,
                  color: AppColors.amber,
                ),
                const SizedBox(width: 8),
                Text(
                  _isLoading
                      ? 'The Morning Press'
                      : 'The Morning Press • $headlineCount today',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                if (hasGroq && !_isLoading) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.mint.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'Groq Brief',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.mint,
                      ),
                    ),
                  ),
                ],
                if (hasPrompt) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.okumPurple.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppColors.okumPurpleLight.withValues(alpha: 0.4),
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.auto_awesome,
                          size: 11,
                          color: AppColors.okumPurpleLight,
                        ),
                        SizedBox(width: 4),
                        Text(
                          '1 reflection',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: AppColors.okumPurpleLight,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const Spacer(),
                Text(
                  _isExpanded ? 'Fold' : 'Open',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textMuted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 4),
                AnimatedRotation(
                  turns: _isExpanded ? 0.5 : 0.0,
                  duration: const Duration(milliseconds: 200),
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),

        // Expanded Drawer Contents
        AnimatedSize(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _isExpanded
              ? Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Column(
                    children: [
                      if (_prompt != null) ...[
                        _buildSurveyCard(_prompt!),
                        const SizedBox(height: 10),
                      ],
                      _buildGatewayBroadsheet(),
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _buildSurveyCard(PoeticPrompt prompt) {
    return FrostedGlass(
      useBlur: false,
      borderRadius: BorderRadius.circular(18),
      color: AppColors.surfaceHighlight.withValues(alpha: 0.55),
      border: Border.all(color: AppColors.okumPurpleLight.withValues(alpha: 0.45)),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome, size: 14, color: AppColors.okumPurpleLight),
              const SizedBox(width: 6),
              const Text(
                'QUIET CHECK-IN',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.8,
                  color: AppColors.okumPurpleLight,
                ),
              ),
              const Spacer(),
              InkWell(
                onTap: () => setState(() => _prompt = null),
                child: Icon(Icons.close, size: 15, color: AppColors.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            prompt.question,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.45,
              color: AppColors.textPrimary,
              fontStyle: FontStyle.italic,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (int i = 0; i < prompt.choices.length; i++)
                InkWell(
                  onTap: () => _handleSurveyChoice(i),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.okumPurpleLight.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      prompt.choices[i].label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // =================== GATEWAY EDITORIAL HERO BROADSHEET ===================
  Widget _buildGatewayBroadsheet() {
    final cards = _cards;
    final safeIdx = _currentPage.clamp(0, cards.length - 1);
    final activeCard = cards[safeIdx];
    final accent = _accentForSlot(activeCard.slotId);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final usedGroq = _edition?.usedGroqDigest ?? false;

    final baseBg = isDark ? const Color(0xFF0A1222) : const Color(0xFFFFFFFF);
    final secondaryBg = isDark ? const Color(0xFF101C34) : const Color(0xFFF4F7FB);

    return MouseRegion(
      onEnter: (_) => _isHovered = true,
      onExit: (_) => _isHovered = false,
      child: GestureDetector(
        onHorizontalDragEnd: (details) {
          final v = details.primaryVelocity ?? 0;
          if (v < -250) {
            _stepPage(1);
          } else if (v > 250) {
            _stepPage(-1);
          }
        },
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [baseBg, secondaryBg],
            ),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.11)
                  : AppColors.border,
              width: 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.08),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Stack(
            children: [
              // 1. Ambient Editorial Backdrop Image or Category Radial Glow
              Positioned.fill(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 350),
                  child: _buildCardBackdrop(
                    key: ValueKey('bg_${activeCard.slotId}_${activeCard.imageUrl}'),
                    card: activeCard,
                    accent: accent,
                    baseBg: baseBg,
                    isDark: isDark,
                  ),
                ),
              ),

              // 2. Foreground Editorial Content
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 15, 18, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Masthead Header Row
                    _buildMastheadRow(
                      cardsCount: cards.length,
                      safeIdx: safeIdx,
                      usedGroq: usedGroq,
                    ),
                    const SizedBox(height: 14),

                    // Story Body with smooth transition
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 240),
                      switchInCurve: Curves.easeOutCubic,
                      child: _buildHeroStoryBody(
                        key: ValueKey('story_${activeCard.slotId}_${activeCard.title}'),
                        card: activeCard,
                        accent: accent,
                      ),
                    ),

                    const SizedBox(height: 14),

                    // Bottom Bar: 5 Numbered Category Switcher Pills + Dots
                    _buildCategoryFooterRow(cards, safeIdx, accent),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCardBackdrop({
    required Key key,
    required PressCard card,
    required Color accent,
    required Color baseBg,
    required bool isDark,
  }) {
    final hasImage = card.imageUrl.startsWith('http');
    return Stack(
      key: key,
      fit: StackFit.expand,
      children: [
        // Subtle category radial tint on right
        Positioned(
          top: -40,
          right: -40,
          child: Container(
            width: 300,
            height: 300,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  accent.withValues(alpha: isDark ? 0.20 : 0.12),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),

        // Editorial article photo gently masked on the right side
        if (hasImage)
          Positioned.fill(
            child: Align(
              alignment: Alignment.centerRight,
              child: FractionallySizedBox(
                widthFactor: 0.62,
                heightFactor: 1.0,
                child: Image.network(
                  card.imageUrl,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          ),

        // Readability gradient scrim so headline & brief always stay ultra-crisp
        if (hasImage)
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  stops: const [0.0, 0.42, 0.72, 1.0],
                  colors: [
                    baseBg,
                    baseBg.withValues(alpha: isDark ? 0.94 : 0.95),
                    baseBg.withValues(alpha: isDark ? 0.56 : 0.72),
                    baseBg.withValues(alpha: isDark ? 0.34 : 0.58),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildMastheadRow({
    required int cardsCount,
    required int safeIdx,
    required bool usedGroq,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 540;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                // Warm amber masthead badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.amber.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColors.amber.withValues(alpha: 0.42),
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.local_cafe_rounded, size: 12, color: AppColors.amber),
                      SizedBox(width: 5),
                      Text(
                        'THE MORNING PRESS',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.7,
                          color: AppColors.amber,
                        ),
                      ),
                    ],
                  ),
                ),

                // Date pill
                if (!isCompact)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.borderSubtle),
                    ),
                    child: Text(
                      _humanEditionDate(),
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),

                // 24h Locked Edition · Groq Brief badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: (usedGroq ? AppColors.mint : AppColors.cyan)
                        .withValues(alpha: 0.13),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: (usedGroq ? AppColors.mint : AppColors.cyan)
                          .withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        usedGroq ? Icons.lock_clock_rounded : Icons.rss_feed_rounded,
                        size: 11,
                        color: usedGroq ? AppColors.mint : AppColors.cyan,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        usedGroq
                            ? '24h Locked Edition · Groq Brief'
                            : '24h Edition · RSS Digest',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: usedGroq ? AppColors.mint : AppColors.cyan,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            // Right side controls: counter, pause/play, prev/next, refresh
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${safeIdx + 1} / $cardsCount',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(width: 8),
                _mastheadIconBtn(
                  tooltip: _isPaused ? 'Resume Auto-Advance' : 'Pause Auto-Advance',
                  icon: _isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                  onTap: () {
                    setState(() => _isPaused = !_isPaused);
                    _syncAutoAdvanceTimer();
                  },
                ),
                const SizedBox(width: 4),
                _mastheadIconBtn(
                  tooltip: 'Previous Story',
                  icon: Icons.arrow_back_rounded,
                  onTap: () => _stepPage(-1),
                ),
                const SizedBox(width: 4),
                _mastheadIconBtn(
                  tooltip: 'Next Story',
                  icon: Icons.arrow_forward_rounded,
                  onTap: () => _stepPage(1),
                ),
                const SizedBox(width: 4),
                _mastheadIconBtn(
                  tooltip: 'Fetch New 4 Stories',
                  icon: Icons.refresh_rounded,
                  isBusy: _isRefreshingNews,
                  onTap: _isRefreshingNews ? null : _fetchFreshFourCards,
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _mastheadIconBtn({
    required String tooltip,
    required IconData icon,
    required VoidCallback? onTap,
    bool isBusy = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.borderSubtle),
          ),
          child: isBusy
              ? const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.7,
                    color: AppColors.cyan,
                  ),
                )
              : Icon(icon, size: 14, color: AppColors.textPrimary),
        ),
      ),
    );
  }

  Widget _buildHeroStoryBody({
    required Key key,
    required PressCard card,
    required Color accent,
  }) {
    if (card.isClosingCard) {
      return Column(
        key: key,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: AppColors.mint.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(6),
            ),
            child: const Text(
              'THE STUDY BRIDGE',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
                color: AppColors.mint,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            card.title,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            card.summary,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.5,
              fontStyle: FontStyle.italic,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (widget.onOpenFocusRoom != null)
                ElevatedButton.icon(
                  onPressed: () {
                    setState(() => _isExpanded = false);
                    _syncAutoAdvanceTimer();
                    widget.onOpenFocusRoom!.call();
                  },
                  icon: const Icon(Icons.spa_rounded, size: 15),
                  label: const Text('Enter Focus Room', style: TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.mint,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                    minimumSize: Size.zero,
                  ),
                ),
              OutlinedButton.icon(
                onPressed: () {
                  setState(() => _isExpanded = false);
                  _syncAutoAdvanceTimer();
                  widget.onOpenLibrary?.call();
                },
                icon: const Icon(Icons.menu_book_rounded, size: 14),
                label: const Text('Open Ulwazi', style: TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.cyan,
                  side: BorderSide(color: AppColors.cyan.withValues(alpha: 0.45)),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  minimumSize: Size.zero,
                ),
              ),
              TextButton(
                onPressed: () {
                  setState(() => _isExpanded = false);
                  _syncAutoAdvanceTimer();
                },
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.textMuted,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  minimumSize: Size.zero,
                ),
                child: const Text('Fold paper', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ],
      );
    }

    final metaLine = [
      if (card.sourceName.isNotEmpty) card.sourceName,
      if (card.publishedAt.isNotEmpty) card.publishedAt,
    ].join('  •  ');

    return InkWell(
      key: key,
      onTap: () => _openPressReaderSheet(card),
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Category badge + Source + Timestamp
            Wrap(
              spacing: 10,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: accent.withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    card.columnLabel.toUpperCase(),
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: accent,
                    ),
                  ),
                ),
                if (metaLine.isNotEmpty)
                  Text(
                    metaLine,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textMuted,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),

            // Bold Headline
            Text(
              card.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                height: 1.25,
                letterSpacing: -0.35,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),

            // 2-Sentence Groq Brief
            Text(
              card.summary,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: AppColors.textSecondary,
              ),
            ),

            // Warm Amber Key Takeaway + Read Source Button
            if (card.takeaway.isNotEmpty || card.url.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (card.takeaway.isNotEmpty)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 1),
                          child: Icon(
                            Icons.lightbulb_rounded,
                            size: 14,
                            color: AppColors.amber,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            card.takeaway,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontStyle: FontStyle.italic,
                              height: 1.4,
                              color: AppColors.amber.withValues(alpha: 0.92),
                            ),
                          ),
                        ),
                      ],
                    ),
                  if (card.url.isNotEmpty)
                    InkWell(
                      onTap: () => BackgroundService.instance.openExternalUrl(card.url),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.cyan.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppColors.cyan.withValues(alpha: 0.42),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Read Source',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.cyan,
                              ),
                            ),
                            SizedBox(width: 4),
                            Icon(
                              Icons.north_east_rounded,
                              size: 13,
                              color: AppColors.cyan,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryFooterRow(
    List<PressCard> cards,
    int safeIdx,
    Color activeAccent,
  ) {
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: List.generate(cards.length, (i) {
                final c = cards[i];
                final selected = i == safeIdx;
                final pillLabel = '${i + 1}. ${c.columnLabel}';
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: InkWell(
                    onTap: () => _selectPage(i),
                    borderRadius: BorderRadius.circular(10),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? AppColors.surfaceElevated.withValues(alpha: 0.95)
                            : AppColors.surface.withValues(alpha: 0.42),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected
                              ? activeAccent.withValues(alpha: 0.6)
                              : AppColors.borderSubtle,
                        ),
                      ),
                      child: Text(
                        pillLabel,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected
                              ? AppColors.textPrimary
                              : AppColors.textMuted,
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(cards.length, (i) {
            final active = i == safeIdx;
            return GestureDetector(
              onTap: () => _selectPage(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                margin: const EdgeInsets.symmetric(horizontal: 2.5),
                width: active ? 16 : 5,
                height: 5,
                decoration: BoxDecoration(
                  color: active ? AppColors.amber : AppColors.border,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            );
          }),
        ),
      ],
    );
  }

  void _openPressReaderSheet(PressCard card) {
    final accent = _accentForSlot(card.slotId);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    card.columnLabel.toUpperCase(),
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: accent,
                    ),
                  ),
                ),
                const Spacer(),
                if (card.sourceName.isNotEmpty)
                  Text(
                    card.publishedAt.isNotEmpty
                        ? '${card.sourceName} · ${card.publishedAt}'
                        : card.sourceName,
                    style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              card.title,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                height: 1.3,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              card.summary,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.5,
                color: AppColors.textSecondary,
              ),
            ),
            if (card.takeaway.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.amber.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppColors.amber.withValues(alpha: 0.30),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.lightbulb_rounded, size: 16, color: AppColors.amber),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        card.takeaway,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontStyle: FontStyle.italic,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (card.url.isNotEmpty) ...[
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        BackgroundService.instance.openExternalUrl(card.url);
                      },
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: const Text('Read Full Story'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: card.url));
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Article link copied to clipboard'),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 15),
                    label: const Text('Copy'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
