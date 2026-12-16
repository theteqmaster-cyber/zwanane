import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/markdown/markdown_aware_text_controller.dart';
import '../../../core/markdown/zwanane_markdown_helper.dart';
import '../../../core/markdown/zwanane_markdown_view.dart';
import '../../../core/models/note_model.dart';
import '../../../core/p2p/device_identity.dart';
import '../../../core/p2p/sync_engine.dart';
import '../../../core/theme/theme.dart';
import '../../notak/note_editor_screen.dart';
import '../../notak/widgets/diary_paper_background.dart';
import '../../timio/analytics/timio_analytics_service.dart';

/// Embedded pure Notak diary-paper view designed to live directly inside `LeftV` or `RightV`.
/// Always renders the authentic scroll-synced Notak ruled notebook lines and `PatrickHand`
/// font (preserving every line break cleanly without Markdown paragraph wrapping), with
/// 450ms debounced autosave, P2P sync, and a 1-click escape hatch to full `NoteEditorScreen`.
class FocusNotePane extends StatefulWidget {
  final NoteModel note;
  final Color courseAccent;
  final String slotLabel;
  final bool startInEditMode;
  final ValueChanged<NoteModel> onNoteSaved;
  final VoidCallback onClose;

  const FocusNotePane({
    super.key,
    required this.note,
    required this.courseAccent,
    required this.slotLabel,
    this.startInEditMode = false,
    required this.onNoteSaved,
    required this.onClose,
  });

  @override
  State<FocusNotePane> createState() => _FocusNotePaneState();
}

class _FocusNotePaneState extends State<FocusNotePane> {
  late TextEditingController _titleController;
  late MarkdownAwareTextController _contentController;
  final ScrollController _editorScrollController = ScrollController();
  final ScrollController _previewScrollController = ScrollController();
  final FocusNode _contentFocusNode = FocusNode();

  late NoteModel _workingNote;
  bool _hasMarkdown = false;
  bool _isCleanView = false;
  bool _showAiPasteBanner = false;
  bool _showRuledLines = true;
  bool _isSaving = false;
  DateTime? _lastSavedAt;
  Timer? _debounce;
  bool _isSyncingControllers = false;

  @override
  void initState() {
    super.initState();
    _workingNote = widget.note;
    _titleController = TextEditingController(text: widget.note.title);
    _contentController = MarkdownAwareTextController(
      text: widget.note.content,
      accentColor: widget.courseAccent,
      preserveLineHeight: true,
    );
    _hasMarkdown = ZwananeMarkdownHelper.hasRichMarkdown(widget.note.content);
    _isCleanView = _hasMarkdown && !widget.startInEditMode;
    _titleController.addListener(_onChanged);
    _contentController.addListener(_onContentChanged);
  }

