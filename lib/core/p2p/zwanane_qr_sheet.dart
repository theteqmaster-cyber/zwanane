import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../theme/theme.dart';
import 'device_identity.dart';
import 'discovery_service.dart';
import 'p2p_server.dart';
import 'sync_engine.dart';
import 'zwanane_qr_coder.dart';

/// Opens the non-intrusive Zwanane Mesh & QR Connect dialog/bottom-sheet.
/// Works identically on Linux Desktop (shows crisp pure-Dart QR + direct IP)
/// and Android (adds native camera QR scanner for 1-scan bidirectional mesh linking).
Future<void> showZwananeMeshSheet(BuildContext context) async {
  final isWide = MediaQuery.of(context).size.width >= 720;
  if (isWide) {
    await showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: const _ZwananeMeshPanel(isDialog: true),
        ),
      ),
    );
  } else {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _ZwananeMeshPanel(isDialog: false),
    );
  }
}

class _ZwananeMeshPanel extends StatefulWidget {
  final bool isDialog;

  const _ZwananeMeshPanel({required this.isDialog});

  @override
  State<_ZwananeMeshPanel> createState() => _ZwananeMeshPanelState();
}

class _ZwananeMeshPanelState extends State<_ZwananeMeshPanel> {
  String? _qrUri;
  String _localIp = '';
  bool _loadingQr = true;
  bool _connecting = false;
  String? _feedback;
  bool _feedbackIsError = false;

  @override
  void initState() {
    super.initState();
    _refreshLocalQr();
  }

  Future<void> _refreshLocalQr() async {
    setState(() => _loadingQr = true);
    await P2PServer.instance.ensureRunning();
    final ip = await DiscoveryService.instance.getBestLocalIpv4();
    final uri = await DiscoveryService.instance.buildSelfQrUri();
    if (!mounted) return;
    setState(() {
      _localIp = ip;
      _qrUri = uri;
      _loadingQr = false;
    });
  }

  Future<void> _connectRaw(String raw) async {
    setState(() {
      _connecting = true;
      _feedback = 'Connecting to peer & exchanging mesh keys...';
      _feedbackIsError = false;
    });

    final res = await DiscoveryService.instance.connectDirectPeer(raw);
    if (!mounted) return;

    if (res['ok'] == true) {
      setState(() {
        _connecting = false;
        _feedback = 'Linked to ${res['name']} (${res['ip']}) — syncing now!';
        _feedbackIsError = false;
      });
      SyncEngine.instance.syncWithAllOnlinePeers(includeBlobs: true);
    } else {
      setState(() {
        _connecting = false;
        _feedback = res['error']?.toString() ?? 'Could not link peer';
        _feedbackIsError = true;
      });
    }
  }

