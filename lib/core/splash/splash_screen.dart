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
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _masterController;
  late final AnimationController _ambientController;
  String _bootStatus = 'Initializing Local Vault...';

  @override
  void initState() {
    super.initState();

    // Controls the 3-stroke Z drawing (0.0 -> 0.52) and diagonal shimmer (0.52 -> 1.0)
    _masterController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    )..forward();

    // Controls gentle ambient vector drift & shimmer bar
    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4000),
    )..repeat();

    _initializeAppAndNavigate();
  }

  Future<void> _initializeAppAndNavigate() async {
    final startTime = DateTime.now();

    try {
      await DatabaseHelper.instance.database;
      if (mounted) {
        setState(() => _bootStatus = 'Starting P2P Mesh Engine...');
      }
      await Future.wait([
        DeviceIdentity.instance.initialize(),
        P2PServer.instance.start(),
        DiscoveryService.instance.start(),
      ]);
      if (mounted) {
        setState(() => _bootStatus = 'Synchronizing Mesh Nodes...');
      }
      SyncEngine.instance.initialize();
      await TimioService.instance.init();
    } catch (e) {
      debugPrint('Initialization warning during splash: $e');
    }

    // Hold splash for ~3.4 seconds so the 3-stroke Z draw + shimmer finishes cleanly
    final elapsed = DateTime.now().difference(startTime).inMilliseconds;
    const targetDurationMs = 3400;
    final remaining = targetDurationMs - elapsed;
    if (remaining > 0) {
      if (remaining > 500 && mounted) {
        Future.delayed(Duration(milliseconds: remaining - 450), () {
          if (mounted) setState(() => _bootStatus = 'Ready');
        });
      }
      await Future.delayed(Duration(milliseconds: remaining));
    }

    if (!mounted) return;

    final needsCatchup = await CatchupService.instance.checkIfOutOfSync();

    if (!mounted) return;

    final Widget destination =
        needsCatchup ? const CatchupScreen() : const MainShell();

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 650),
        reverseTransitionDuration: const Duration(milliseconds: 400),
        pageBuilder: (context, animation, secondaryAnimation) => destination,
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curvedAnimation = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );

          return FadeTransition(
            opacity: curvedAnimation,
            child: ScaleTransition(
              scale:
                  Tween<double>(begin: 0.97, end: 1.0).animate(curvedAnimation),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _masterController.dispose();
    _ambientController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF070B13),
      body: AnimatedBuilder(
        animation: Listenable.merge([_masterController, _ambientController]),
        builder: (context, _) {
          final t = _masterController.value;
          final textReveal =
              ((t - 0.32) / 0.35).clamp(0.0, 1.0); // Smooth fade in after Z starts locking

          return Stack(
            fit: StackFit.expand,
            children: [
              // 1. Code-Drawn Minimal Vector Pattern Background (School, Finance, Faith, Mesh, Games)
              CustomPaint(
                size: Size.infinite,
                painter: _ZwananeVectorBackgroundPainter(
                  revealProgress: (t * 1.5).clamp(0.0, 1.0),
                  driftPhase: _ambientController.value * 2 * math.pi,
                ),
              ),

              // 2. Centerpiece: 3-Stroke Self-Drawing Z + Diagonal Shimmer
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 132,
                      height: 132,
                      child: CustomPaint(
                        painter: _KineticZLogoPainter(
                          progress: t,
                          pulsePhase: _ambientController.value * 2 * math.pi,
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    Opacity(
                      opacity: Curves.easeOut.transform(textReveal),
                      child: Transform.translate(
                        offset: Offset(
                            0, (1.0 - Curves.easeOutCubic.transform(textReveal)) * 10),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              'Zwanane',
                              style: TextStyle(
                                fontFamily: 'sans-serif',
                                fontSize: 36,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 2.2,
                                color: Colors.white,
                                shadows: [
                                  Shadow(
                                    color: Colors.black87,
                                    offset: Offset(0, 4),
                                    blurRadius: 16,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'CONNECT  •  SHARE  •  SYNCHRONIZE',
                              style: TextStyle(
                                fontFamily: 'sans-serif',
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 3.0,
                                color: AppColors.mint.withValues(alpha: 0.95),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // 3. Bottom Loading Progress Bar & Live Boot Stage
              Positioned(
                bottom: 42,
                left: 0,
                right: 0,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _bootStatus,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.8,
                          color: Colors.white.withValues(alpha: 0.55),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        width: 150,
                        height: 3.5,
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(2),
                        ),
                        child: CustomPaint(
                          painter: _ShimmerPainter(_ambientController.value),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'M.P.A.S',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 3.2,
                          color: Colors.white.withValues(alpha: 0.88),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        AppConstants.displayVersion,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.4,
                          color: AppConstants.isTestingBuild
                              ? AppColors.amber.withValues(alpha: 0.9)
                              : AppColors.mint.withValues(alpha: 0.75),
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
}

/// Code-drawn minimal vector background with a neatly aligned staggered grid
/// representing Zwanane's core services (Academics, Finance, Faith, Mesh, Media, Games)
/// and a radial clear-zone vignette around the center Z logo.
class _ZwananeVectorBackgroundPainter extends CustomPainter {
  final double revealProgress;
  final double driftPhase;

  _ZwananeVectorBackgroundPainter({
    required this.revealProgress,
    required this.driftPhase,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final center = Offset(size.width / 2, size.height / 2 - 16);

    // 1. Deep Obsidian-Slate Base Gradient
    final bgPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFF0D1726),
          Color(0xFF09101B),
          Color(0xFF060A12),
        ],
      ).createShader(rect);
    canvas.drawRect(rect, bgPaint);

    // 2. Subtle Ambient Radial Glow Behind Center Z
    final glowRadius = math.min(size.width, size.height) * 0.48;
    final centerGlowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          AppColors.mint.withValues(alpha: 0.11 * revealProgress),
          const Color(0xFF6366F1).withValues(alpha: 0.05 * revealProgress),
          Colors.transparent,
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: glowRadius));
    canvas.drawCircle(center, glowRadius, centerGlowPaint);

    // 3. Neatly Aligned Staggered Vector Lattice
    final double cellSize = size.width >= 760 ? 118.0 : 88.0;
    final int cols = (size.width / cellSize).ceil() + 1;
    final int rows = (size.height / cellSize).ceil() + 1;

    final double clearRadius = size.width >= 760 ? 150.0 : 125.0;
    final double fadeBand = size.width >= 760 ? 140.0 : 100.0;

    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        final double staggerX = (r.isOdd ? 0.5 : 0.0) * cellSize;
        final double x = (c * cellSize) + staggerX + (cellSize * 0.35);
        final double y = (r * cellSize) + (cellSize * 0.4);

        final pos = Offset(x, y);
        final dist = (pos - center).distance;

        // Keep center breathing room completely clean around the Big Z
        if (dist < clearRadius) continue;

        final double radialFactor =
            ((dist - clearRadius) / fadeBand).clamp(0.0, 1.0);
        // Also soften near extreme screen edges
        final double edgeAlpha = (radialFactor * revealProgress) * 0.095;
        if (edgeAlpha <= 0.005) continue;

        final int iconIndex = (r * 5 + c * 3) % 12;
        final bool isMintAccent = (r + c) % 4 == 0;
        final Color strokeColor = isMintAccent
            ? AppColors.mint.withValues(alpha: edgeAlpha * 1.15)
            : Colors.white.withValues(alpha: edgeAlpha);

        final paint = Paint()
          ..color = strokeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.45
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;

        // Gentle artistic tilt + subtle floating motion
        final double floatY = math.sin(driftPhase + r * 0.9 + c * 0.7) * 2.5;
        final double tiltAngle =
            ((r + c).isEven ? -1 : 1) * 0.14; // ~8 degrees

        canvas.save();
        canvas.translate(x, y + floatY);
        canvas.rotate(tiltAngle);
        _drawServiceVector(canvas, paint, iconIndex, 15.0);
        canvas.restore();
      }
    }
  }

  /// Draws 1 of 12 Zwanane service line-art icons centered at (0, 0) within radius `s`
  void _drawServiceVector(Canvas canvas, Paint paint, int type, double s) {
    switch (type) {
      case 0:
        // 1. Graduation Cap (NUST Academics)
        final diamond = Path()
          ..moveTo(0, -s * 0.75)
          ..lineTo(s, -s * 0.2)
          ..lineTo(0, s * 0.35)
          ..lineTo(-s, -s * 0.2)
          ..close();
        canvas.drawPath(diamond, paint);
        final capBase = Path()
          ..moveTo(-s * 0.55, s * 0.05)
          ..lineTo(-s * 0.55, s * 0.55)
          ..quadraticBezierTo(0, s * 0.85, s * 0.55, s * 0.55)
          ..lineTo(s * 0.55, s * 0.05);
        canvas.drawPath(capBase, paint);
        // Tassel
        canvas.drawLine(
            Offset(s * 0.82, -s * 0.1), Offset(s * 0.82, s * 0.55), paint);
        break;

      case 1:
        // 2. Open Book (Ulwazi Local Library)
        final leftPage = Path()
          ..moveTo(0, -s * 0.55)
          ..quadraticBezierTo(-s * 0.45, -s * 0.75, -s * 0.9, -s * 0.55)
          ..lineTo(-s * 0.9, s * 0.55)
          ..quadraticBezierTo(-s * 0.45, s * 0.35, 0, s * 0.55);
        final rightPage = Path()
          ..moveTo(0, -s * 0.55)
          ..quadraticBezierTo(s * 0.45, -s * 0.75, s * 0.9, -s * 0.55)
          ..lineTo(s * 0.9, s * 0.55)
          ..quadraticBezierTo(s * 0.45, s * 0.35, 0, s * 0.55);
        canvas.drawPath(leftPage, paint);
        canvas.drawPath(rightPage, paint);
        canvas.drawLine(Offset(0, -s * 0.55), Offset(0, s * 0.55), paint);
        break;

      case 2:
        // 3. Pencil & Note (Notak Lecture Notes)
        final pencil = Path()
          ..moveTo(-s * 0.65, s * 0.65)
          ..lineTo(-s * 0.25, s * 0.65)
          ..lineTo(s * 0.7, -s * 0.3)
          ..lineTo(s * 0.3, -s * 0.7)
          ..lineTo(-s * 0.65, s * 0.25)
          ..close();
        canvas.drawPath(pencil, paint);
        canvas.drawLine(
            Offset(s * 0.1, -s * 0.5), Offset(s * 0.5, -s * 0.1), paint);
        break;

      case 3:
        // 4. Bar Chart & Analytics (STrack / LTrack)
        canvas.drawLine(
            Offset(-s * 0.85, s * 0.7), Offset(s * 0.85, s * 0.7), paint);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(-s * 0.68, s * 0.1, s * 0.3, s * 0.6),
            const Radius.circular(2),
          ),
          paint,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(-s * 0.15, -s * 0.25, s * 0.3, s * 0.95),
            const Radius.circular(2),
          ),
          paint,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(s * 0.38, -s * 0.65, s * 0.3, s * 1.35),
            const Radius.circular(2),
          ),
          paint,
        );
        break;

      case 4:
        // 5. Vault Lock / Shield (Federal Reserve)
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset(0, s * 0.22), width: s * 1.3, height: s * 1.0),
            const Radius.circular(4),
          ),
          paint,
        );
        final shackle = Path()
          ..moveTo(-s * 0.38, -s * 0.28)
          ..lineTo(-s * 0.38, -s * 0.52)
          ..arcToPoint(
            Offset(s * 0.38, -s * 0.52),
            radius: Radius.circular(s * 0.38),
          )
          ..lineTo(s * 0.38, -s * 0.28);
        canvas.drawPath(shackle, paint);
        canvas.drawCircle(Offset(0, s * 0.2), s * 0.12, paint);
        break;

      case 5:
        // 6. Upward Financial Trend Arrow (Federal Reserve Investments)
        final trend = Path()
          ..moveTo(-s * 0.85, s * 0.5)
          ..lineTo(-s * 0.25, -s * 0.05)
          ..lineTo(s * 0.15, s * 0.25)
          ..lineTo(s * 0.8, -s * 0.45);
        canvas.drawPath(trend, paint);
        final arrowHead = Path()
          ..moveTo(s * 0.35, -s * 0.45)
          ..lineTo(s * 0.8, -s * 0.45)
          ..lineTo(s * 0.8, 0);
        canvas.drawPath(arrowHead, paint);
        break;

      case 6:
        // 7. Shopping Cart (Smart Groceries)
        final cart = Path()
          ..moveTo(-s * 0.9, -s * 0.6)
          ..lineTo(-s * 0.55, -s * 0.6)
          ..lineTo(-s * 0.3, s * 0.3)
          ..lineTo(s * 0.65, s * 0.3)
          ..lineTo(s * 0.85, -s * 0.3)
          ..lineTo(-s * 0.45, -s * 0.3);
        canvas.drawPath(cart, paint);
        canvas.drawCircle(Offset(-s * 0.2, s * 0.62), s * 0.14, paint);
        canvas.drawCircle(Offset(s * 0.5, s * 0.62), s * 0.14, paint);
        break;

      case 7:
        // 8. Paper Plane (MShare Radar Fast Transfer)
        final plane = Path()
          ..moveTo(-s * 0.85, -s * 0.05)
          ..lineTo(s * 0.85, -s * 0.75)
          ..lineTo(s * 0.15, s * 0.8)
          ..lineTo(-s * 0.15, s * 0.18)
          ..close();
        canvas.drawPath(plane, paint);
        canvas.drawLine(
            Offset(-s * 0.15, s * 0.18), Offset(s * 0.85, -s * 0.75), paint);
        break;

      case 8:
        // 9. 3-Node P2P Mesh Cluster (Decentralized Sync)
        final p1 = Offset(0, -s * 0.65);
        final p2 = Offset(-s * 0.65, s * 0.5);
        final p3 = Offset(s * 0.65, s * 0.5);
        canvas.drawLine(Offset(p1.dx, p1.dy + s * 0.2),
            Offset(p2.dx + s * 0.15, p2.dy - s * 0.15), paint);
        canvas.drawLine(Offset(p1.dx, p1.dy + s * 0.2),
            Offset(p3.dx - s * 0.15, p3.dy - s * 0.15), paint);
        canvas.drawLine(Offset(p2.dx + s * 0.2, p2.dy),
            Offset(p3.dx - s * 0.2, p3.dy), paint);
        canvas.drawCircle(p1, s * 0.22, paint);
        canvas.drawCircle(p2, s * 0.22, paint);
        canvas.drawCircle(p3, s * 0.22, paint);
        break;

      case 9:
        // 10. Printer (Qprint)
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset(0, s * 0.05), width: s * 1.5, height: s * 0.75),
            const Radius.circular(3),
          ),
          paint,
        );
        canvas.drawRect(
          Rect.fromCenter(
              center: Offset(0, -s * 0.52), width: s * 0.9, height: s * 0.4),
          paint,
        );
        canvas.drawRect(
          Rect.fromCenter(
              center: Offset(0, s * 0.58), width: s * 0.9, height: s * 0.45),
          paint,
        );
        break;

      case 10:
        // 11. Scripture Book & Cross (Faith Word)
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset.zero, width: s * 1.25, height: s * 1.5),
            const Radius.circular(3),
          ),
          paint,
        );
        canvas.drawLine(Offset(0, -s * 0.42), Offset(0, s * 0.42), paint);
        canvas.drawLine(
            Offset(-s * 0.28, -s * 0.12), Offset(s * 0.28, -s * 0.12), paint);
        break;

      case 11:
      default:
        // 12. Gamepad / Play Frame (Offline Arcade & MFlix)
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset.zero, width: s * 1.65, height: s * 1.05),
            const Radius.circular(8),
          ),
          paint,
        );
        // D-pad cross on left
        canvas.drawLine(
            Offset(-s * 0.42, -s * 0.2), Offset(-s * 0.42, s * 0.2), paint);
        canvas.drawLine(
            Offset(-s * 0.62, 0), Offset(-s * 0.22, 0), paint);
        // Action buttons on right
        canvas.drawCircle(Offset(s * 0.35, -s * 0.12), s * 0.09, paint);
        canvas.drawCircle(Offset(s * 0.55, s * 0.12), s * 0.09, paint);
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _ZwananeVectorBackgroundPainter oldDelegate) {
    return oldDelegate.revealProgress != revealProgress ||
        oldDelegate.driftPhase != driftPhase;
  }
}

