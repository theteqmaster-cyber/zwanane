import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/database_helper.dart';
import '../../core/models/faith_verse_model.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/p2p/device_identity.dart';
import '../../core/theme/theme.dart';

class FaithWordScreen extends StatefulWidget {
  const FaithWordScreen({super.key});

  @override
  State<FaithWordScreen> createState() => _FaithWordScreenState();
}

class _FaithWordScreenState extends State<FaithWordScreen> {
  List<FaithVerse> _verses = [];
  FaithVerse? _todayVerse;
  int _streakDays = 0;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  String _getTodayKey() {
    final now = DateTime.now();
    return "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
  }

  Future<void> _loadData() async {
    final todayKey = _getTodayKey();
    final today = await DatabaseHelper.instance.getTodayFaithVerse(todayKey);
    final all = await DatabaseHelper.instance.getAllFaithVerses();
    final streak = await DatabaseHelper.instance.getFaithStreakDays();
    if (mounted) {
      setState(() {
        _todayVerse = today;
        _verses = all;
        _streakDays = streak;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          'Faith Word',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
        ),
        leadingWidth: Navigator.canPop(context) ? 84 : 48,
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: Icon(Icons.home_rounded, size: 20, color: AppColors.textPrimary),
              tooltip: 'Home Dashboard',
              onPressed: () => AppNavigation.toHome(context),
            ),
            if (Navigator.canPop(context))
              IconButton(
                icon: Icon(Icons.arrow_back_rounded, size: 20, color: AppColors.textPrimary),
                tooltip: 'Back',
                onPressed: () => Navigator.pop(context),
              ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.add_rounded, size: 22, color: AppColors.textPrimary),
            tooltip: 'Record Verse',
            onPressed: () => _showAddVerseSheet(context),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadData,
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                children: [
                  // Streak & Encouragement Banner
                  _buildStreakCard(),
                  const SizedBox(height: 16),

                  // Today's Spotlight
                  _buildTodaySpotlight(),
                  const SizedBox(height: 20),

                  // History Timeline Header
                  Row(
                    children: [
                      Icon(Icons.history_edu_rounded, size: 18, color: AppColors.textSecondary),
                      const SizedBox(width: 8),
                      Text(
                        'Scripture Reflections',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                      ),
                      const Spacer(),
                      Text(
                        '${_verses.length} recorded',
                        style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  if (_verses.isEmpty)
                    _buildEmptyState()
                  else
                    ..._verses.map((verse) => _buildVerseCard(verse)),
                  const SizedBox(height: 40),
                ],
              ),
            ),
    );
  }

  Widget _buildStreakCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.gold.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(Icons.auto_stories_rounded, size: 24, color: AppColors.gold),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '$_streakDays Days Consistent',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.emerald.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        _todayVerse != null ? 'Today Completed' : 'Pending Today',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: _todayVerse != null ? AppColors.emerald : AppColors.amber,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '"I can do all things through Christ who strengthens me." — Phil 4:13',
                  style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTodaySpotlight() {
    if (_todayVerse == null) {
      return InkWell(
        onTap: () => _showAddVerseSheet(context),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.gold.withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.gold.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.add_rounded, size: 20, color: AppColors.gold),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Record Today\'s Word',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Take a moment to record 1 verse and your thoughts for today.',
                      style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios_rounded, size: 14, color: AppColors.textMuted),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.gold.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Today\'s Verse',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.gold),
                ),
              ),
              const Spacer(),
              Text(
                DateFormat.jm().format(_todayVerse!.timestamp),
                style: TextStyle(fontSize: 11, color: AppColors.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _todayVerse!.verseReference,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 6),
          Text(
            '"${_todayVerse!.verseText}"',
            style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.textSecondary),
          ),
          if (_todayVerse!.reflection.isNotEmpty) ...[
            Divider(height: 20, color: AppColors.border),
            Text(
              _todayVerse!.reflection,
              style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.textPrimary),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildVerseCard(FaithVerse verse) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  verse.verseReference,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                ),
              ),
              Text(
                DateFormat.yMMMd().format(verse.timestamp),
                style: TextStyle(fontSize: 11, color: AppColors.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '"${verse.verseText}"',
            style: TextStyle(fontSize: 12, height: 1.4, fontStyle: FontStyle.italic, color: AppColors.textSecondary),
          ),
          if (verse.reflection.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                verse.reflection,
                style: TextStyle(fontSize: 11, color: AppColors.textPrimary),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 40),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.menu_book_rounded, size: 36, color: AppColors.textMuted),
          SizedBox(height: 10),
          Text(
            'No scriptures recorded yet. Tap + to log your first verse.',
            style: TextStyle(fontSize: 13, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }

  void _showAddVerseSheet(BuildContext context) {
    final refController = TextEditingController();
    final textController = TextEditingController();
    final reflectionController = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
          left: 16,
          right: 16,
          top: 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Record Daily Scripture', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  IconButton(icon: const Icon(Icons.close_rounded, size: 20), onPressed: () => Navigator.pop(ctx)),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: refController,
                decoration: const InputDecoration(labelText: 'Scripture Reference *', hintText: 'e.g. Philippians 4:13'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: textController,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Verse Text *', hintText: 'I can do all things through Christ...'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: reflectionController,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Personal Reflection / Today\'s Notes', hintText: 'What did God speak to you today?'),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () async {
                    final ref = refController.text.trim();
                    final text = textController.text.trim();
                    if (ref.isEmpty || text.isEmpty) return;
                    const uuid = Uuid();
                    final now = DateTime.now();
                    final verse = FaithVerse(
                      id: uuid.v4(),
                      verseReference: ref,
                      verseText: text,
                      reflection: reflectionController.text.trim(),
                      dateKey: _getTodayKey(),
                      timestamp: now,
                      createdAt: now,
                      updatedAt: now,
                    );
                    await DatabaseHelper.instance.upsertFaithVerse(verse, DeviceIdentity.instance.deviceId);
                    if (!ctx.mounted) return;
                    Navigator.pop(ctx);
                    _loadData();
                  },
                  child: const Text('Save to Scripture Journal'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