  Future<void> _openScanner() async {
    if (!(Platform.isAndroid || Platform.isIOS)) return;
    final res = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(builder: (_) => const ZwananeQrScanScreen()),
    );
    if (!mounted || res == null) return;
    if (res['ok'] == true) {
      setState(() {
        _feedback = 'Linked to ${res['name']} (${res['ip']}) — syncing now!';
        _feedbackIsError = false;
      });
      SyncEngine.instance.syncWithAllOnlinePeers(includeBlobs: true);
    }
  }

  Future<void> _openManualIpDialog() async {
    final cached = DiscoveryService.instance.cachedPeerIps;
    final ctrl = TextEditingController(text: cached.isNotEmpty ? cached.first : '');
    final entered = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          'Connect Peer by IP',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Enter the LAN IP shown on your other Zwanane device (e.g. 10.130.18.179).',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                hintText: '10.130.18.179',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
            ),
            if (cached.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                'Recent Peer IPs',
                style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final ip in cached.take(4))
                    ActionChip(
                      label: Text(ip, style: const TextStyle(fontSize: 11.5)),
                      onPressed: () => Navigator.pop(ctx, ip),
                    ),
                ],
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.mint,
              foregroundColor: const Color(0xFF042F2E),
            ),
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Connect'),
          ),
        ],
      ),
    );
    if (entered != null && entered.isNotEmpty) {
      await _connectRaw(entered);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = Platform.isAndroid || Platform.isIOS;
    final identity = DeviceIdentity.instance;

    return AnimatedBuilder(
      animation: Listenable.merge([DiscoveryService.instance, SyncEngine.instance]),
      builder: (context, _) {
        final peers = DiscoveryService.instance.onlinePeers;
        final isSyncing = SyncEngine.instance.isSyncing;

        return Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: widget.isDialog
                ? BorderRadius.circular(22)
                : const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border.all(color: AppColors.border),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!widget.isDialog)
                    Center(
                      child: Container(
                        width: 40,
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
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.mint.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: const Icon(
                          Icons.qr_code_2_rounded,
                          color: AppColors.mint,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Zwanane Mesh & QR Connect',
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '${identity.deviceName} • ${_localIp.isNotEmpty ? "$_localIp:${P2PServer.instance.currentPort}" : "No LAN IP"}',
                              style: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(Icons.close_rounded, color: AppColors.textMuted, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Online Peers strip
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: peers.isEmpty
                        ? Row(
                            children: [
                              Icon(Icons.wifi_find_rounded,
                                  size: 17, color: AppColors.textMuted),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  isMobile
                                      ? 'No peers online yet — scan PC QR below for instant bidirectional sync.'
                                      : 'Waiting for phone — scan the QR below from Zwanane Android.',
                                  style: TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final p in peers)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 3),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 8,
                                        height: 8,
                                        decoration: const BoxDecoration(
                                          color: VaultTheme.emerald,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '${p.name} (${p.ip})',
                                          style: TextStyle(
                                            color: AppColors.textPrimary,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        p.platform.toUpperCase(),
                                        style: const TextStyle(
                                          color: AppColors.mint,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 14),

                  if (isMobile) ...[
                    FilledButton.icon(
                      onPressed: _connecting ? null : _openScanner,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.mint,
                        foregroundColor: const Color(0xFF042F2E),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                      ),
                      icon: const Icon(Icons.qr_code_scanner_rounded, size: 20),
                      label: const Text(
                        'Scan PC / Peer QR (Instant Link)',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],

                  // Show My QR Card (Pure-Dart, 100% Offline, Linux + Android)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.cardBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      children: [
                        Text(
                          isMobile ? 'OR SHOW THIS DEVICE QR' : 'SCAN FROM ZWANANE ANDROID APK',
                          style: TextStyle(
                            color: AppColors.mint,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.7,
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (_loadingQr)
                          const SizedBox(
                            height: 196,
                            child: Center(
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        else if (_qrUri != null)
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.28),
                                  blurRadius: 16,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: ZwananeQrView(
                              data: _qrUri!,
                              size: isMobile ? 176 : 210,
                            ),
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 22),
                            child: Text(
                              'Connect to Wi-Fi / Hotspot to generate LAN QR code.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                            ),
                          ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            TextButton.icon(
                              onPressed: _refreshLocalQr,
                              icon: const Icon(Icons.refresh_rounded, size: 15),
                              label: const Text('Refresh IP', style: TextStyle(fontSize: 12)),
                            ),
                            if (_localIp.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              TextButton.icon(
                                onPressed: () {
                                  Clipboard.setData(ClipboardData(text: _localIp));
                                  setState(() {
                                    _feedback = 'Copied LAN IP: $_localIp';
                                    _feedbackIsError = false;
                                  });
                                },
                                icon: const Icon(Icons.copy_rounded, size: 15),
                                label: Text(_localIp, style: const TextStyle(fontSize: 12)),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),

                  if (_feedback != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: (_feedbackIsError ? AppColors.error : VaultTheme.emerald)
                            .withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: (_feedbackIsError ? AppColors.error : VaultTheme.emerald)
                              .withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        _feedback!,
                        style: TextStyle(
                          color: _feedbackIsError ? AppColors.error : AppColors.textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],

                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _connecting ? null : _openManualIpDialog,
                          icon: const Icon(Icons.keyboard_rounded, size: 16),
                          label: const Text('Enter IP', style: TextStyle(fontSize: 12.5)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: isSyncing
                              ? null
                              : () {
                                  DiscoveryService.instance.triggerTurboScan();
                                  SyncEngine.instance.syncWithAllOnlinePeers(includeBlobs: true);
                                  setState(() {
                                    _feedback = 'Turbo Scan & Sync triggered...';
                                    _feedbackIsError = false;
                                  });
                                },
                          icon: const Icon(Icons.radar_rounded, size: 16),
                          label: Text(
                            isSyncing ? 'Syncing...' : 'Turbo Sync',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Mobile-only native camera QR scanner for Zwanane peer mesh linking.
class ZwananeQrScanScreen extends StatefulWidget {
  const ZwananeQrScanScreen({super.key});

  @override
  State<ZwananeQrScanScreen> createState() => _ZwananeQrScanScreenState();
}

class _ZwananeQrScanScreenState extends State<ZwananeQrScanScreen> {
  final MobileScannerController _scanner = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    facing: CameraFacing.back,
    torchEnabled: false,
  );

  bool _handling = false;
  bool _torchOn = false;
  String? _statusBanner;
  bool _statusIsError = false;

  @override
  void dispose() {
    _scanner.dispose();
    super.dispose();
  }

  Future<void> _handleRawCode(String raw) async {
    if (_handling) return;
    final parsed = DiscoveryService.parseDirectTarget(raw);
    if (parsed == null) return;

    setState(() {
      _handling = true;
      _statusIsError = false;
      _statusBanner = 'Found peer (${parsed['host']}) — Handshaking...';
    });
    HapticFeedback.mediumImpact();

    final res = await DiscoveryService.instance.connectDirectPeer(raw);
    if (!mounted) return;

    if (res['ok'] == true) {
      HapticFeedback.lightImpact();
      Navigator.of(context).pop(res);
    } else {
      setState(() {
        _statusIsError = true;
        _statusBanner = res['error']?.toString() ?? 'Could not reach peer';
      });
      await Future<void>.delayed(const Duration(milliseconds: 1600));
      if (mounted) {
        setState(() => _handling = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF080C14),
      appBar: AppBar(
        backgroundColor: const Color(0xFF080C14),
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text(
          'Scan Zwanane Peer QR',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        ),
        actions: [
          IconButton(
            tooltip: _torchOn ? 'Turn off flash' : 'Turn on flash',
            icon: Icon(
              _torchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
              color: _torchOn ? Colors.amberAccent : Colors.white,
            ),
            onPressed: () async {
              await _scanner.toggleTorch();
              if (mounted) setState(() => _torchOn = !_torchOn);
            },
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _scanner,
            onDetect: (capture) {
              if (_handling) return;
              for (final b in capture.barcodes) {
                final raw = b.rawValue;
                if (raw != null && raw.trim().isNotEmpty) {
                  _handleRawCode(raw);
                  break;
                }
              }
            },
          ),
          IgnorePointer(
            child: CustomPaint(painter: _ZwananeScannerOverlayPainter()),
          ),
          Positioned(
            top: 22,
            left: 24,
            right: 24,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xDD080C14),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: Colors.white24),
                ),
                child: const Text(
                  'Point camera at Zwanane Desktop or Gateway QR',
                  style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
          if (_statusBanner != null)
            Positioned(
              left: 20,
              right: 20,
              bottom: 32,
              child: SafeArea(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: _statusIsError ? const Color(0xEE450A0A) : const Color(0xEE0F172A),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _statusIsError ? Colors.redAccent : AppColors.mint,
                    ),
                  ),
                  child: Row(
                    children: [
                      if (!_statusIsError)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: AppColors.mint,
                          ),
                        )
                      else
                        const Icon(Icons.error_outline_rounded, color: Colors.redAccent, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _statusBanner!,
                          style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ZwananeScannerOverlayPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final side = (size.shortestSide * 0.66).clamp(210.0, 300.0);
    final rect = Rect.fromCenter(
      center: Offset(size.width * 0.5, size.height * 0.45),
      width: side,
      height: side,
    );
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(22));

    final bgPath = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(rrect)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(bgPath, Paint()..color = const Color(0x99080C14));

    final bracket = Paint()
      ..color = AppColors.mint
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    const len = 28.0;
    const r = 18.0;
    canvas.drawPath(
      Path()
        ..moveTo(rect.left, rect.top + len)
        ..lineTo(rect.left, rect.top + r)
        ..quadraticBezierTo(rect.left, rect.top, rect.left + r, rect.top)
        ..lineTo(rect.left + len, rect.top),
      bracket,
    );
    canvas.drawPath(
      Path()
        ..moveTo(rect.right - len, rect.top)
        ..lineTo(rect.right - r, rect.top)
        ..quadraticBezierTo(rect.right, rect.top, rect.right, rect.top + r)
        ..lineTo(rect.right, rect.top + len),
      bracket,
    );
    canvas.drawPath(
      Path()
        ..moveTo(rect.left, rect.bottom - len)
        ..lineTo(rect.left, rect.bottom - r)
        ..quadraticBezierTo(rect.left, rect.bottom, rect.left + r, rect.bottom)
        ..lineTo(rect.left + len, rect.bottom),
      bracket,
    );
    canvas.drawPath(
      Path()
        ..moveTo(rect.right - len, rect.bottom)
        ..lineTo(rect.right - r, rect.bottom)
        ..quadraticBezierTo(rect.right, rect.bottom, rect.right, rect.bottom - r)
        ..lineTo(rect.right, rect.bottom - len),
      bracket,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