/// CustomPainter for the centerpiece Zwanane "Z" Logo:
/// Phase 1 (0.00 -> 0.52): 3-Stroke Self-Drawing Animation with glowing mint spark
/// Phase 2 (0.52 -> 1.00): Geometric fill + Diagonal Metallic Shimmer Sweep + Sonar Ring
class _KineticZLogoPainter extends CustomPainter {
  final double progress;
  final double pulsePhase;

  _KineticZLogoPainter({
    required this.progress,
    required this.pulsePhase,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final w = size.width;
    final h = size.height;

    // Subtle sonar ripple when the 3rd stroke locks into place (t = 0.48..0.85)
    if (progress > 0.45) {
      final rippleT = ((progress - 0.45) / 0.45).clamp(0.0, 1.0);
      final rippleRadius = (w * 0.36) + (w * 0.38 * Curves.easeOut.transform(rippleT));
      final ripplePaint = Paint()
        ..color = AppColors.mint.withValues(alpha: (1.0 - rippleT) * 0.32)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0;
      canvas.drawCircle(center, rippleRadius, ripplePaint);
    }

    // Soft ambient mint glow behind the Z
    final glowIntensity = (progress / 0.5).clamp(0.0, 1.0);
    final glowPaint = Paint()
      ..color = AppColors.mint.withValues(
          alpha: (0.22 + 0.06 * math.sin(pulsePhase)) * glowIntensity)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 24);
    canvas.drawCircle(center, w * 0.34, glowPaint);

    // Define the 3 bold strokes of the stylized Zwanane "Z"
    // Coordinates normalized to [0..w, 0..h]
    final pTopStart = Offset(w * 0.20, h * 0.23);
    final pTopEnd = Offset(w * 0.78, h * 0.21);
    final pDiagEnd = Offset(w * 0.22, h * 0.79);
    final pBotEnd = Offset(w * 0.82, h * 0.76);

    final double strokeWidth = w * 0.145;

    // Progress per stroke:
    // Stroke 1 (Top bar): 0.00 -> 0.18
    // Stroke 2 (Diagonal): 0.16 -> 0.36
    // Stroke 3 (Bottom bar): 0.34 -> 0.52
    final double s1 = (progress / 0.18).clamp(0.0, 1.0);
    final double s2 = ((progress - 0.16) / 0.20).clamp(0.0, 1.0);
    final double s3 = ((progress - 0.34) / 0.18).clamp(0.0, 1.0);

    final double e1 = Curves.easeOutCubic.transform(s1);
    final double e2 = Curves.easeInOutCubic.transform(s2);
    final double e3 = Curves.easeOutBack.transform(s3).clamp(0.0, 1.03);

    // Build partial or completed Z path
    final zStrokePath = Path();
    Offset? activeSparkPos;

    if (e1 > 0) {
      final cur1 = Offset.lerp(pTopStart, pTopEnd, e1)!;
      zStrokePath.moveTo(pTopStart.dx, pTopStart.dy);
      zStrokePath.lineTo(cur1.dx, cur1.dy);
      if (s1 < 1.0) activeSparkPos = cur1;
    }

    if (e2 > 0) {
      final cur2 = Offset.lerp(pTopEnd, pDiagEnd, e2)!;
      zStrokePath.lineTo(cur2.dx, cur2.dy);
      if (s2 < 1.0) activeSparkPos = cur2;
    }

    if (e3 > 0) {
      final cur3 = Offset.lerp(pDiagEnd, pBotEnd, e3)!;
      zStrokePath.lineTo(cur3.dx, cur3.dy);
      if (s3 < 1.0) activeSparkPos = cur3;
    }

    // Drop shadow for crisp elevation
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.square
      ..strokeJoin = StrokeJoin.miter
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
    canvas.save();
    canvas.translate(0, 4);
    canvas.drawPath(zStrokePath, shadowPaint);
    canvas.restore();

    // Base crisp white Z stroke
    final basePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.square
      ..strokeJoin = StrokeJoin.miter;
    canvas.drawPath(zStrokePath, basePaint);

    // Subtle geometric notch accents once strokes lock in (matching Zwanane brand mark)
    if (progress > 0.48) {
      final notchAlpha = ((progress - 0.48) / 0.15).clamp(0.0, 1.0);
      final mintRimPaint = Paint()
        ..color = AppColors.mint.withValues(alpha: 0.45 * notchAlpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0;
      canvas.drawLine(
        Offset(pTopStart.dx - strokeWidth * 0.35, pTopStart.dy - strokeWidth * 0.5),
        Offset(pTopEnd.dx + strokeWidth * 0.35, pTopEnd.dy - strokeWidth * 0.5),
        mintRimPaint,
      );
      canvas.drawLine(
        Offset(pDiagEnd.dx - strokeWidth * 0.35, pDiagEnd.dy + strokeWidth * 0.5),
        Offset(pBotEnd.dx + strokeWidth * 0.45, pBotEnd.dy + strokeWidth * 0.5),
        mintRimPaint,
      );
    }

    // Diagonal Metallic Shimmer Sweep across the Z (0.50 -> 1.00)
    if (progress > 0.50) {
      final shimmerT = ((progress - 0.50) / 0.50).clamp(0.0, 1.0);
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
            AppColors.mint.withValues(alpha: 0.85),
            Colors.white,
            AppColors.mint.withValues(alpha: 0.65),
            Colors.white.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.38, 0.50, 0.62, 1.0],
        ).createShader(
          Rect.fromLTWH(sweepOffset - w * 0.4, 0, w * 0.9, h),
        );
      canvas.drawPath(zStrokePath, shimmerPaint);
    }

    // Leading Mint Spark while drawing the 3 strokes
    if (activeSparkPos != null) {
      final sparkGlow = Paint()
        ..color = AppColors.mint
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);
      canvas.drawCircle(activeSparkPos, strokeWidth * 0.65, sparkGlow);

      final sparkCore = Paint()..color = Colors.white;
      canvas.drawCircle(activeSparkPos, strokeWidth * 0.28, sparkCore);
    }
  }

  @override
  bool shouldRepaint(covariant _KineticZLogoPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.pulsePhase != pulsePhase;
  }
}

class _ShimmerPainter extends CustomPainter {
  final double progress;
  _ShimmerPainter(this.progress);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..shader = LinearGradient(
        colors: [
          Colors.transparent,
          AppColors.mint,
          AppColors.emerald,
          Colors.transparent,
        ],
        stops: const [0.0, 0.45, 0.55, 1.0],
      ).createShader(
        Rect.fromLTWH(
          (progress * 2 - 1) * size.width,
          0,
          size.width,
          size.height,
        ),
      );

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, size.width, size.height),
        const Radius.circular(2),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _ShimmerPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