  @override
  void didUpdateWidget(covariant FocusNotePane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.note.id != widget.note.id) {
      if (_debounce?.isActive ?? false) {
        _debounce?.cancel();
        _flushDetachedSave(
          _workingNote,
          _titleController.text,
          _contentController.text,
        );
      } else {
        _debounce?.cancel();
      }
      _workingNote = widget.note;
      _lastSavedAt = null;
      _setControllersSilently(widget.note.title, widget.note.content);
      _hasMarkdown = ZwananeMarkdownHelper.hasRichMarkdown(widget.note.content);
      _isCleanView = _hasMarkdown && !widget.startInEditMode;
      _showAiPasteBanner = false;
    } else if (widget.note.updatedAt.isAfter(_workingNote.updatedAt) &&
        !_isSaving) {
      // Remote or sibling-pane update landed
      _workingNote = widget.note;
      if (_titleController.text != widget.note.title ||
          _contentController.text != widget.note.content) {
        _setControllersSilently(widget.note.title, widget.note.content);
        final detected =
            ZwananeMarkdownHelper.hasRichMarkdown(widget.note.content);
        if (detected != _hasMarkdown) {
          _hasMarkdown = detected;
          if (!detected) {
            _isCleanView = false;
            _showAiPasteBanner = false;
          }
        }
      }
    }
  }

  /// Persists any pending unsaved note edits safely even if the pane is
  /// immediately switching notes or disposing.
  void _flushDetachedSave(NoteModel note, String rawTitle, String nextContent) {
    final trimmedTitle = rawTitle.trim();
    final effectiveTitle =
        trimmedTitle.isEmpty ? 'Untitled Note' : trimmedTitle;
    if (effectiveTitle == note.title && nextContent == note.content) {
      return;
    }
    final updated = note.copyWith(
      title: effectiveTitle,
      content: nextContent,
      updatedAt: DateTime.now(),
    );
    DatabaseHelper.instance
        .upsertNote(updated, DeviceIdentity.instance.deviceId)
        .then((_) {
      SyncEngine.instance.notifyLocalMutation();
      SyncEngine.instance.triggerQuickSync();
      if (mounted) {
        widget.onNoteSaved(updated);
      }
    });
  }

  void _setControllersSilently(String title, String content) {
    _isSyncingControllers = true;
    _titleController.text = title;
    _contentController.text = content;
    _isSyncingControllers = false;
  }

  @override
  void dispose() {
    if (_debounce?.isActive ?? false) {
      _debounce?.cancel();
      _flushDetachedSave(
        _workingNote,
        _titleController.text,
        _contentController.text,
      );
    } else {
      _debounce?.cancel();
    }
    _titleController.removeListener(_onChanged);
    _contentController.removeListener(_onContentChanged);
    _titleController.dispose();
    _contentController.dispose();
    _editorScrollController.dispose();
    _previewScrollController.dispose();
    _contentFocusNode.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (_isSyncingControllers) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), _saveNow);
  }

  void _onContentChanged() {
    if (_isSyncingControllers) return;
    final detected =
        ZwananeMarkdownHelper.hasRichMarkdown(_contentController.text);
    if (detected != _hasMarkdown) {
      setState(() {
        if (!_hasMarkdown && detected && !_isCleanView) {
          _showAiPasteBanner = true;
        }
        _hasMarkdown = detected;
        if (!detected) {
          _isCleanView = false;
          _showAiPasteBanner = false;
        }
      });
    }
    _onChanged();
  }

  void _enterEditMode({bool moveCursorToEnd = false}) {
    setState(() {
      _isCleanView = false;
      _showAiPasteBanner = false;
    });
    if (moveCursorToEnd) {
      _contentController.selection = TextSelection.collapsed(
        offset: _contentController.text.length,
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _contentFocusNode.requestFocus();
    });
  }

  void _enterCleanView() {
    setState(() {
      _isCleanView = true;
      _showAiPasteBanner = false;
    });
  }

  void _toggleChecklistLine(int lineIndex) {
    final updated = ZwananeMarkdownHelper.toggleCheckboxAtLine(
      _contentController.text,
      lineIndex,
    );
    if (updated == _contentController.text) return;
    _contentController.text = updated;
    _debounce?.cancel();
    setState(() {});
    _saveNow();
  }

  Future<void> _saveNow() async {
    final nextTitle = _titleController.text.trim();
    final nextContent = _contentController.text;
    final effectiveTitle = nextTitle.isEmpty ? 'Untitled Note' : nextTitle;

    if (effectiveTitle == _workingNote.title &&
        nextContent == _workingNote.content) {
      return;
    }

    if (mounted) setState(() => _isSaving = true);

    final updated = _workingNote.copyWith(
      title: effectiveTitle,
      content: nextContent,
      updatedAt: DateTime.now(),
    );

    await DatabaseHelper.instance.upsertNote(
      updated,
      DeviceIdentity.instance.deviceId,
    );
    TimioAnalyticsService.instance.logAppActivity(
      tool: 'notak',
      action: 'focus_note_write',
      courseCode: updated.courseCode,
      targetId: updated.id,
      targetTitle: updated.title,
    );
    SyncEngine.instance.notifyLocalMutation();
    SyncEngine.instance.triggerQuickSync();

    _workingNote = updated;
    if (mounted) {
      widget.onNoteSaved(updated);
      setState(() {
        _isSaving = false;
        _lastSavedAt = DateTime.now();
      });
    }
  }

  Future<void> _openFullEditor() async {
    _debounce?.cancel();
    await _saveNow();
    if (!mounted) return;
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => NoteEditorScreen(note: _workingNote)),
    );
    final fresh = await DatabaseHelper.instance.getNoteById(_workingNote.id);
    if (fresh != null && mounted) {
      _workingNote = fresh;
      _setControllersSilently(fresh.title, fresh.content);
      _hasMarkdown = ZwananeMarkdownHelper.hasRichMarkdown(fresh.content);
      if (!_hasMarkdown) {
        _isCleanView = false;
        _showAiPasteBanner = false;
      }
      widget.onNoteSaved(fresh);
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Pure Notak Pane Header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: AppColors.surface.withValues(alpha: 0.92),
            border: Border(bottom: BorderSide(color: AppColors.borderSubtle)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: widget.courseAccent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  widget.slotLabel,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    color: widget.courseAccent,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.edit_note_rounded, size: 16, color: widget.courseAccent),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  controller: _titleController,
                  style: TextStyle(
                    fontFamily: 'PatrickHand',
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Note title...',
                    hintStyle: TextStyle(
                      fontFamily: 'PatrickHand',
                      fontSize: 17,
                      color: AppColors.textMuted,
                    ),
                    isDense: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 2),
                  ),
                ),
              ),
              if (_isSaving)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6),
                  child: SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 1.8),
                  ),
                )
              else if (_lastSavedAt != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    'Saved ${DateFormat('HH:mm').format(_lastSavedAt!)}',
                    style: const TextStyle(fontSize: 10.5, color: AppColors.mint),
                  ),
                ),
              // Smart Auto-Detected Edit / Done pill (ONLY visible when AI Markdown was caught!)
              if (_hasMarkdown)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: InkWell(
                    key: const Key('focus_note_markdown_toggle'),
                    onTap: () {
                      if (_isCleanView) {
                        _enterEditMode();
                      } else {
                        _enterCleanView();
                      }
                    },
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: (_isCleanView
                                ? widget.courseAccent
                                : AppColors.mint)
                            .withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: (_isCleanView
                                  ? widget.courseAccent
                                  : AppColors.mint)
                              .withValues(alpha: 0.42),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _isCleanView
                                ? Icons.edit_rounded
                                : Icons.auto_awesome_rounded,
                            size: 12,
                            color: _isCleanView
                                ? widget.courseAccent
                                : AppColors.mint,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _isCleanView ? 'Edit' : 'Done',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: _isCleanView
                                  ? widget.courseAccent
                                  : AppColors.mint,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              IconButton(
                tooltip: _showRuledLines
                    ? 'Hide Notebook Lines'
                    : 'Show Notebook Lines',
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(28, 28),
                  padding: EdgeInsets.zero,
                ),
                icon: Icon(
                  _showRuledLines
                      ? Icons.format_align_justify_rounded
                      : Icons.crop_portrait_rounded,
                  size: 16,
                  color: _showRuledLines ? AppColors.cyan : AppColors.textMuted,
                ),
                onPressed: () =>
                    setState(() => _showRuledLines = !_showRuledLines),
              ),
              IconButton(
                tooltip: 'Open in Full Notak Editor',
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(28, 28),
                  padding: EdgeInsets.zero,
                ),
                icon: Icon(
                  Icons.open_in_new_rounded,
                  size: 16,
                  color: AppColors.textSecondary,
                ),
                onPressed: _openFullEditor,
              ),
              IconButton(
                tooltip: 'Close Pane',
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(28, 28),
                  padding: EdgeInsets.zero,
                ),
                icon: Icon(
                  Icons.close_rounded,
                  size: 16,
                  color: AppColors.textMuted,
                ),
                onPressed: () async {
                  _debounce?.cancel();
                  await _saveNow();
                  widget.onClose();
                },
              ),
            ],
          ),
        ),

        // Subtle metadata subtitle strip
        if (_workingNote.lecturer.isNotEmpty || _workingNote.topic.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
            color: AppColors.surfaceElevated.withValues(alpha: 0.35),
            child: Row(
              children: [
                if (_workingNote.lecturer.isNotEmpty) ...[
                  Icon(
                    Icons.person_outline_rounded,
                    size: 12,
                    color: AppColors.textMuted,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _workingNote.lecturer,
                    style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                  ),
                  const SizedBox(width: 12),
                ],
                if (_workingNote.topic.isNotEmpty) ...[
                  Icon(
                    Icons.location_on_outlined,
                    size: 12,
                    color: AppColors.textMuted,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    _workingNote.topic,
                    style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                  ),
                ],
                const Spacer(),
                Text(
                  DateFormat('MMM d · HH:mm').format(_workingNote.updatedAt),
                  style: TextStyle(fontSize: 10.5, color: AppColors.textMuted),
                ),
              ],
            ),
          ),

        // Live AI-Markdown paste detection strip (only when pasting AI Markdown into a plain note)
        if (_showAiPasteBanner && !_isCleanView)
          Container(
            key: const Key('focus_note_ai_paste_banner'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: widget.courseAccent.withValues(alpha: 0.12),
              border: Border(
                bottom: BorderSide(
                  color: widget.courseAccent.withValues(alpha: 0.28),
                ),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.auto_awesome_rounded,
                  size: 13,
                  color: widget.courseAccent,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'AI Markdown detected',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    backgroundColor: widget.courseAccent.withValues(alpha: 0.2),
                    foregroundColor: widget.courseAccent,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: _enterCleanView,
                  child: const Text(
                    'Render Clean',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 2),
                IconButton(
                  icon: Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: AppColors.textMuted,
                  ),
                  onPressed: () => setState(() => _showAiPasteBanner = false),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
                ),
              ],
            ),
          ),

        // Pure Notak Scroll-Synced Ruled Diary Paper & PatrickHand Font
        // (Handwritten notes always stay straight in Edit; AI Markdown auto-renders cleanly!)
        Expanded(
          child: DiaryPaperBackground(
            lineHeight: 28.0,
            leftMarginOffset: 44.0,
            topOffset: 4.0,
            showRuledLines: _showRuledLines,
            scrollController: _isCleanView
                ? _previewScrollController
                : _editorScrollController,
            child: (_isCleanView && _hasMarkdown)
                ? ZwananeMarkdownView(
                    key: const Key('focus_note_markdown_clean_view'),
                    data: _contentController.text,
                    variant: ZwananeMarkdownVariant.notakPaper,
                    accentColor: widget.courseAccent,
                    scrollable: true,
                    scrollController: _previewScrollController,
                    padding: const EdgeInsets.fromLTRB(52, 8, 16, 28),
                    onToggleCheckbox: _toggleChecklistLine,
                    onRequestEdit: () => _enterEditMode(moveCursorToEnd: true),
                    showContinueWritingHint: true,
                  )
                : Padding(
                    padding: const EdgeInsets.fromLTRB(52, 4, 16, 24),
                    child: TextField(
                      key: const Key('focus_notak_diary_field'),
                      controller: _contentController,
                      focusNode: _contentFocusNode,
                      scrollController: _editorScrollController,
                      autofocus: widget.startInEditMode,
                      maxLines: null,
                      expands: true,
                      textAlignVertical: TextAlignVertical.top,
                      strutStyle: const StrutStyle(
                        fontFamily: 'PatrickHand',
                        fontSize: 18,
                        height: 28.0 / 18.0,
                        forceStrutHeight: true,
                      ),
                      style: TextStyle(
                        fontFamily: 'PatrickHand',
                        fontSize: 18,
                        color: AppColors.textPrimary,
                        height: 28.0 / 18.0,
                        letterSpacing: 0.2,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                        hintText: 'Start writing lecture notes...',
                        hintStyle: TextStyle(
                          fontFamily: 'PatrickHand',
                          fontSize: 17,
                          color: AppColors.textMuted,
                        ),
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                      ),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}
