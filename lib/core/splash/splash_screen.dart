import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../constants/constants.dart';
import '../database/database_helper.dart';
import '../p2p/device_identity.dart';
import '../p2p/discovery_service.dart';
import '../p2p/p2p_server.dart';
import '../p2p/sync_engine.dart';
import '../p2p/catchup_service.dart';
import '../catchup/catchup_screen.dart';
import '../theme/theme.dart';
import '../../main.dart';
import '../../services/timio/timio_service.dart';

class SplashScreen extends StatefulWidget {
  /// Kept `true` in production; tests can set `false` to inspect frames without
  /// launching background network sockets or timers.
  final bool autoInitialize;

  /// Optional fixed timeline progress `[0.0, 1.0]` for deterministic frame tests.
  final double? debugProgress;

  const SplashScreen({
    super.key,
    this.autoInitialize = true,
    this.debugProgress,
  });

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _masterController;
  late final AnimationController _ambientController;

  String _bootStatus = 'Initializing Local Vault...';
  int _bootStageIndex = 0; // 0: Vault, 1: Mesh, 2: Sync, 3: Ready
  double _bootProgress = 0.18;
  bool _disposed = false;
  Timer? _readyLabelTimer;

  static const _stageLabels = ['Vault', 'Mesh', 'Sync', 'Ready'];

  @override
  void initState() {
    super.initState();

    // Snappy HD master sequence:
    // 0.00->0.12 blueprint ticks | 0.04->0.46 3-stroke Z forge + sparks
    // 0.46->0.88 twin sonar rings + lattice light wave | 0.48->0.96 chrome shimmer
    _masterController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );

