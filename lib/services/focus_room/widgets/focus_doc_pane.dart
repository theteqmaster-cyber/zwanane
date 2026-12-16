import 'dart:io';
import 'package:flutter/material.dart';
import 'package:photo_view/photo_view.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/markdown/zwanane_markdown_view.dart';
import '../../../core/models/document_model.dart';
import '../../../core/navigation/document_launcher.dart';
import '../../../core/p2p/discovery_service.dart';
import '../../../core/p2p/p2p_client.dart';
import '../../../core/storage/blob_storage.dart';
import '../../../core/storage/thumbnail_service.dart';
import '../../../core/theme/theme.dart';
import '../../ulwazi/viewers/image_viewer_screen.dart';
import '../../timio/analytics/timio_analytics_service.dart';
import 'focus_pdf_renderer.dart';

enum _DocViewKind {
  loading,
  missingBlob,
  pdf,
  image,
  markdown,
  plainText,
  officeLinux,
  externalOnly,
}

/// Embedded Ulwazi document reader inside `LeftV` or `RightV`.
/// Renders PDFs (offline via `FocusPdfRenderer`), images (`PhotoView`), Markdown,
/// plain text/code, and offers Linux LibreOffice-to-PDF in-pane preview + Open External.
class FocusDocPane extends StatefulWidget {
  final DocumentModel document;
  final Color courseAccent;
  final String slotLabel;
  final VoidCallback onClose;

  const FocusDocPane({
    super.key,
    required this.document,
    required this.courseAccent,
    required this.slotLabel,
    required this.onClose,
  });

  @override
  State<FocusDocPane> createState() => _FocusDocPaneState();
}

class _FocusDocPaneState extends State<FocusDocPane> {
  static const Set<String> _imageExts = {'jpg', 'jpeg', 'png', 'webp', 'gif'};
  static const Set<String> _markdownExts = {'md', 'markdown'};
  static const Set<String> _textExts = {
    'txt',
    'json',
    'csv',
    'yaml',
    'yml',
    'xml',
    'html',
    'css',
    'js',
    'ts',
    'dart',
    'py',
    'c',
    'cpp',
    'h',
    'java',
    'sql',
    'sh',
    'log',
    'ini',
    'cfg',
    'tex',
  };
  static const Set<String> _officeExts = {'pptx', 'ppt', 'docx', 'doc', 'odt', 'odp'};

  _DocViewKind _kind = _DocViewKind.loading;
  File? _localFile;
  File? _activePdfFile;
  String? _textContent;
  bool _showRawMarkdown = false;

  // PDF reader state
  int _pdfPageCount = 0;
  int _currentPage = 0; // 0-based
  double _zoom = 1.0;
  bool _continuousScroll = true;
  final Map<String, File?> _renderedPages = {};
  final Set<String> _renderingKeys = {};

