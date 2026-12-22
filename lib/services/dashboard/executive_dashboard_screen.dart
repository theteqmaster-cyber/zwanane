import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/database_helper.dart';
import '../../core/models/focus_model.dart';
import '../../core/models/task_model.dart';
import '../../core/p2p/device_identity.dart';
import '../../core/p2p/discovery_service.dart';
import '../../core/p2p/sync_engine.dart';
import '../../core/theme/theme.dart';
import '../focus/focus_room_screen.dart';
import '../uplite/uplite_screen.dart';
import '../uplite/uplite_service.dart';
import '../mshare/mshare_screen.dart';
import '../nust/nust_hub_screen.dart';
import '../printing/printcraft_screen.dart';

class ExecutiveDashboardScreen extends StatefulWidget {
  const ExecutiveDashboardScreen({super.key});

  @override
  State<ExecutiveDashboardScreen> createState() => _ExecutiveDashboardScreenState();
}

class _ExecutiveDashboardScreenState extends State<ExecutiveDashboardScreen> {
  List<TaskModel> _topTasks = [];
  Map<String, dynamic> _printStats = {};
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    DiscoveryService.instance.addListener(_onNetworkUpdate);
    SyncEngine.instance.addListener(_onNetworkUpdate);
    _loadDashboardData();
  }

  @override
  void dispose() {
    DiscoveryService.instance.removeListener(_onNetworkUpdate);
    SyncEngine.instance.removeListener(_onNetworkUpdate);
    super.dispose();
  }

  void _onNetworkUpdate() {
    if (mounted) setState(() {});
  }

  Future<void> _loadDashboardData() async {
    final tasks = await DatabaseHelper.instance.getAllTasks();
    final printStats = await DatabaseHelper.instance.getPrintCraftStats();

    if (mounted) {
      setState(() {
        _topTasks = tasks.where((t) => !t.isCompleted).take(4).toList();
        _printStats = printStats;
        _isLoading = false;
      });
    }
  }

  void _openGnreRoom(TaskModel task) {
    final focusTask = FocusTask(
      id: task.id,
      title: task.title,
      docContent: task.docContent,
      satisfactionPercent: task.satisfactionPercent,
      status: task.isCompleted ? 'completed' : 'in_progress',
      createdAt: task.createdAt,
      updatedAt: task.updatedAt,
    );

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => FocusRoomScreen(
          task: focusTask,
          onTaskUpdated: _loadDashboardData,
        ),
      ),
    );
  }

  void _toggleTask(TaskModel task) async {
    final updated = task.copyWith(
      isCompleted: !task.isCompleted,
      updatedAt: DateTime.now(),
    );
    await DatabaseHelper.instance.upsertTask(updated, DeviceIdentity.instance.deviceId);
    _loadDashboardData();
  }

  void _showQuickAddTaskDialog() {
    final controller = TextEditingController();
    String priority = 'medium';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Add Task', style: TextStyle(fontSize: 16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'What needs to be done?',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _priorityChoice('low', 'Low', AppColors.cyan, priority, (p) => setDialogState(() => priority = p)),
                  _priorityChoice('medium', 'Med', AppColors.amber, priority, (p) => setDialogState(() => priority = p)),
                  _priorityChoice('high', 'High', AppColors.rose, priority, (p) => setDialogState(() => priority = p)),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                final title = controller.text.trim();
                if (title.isEmpty) return;
                final task = TaskModel(
                  id: const Uuid().v4(),
                  title: title,
                  priority: priority,
                  createdAt: DateTime.now(),
                  updatedAt: DateTime.now(),
                );
                await DatabaseHelper.instance.upsertTask(task, DeviceIdentity.instance.deviceId);
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                _loadDashboardData();
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _priorityChoice(String val, String label, Color color, String current, Function(String) onSelect) {
    final isSelected = val == current;
    return InkWell(
      onTap: () => onSelect(val),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? color.withValues(alpha: 0.2) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: isSelected ? color : AppColors.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? color : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final onlinePeers = DiscoveryService.instance.onlinePeers;
    final isSyncing = SyncEngine.instance.isSyncing;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _loadDashboardData,
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  children: [
                    // Top App Header: Mesh Status + Actions
                    _buildTopHeader(onlinePeers.length, isSyncing),
                    const SizedBox(height: 14),

                    // Top Tasks Deck (Action-First Front & Center)
                    _buildTopTasksSection(),
                    const SizedBox(height: 18),

                    // Services Matrix (Pillars Grid)
                    _buildServicesMatrixHeader(),
                    const SizedBox(height: 10),
                    _buildServicesGrid(),
                    const SizedBox(height: 40),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildTopHeader(int peerCount, bool isSyncing) {
    return Row(
      children: [
        // Brand Title
        Text(
          'Zwanane',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(width: 10),

        // Online Peers Pill
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: peerCount > 0 ? AppColors.emerald.withValues(alpha: 0.12) : AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: peerCount > 0 ? AppColors.emerald.withValues(alpha: 0.3) : AppColors.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: isSyncing
                      ? AppColors.amber
                      : (peerCount > 0 ? AppColors.emerald : AppColors.textMuted),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                isSyncing
                    ? 'Syncing'
                    : (peerCount > 0 ? '$peerCount online' : 'Standby'),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: peerCount > 0 ? AppColors.emerald : AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
        const Spacer(),

        // Quick Sync Action
        IconButton(
          icon: Icon(
            isSyncing ? Icons.sync_rounded : Icons.sync_outlined,
            size: 20,
            color: isSyncing ? AppColors.amber : AppColors.textSecondary,
          ),
          tooltip: 'Sync with Mesh',
          onPressed: () {
            SyncEngine.instance.syncWithAllOnlinePeers();
            _loadDashboardData();
          },
        ),

        // P2P MShare Radar Quick Access
        IconButton(
          icon: const Icon(Icons.share_rounded, size: 20, color: AppColors.cyan),
          tooltip: 'P2P Radar',
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MShareScreen())),
        ),
      ],
    );
  }

  Widget _buildTopTasksSection() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.check_circle_outline_rounded, size: 18, color: AppColors.okumPurple),
              const SizedBox(width: 8),
              Text(
                'Top Tasks',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.add_rounded, size: 20, color: AppColors.okumPurple),
                tooltip: 'Add Task',
                onPressed: _showQuickAddTaskDialog,
              ),
              IconButton(
                icon: Icon(Icons.arrow_forward_rounded, size: 18, color: AppColors.textSecondary),
                tooltip: 'All Tasks',
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NustHubScreen(initialTab: 0))),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (_topTasks.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text(
                  'No pending tasks. You are all caught up!',
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                ),
              ),
            )
          else
            ..._topTasks.map((t) => _buildTaskRow(t)),
        ],
      ),
    );
  }

  Widget _buildTaskRow(TaskModel task) {
    Color priorityColor;
    switch (task.priority) {
      case 'high':
        priorityColor = AppColors.rose;
        break;
      case 'low':
        priorityColor = AppColors.cyan;
        break;
      case 'medium':
      default:
        priorityColor = AppColors.amber;
        break;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          // Checkbox
          InkWell(
            onTap: () => _toggleTask(task),
            borderRadius: BorderRadius.circular(6),
            child: Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: AppColors.borderGlow, width: 1.5),
              ),
              child: task.isCompleted
                  ? const Icon(Icons.check_rounded, size: 14, color: AppColors.okumPurple)
                  : null,
            ),
          ),
          const SizedBox(width: 10),

          // Title
          Expanded(
            child: Text(
              task.title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),

          // Priority Tag
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: priorityColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              task.priority.toUpperCase(),
              style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: priorityColor),
            ),
          ),
          const SizedBox(width: 8),

          // GNRE Deep Dive Button (Default -> Yellow when holding pics -> Red when maxed 4/4)
          Builder(
            builder: (context) {
              final picCount = task.gnreImageHashes.length;
              final Color gnreColor = picCount >= TaskModel.maxGnreImages
                  ? AppColors.error
                  : (picCount > 0
                      ? const Color(0xFFF59E0B)
                      : AppColors.okumPurple);
              final String gnreLabel = picCount >= TaskModel.maxGnreImages
                  ? 'GNRE • 4/4'
                  : (picCount > 0 ? 'GNRE • $picCount' : 'GNRE');
              return InkWell(
                onTap: () => _openGnreRoom(task),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: gnreColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: gnreColor.withValues(alpha: 0.42)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        picCount > 0
                            ? Icons.collections_rounded
                            : Icons.gps_fixed_rounded,
                        size: 12,
                        color: gnreColor,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        gnreLabel,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: gnreColor,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildServicesMatrixHeader() {
    return Row(
      children: [
        Icon(Icons.dashboard_rounded, size: 16, color: AppColors.textSecondary),
        SizedBox(width: 6),
        Text(
          'Service Hubs',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
        ),
      ],
    );
  }

  Widget _buildServicesGrid() {
    final pendingJobs = _printStats['pendingJobs'] ?? 0;
    final unpaidZar = _printStats['totalUnpaid'] ?? 0.0;

    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      childAspectRatio: 1.45,
      children: [
        // 1. NUST Academics
        _buildServiceTile(
          title: 'NUST Academics',
          subtitle: 'Notes, Library, Logs',
          icon: Icons.school_rounded,
          accentColor: AppColors.indigo,
          badgeText: 'Study Hub',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NustHubScreen())),
        ),

        // 2. Uplite (Proactive Study Messenger)
        AnimatedBuilder(
          animation: UpliteService.instance,
          builder: (_, _) {
            final unread = UpliteService.instance.unreadCount;
            final latest = UpliteService.instance.latestIncoming;
            return _buildServiceTile(
              title: 'Uplite',
              subtitle: latest != null
                  ? (latest.title.isNotEmpty ? latest.title : latest.body)
                  : 'Notes, Books & 3-Day Pulse',
              icon: Icons.bolt_rounded,
              accentColor: AppColors.emerald,
              badgeText: unread > 0 ? '$unread New' : 'Live Inbox',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const UpliteScreen()),
              ),
            );
          },
        ),

        // 3. PrintCraft
        _buildServiceTile(
          title: 'PrintCraft',
          subtitle: '$pendingJobs Pending • R ${unpaidZar.toStringAsFixed(0)} Due',
          icon: Icons.print_rounded,
          accentColor: AppColors.amber,
          badgeText: pendingJobs > 0 ? '$pendingJobs Queue' : 'All Clear',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PrintCraftScreen())),
        ),

        // 4. MShare Radar
        _buildServiceTile(
          title: 'MShare Radar',
          subtitle: 'P2P Offline Mesh Sync',
          icon: Icons.share_rounded,
          accentColor: AppColors.cyan,
          badgeText: 'Mesh Ready',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MShareScreen())),
        ),
      ],
    );
  }

  Widget _buildServiceTile({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    required String badgeText,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 18, color: accentColor),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    badgeText,
                    style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: accentColor),
                  ),
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 10, color: AppColors.textSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