    // Continuous smooth orbital drift & micro-shimmer loop
    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4600),
    );

    if (widget.debugProgress != null) {
      _masterController.value = widget.debugProgress!.clamp(0.0, 1.0);
      _ambientController.value = 0.35;
      _bootStageIndex = widget.debugProgress! >= 0.85
          ? 3
          : (widget.debugProgress! >= 0.55 ? 2 : 1);
      _bootProgress = widget.debugProgress!.clamp(0.18, 1.0);
      _bootStatus = _bootStageIndex == 3 ? 'Ready' : 'Synchronizing Mesh Nodes...';
    } else {
      _masterController.forward();
      _ambientController.repeat();
    }

    if (widget.autoInitialize) {
      _initializeAppAndNavigate();
    }
  }

  void _setBootStage(int index, double progress, String status) {
    if (!mounted || _disposed) return;
    setState(() {
      _bootStageIndex = index;
      _bootProgress = progress;
      _bootStatus = status;
    });
  }

  Future<void> _initializeAppAndNavigate() async {
    final startTime = DateTime.now();

    try {
      await DatabaseHelper.instance.database;
      _setBootStage(1, 0.48, 'Starting P2P Mesh Engine...');

      await Future.wait([
        DeviceIdentity.instance.initialize(),
        P2PServer.instance.start(),
        DiscoveryService.instance.start(),
      ]);
      _setBootStage(2, 0.78, 'Synchronizing Mesh & Focus Core...');

      SyncEngine.instance.initialize();
      await TimioService.instance.init();
    } catch (e) {
      debugPrint('Initialization warning during splash: $e');
    }

    // Snappy ~2.55s total floor so the 3-stroke HD forge + wave + shimmer lands cleanly
    final elapsed = DateTime.now().difference(startTime).inMilliseconds;
    const targetDurationMs = 2550;
    final remaining = targetDurationMs - elapsed;

    if (remaining > 0) {
      if (remaining > 380 && mounted && !_disposed) {
        _readyLabelTimer = Timer(Duration(milliseconds: remaining - 340), () {
          _setBootStage(3, 1.0, 'Ready');
        });
      } else {
        _setBootStage(3, 1.0, 'Ready');
      }
      await Future.delayed(Duration(milliseconds: remaining));
    } else {
      _setBootStage(3, 1.0, 'Ready');
    }

    if (!mounted || _disposed) return;

    final needsCatchup = await CatchupService.instance.checkIfOutOfSync();

    if (!mounted || _disposed) return;

    final Widget destination =
        needsCatchup ? const CatchupScreen() : const MainShell();

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 480),
        reverseTransitionDuration: const Duration(milliseconds: 320),
        pageBuilder: (context, animation, secondaryAnimation) => destination,
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutExpo,
          );
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.985, end: 1.0).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _readyLabelTimer?.cancel();
    _masterController.dispose();
    _ambientController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final isCompact = media.size.width < 460 || media.size.height < 640;
    final double emblemSize = isCompact ? 136.0 : 164.0;

    return Scaffold(
      backgroundColor: const Color(0xFF060A12),
      body: AnimatedBuilder(
        animation: Listenable.merge([_masterController, _ambientController]),
        builder: (context, _) {
          final t = _masterController.value;
          final ambient = _ambientController.value;
          final driftPhase = ambient * 2 * math.pi;

          // Smooth typographic reveal starting as stroke 2 finishes
          final rawTextReveal = ((t - 0.28) / 0.30).clamp(0.0, 1.0);
          final textReveal = Curves.easeOutCubic.transform(rawTextReveal);
          final letterSpacing = 3.4 - (1.3 * textReveal); // Crisp tracking lock-in

          // Radial illumination shockwave launched when Z stroke 3 locks in (t = 0.45 -> 0.95)
          final waveProgress = ((t - 0.45) / 0.50).clamp(0.0, 1.0);

          // Combined progress bar value (blends animation beat + real boot milestones smoothly)
          final visualProgress = math.max(
            _bootProgress,
            (0.14 + t * 0.86).clamp(0.0, _bootStageIndex >= 3 ? 1.0 : 0.92),
          );

          return Stack(
            fit: StackFit.expand,
            children: [
              // 1. HD Architectural Dot-Grid + Volumetric Bokeh + 12 Dual-Detail Service Vectors + Shockwave
              RepaintBoundary(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _ZwananeHdBackgroundPainter(
                    revealProgress: (t * 1.85).clamp(0.0, 1.0),
                    driftPhase: driftPhase,
                    waveProgress: waveProgress,
                  ),
                ),
              ),

              // 2. Centerpiece: Precision Orbital Rings + Machined 3-Stroke Self-Drawing Z + Wordmark
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 44),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      RepaintBoundary(
                        child: SizedBox(
                          width: emblemSize,
                          height: emblemSize,
                          child: CustomPaint(
                            painter: _KineticHdZLogoPainter(
                              progress: t,
                              pulsePhase: driftPhase,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(height: isCompact ? 16 : 22),
                      Opacity(
                        opacity: textReveal,
                        child: Transform.translate(
                          offset: Offset(0, (1.0 - textReveal) * 11),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Lustrous Platinum-White Wordmark
                              ShaderMask(
                                shaderCallback: (bounds) => const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.white,
                                    Color(0xFFE8F1FA),
                                    Color(0xFFCBD5E1),
                                  ],
                                  stops: [0.0, 0.58, 1.0],
                                ).createShader(bounds),
                                child: Text(
                                  'Zwanane',
                                  style: TextStyle(
                                    fontFamily: 'sans-serif',
                                    fontSize: isCompact ? 32 : 38,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: letterSpacing,
                                    color: Colors.white,
                                    shadows: [
                                      Shadow(
                                        color: AppColors.mint.withValues(alpha: 0.25 * textReveal),
                                        offset: Offset.zero,
                                        blurRadius: 22,
                                      ),
                                      const Shadow(
                                        color: Colors.black87,
                                        offset: Offset(0, 4),
                                        blurRadius: 16,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              // Flanking hairline rules + crisp tagline
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _hairlineAccent(leftToRight: true, alpha: 0.45 * textReveal),
                                    const SizedBox(width: 10),
                                    Flexible(
                                      child: Text(
                                        'CONNECT  •  SHARE  •  SYNCHRONIZE',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: 'sans-serif',
                                          fontSize: isCompact ? 9.5 : 10.5,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: isCompact ? 2.1 : 2.9,
                                          color: AppColors.mint.withValues(alpha: 0.96),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    _hairlineAccent(leftToRight: false, alpha: 0.45 * textReveal),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // 3. Bottom Live Boot Telemetry, Stage Pips & HD Progress Rail
              Positioned(
                bottom: isCompact ? 26 : 38,
                left: 20,
                right: 20,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Live boot status pill
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        child: Text(
                          _bootStatus,
                          key: ValueKey(_bootStatus),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.75,
                            color: _bootStageIndex >= 3
                                ? AppColors.mint.withValues(alpha: 0.92)
                                : Colors.white.withValues(alpha: 0.62),
                          ),
                        ),
                      ),
                      const SizedBox(height: 9),

                      // Stage-Driven HD Progress Rail with glowing tip + shimmer sweep
                      TweenAnimationBuilder<double>(
                        tween: Tween<double>(end: visualProgress),
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeOutCubic,
                        builder: (context, animatedFill, _) {
                          return SizedBox(
                            width: 196,
                            height: 10,
                            child: CustomPaint(
                              painter: _HdProgressRailPainter(
                                fillProgress: animatedFill,
                                shimmerPhase: ambient,
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 8),

                      // Micro-Stage Indicator Pips (Vault · Mesh · Sync · Ready)
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        alignment: WrapAlignment.center,
                        children: List.generate(_stageLabels.length, (i) {
                          final active = i <= _bootStageIndex;
                          final current = i == _bootStageIndex;
                          return Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                width: current ? 6.5 : 4.5,
                                height: current ? 6.5 : 4.5,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: active
                                      ? AppColors.mint
                                      : Colors.white.withValues(alpha: 0.18),
                                  boxShadow: current
                                      ? [
                                          BoxShadow(
                                            color: AppColors.mint.withValues(alpha: 0.75),
                                            blurRadius: 6,
                                          ),
                                        ]
                                      : null,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _stageLabels[i],
                                style: TextStyle(
                                  fontSize: 9.0,
                                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                  letterSpacing: 0.4,
                                  color: active
                                      ? Colors.white.withValues(alpha: 0.75)
                                      : Colors.white.withValues(alpha: 0.28),
                                ),
                              ),
                            ],
                          );
                        }),
                      ),
                      const SizedBox(height: 13),

                      // Signature M.P.A.S + Version Badge
                      Text(
                        'M.P.A.S',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 3.4,
                          color: Colors.white.withValues(alpha: 0.88),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        AppConstants.displayVersion,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.3,
                          color: AppConstants.isTestingBuild
                              ? AppColors.amber.withValues(alpha: 0.92)
                              : AppColors.mint.withValues(alpha: 0.78),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _hairlineAccent({required bool leftToRight, required double alpha}) {
    return Container(
      width: 24,
      height: 1,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: leftToRight
              ? [Colors.transparent, AppColors.mint.withValues(alpha: alpha)]
              : [AppColors.mint.withValues(alpha: alpha), Colors.transparent],
        ),
      ),
    );
  }
}

/// HD Layered Obsidian Background Painter:
/// 1. Deep nocturnal slate-obsidian vignette gradient
/// 2. Dual-depth volumetric mint + ocean-cyan + indigo ambient bokeh halos
/// 3. Subtle architectural precision dot-lattice
/// 4. 12 dual-detail Zwanane v1.1.4 service vectors (accent tint fill + crisp outer stroke + micro-detail pass)
/// 5. Radial mint shockwave illuminating each service icon as the center Z locks in
class _ZwananeHdBackgroundPainter extends CustomPainter {
  final double revealProgress;
  final double driftPhase;
  final double waveProgress;

  _ZwananeHdBackgroundPainter({
    required this.revealProgress,
    required this.driftPhase,
    required this.waveProgress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final center = Offset(size.width / 2, size.height / 2 - 28);
    final maxDim = math.max(size.width, size.height);
    final minDim = math.min(size.width, size.height);

    // 1. Deep Obsidian-Midnight Studio Gradient
    final bgPaint = Paint()
      ..shader = const RadialGradient(
        center: Alignment(0, -0.08),
        radius: 1.15,
        colors: [
          Color(0xFF101C2E),
          Color(0xFF0A111D),
          Color(0xFF050810),
        ],
        stops: [0.0, 0.52, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, bgPaint);

    // 2. Dual-Depth Volumetric Ambient Glows (slow organic parallax breathing)
    final driftX = math.cos(driftPhase) * 18;
    final driftY = math.sin(driftPhase) * 12;

    final mintGlowCenter = Offset(center.dx - 24 + driftX, center.dy - 14 + driftY);
    final mintGlowRadius = minDim * 0.54;
    canvas.drawCircle(
      mintGlowCenter,
      mintGlowRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            AppColors.mint.withValues(alpha: 0.13 * revealProgress),
            AppColors.cyan.withValues(alpha: 0.055 * revealProgress),
            Colors.transparent,
          ],
          stops: const [0.0, 0.48, 1.0],
        ).createShader(Rect.fromCircle(center: mintGlowCenter, radius: mintGlowRadius)),
    );

    final indigoGlowCenter = Offset(center.dx + 46 - driftX * 0.8, center.dy + 26 - driftY);
    final indigoGlowRadius = minDim * 0.44;
    canvas.drawCircle(
      indigoGlowCenter,
      indigoGlowRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF6366F1).withValues(alpha: 0.085 * revealProgress),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: indigoGlowCenter, radius: indigoGlowRadius)),
    );

    // 3. Radial Illumination Shockwave Ring (expands from Z lock-in across the lattice)
    final double waveRadius = waveProgress > 0
        ? Curves.easeOutCubic.transform(waveProgress) * (maxDim * 0.82)
        : -999.0;
    final double waveEnvelope =
        waveProgress > 0 && waveProgress < 1.0 ? math.sin(waveProgress * math.pi) : 0.0;

    if (waveEnvelope > 0.01) {
      canvas.drawCircle(
        center,
        waveRadius,
        Paint()
          ..color = AppColors.mint.withValues(alpha: 0.11 * waveEnvelope)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }

    // 4. Precision Architectural Micro-Dot Grid + Dual-Detail Staggered Service Lattice
    final double cellSize = size.width >= 760 ? 116.0 : 88.0;
    final int cols = (size.width / cellSize).ceil() + 1;
    final int rows = (size.height / cellSize).ceil() + 1;

    final double clearRadius = size.width >= 760 ? 156.0 : 128.0;
    final double fadeBand = size.width >= 760 ? 132.0 : 94.0;

    final dotPaint = Paint()..style = PaintingStyle.fill;

    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        // Subtle architectural intersection micro-dots
        final double gx = c * cellSize;
        final double gy = r * cellSize;
        final double gDist = (Offset(gx, gy) - center).distance;
        if (gDist > clearRadius * 0.85) {
          final double gWaveBoost = waveEnvelope > 0
              ? math.max(0.0, 1.0 - ((gDist - waveRadius).abs() / 90.0)) * waveEnvelope
              : 0.0;
          dotPaint.color = gWaveBoost > 0.15
              ? AppColors.mint.withValues(alpha: (0.05 + 0.16 * gWaveBoost) * revealProgress)
              : Colors.white.withValues(alpha: 0.055 * revealProgress);
          canvas.drawCircle(Offset(gx, gy), 1.15 + gWaveBoost * 0.9, dotPaint);
        }

        // Staggered Service Icon Cell
        final double staggerX = (r.isOdd ? 0.5 : 0.0) * cellSize;
        final double x = (c * cellSize) + staggerX + (cellSize * 0.34);
        final double y = (r * cellSize) + (cellSize * 0.40);
        final pos = Offset(x, y);
        final dist = (pos - center).distance;

        if (dist < clearRadius) continue;

        final double radialFactor = ((dist - clearRadius) / fadeBand).clamp(0.0, 1.0);
        // Smooth illumination boost when the Z lock-in shockwave sweeps over this icon
        final double waveBoost = waveEnvelope > 0
            ? math.max(0.0, 1.0 - ((dist - waveRadius).abs() / 115.0)) * waveEnvelope
            : 0.0;

        final double baseAlpha = (radialFactor * revealProgress) * 0.105;
        final double finalAlpha = (baseAlpha + waveBoost * 0.24 * radialFactor).clamp(0.0, 0.42);
        if (finalAlpha <= 0.005) continue;

        final int iconIndex = (r * 5 + c * 3) % 12;
        final Color paletteAccent = _accentForIcon(iconIndex);
        final bool isHighlighted = waveBoost > 0.18 || (r + c) % 3 == 0;

        final Color strokeColor = isHighlighted
            ? Color.lerp(paletteAccent, AppColors.mint, waveBoost * 0.75)!
                .withValues(alpha: finalAlpha * 1.18)
            : Colors.white.withValues(alpha: finalAlpha);

        final primaryPaint = Paint()
          ..color = strokeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.35 + (waveBoost * 0.35)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;

        final detailPaint = Paint()
          ..color = strokeColor.withValues(alpha: (finalAlpha * 0.72).clamp(0.0, 0.35))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;

        final fillPaint = Paint()
          ..color = paletteAccent.withValues(alpha: (finalAlpha * 0.22).clamp(0.0, 0.12))
          ..style = PaintingStyle.fill;

        final double floatY = math.sin(driftPhase + r * 0.85 + c * 0.65) * 2.4;
        final double tiltAngle = ((r + c).isEven ? -1 : 1) * 0.12;

        canvas.save();
        canvas.translate(x, y + floatY);
        canvas.rotate(tiltAngle);
        _drawHdServiceVector(canvas, primaryPaint, detailPaint, fillPaint, iconIndex, 15.5);
        canvas.restore();
      }
    }

    // 5. Subtle Edge Cinema Vignette for Depth
    final vignette = Paint()
      ..shader = RadialGradient(
        center: Alignment.center,
        radius: 0.98,
        colors: [
          Colors.transparent,
          Colors.black.withValues(alpha: 0.32),
        ],
        stops: const [0.62, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, vignette);
  }

  Color _accentForIcon(int type) {
    switch (type) {
      case 0:
      case 2:
        return AppColors.indigo; // NUST / Notak
      case 1:
      case 9:
        return AppColors.cyan; // Ulwazi / MShare
      case 3:
      case 10:
        return AppColors.mint; // Focus Room / P2P Mesh
      case 4:
      case 6:
        return AppColors.okumPurpleLight; // Timio / Focusy AI
      case 7:
      case 8:
        return AppColors.amber; // Qprint / mReceipt
      case 5:
        return AppColors.emerald; // Uplite
      default:
        return AppColors.mint;
    }
  }

  /// Draws 1 of 12 crisp dual-detail Zwanane v1.1.4 service vectors centered at (0, 0)
  void _drawHdServiceVector(
    Canvas canvas,
    Paint stroke,
    Paint detail,
    Paint fill,
    int type,
    double s,
  ) {
    switch (type) {
      case 0:
        // 1. NUST Graduation Cap (mortarboard + inner fill + tassel bead)
        final diamond = Path()
          ..moveTo(0, -s * 0.78)
          ..lineTo(s * 1.02, -s * 0.22)
          ..lineTo(0, s * 0.34)
          ..lineTo(-s * 1.02, -s * 0.22)
          ..close();
        canvas.drawPath(diamond, fill);
        canvas.drawPath(diamond, stroke);
        final capBase = Path()
          ..moveTo(-s * 0.56, s * 0.04)
          ..lineTo(-s * 0.56, s * 0.54)
          ..quadraticBezierTo(0, s * 0.86, s * 0.56, s * 0.54)
          ..lineTo(s * 0.56, s * 0.04);
        canvas.drawPath(capBase, stroke);
        canvas.drawLine(Offset(s * 0.84, -s * 0.12), Offset(s * 0.84, s * 0.54), detail);
        canvas.drawCircle(Offset(s * 0.84, s * 0.62), s * 0.09, stroke);
        break;

      case 1:
        // 2. Ulwazi Local Library Open Book (with micro page lines)
        final bookPath = Path()
          ..moveTo(0, -s * 0.56)
          ..quadraticBezierTo(-s * 0.48, -s * 0.78, -s * 0.94, -s * 0.56)
          ..lineTo(-s * 0.94, s * 0.56)
          ..quadraticBezierTo(-s * 0.48, s * 0.36, 0, s * 0.56)
          ..quadraticBezierTo(s * 0.48, s * 0.36, s * 0.94, s * 0.56)
          ..lineTo(s * 0.94, -s * 0.56)
          ..quadraticBezierTo(s * 0.48, -s * 0.78, 0, -s * 0.56)
          ..close();
        canvas.drawPath(bookPath, fill);
        canvas.drawPath(bookPath, stroke);
        canvas.drawLine(Offset(0, -s * 0.56), Offset(0, s * 0.56), stroke);
        // Fine page lines
        canvas.drawLine(Offset(-s * 0.68, -s * 0.22), Offset(-s * 0.24, -s * 0.22), detail);
        canvas.drawLine(Offset(-s * 0.68, s * 0.08), Offset(-s * 0.28, s * 0.08), detail);
        canvas.drawLine(Offset(s * 0.24, -s * 0.22), Offset(s * 0.68, -s * 0.22), detail);
        canvas.drawLine(Offset(s * 0.28, s * 0.08), Offset(s * 0.68, s * 0.08), detail);
        break;

      case 2:
        // 3. Notak Structured Note Card & Stylus
        final card = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(-s * 0.14, 0), width: s * 1.18, height: s * 1.48),
          const Radius.circular(3),
        );
        canvas.drawRRect(card, fill);
        canvas.drawRRect(card, stroke);
        canvas.drawLine(Offset(-s * 0.5, -s * 0.34), Offset(s * 0.22, -s * 0.34), detail);
        canvas.drawLine(Offset(-s * 0.5, 0), Offset(s * 0.18, 0), detail);
        canvas.drawLine(Offset(-s * 0.5, s * 0.34), Offset(0, s * 0.34), detail);
        // Stylus
        canvas.drawLine(Offset(s * 0.25, s * 0.55), Offset(s * 0.85, -s * 0.35), stroke);
        break;

      case 3:
        // 4. Focus Room Split Workspace (LeftV / RightV panes + handle)
        final frame = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: s * 1.66, height: s * 1.22),
          const Radius.circular(3.5),
        );
        canvas.drawRRect(frame, fill);
        canvas.drawRRect(frame, stroke);
        canvas.drawLine(Offset(-s * 0.83, -s * 0.28), Offset(s * 0.83, -s * 0.28), detail);
        canvas.drawLine(Offset(0, -s * 0.28), Offset(0, s * 0.61), stroke);
        // Draggable pill handle
        canvas.drawLine(Offset(0, s * 0.04), Offset(0, s * 0.28), stroke);
        canvas.drawCircle(Offset(-s * 0.58, -s * 0.44), s * 0.06, detail);
        canvas.drawCircle(Offset(-s * 0.38, -s * 0.44), s * 0.06, detail);
        break;

      case 4:
        // 5. Timio Focus Hourglass & Timeline
        canvas.drawLine(Offset(-s * 0.64, -s * 0.72), Offset(s * 0.64, -s * 0.72), stroke);
        canvas.drawLine(Offset(-s * 0.64, s * 0.72), Offset(s * 0.64, s * 0.72), stroke);
        final glass = Path()
          ..moveTo(-s * 0.52, -s * 0.72)
          ..lineTo(-s * 0.52, -s * 0.35)
          ..lineTo(0, 0)
          ..lineTo(s * 0.52, -s * 0.35)
          ..lineTo(s * 0.52, -s * 0.72)
          ..moveTo(-s * 0.52, s * 0.72)
          ..lineTo(-s * 0.52, s * 0.35)
          ..lineTo(0, 0)
          ..lineTo(s * 0.52, s * 0.35)
          ..lineTo(s * 0.52, s * 0.72);
        canvas.drawPath(glass, stroke);
        final sand = Path()
          ..moveTo(-s * 0.28, s * 0.62)
          ..lineTo(0, s * 0.34)
          ..lineTo(s * 0.28, s * 0.62)
          ..close();
        canvas.drawPath(sand, fill);
        canvas.drawLine(Offset(0, s * 0.08), Offset(0, s * 0.32), detail);
        break;

      case 5:
        // 6. Uplite Ambient Pulse Chat Bubble + Live Signal Dot
        final bubble = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(0, -s * 0.08), width: s * 1.54, height: s * 1.08),
          const Radius.circular(5),
        );
        canvas.drawRRect(bubble, fill);
        canvas.drawRRect(bubble, stroke);
        final tail = Path()
          ..moveTo(-s * 0.35, s * 0.46)
          ..lineTo(-s * 0.58, s * 0.78)
          ..lineTo(-s * 0.04, s * 0.46);
        canvas.drawPath(tail, stroke);
        canvas.drawLine(Offset(-s * 0.44, -s * 0.22), Offset(s * 0.36, -s * 0.22), detail);
        canvas.drawLine(Offset(-s * 0.44, s * 0.08), Offset(s * 0.16, s * 0.08), detail);
        canvas.drawCircle(Offset(s * 0.68, -s * 0.56), s * 0.16, stroke);
        break;

      case 6:
        // 7. Focusy AI 4-Point Precision Spark & Orbit Nodes
        final star = Path()
          ..moveTo(0, -s * 0.85)
          ..quadraticBezierTo(s * 0.08, -s * 0.08, s * 0.85, 0)
          ..quadraticBezierTo(s * 0.08, s * 0.08, 0, s * 0.85)
          ..quadraticBezierTo(-s * 0.08, s * 0.08, -s * 0.85, 0)
          ..quadraticBezierTo(-s * 0.08, -s * 0.08, 0, -s * 0.85)
          ..close();
        canvas.drawPath(star, fill);
        canvas.drawPath(star, stroke);
        canvas.drawCircle(Offset(s * 0.58, -s * 0.56), s * 0.12, detail);
        canvas.drawCircle(Offset(-s * 0.58, s * 0.56), s * 0.09, detail);
        break;

      case 7:
        // 8. Qprint Studio Printer + CMYK Ink Micro-Dots
        final body = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(0, s * 0.04), width: s * 1.56, height: s * 0.78),
          const Radius.circular(3.5),
        );
        canvas.drawRRect(body, fill);
        canvas.drawRRect(body, stroke);
        canvas.drawRect(
          Rect.fromCenter(center: Offset(0, -s * 0.52), width: s * 0.88, height: s * 0.36),
          stroke,
        );
        canvas.drawRect(
          Rect.fromCenter(center: Offset(0, s * 0.58), width: s * 0.88, height: s * 0.44),
          stroke,
        );
        // Output page line + 3 tiny status/ink dots
        canvas.drawLine(Offset(-s * 0.24, s * 0.58), Offset(s * 0.24, s * 0.58), detail);
        canvas.drawCircle(Offset(s * 0.48, -s * 0.12), s * 0.07, detail);
        canvas.drawCircle(Offset(s * 0.26, -s * 0.12), s * 0.07, detail);
        break;

      case 8:
        // 9. mReceipt Scalloped Receipt Ticket
        final ticket = Path()
          ..moveTo(-s * 0.6, -s * 0.76)
          ..lineTo(s * 0.6, -s * 0.76)
          ..lineTo(s * 0.6, s * 0.68)
          ..lineTo(s * 0.3, s * 0.48)
          ..lineTo(0, s * 0.72)
          ..lineTo(-s * 0.3, s * 0.48)
          ..lineTo(-s * 0.6, s * 0.68)
          ..close();
        canvas.drawPath(ticket, fill);
        canvas.drawPath(ticket, stroke);
        canvas.drawLine(Offset(-s * 0.34, -s * 0.36), Offset(s * 0.34, -s * 0.36), detail);
        canvas.drawLine(Offset(-s * 0.34, -s * 0.06), Offset(s * 0.34, -s * 0.06), detail);
        canvas.drawLine(Offset(-s * 0.34, s * 0.22), Offset(s * 0.12, s * 0.22), detail);
        break;

      case 9:
        // 10. MShare Radar Paper Plane + Signal Wave
        final plane = Path()
          ..moveTo(-s * 0.85, -s * 0.04)
          ..lineTo(s * 0.85, -s * 0.74)
          ..lineTo(s * 0.16, s * 0.78)
          ..lineTo(-s * 0.15, s * 0.18)
          ..close();
        canvas.drawPath(plane, fill);
        canvas.drawPath(plane, stroke);
        canvas.drawLine(Offset(-s * 0.15, s * 0.18), Offset(s * 0.85, -s * 0.74), detail);
        canvas.drawArc(
          Rect.fromCircle(center: Offset(-s * 0.45, s * 0.48), radius: s * 0.38),
          0.3,
          1.2,
          false,
          detail,
        );
        break;

      case 10:
        // 11. P2P 3-Node Mesh Cluster (links + concentric node rings)
        final p1 = Offset(0, -s * 0.66);
        final p2 = Offset(-s * 0.68, s * 0.5);
        final p3 = Offset(s * 0.68, s * 0.5);
        canvas.drawLine(
          Offset(p1.dx, p1.dy + s * 0.22),
          Offset(p2.dx + s * 0.16, p2.dy - s * 0.16),
          detail,
        );
        canvas.drawLine(
          Offset(p1.dx, p1.dy + s * 0.22),
          Offset(p3.dx - s * 0.16, p3.dy - s * 0.16),
          detail,
        );
        canvas.drawLine(
          Offset(p2.dx + s * 0.22, p2.dy),
          Offset(p3.dx - s * 0.22, p3.dy),
          detail,
        );
        for (final p in [p1, p2, p3]) {
          canvas.drawCircle(p, s * 0.22, fill);
          canvas.drawCircle(p, s * 0.22, stroke);
          canvas.drawCircle(p, s * 0.07, detail);
        }
        break;

      case 11:
      default:
        // 12. STrack Analytics Bars + Ascending Trend Curve
        canvas.drawLine(Offset(-s * 0.86, s * 0.7), Offset(s * 0.86, s * 0.7), detail);
        final b1 = RRect.fromRectAndRadius(
          Rect.fromLTWH(-s * 0.68, s * 0.18, s * 0.3, s * 0.52),
          const Radius.circular(2),
        );
        final b2 = RRect.fromRectAndRadius(
          Rect.fromLTWH(-s * 0.15, -s * 0.16, s * 0.3, s * 0.86),
          const Radius.circular(2),
        );
        final b3 = RRect.fromRectAndRadius(
          Rect.fromLTWH(s * 0.38, -s * 0.52, s * 0.3, s * 1.22),
          const Radius.circular(2),
        );
        canvas.drawRRect(b1, fill);
        canvas.drawRRect(b2, fill);
        canvas.drawRRect(b3, fill);
        canvas.drawRRect(b1, stroke);
        canvas.drawRRect(b2, stroke);
        canvas.drawRRect(b3, stroke);
        final trend = Path()
          ..moveTo(-s * 0.6, -s * 0.06)
          ..lineTo(-s * 0.02, -s * 0.42)
          ..lineTo(s * 0.56, -s * 0.76);
        canvas.drawPath(trend, detail);
        canvas.drawCircle(Offset(s * 0.56, -s * 0.76), s * 0.09, stroke);
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _ZwananeHdBackgroundPainter oldDelegate) {
    return oldDelegate.revealProgress != revealProgress ||
        oldDelegate.driftPhase != driftPhase ||
        oldDelegate.waveProgress != waveProgress;
  }
}

/// Centerpiece HD Machined Zwanane "Z" Emblem Painter:
/// - Same iconic 3-stroke stylized Z motion & silhouette
/// - Added HD detail layers:
///   1. Twin counter-rotating hairline orbital calibration rings + cardinal ticks
///   2. Blueprint trace wireframe + precision corner crosshairs as Z begins forging
///   3. Multi-pass brushed-platinum stroke + recessed shadow + top-edge specular rim
///   4. 4-point lens flare laser spark + 7 deterministic trailing micro-embers while drawing
///   5. Twin concentric mint/cyan sonar rings + corner vertex glint nodes at lock-in
///   6. Dual-band iridescent chrome shimmer sweep across the forged Z
class _KineticHdZLogoPainter extends CustomPainter {
  final double progress;
  final double pulsePhase;

  _KineticHdZLogoPainter({
    required this.progress,
    required this.pulsePhase,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final w = size.width;
    final h = size.height;

    // Normalized stylized Z vertices (inset gracefully inside the orbital calibration rings)
    final pTopStart = Offset(w * 0.25, h * 0.27);
    final pTopEnd = Offset(w * 0.74, h * 0.25);
    final pDiagEnd = Offset(w * 0.26, h * 0.75);
    final pBotEnd = Offset(w * 0.77, h * 0.72);
    final double strokeWidth = w * 0.118;

    // 1. Twin Counter-Rotating Precision Calibration Halo Rings
    final double haloReveal = Curves.easeOut.transform((progress / 0.35).clamp(0.0, 1.0));
    if (haloReveal > 0.01) {
      _drawCalibrationHalo(canvas, center, w * 0.455, haloReveal, pulsePhase);
    }

    // 2. Twin Concentric Sonar Rings at Lock-In (t = 0.44 -> 0.90)
    if (progress > 0.44) {
      final r1 = ((progress - 0.44) / 0.42).clamp(0.0, 1.0);
      final rad1 = (w * 0.30) + (w * 0.32 * Curves.easeOutCubic.transform(r1));
      canvas.drawCircle(
        center,
        rad1,
        Paint()
          ..color = AppColors.mint.withValues(alpha: (1.0 - r1) * 0.42)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }
    if (progress > 0.50) {
      final r2 = ((progress - 0.50) / 0.42).clamp(0.0, 1.0);
      final rad2 = (w * 0.28) + (w * 0.36 * Curves.easeOutCubic.transform(r2));
      canvas.drawCircle(
        center,
        rad2,
        Paint()
          ..color = AppColors.cyan.withValues(alpha: (1.0 - r2) * 0.28)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.25,
      );
    }

    // 3. Soft Volumetric Mint + Cyan Ambient Bloom Behind the Z
    final double glowIntensity = (progress / 0.45).clamp(0.0, 1.0);
    canvas.drawCircle(
      center,
      w * 0.31,
      Paint()
        ..color = AppColors.mint.withValues(
          alpha: (0.20 + 0.06 * math.sin(pulsePhase)) * glowIntensity,
        )
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 26),
    );
    canvas.drawCircle(
      center.translate(w * 0.05, h * 0.04),
      w * 0.22,
      Paint()
        ..color = AppColors.cyan.withValues(
          alpha: (0.10 + 0.04 * math.cos(pulsePhase)) * glowIntensity,
        )
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 20),
    );

    // 4. Precision Blueprint Trace Guide (ghosts in briefly while Z is forging, fades out on lock-in)
    final double guideFadeIn = (progress / 0.12).clamp(0.0, 1.0);
    final double guideFadeOut = 1.0 - ((progress - 0.42) / 0.22).clamp(0.0, 1.0);
    final double guideAlpha = guideFadeIn * guideFadeOut * 0.28;
    if (guideAlpha > 0.01) {
      final fullGuidePath = Path()
        ..moveTo(pTopStart.dx, pTopStart.dy)
        ..lineTo(pTopEnd.dx, pTopEnd.dy)
        ..lineTo(pDiagEnd.dx, pDiagEnd.dy)
        ..lineTo(pBotEnd.dx, pBotEnd.dy);
      canvas.drawPath(
        fullGuidePath,
        Paint()
          ..color = AppColors.mint.withValues(alpha: guideAlpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..strokeJoin = StrokeJoin.miter,
      );
      // Tiny technical registration crosshairs at the 4 Z vertices
      final crossPaint = Paint()
        ..color = Colors.white.withValues(alpha: guideAlpha * 1.1)
        ..strokeWidth = 0.9;
      for (final v in [pTopStart, pTopEnd, pDiagEnd, pBotEnd]) {
        canvas.drawLine(v.translate(-4, 0), v.translate(4, 0), crossPaint);
        canvas.drawLine(v.translate(0, -4), v.translate(0, 4), crossPaint);
      }
    }

    // 5. Snappy 3-Stroke Progress Calculation
    // Stroke 1 (Top bar):  0.03 -> 0.18
    // Stroke 2 (Diagonal): 0.16 -> 0.33
    // Stroke 3 (Bottom):   0.31 -> 0.46
    final double s1 = ((progress - 0.03) / 0.15).clamp(0.0, 1.0);
    final double s2 = ((progress - 0.16) / 0.17).clamp(0.0, 1.0);
    final double s3 = ((progress - 0.31) / 0.15).clamp(0.0, 1.0);

    final double e1 = Curves.easeOutCubic.transform(s1);
    final double e2 = Curves.easeInOutCubic.transform(s2);
    final double e3 = Curves.easeOutBack.transform(s3).clamp(0.0, 1.025);

    final zStrokePath = Path();
    Offset? activeSparkPos;
    Offset? sparkDirection;

    if (e1 > 0) {
      final cur1 = Offset.lerp(pTopStart, pTopEnd, e1)!;
      zStrokePath.moveTo(pTopStart.dx, pTopStart.dy);
      zStrokePath.lineTo(cur1.dx, cur1.dy);
      if (s1 < 1.0) {
        activeSparkPos = cur1;
        sparkDirection = pTopEnd - pTopStart;
      }
    }
    if (e2 > 0) {
      final cur2 = Offset.lerp(pTopEnd, pDiagEnd, e2)!;
      zStrokePath.lineTo(cur2.dx, cur2.dy);
      if (s2 < 1.0) {
        activeSparkPos = cur2;
        sparkDirection = pDiagEnd - pTopEnd;
      }
    }
    if (e3 > 0) {
      final cur3 = Offset.lerp(pDiagEnd, pBotEnd, e3)!;
      zStrokePath.lineTo(cur3.dx, cur3.dy);
      if (s3 < 1.0) {
        activeSparkPos = cur3;
        sparkDirection = pBotEnd - pDiagEnd;
      }
    }

    if (e1 > 0) {
      // Pass A: Deep sculpted drop shadow for 3D depth
      canvas.save();
      canvas.translate(0, 4.5);
      canvas.drawPath(
        zStrokePath,
        Paint()
          ..color = Colors.black.withValues(alpha: 0.56)
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.square
          ..strokeJoin = StrokeJoin.miter
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
      );
      canvas.restore();

      // Pass B: Subtle Mint Back-Glow Rim Halo right behind the metal stroke
      canvas.drawPath(
        zStrokePath,
        Paint()
          ..color = AppColors.mint.withValues(alpha: 0.22 * glowIntensity)
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth + 3.0
          ..strokeCap = StrokeCap.square
          ..strokeJoin = StrokeJoin.miter
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );

      // Pass C: Brushed-Platinum Metallic Base Fill
      final metallicBase = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.square
        ..strokeJoin = StrokeJoin.miter
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFFFFFFF),
            Color(0xFFE6EEF7),
            Color(0xFFFFFFFF),
            Color(0xFFD5E1EE),
          ],
          stops: [0.0, 0.38, 0.66, 1.0],
        ).createShader(Rect.fromLTWH(0, 0, w, h));
      canvas.drawPath(zStrokePath, metallicBase);

      // Pass D: Fine Top-Edge Specular Bevel Highlight (gives crisp machined HD look)
      canvas.save();
      canvas.translate(-0.8, -1.2);
      canvas.drawPath(
        zStrokePath,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth * 0.24
          ..strokeCap = StrokeCap.square
          ..strokeJoin = StrokeJoin.miter,
      );
      canvas.restore();
    }

    // 6. Machined Mint Rim Accents & Vertex Glint Nodes once Z locks in (t > 0.44)
    if (progress > 0.44) {
      final notchAlpha = Curves.easeOut.transform(((progress - 0.44) / 0.16).clamp(0.0, 1.0));
      final mintRimPaint = Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.transparent,
            AppColors.mint.withValues(alpha: 0.72 * notchAlpha),
            AppColors.cyan.withValues(alpha: 0.55 * notchAlpha),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(w * 0.18, 0, w * 0.64, h))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round;

      canvas.drawLine(
        Offset(pTopStart.dx - strokeWidth * 0.42, pTopStart.dy - strokeWidth * 0.54),
        Offset(pTopEnd.dx + strokeWidth * 0.42, pTopEnd.dy - strokeWidth * 0.54),
        mintRimPaint,
      );
      canvas.drawLine(
        Offset(pDiagEnd.dx - strokeWidth * 0.42, pDiagEnd.dy + strokeWidth * 0.54),
        Offset(pBotEnd.dx + strokeWidth * 0.48, pBotEnd.dy + strokeWidth * 0.54),
        mintRimPaint,
      );

      // Brief specular corner flare right at lock-in (0.45 -> 0.72)
      final lockFlash = math.sin(
        (((progress - 0.45) / 0.28).clamp(0.0, 1.0)) * math.pi,
      );
      if (lockFlash > 0.02) {
        _drawLensFlareStar(canvas, pBotEnd, 14.0 * lockFlash, AppColors.mint, lockFlash);
        _drawLensFlareStar(canvas, pTopEnd, 9.5 * lockFlash, AppColors.cyan, lockFlash * 0.75);
      }
    }

    // 7. Dual-Band Iridescent Chrome Shimmer Sweep (0.48 -> 0.96)
    if (progress > 0.48) {
      final shimmerT = Curves.easeInOutCubic.transform(((progress - 0.48) / 0.48).clamp(0.0, 1.0));
      final double sweepOffset = (shimmerT * 2.4 - 0.7) * w;
      final shimmerPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.square
        ..strokeJoin = StrokeJoin.miter
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.0),
            AppColors.cyan.withValues(alpha: 0.42),
            AppColors.mint.withValues(alpha: 0.88),
            Colors.white,
            AppColors.mint.withValues(alpha: 0.72),
            Colors.white.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.30, 0.43, 0.50, 0.58, 1.0],
        ).createShader(
          Rect.fromLTWH(sweepOffset - w * 0.36, 0, w * 0.84, h),
        );
      canvas.drawPath(zStrokePath, shimmerPaint);
    }

    // 8. Active Laser Forge Spark + 7 Deterministic Trailing Micro-Embers (while drawing)
    if (activeSparkPos != null) {
      final dir = sparkDirection ?? const Offset(1, 0);
      final len = dir.distance > 0.001 ? dir.distance : 1.0;
      final ux = dir.dx / len;
      final uy = dir.dy / len;
      // Perpendicular vector for deterministic ember spread
      final px = -uy;
      final py = ux;

      for (int i = 0; i < 7; i++) {
        final frac = (i + 1) / 8.0;
        final trailDist = 7.0 + frac * 24.0;
        final wobble = math.sin(progress * 42.0 + i * 2.1) * (3.5 + frac * 5.0);
        final emberPos = Offset(
          activeSparkPos.dx - ux * trailDist + px * wobble,
          activeSparkPos.dy - uy * trailDist + py * wobble,
        );
        final emberAlpha = (1.0 - frac) * 0.85;
        canvas.drawCircle(
          emberPos,
          (2.2 - frac * 1.4).clamp(0.7, 2.4),
          Paint()
            ..color = (i.isEven ? AppColors.mint : Colors.white)
                .withValues(alpha: emberAlpha),
        );
      }

      // Main bloom + 4-point specular lens flare
      canvas.drawCircle(
        activeSparkPos,
        strokeWidth * 0.72,
        Paint()
          ..color = AppColors.mint.withValues(alpha: 0.85)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
      );
      _drawLensFlareStar(canvas, activeSparkPos, strokeWidth * 0.95, AppColors.mint, 1.0);
      canvas.drawCircle(activeSparkPos, strokeWidth * 0.24, Paint()..color = Colors.white);
    }
  }

  /// Draws twin counter-rotating hairline segmented technical calibration rings
  void _drawCalibrationHalo(
    Canvas canvas,
    Offset center,
    double outerR,
    double reveal,
    double phase,
  ) {
    final innerR = outerR * 0.86;

    // Outer subtle segmented arcs (clockwise slow rotation)
    final outerPaint = Paint()
      ..color = AppColors.mint.withValues(alpha: 0.24 * reveal)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;

    final outerRect = Rect.fromCircle(center: center, radius: outerR);
    final rotOuter = phase * 0.28;
    for (int i = 0; i < 4; i++) {
      final start = rotOuter + i * (math.pi / 2) + 0.18;
      canvas.drawArc(outerRect, start, (math.pi / 2) - 0.36, false, outerPaint);
    }

    // Inner finer ring with dashed compass ticks (counter-clockwise)
    final innerPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.14 * reveal)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..strokeCap = StrokeCap.round;

    final innerRect = Rect.fromCircle(center: center, radius: innerR);
    final rotInner = -phase * 0.36;
    for (int i = 0; i < 6; i++) {
      final start = rotInner + i * (math.pi / 3) + 0.14;
      canvas.drawArc(innerRect, start, (math.pi / 3) - 0.32, false, innerPaint);
    }

    // 4 subtle cardinal precision ticks
    final tickPaint = Paint()
      ..color = AppColors.cyan.withValues(alpha: 0.34 * reveal)
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 4; i++) {
      final angle = i * (math.pi / 2);
      final p1 = Offset(
        center.dx + math.cos(angle) * (outerR + 2),
        center.dy + math.sin(angle) * (outerR + 2),
      );
      final p2 = Offset(
        center.dx + math.cos(angle) * (outerR + 7),
        center.dy + math.sin(angle) * (outerR + 7),
      );
      canvas.drawLine(p1, p2, tickPaint);
    }
  }

  /// Crisp 4-point diamond lens-flare star for high-definition specular sparkle
  void _drawLensFlareStar(
    Canvas canvas,
    Offset center,
    double radius,
    Color tint,
    double intensity,
  ) {
    final starPath = Path()
      ..moveTo(center.dx, center.dy - radius)
      ..quadraticBezierTo(center.dx, center.dy, center.dx + radius, center.dy)
      ..quadraticBezierTo(center.dx, center.dy, center.dx, center.dy + radius)
      ..quadraticBezierTo(center.dx, center.dy, center.dx - radius, center.dy)
      ..quadraticBezierTo(center.dx, center.dy, center.dx, center.dy - radius)
      ..close();

    canvas.drawPath(
      starPath,
      Paint()
        ..color = tint.withValues(alpha: 0.55 * intensity)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawPath(
      starPath,
      Paint()..color = Colors.white.withValues(alpha: 0.92 * intensity),
    );
  }

  @override
  bool shouldRepaint(covariant _KineticHdZLogoPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.pulsePhase != pulsePhase;
  }
}