  // Peer fetch & office conversion state
  bool _isFetchingPeer = false;
  bool _isConvertingOffice = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _prepareDocument();
  }

  @override
  void didUpdateWidget(covariant FocusDocPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.document.id != widget.document.id ||
        oldWidget.document.fileHash != widget.document.fileHash) {
      _resetAndPrepare();
    }
  }

  void _resetAndPrepare() {
    _renderedPages.clear();
    _renderingKeys.clear();
    _activePdfFile = null;
    _localFile = null;
    _textContent = null;
    _pdfPageCount = 0;
    _currentPage = 0;
    _zoom = 1.0;
    _statusMessage = null;
    _isConvertingOffice = false;
    _kind = _DocViewKind.loading;
    _prepareDocument();
  }

  String get _ext {
    final name = widget.document.fileName;
    if (!name.contains('.')) return '';
    return name.split('.').last.toLowerCase();
  }

  Future<void> _prepareDocument() async {
    final doc = widget.document;
    TimioAnalyticsService.instance.logAppActivity(
      tool: 'ulwazi',
      action: 'focus_doc_open',
      courseCode: doc.courseCode,
      targetId: doc.id,
      targetTitle: doc.title,
    );
    final blob = await BlobStorage.instance.getBlobFile(doc.fileHash);
    if (!mounted) return;

    if (blob == null || !await blob.exists()) {
      setState(() {
        _localFile = null;
        _kind = _DocViewKind.missingBlob;
      });
      return;
    }

    _localFile = blob;
    // Record study session so STrack analytics stay accurate inside Focus Room
    DatabaseHelper.instance.recordStudySession(doc);

    final ext = _ext;
    final mime = doc.mimeType.toLowerCase();

    if (ext == 'pdf' || mime == 'application/pdf') {
      await _openPdfFile(blob);
      return;
    }

    if (_imageExts.contains(ext) || mime.startsWith('image/')) {
      if (mounted) setState(() => _kind = _DocViewKind.image);
      return;
    }

    if (_markdownExts.contains(ext) || _textExts.contains(ext) || mime.startsWith('text/')) {
      try {
        final len = await blob.length();
        if (len <= 2 * 1024 * 1024) {
          final raw = await blob.readAsString();
          if (mounted) {
            setState(() {
              _textContent = raw;
              _kind = _markdownExts.contains(ext)
                  ? _DocViewKind.markdown
                  : _DocViewKind.plainText;
            });
          }
          return;
        }
      } catch (_) {}
    }

    if (_officeExts.contains(ext) && Platform.isLinux) {
      if (mounted) setState(() => _kind = _DocViewKind.officeLinux);
      return;
    }

    if (mounted) setState(() => _kind = _DocViewKind.externalOnly);
  }

  Future<void> _openPdfFile(File pdfFile) async {
    final count = await FocusPdfRenderer.instance.getPageCount(pdfFile);
    if (!mounted) return;

    if (count <= 0) {
      setState(() {
        _statusMessage = 'Could not read PDF pages inline — open with system viewer.';
        _kind = _DocViewKind.externalOnly;
      });
      return;
    }

    setState(() {
      _activePdfFile = pdfFile;
      _pdfPageCount = count;
      _currentPage = 0;
      _kind = _DocViewKind.pdf;
    });

    _ensurePageRendered(0);
    if (count > 1) _ensurePageRendered(1);
  }

  int get _renderWidthPx => (1160 * _zoom).round().clamp(680, 2200);

  String _pageCacheKey(int index, int width) => '${index}_$width';

  Future<void> _ensurePageRendered(int pageIndex) async {
    final pdf = _activePdfFile;
    if (pdf == null || pageIndex < 0 || pageIndex >= _pdfPageCount) return;

    final width = _renderWidthPx;
    final key = _pageCacheKey(pageIndex, width);
    if (_renderedPages.containsKey(key) || _renderingKeys.contains(key)) return;

    _renderingKeys.add(key);
    final file = await FocusPdfRenderer.instance.renderPage(
      pdfFile: pdf,
      cacheKey: widget.document.fileHash.isNotEmpty
          ? widget.document.fileHash
          : widget.document.id,
      pageIndex: pageIndex,
      widthPx: width,
    );
    _renderingKeys.remove(key);
    if (!mounted) return;
    setState(() {
      _renderedPages[key] = file;
    });
  }

  Future<void> _convertOfficeForInlineRead() async {
    final file = _localFile;
    if (file == null || _isConvertingOffice) return;
    setState(() {
      _isConvertingOffice = true;
      _statusMessage = 'Preparing clean in-pane preview...';
    });

    final converted = await FocusPdfRenderer.instance.convertOfficeToPdfLinux(
      sourceFile: file,
      ext: _ext,
      cacheKey: widget.document.fileHash.isNotEmpty
          ? widget.document.fileHash
          : widget.document.id,
    );
    if (!mounted) return;
    setState(() => _isConvertingOffice = false);

    if (converted != null && await converted.exists()) {
      await _openPdfFile(converted);
    } else {
      setState(() {
        _statusMessage = 'In-pane conversion unavailable — use Open External.';
      });
    }
  }

  Future<void> _fetchFromMeshPeer() async {
    if (_isFetchingPeer) return;
    final peers = DiscoveryService.instance.onlinePeers;
    if (peers.isEmpty) {
      setState(() {
        _statusMessage = 'No online Zwanane peers found on local Wi-Fi right now.';
      });
      return;
    }

    setState(() {
      _isFetchingPeer = true;
      _statusMessage = 'Downloading from mesh peer...';
    });

    bool downloaded = false;
    for (final peer in peers) {
      final ok = await P2PClient.instance.downloadBlob(peer, widget.document.fileHash);
      if (ok) {
        downloaded = true;
        break;
      }
    }

    if (!mounted) return;
    setState(() => _isFetchingPeer = false);

    if (downloaded) {
      await DatabaseHelper.instance.updateDocumentDownloadedStatus(widget.document.id, true);
      await _prepareDocument();
    } else {
      setState(() {
        _statusMessage = 'Peer does not have this file cached yet.';
      });
    }
  }

  Future<void> _openExternal() async {
    await DocumentLauncher.openDocument(context, widget.document);
  }

  Future<void> _promptJumpToPage() async {
    final ctrl = TextEditingController(text: '${_currentPage + 1}');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Go to Page', style: TextStyle(fontSize: 15)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            hintText: '1 – $_pdfPageCount',
            isDense: true,
          ),
          onSubmitted: (val) {
            final parsed = int.tryParse(val.trim());
            if (parsed != null && parsed >= 1 && parsed <= _pdfPageCount) {
              setState(() {
                _currentPage = parsed - 1;
                _continuousScroll = false;
              });
              _ensurePageRendered(_currentPage);
            }
            Navigator.pop(ctx);
          },
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              final parsed = int.tryParse(ctrl.text.trim());
              if (parsed != null && parsed >= 1 && parsed <= _pdfPageCount) {
                setState(() {
                  _currentPage = parsed - 1;
                  _continuousScroll = false;
                });
                _ensurePageRendered(_currentPage);
              }
              Navigator.pop(ctx);
            },
            child: const Text('Jump'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(),
        Expanded(child: _buildBody()),
      ],
    );
  }

  Widget _buildHeader() {
    final doc = widget.document;
    return Container(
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
          Icon(
            _kind == _DocViewKind.pdf
                ? Icons.picture_as_pdf_rounded
                : (_kind == _DocViewKind.image
                    ? Icons.image_rounded
                    : Icons.description_rounded),
            size: 15,
            color: AppColors.cyan,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              doc.title.isNotEmpty ? doc.title : doc.fileName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ),

          // PDF controls
          if (_kind == _DocViewKind.pdf && _pdfPageCount > 0) ...[
            if (!_continuousScroll) ...[
              IconButton(
                tooltip: 'Previous Page',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.chevron_left_rounded, size: 18),
                onPressed: _currentPage > 0
                    ? () {
                        setState(() => _currentPage--);
                        _ensurePageRendered(_currentPage);
                      }
                    : null,
              ),
            ],
            InkWell(
              onTap: _promptJumpToPage,
              borderRadius: BorderRadius.circular(6),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  _continuousScroll
                      ? '$_pdfPageCount pp'
                      : '${_currentPage + 1} / $_pdfPageCount',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ),
            if (!_continuousScroll) ...[
              IconButton(
                tooltip: 'Next Page',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.chevron_right_rounded, size: 18),
                onPressed: _currentPage + 1 < _pdfPageCount
                    ? () {
                        setState(() => _currentPage++);
                        _ensurePageRendered(_currentPage);
                        if (_currentPage + 1 < _pdfPageCount) {
                          _ensurePageRendered(_currentPage + 1);
                        }
                      }
                    : null,
              ),
            ],
            IconButton(
              tooltip: _continuousScroll ? 'Single-Page Mode' : 'Continuous Scroll Mode',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                _continuousScroll
                    ? Icons.view_day_outlined
                    : Icons.auto_stories_outlined,
                size: 16,
                color: AppColors.textSecondary,
              ),
              onPressed: () {
                setState(() => _continuousScroll = !_continuousScroll);
                _ensurePageRendered(_currentPage);
              },
            ),
            IconButton(
              tooltip: 'Zoom Out',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.zoom_out_rounded, size: 16),
              onPressed: _zoom > 0.75
                  ? () {
                      setState(() => _zoom = (_zoom - 0.25).clamp(0.75, 2.0));
                      _ensurePageRendered(_currentPage);
                    }
                  : null,
            ),
            IconButton(
              tooltip: 'Zoom In',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.zoom_in_rounded, size: 16),
              onPressed: _zoom < 2.0
                  ? () {
                      setState(() => _zoom = (_zoom + 0.25).clamp(0.75, 2.0));
                      _ensurePageRendered(_currentPage);
                    }
                  : null,
            ),
          ],

          // Markdown formatted / raw toggle
          if (_kind == _DocViewKind.markdown)
            TextButton(
              onPressed: () => setState(() => _showRawMarkdown = !_showRawMarkdown),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: Text(
                _showRawMarkdown ? 'Formatted' : 'Raw',
                style: const TextStyle(fontSize: 11),
              ),
            ),

          // Fullscreen for image
          if (_kind == _DocViewKind.image && _localFile != null)
            IconButton(
              tooltip: 'Fullscreen Image Viewer',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.fullscreen_rounded, size: 18, color: AppColors.textSecondary),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ImageViewerScreen(
                      file: _localFile!,
                      title: doc.title,
                    ),
                  ),
                );
              },
            ),

          // Open External
          IconButton(
            tooltip: 'Open in External App',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.open_in_new_rounded, size: 16, color: AppColors.textSecondary),
            onPressed: _openExternal,
          ),
          IconButton(
            tooltip: 'Close Pane',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.close_rounded, size: 16, color: AppColors.textMuted),
            onPressed: widget.onClose,
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    switch (_kind) {
      case _DocViewKind.loading:
        return const Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2.2),
          ),
        );

      case _DocViewKind.missingBlob:
        return _buildMissingBlobView();

      case _DocViewKind.pdf:
        return _buildPdfView();

      case _DocViewKind.image:
        return _localFile == null
            ? _buildMissingBlobView()
            : Container(
                color: Colors.black.withValues(alpha: 0.85),
                child: PhotoView(
                  imageProvider: FileImage(_localFile!),
                  backgroundDecoration: const BoxDecoration(color: Colors.transparent),
                  minScale: PhotoViewComputedScale.contained,
                  maxScale: PhotoViewComputedScale.covered * 3.0,
                ),
              );

      case _DocViewKind.markdown:
        final data = _textContent ?? '';
        return Container(
          color: AppColors.background,
          child: _showRawMarkdown
              ? SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: SelectableText(
                    data,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                      height: 1.55,
                      color: AppColors.textPrimary,
                    ),
                  ),
                )
              : ZwananeMarkdownView(
                  data: data,
                  variant: ZwananeMarkdownVariant.okumCard,
                  accentColor: widget.courseAccent,
                  selectable: true,
                  scrollable: true,
                  padding: const EdgeInsets.fromLTRB(24, 18, 24, 44),
                ),
        );

      case _DocViewKind.plainText:
        return Container(
          color: AppColors.background,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: SelectableText(
              _textContent ?? '',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                height: 1.55,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        );

      case _DocViewKind.officeLinux:
        return _buildOfficeLinuxCard();

      case _DocViewKind.externalOnly:
        return _buildExternalOnlyCard();
    }
  }

  Widget _buildPdfView() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0A0F1A) : const Color(0xFFE9EEF5);

    if (!_continuousScroll) {
      return Container(
        color: bg,
        child: InteractiveViewer(
          minScale: 0.6,
          maxScale: 3.0,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: Center(
              child: _buildPdfPageTile(_currentPage),
            ),
          ),
        ),
      );
    }

    return Container(
      color: bg,
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        itemCount: _pdfPageCount,
        itemBuilder: (context, index) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Center(child: _buildPdfPageTile(index)),
          );
        },
      ),
    );
  }

  Widget _buildPdfPageTile(int pageIndex) {
    final width = _renderWidthPx;
    final key = _pageCacheKey(pageIndex, width);
    final file = _renderedPages[key];

    if (file == null && !_renderingKeys.contains(key)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensurePageRendered(pageIndex);
      });
    }

    final displayMaxWidth = 820.0 * _zoom;

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: displayMaxWidth),
      child: Column(
        children: [
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.14),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: file != null && file.existsSync()
                ? Image.file(
                    file,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                    filterQuality: FilterQuality.medium,
                  )
                : SizedBox(
                    height: 520,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Rendering page ${pageIndex + 1}...',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 6),
          Text(
            'Page ${pageIndex + 1} of $_pdfPageCount',
            style: TextStyle(fontSize: 10.5, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }

  Widget _buildOfficeLinuxCard() {
    final doc = widget.document;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildThumbPreview(doc),
              const SizedBox(height: 16),
              Text(
                doc.title.isNotEmpty ? doc.title : doc.fileName,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${_ext.toUpperCase()}  ·  ${_formatSize(doc.fileSize)}  ·  ${doc.category}',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              if (_statusMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _statusMessage!,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: AppColors.amber),
                ),
              ],
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  ElevatedButton.icon(
                    onPressed: _isConvertingOffice ? null : _convertOfficeForInlineRead,
                    icon: _isConvertingOffice
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.menu_book_rounded, size: 17),
                    label: Text(
                      _isConvertingOffice ? 'Rendering...' : 'Preview In-Pane',
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: widget.courseAccent,
                      foregroundColor: Colors.white,
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _openExternal,
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text('Open External'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildExternalOnlyCard() {
    final doc = widget.document;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildThumbPreview(doc),
              const SizedBox(height: 16),
              Text(
                doc.title.isNotEmpty ? doc.title : doc.fileName,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${_ext.toUpperCase()}  ·  ${_formatSize(doc.fileSize)}  ·  ${doc.category}',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              if (_statusMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _statusMessage!,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: _openExternal,
                icon: const Icon(Icons.open_in_new_rounded, size: 17),
                label: const Text('Open with System App'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: widget.courseAccent,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMissingBlobView() {
    final doc = widget.document;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_download_outlined,
                size: 42,
                color: AppColors.cyan.withValues(alpha: 0.7),
              ),
              const SizedBox(height: 14),
              Text(
                doc.title.isNotEmpty ? doc.title : doc.fileName,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _statusMessage ??
                    'This document is indexed from your mesh but not cached on this device yet.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _isFetchingPeer ? null : _fetchFromMeshPeer,
                icon: _isFetchingPeer
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.sync_rounded, size: 17),
                label: Text(_isFetchingPeer ? 'Fetching...' : 'Fetch from Mesh Peer'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.cyan,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildThumbPreview(DocumentModel doc) {
    return ValueListenableBuilder<File?>(
      valueListenable: ThumbnailService.instance.getThumbnailNotifier(doc),
      builder: (context, thumbFile, _) {
        if (thumbFile != null && thumbFile.existsSync()) {
          return Container(
            width: 140,
            height: 175,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.14),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Image.file(thumbFile, fit: BoxFit.cover),
          );
        }
        return Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            color: AppColors.cyan.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Icon(Icons.description_outlined, size: 34, color: AppColors.cyan),
        );
      },
    );
  }
}

