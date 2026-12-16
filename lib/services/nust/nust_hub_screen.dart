import 'package:flutter/material.dart';

import '../../core/navigation/app_navigation.dart';
import '../../core/theme/theme.dart';
import '../timio/timio_screen.dart';
import '../notak/notak_screen.dart';
import '../ulwazi/ulwazi_screen.dart';
import '../focus_room/focus_room_hub_screen.dart';
import '../notak/course_management_screen.dart';
import '../fr/widgets/p2p_sync_pill.dart';

class NustHubScreen extends StatefulWidget {
  final int? initialTab;

  const NustHubScreen({super.key, this.initialTab});

  @override
  State<NustHubScreen> createState() => _NustHubScreenState();
}

class _NustHubScreenState extends State<NustHubScreen> {
  late int _currentTab;

  final List<({String label, IconData icon, Color color})> _tabs = const [
    (label: 'Timio', icon: Icons.hourglass_bottom_rounded, color: AppColors.amber),
    (label: 'Notes', icon: Icons.edit_note_rounded, color: AppColors.indigo),
    (label: 'Library', icon: Icons.menu_book_rounded, color: AppColors.cyan),
    (label: 'Focus', icon: Icons.spa_rounded, color: AppColors.mint),
    (label: 'Courses', icon: Icons.school_rounded, color: AppColors.mint),
  ];

  @override
  void initState() {
    super.initState();
    final requested = widget.initialTab ?? AppNavigation.nustSubTab.value;
    _currentTab = requested.clamp(0, _tabs.length - 1);
    if (AppNavigation.nustSubTab.value != _currentTab) {
      AppNavigation.nustSubTab.value = _currentTab;
    }
    AppNavigation.nustSubTab.addListener(_onSubTabChanged);
  }

  @override
  void dispose() {
    AppNavigation.nustSubTab.removeListener(_onSubTabChanged);
    super.dispose();
  }

  void _selectTab(int idx) {
    final target = idx.clamp(0, _tabs.length - 1);
    if (AppNavigation.nustSubTab.value != target) {
      AppNavigation.nustSubTab.value = target;
    }
    if (mounted && _currentTab != target) {
      setState(() => _currentTab = target);
    }
  }

  void _onSubTabChanged() {
    final target = AppNavigation.nustSubTab.value.clamp(0, _tabs.length - 1);
    if (mounted && _currentTab != target) {
      setState(() => _currentTab = target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      TimioScreen(
        onAcademicTabSelected: _selectTab,
      ),
      const NotakScreen(),
      const UlwaziScreen(),
      const FocusRoomHubScreen(),
      const CourseManagementScreen(),
    ];

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          _buildHeader(context),
          Divider(height: 1, color: AppColors.border),
          Expanded(
            child: IndexedStack(
              index: _currentTab,
              children: screens,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Container(
      color: AppColors.surface,
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 6,
        left: 12,
        right: 12,
        bottom: 8,
      ),
      child: Row(
        children: [
          // Home Button
          IconButton(
            icon: Icon(Icons.home_rounded, size: 20, color: AppColors.textPrimary),
            tooltip: 'Home Dashboard',
            onPressed: () => AppNavigation.toHome(context),
          ),
          if (Navigator.canPop(context)) ...[
            IconButton(
              icon: Icon(Icons.arrow_back_rounded, size: 20, color: AppColors.textPrimary),
              tooltip: 'Back',
              onPressed: () => Navigator.pop(context),
            ),
            const SizedBox(width: 2),
          ],

          // Title
          Text(
            'NUST Academics',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(width: 14),

          // Compact Tab Segment Switcher — directly on the LEFT beside title
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: List.generate(_tabs.length, (idx) {
                  final tab = _tabs[idx];
                  final isSelected = _currentTab == idx;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: InkWell(
                      onTap: () => _selectTab(idx),
                      borderRadius: BorderRadius.circular(10),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: isSelected ? tab.color.withValues(alpha: 0.12) : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSelected ? tab.color.withValues(alpha: 0.4) : Colors.transparent,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              tab.icon,
                              size: 16,
                              color: isSelected ? tab.color : AppColors.textMuted,
                            ),
                            if (isSelected) ...[
                              const SizedBox(width: 6),
                              Text(
                                tab.label,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: tab.color,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),

          const SizedBox(width: 10),

          // Peer & Sync Status Pill at far right end
          const P2PSyncPill(),
        ],
      ),
    );
  }
}
