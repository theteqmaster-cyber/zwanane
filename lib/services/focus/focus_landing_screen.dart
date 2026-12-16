import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/database_helper.dart';
import '../../core/models/focus_model.dart';
import '../../core/theme/theme.dart';
import '../../core/p2p/sync_engine.dart';
import 'focus_room_screen.dart';

class FocusLandingScreen extends StatefulWidget {
  const FocusLandingScreen({super.key});

  @override
  State<FocusLandingScreen> createState() => _FocusLandingScreenState();
}

class _FocusLandingScreenState extends State<FocusLandingScreen> {
  List<FocusTask> _tasks = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadTasks();
    SyncEngine.instance.addListener(_onSyncUpdate);
  }

  @override
  void dispose() {
    SyncEngine.instance.removeListener(_onSyncUpdate);
    super.dispose();
  }

  void _onSyncUpdate() {
    if (mounted) {
      _loadTasksSilently();
    }
  }

  Future<void> _loadTasksSilently() async {
    final list = await DatabaseHelper.instance.getFocusTasks();
    if (mounted) {
      setState(() {
        _tasks = list;
      });
    }
  }

  Future<void> _loadTasks() async {
    setState(() => _isLoading = true);
    final list = await DatabaseHelper.instance.getFocusTasks();
    if (mounted) {
      setState(() {
        _tasks = list;
        _isLoading = false;
      });
    }
  }

  void _showNewTaskDialog() {
    final titleController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create New Focus Task', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'A dedicated, distraction-free workbench with full markdown document canvas, sprint logs, and satisfaction rating upon completion.',
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: titleController,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Task Title (e.g. Distributed Consensus in Paxos vs Raft)',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (v) => _createTask(titleController.text.trim(), ctx),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => _createTask(titleController.text.trim(), ctx),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.cyan, foregroundColor: Colors.white),
            child: const Text('Launch Workbench'),
          ),
        ],
      ),
    );
  }

  Future<void> _createTask(String title, BuildContext ctx) async {
    if (title.isEmpty) return;
    const uuid = Uuid();
    final now = DateTime.now();
    final task = FocusTask(
      id: uuid.v4(),
      title: title,
      status: 'in_progress',
      satisfactionPercent: 80,
      docContent: '# $title\n\n## Objective & Key Findings\n\n',
      createdAt: now,
      updatedAt: now,
    );
    Navigator.pop(ctx);
    await DatabaseHelper.instance.insertFocusTask(task);
    _loadTasks();

    if (mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => FocusRoomScreen(
            task: task,
            onTaskUpdated: _loadTasks,
          ),
        ),
      );
    }
  }

  void _openRoom(FocusTask task) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => FocusRoomScreen(
          task: task,
          onTaskUpdated: _loadTasks,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final activeTasks = _tasks.where((t) => !t.isCompleted).toList();
    final completedTasks = _tasks.where((t) => t.isCompleted).toList();

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Bar
            LayoutBuilder(
              builder: (context, constraints) {
                final isCompact = constraints.maxWidth < 560;
                if (isCompact) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Focus Workbench',
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Distraction-free document canvas • Sprint logs • Satisfaction rating',
                        style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: _showNewTaskDialog,
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Create New Focus Task'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.cyan,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ),
                    ],
                  );
                }
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Focus Workbench',
                            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                          ),
                          SizedBox(height: 3),
                          Text(
                            'Distraction-free document canvas • Sprint logs • Satisfaction rating',
                            style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    ElevatedButton.icon(
                      onPressed: _showNewTaskDialog,
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('New Focus Task'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.cyan,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ],
                );
              },
            ),

            const SizedBox(height: 20),

            // High-Level Stat Bar
            Row(
              children: [
                _buildStatPill('Total Tasks', '${_tasks.length}', AppColors.textPrimary),
                const SizedBox(width: 10),
                _buildStatPill('In Progress', '${activeTasks.length}', AppColors.cyan),
                const SizedBox(width: 10),
                _buildStatPill('Completed', '${completedTasks.length}', VaultTheme.emeraldDark),
              ],
            ),

            const SizedBox(height: 24),

            // Active Tasks Section
            if (activeTasks.isNotEmpty) ...[
              Text(
                'Active Focus Tasks',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
              ),
              const SizedBox(height: 10),
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: activeTasks.length,
                separatorBuilder: (c, i) => const SizedBox(height: 10),
                itemBuilder: (context, index) => _buildTaskCard(activeTasks[index]),
              ),
              const SizedBox(height: 24),
            ],

            // Completed Tasks Section
            if (completedTasks.isNotEmpty) ...[
              Text(
                'Completed Tasks & Satisfaction Ratings',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
              ),
              const SizedBox(height: 10),
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: completedTasks.length,
                separatorBuilder: (c, i) => const SizedBox(height: 10),
                itemBuilder: (context, index) => _buildTaskCard(completedTasks[index]),
              ),
            ],

            if (_tasks.isEmpty)
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40.0),
                  child: Column(
                    children: [
                      Icon(Icons.explore_outlined, size: 54, color: AppColors.cyan.withValues(alpha: 0.5)),
                      const SizedBox(height: 14),
                      Text(
                        'No Focus Tasks Created Yet',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Create a task to launch your document canvas, write with instant autosave, log progress, and rate your depth of completion.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton.icon(
                        onPressed: _showNewTaskDialog,
                        icon: const Icon(Icons.add),
                        label: const Text('Start First Focus Task'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.cyan,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatPill(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
            const SizedBox(height: 4),
            Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: color)),
          ],
        ),
      ),
    );
  }

  Widget _buildTaskCard(FocusTask task) {
    final isCompleted = task.isCompleted;

    return InkWell(
      onTap: () => _openRoom(task),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isCompleted ? VaultTheme.emerald.withValues(alpha: 0.3) : AppColors.border,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.02),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: (isCompleted ? VaultTheme.emerald : AppColors.cyan).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                isCompleted ? Icons.check_circle_rounded : Icons.explore_rounded,
                size: 20,
                color: isCompleted ? VaultTheme.emeraldDark : AppColors.cyan,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task.title,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(
                        '${task.wordCount} words',
                        style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      ),
                      const SizedBox(width: 8),
                      Text('•', style: TextStyle(color: AppColors.textMuted)),
                      const SizedBox(width: 8),
                      Text(
                        DateFormat('d MMM yyyy').format(task.updatedAt),
                        style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (isCompleted)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: VaultTheme.emerald.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.star_rounded, size: 14, color: VaultTheme.emeraldDark),
                    const SizedBox(width: 4),
                    Text(
                      '${task.satisfactionPercent}% Satisfied',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: VaultTheme.emeraldDark),
                    ),
                  ],
                ),
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: AppColors.cyan.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'In Progress',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.cyan),
                ),
              ),
            const SizedBox(width: 6),
            IconButton(
              icon: Icon(Icons.close, size: 16, color: AppColors.textMuted),
              onPressed: () async {
                await DatabaseHelper.instance.deleteFocusTask(task.id);
                _loadTasks();
              },
            ),
          ],
        ),
      ),
    );
  }
}