/// HD Stage-Driven Progress Rail Painter:
/// Crisp obsidian track + smooth Mint→Cyan gradient fill + glowing leading tip + chrome shimmer pass
class _HdProgressRailPainter extends CustomPainter {
  final double fillProgress;
  final double shimmerPhase;

  _HdProgressRailPainter({
    required this.fillProgress,
    required this.shimmerPhase,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    const barH = 3.5;
    final trackRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, cy - barH / 2, size.width, barH),
      const Radius.circular(2),
    );

    // Track
    canvas.drawRRect(
      trackRect,
      Paint()..color = Colors.white.withValues(alpha: 0.11),
    );

    final clampedFill = fillProgress.clamp(0.05, 1.0);
    final fillW = size.width * clampedFill;
    final fillRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, cy - barH / 2, fillW, barH),
      const Radius.circular(2),
    );

    // Gradient Fill
    canvas.drawRRect(
      fillRect,
      Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0xFF059669),
            AppColors.mint,
            AppColors.cyan,
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );

    // Traveling White Shimmer Glint inside the filled rail
    canvas.save();
    canvas.clipRRect(fillRect);
    final sweepX = (shimmerPhase * 2.2 - 0.5) * size.width;
    canvas.drawRect(
      Rect.fromLTWH(sweepX - 28, cy - barH / 2, 56, barH),
      Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.white.withValues(alpha: 0.0),
            Colors.white.withValues(alpha: 0.85),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromLTWH(sweepX - 28, 0, 56, size.height)),
    );
    canvas.restore();

    // Glowing Leading Edge Bead
    final tip = Offset(fillW, cy);
    canvas.drawCircle(
      tip,
      4.5,
      Paint()
        ..color = AppColors.mint.withValues(alpha: 0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawCircle(
      tip,
      2.1,
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant _HdProgressRailPainter oldDelegate) {
    return oldDelegate.fillProgress != fillProgress ||
        oldDelegate.shimmerPhase != shimmerPhase;
  }
}
