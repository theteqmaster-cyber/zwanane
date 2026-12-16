import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';

import '../../core/database/database_helper.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/theme/theme.dart';

class ArcadeScreen extends StatefulWidget {
  const ArcadeScreen({super.key});

  @override
  State<ArcadeScreen> createState() => _ArcadeScreenState();
}

class _ArcadeScreenState extends State<ArcadeScreen> {
  int _activeGame = 0; // 0: Menu, 1: Snake, 2: Gravity Dash, 3: 2048
  int _snakeHigh = 0;
  int _gravityHigh = 0;
  int _tileHigh = 0;

  @override
  void initState() {
    super.initState();
    _loadHighScores();
  }

  Future<void> _loadHighScores() async {
    final s = await DatabaseHelper.instance.getGameHighScore('neon_snake');
    final g = await DatabaseHelper.instance.getGameHighScore('gravity_dash');
    final t = await DatabaseHelper.instance.getGameHighScore('tile_2048');
    if (mounted) {
      setState(() {
        _snakeHigh = s;
        _gravityHigh = g;
        _tileHigh = t;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_activeGame == 1) {
      return NeonSnakeGame(highScore: _snakeHigh, onExit: () { setState(() => _activeGame = 0); _loadHighScores(); });
    } else if (_activeGame == 2) {
      return GravityDashGame(highScore: _gravityHigh, onExit: () { setState(() => _activeGame = 0); _loadHighScores(); });
    } else if (_activeGame == 3) {
      return Tile2048Game(highScore: _tileHigh, onExit: () { setState(() => _activeGame = 0); _loadHighScores(); });
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          'Offline Arcade',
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
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          // Banner
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                Icon(Icons.sports_esports_rounded, size: 28, color: AppColors.pink),
                SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Recharge & Unwind',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Zero-lag, battery-friendly canvas mini-games to clear your mind between study blocks.',
                        style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Game 1: Neon Snake
          _buildGameCard(
            title: 'Neon Snake',
            description: 'Classic endless grid crawler. Collect pellets, grow longer, avoid collisions.',
            highScore: _snakeHigh,
            icon: Icons.grain_rounded,
            accentColor: AppColors.emerald,
            onPlay: () => setState(() => _activeGame = 1),
          ),
          const SizedBox(height: 12),

          // Game 2: Gravity Dash
          _buildGameCard(
            title: 'Gravity Dash',
            description: 'Endless obstacle runner. Tap anywhere to jump over spikes with rising velocity.',
            highScore: _gravityHigh,
            icon: Icons.flight_takeoff_rounded,
            accentColor: AppColors.cyan,
            onPlay: () => setState(() => _activeGame = 2),
          ),
          const SizedBox(height: 12),

          // Game 3: 2048 Cascade
          _buildGameCard(
            title: 'Tile 2048',
            description: 'Strategic sliding numbers. Merge matching numbers to reach the legendary 2048 tile.',
            highScore: _tileHigh,
            icon: Icons.grid_view_rounded,
            accentColor: AppColors.amber,
            onPlay: () => setState(() => _activeGame = 3),
          ),
        ],
      ),
    );
  }

  Widget _buildGameCard({
    required String title,
    required String description,
    required int highScore,
    required IconData icon,
    required Color accentColor,
    required VoidCallback onPlay,
  }) {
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
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, size: 24, color: accentColor),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      title,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Best: $highScore',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 32,
                  child: ElevatedButton.icon(
                    onPressed: onPlay,
                    icon: const Icon(Icons.play_arrow_rounded, size: 16),
                    label: const Text('Play Now', style: TextStyle(fontSize: 12)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accentColor,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ──────────────────────────────────────────────
// GAME 1: NEON SNAKE
// ──────────────────────────────────────────────
class NeonSnakeGame extends StatefulWidget {
  final int highScore;
  final VoidCallback onExit;

  const NeonSnakeGame({super.key, required this.highScore, required this.onExit});

  @override
  State<NeonSnakeGame> createState() => _NeonSnakeGameState();
}

class _NeonSnakeGameState extends State<NeonSnakeGame> {
  static const int rows = 20;
  static const int cols = 20;
  List<Point<int>> snake = [const Point(10, 10), const Point(10, 11), const Point(10, 12)];
  Point<int> food = const Point(5, 5);
  Point<int> direction = const Point(0, -1);
  Timer? _timer;
  int _score = 0;
  late int _high;
  bool _isGameOver = false;

  @override
  void initState() {
    super.initState();
    _high = widget.highScore;
    _startGame();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startGame() {
    snake = [const Point(10, 10), const Point(10, 11), const Point(10, 12)];
    direction = const Point(0, -1);
    _score = 0;
    _isGameOver = false;
    _spawnFood();
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 160), (_) => _tick());
  }

  void _spawnFood() {
    final rng = Random();
    Point<int> p;
    do {
      p = Point(rng.nextInt(cols), rng.nextInt(rows));
    } while (snake.contains(p));
    food = p;
  }

  void _tick() {
    if (_isGameOver) return;
    final head = Point((snake.first.x + direction.x + cols) % cols, (snake.first.y + direction.y + rows) % rows);

    if (snake.contains(head)) {
      _gameOver();
      return;
    }

    setState(() {
      snake.insert(0, head);
      if (head == food) {
        _score += 10;
        if (_score > _high) {
          _high = _score;
          DatabaseHelper.instance.saveGameHighScore('neon_snake', _high);
        }
        _spawnFood();
      } else {
        snake.removeLast();
      }
    });
  }

  void _gameOver() {
    _timer?.cancel();
    setState(() => _isGameOver = true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text('Neon Snake • Score: $_score (Best: $_high)', style: const TextStyle(fontSize: 14, color: Colors.white)),
        leading: IconButton(icon: const Icon(Icons.arrow_back_rounded, color: Colors.white), onPressed: widget.onExit),
      ),
      body: Column(
        children: [
          Expanded(
            child: GestureDetector(
              onVerticalDragUpdate: (details) {
                if (details.delta.dy < -5 && direction != const Point(0, 1)) direction = const Point(0, -1);
                if (details.delta.dy > 5 && direction != const Point(0, -1)) direction = const Point(0, 1);
              },
              onHorizontalDragUpdate: (details) {
                if (details.delta.dx < -5 && direction != const Point(1, 0)) direction = const Point(-1, 0);
                if (details.delta.dx > 5 && direction != const Point(-1, 0)) direction = const Point(1, 0);
              },
              child: AspectRatio(
                aspectRatio: 1.0,
                child: Container(
                  margin: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E293B),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                  ),
                  child: CustomPaint(
                    painter: SnakePainter(snake: snake, food: food, rows: rows, cols: cols),
                  ),
                ),
              ),
            ),
          ),
          if (_isGameOver) ...[
            const Text('Game Over!', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white)),
            const SizedBox(height: 8),
            ElevatedButton(onPressed: _startGame, child: const Text('Play Again')),
          ] else ...[
            const Text('Swipe screen or use buttons to navigate', style: TextStyle(fontSize: 11, color: Colors.white70)),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(icon: const Icon(Icons.arrow_upward_rounded, color: Colors.white), onPressed: () { if (direction != const Point(0, 1)) direction = const Point(0, -1); }),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(icon: const Icon(Icons.arrow_back_rounded, color: Colors.white), onPressed: () { if (direction != const Point(1, 0)) direction = const Point(-1, 0); }),
                const SizedBox(width: 40),
                IconButton(icon: const Icon(Icons.arrow_forward_rounded, color: Colors.white), onPressed: () { if (direction != const Point(-1, 0)) direction = const Point(1, 0); }),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(icon: const Icon(Icons.arrow_downward_rounded, color: Colors.white), onPressed: () { if (direction != const Point(0, -1)) direction = const Point(0, 1); }),
              ],
            ),
          ],
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}

class SnakePainter extends CustomPainter {
  final List<Point<int>> snake;
  final Point<int> food;
  final int rows;
  final int cols;

  SnakePainter({required this.snake, required this.food, required this.rows, required this.cols});

  @override
  void paint(Canvas canvas, Size size) {
    final cellWidth = size.width / cols;
    final cellHeight = size.height / rows;

    // Draw Food
    final foodPaint = Paint()..color = const Color(0xFFF43F5E);
    canvas.drawCircle(
      Offset((food.x + 0.5) * cellWidth, (food.y + 0.5) * cellHeight),
      cellWidth * 0.4,
      foodPaint,
    );

    // Draw Snake
    final snakePaint = Paint()..color = const Color(0xFF10B981);
    final headPaint = Paint()..color = const Color(0xFF34D399);

    for (int i = 0; i < snake.length; i++) {
      final p = snake[i];
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(p.x * cellWidth + 1, p.y * cellHeight + 1, cellWidth - 2, cellHeight - 2),
        const Radius.circular(4),
      );
      canvas.drawRRect(rect, i == 0 ? headPaint : snakePaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

// ──────────────────────────────────────────────
// GAME 2: GRAVITY DASH
// ──────────────────────────────────────────────
class GravityDashGame extends StatefulWidget {
  final int highScore;
  final VoidCallback onExit;

  const GravityDashGame({super.key, required this.highScore, required this.onExit});

  @override
  State<GravityDashGame> createState() => _GravityDashGameState();
}

class _GravityDashGameState extends State<GravityDashGame> {
  double playerY = 0.5;
  double velocity = 0.0;
  List<double> obstacles = [1.2, 1.8, 2.4];
  int score = 0;
  late int high;
  bool isGameOver = false;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    high = widget.highScore;
    _start();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void _start() {
    playerY = 0.5;
    velocity = 0.0;
    obstacles = [1.2, 1.8, 2.4];
    score = 0;
    isGameOver = false;
    timer?.cancel();
    timer = Timer.periodic(const Duration(milliseconds: 30), (_) => _update());
  }

  void _jump() {
    if (isGameOver) {
      _start();
    } else {
      velocity = -0.024;
    }
  }

  void _update() {
    setState(() {
      velocity += 0.0018; // gravity
      playerY += velocity;

      if (playerY > 0.92 || playerY < 0.05) {
        _endGame();
        return;
      }

      for (int i = 0; i < obstacles.length; i++) {
        obstacles[i] -= 0.015;
        if (obstacles[i] < -0.2) {
          obstacles[i] = 1.4;
          score++;
          if (score > high) {
            high = score;
            DatabaseHelper.instance.saveGameHighScore('gravity_dash', high);
          }
        }

        // Collision check
        if (obstacles[i] > 0.15 && obstacles[i] < 0.28 && playerY > 0.7) {
          _endGame();
          return;
        }
      }
    });
  }

  void _endGame() {
    timer?.cancel();
    setState(() => isGameOver = true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B132B),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text('Gravity Dash • Score: $score (Best: $high)', style: const TextStyle(fontSize: 14, color: Colors.white)),
        leading: IconButton(icon: const Icon(Icons.arrow_back_rounded, color: Colors.white), onPressed: widget.onExit),
      ),
      body: GestureDetector(
        onTap: _jump,
        behavior: HitTestBehavior.opaque,
        child: Stack(
          children: [
            // Runner Canvas
            Positioned.fill(
              child: CustomPaint(
                painter: DashPainter(playerY: playerY, obstacles: obstacles),
              ),
            ),
            if (isGameOver)
              Center(
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1C2541),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Crashed!', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white)),
                      const SizedBox(height: 8),
                      Text('Final Score: $score', style: const TextStyle(color: Colors.white70)),
                      const SizedBox(height: 12),
                      ElevatedButton(onPressed: _start, child: const Text('Tap to Restart')),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class DashPainter extends CustomPainter {
  final double playerY;
  final List<double> obstacles;

  DashPainter({required this.playerY, required this.obstacles});

  @override
  void paint(Canvas canvas, Size size) {
    // Floor
    final floorPaint = Paint()..color = const Color(0xFF3A506B);
    canvas.drawRect(Rect.fromLTWH(0, size.height * 0.92, size.width, size.height * 0.08), floorPaint);

    // Player
    final playerPaint = Paint()..color = const Color(0xFF00F5A0);
    final px = size.width * 0.2;
    final py = size.height * playerY;
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(px, py), width: 26, height: 26), const Radius.circular(6)), playerPaint);

    // Obstacles
    final obsPaint = Paint()..color = const Color(0xFFFF5376);
    for (final ox in obstacles) {
      final x = size.width * ox;
      final y = size.height * 0.75;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, 24, size.height * 0.17), const Radius.circular(4)), obsPaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

// ──────────────────────────────────────────────
// GAME 3: TILE 2048
// ──────────────────────────────────────────────
class Tile2048Game extends StatefulWidget {
  final int highScore;
  final VoidCallback onExit;

  const Tile2048Game({super.key, required this.highScore, required this.onExit});

  @override
  State<Tile2048Game> createState() => _Tile2048GameState();
}

class _Tile2048GameState extends State<Tile2048Game> {
  List<List<int>> grid = List.generate(4, (_) => List.filled(4, 0));
  int score = 0;
  late int high;

  @override
  void initState() {
    super.initState();
    high = widget.highScore;
    _newGame();
  }

  void _newGame() {
    grid = List.generate(4, (_) => List.filled(4, 0));
    score = 0;
    _spawnTile();
    _spawnTile();
    setState(() {});
  }

  void _spawnTile() {
    final empty = <Point<int>>[];
    for (int r = 0; r < 4; r++) {
      for (int c = 0; c < 4; c++) {
        if (grid[r][c] == 0) empty.add(Point(r, c));
      }
    }
    if (empty.isEmpty) return;
    final p = empty[Random().nextInt(empty.length)];
    grid[p.x][p.y] = Random().nextInt(10) == 0 ? 4 : 2;
  }

  void _slideLeft() {
    bool changed = false;
    for (int r = 0; r < 4; r++) {
      final nonZero = grid[r].where((x) => x != 0).toList();
      final newLine = <int>[];
      int i = 0;
      while (i < nonZero.length) {
        if (i + 1 < nonZero.length && nonZero[i] == nonZero[i + 1]) {
          final merged = nonZero[i] * 2;
          newLine.add(merged);
          score += merged;
          i += 2;
          changed = true;
        } else {
          newLine.add(nonZero[i]);
          i++;
        }
      }
      while (newLine.length < 4) {
        newLine.add(0);
      }
      for (int c = 0; c < 4; c++) {
        if (grid[r][c] != newLine[c]) changed = true;
        grid[r][c] = newLine[c];
      }
    }
    if (changed) {
      if (score > high) {
        high = score;
        DatabaseHelper.instance.saveGameHighScore('tile_2048', high);
      }
      _spawnTile();
      setState(() {});
    }
  }

  void _rotateClockwise() {
    final newGrid = List.generate(4, (_) => List.filled(4, 0));
    for (int r = 0; r < 4; r++) {
      for (int c = 0; c < 4; c++) {
        newGrid[c][3 - r] = grid[r][c];
      }
    }
    grid = newGrid;
  }

  void _swipe(Direction dir) {
    if (dir == Direction.left) {
      _slideLeft();
    } else if (dir == Direction.right) {
      _rotateClockwise();
      _rotateClockwise();
      _slideLeft();
      _rotateClockwise();
      _rotateClockwise();
    } else if (dir == Direction.up) {
      _rotateClockwise();
      _rotateClockwise();
      _rotateClockwise();
      _slideLeft();
      _rotateClockwise();
    } else if (dir == Direction.down) {
      _rotateClockwise();
      _slideLeft();
      _rotateClockwise();
      _rotateClockwise();
      _rotateClockwise();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1E1E2E),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text('2048 • Score: $score (Best: $high)', style: const TextStyle(fontSize: 14, color: Colors.white)),
        leading: IconButton(icon: const Icon(Icons.arrow_back_rounded, color: Colors.white), onPressed: widget.onExit),
        actions: [
          IconButton(icon: const Icon(Icons.refresh_rounded, color: Colors.white), onPressed: _newGame),
        ],
      ),
      body: GestureDetector(
        onHorizontalDragEnd: (d) {
          if (d.primaryVelocity! < 0) _swipe(Direction.left);
          if (d.primaryVelocity! > 0) _swipe(Direction.right);
        },
        onVerticalDragEnd: (d) {
          if (d.primaryVelocity! < 0) _swipe(Direction.up);
          if (d.primaryVelocity! > 0) _swipe(Direction.down);
        },
        child: Center(
          child: AspectRatio(
            aspectRatio: 1.0,
            child: Container(
              margin: const EdgeInsets.all(20),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF2A2A3E),
                borderRadius: BorderRadius.circular(16),
              ),
              child: GridView.builder(
                physics: const NeverScrollableScrollPhysics(),
                itemCount: 16,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                itemBuilder: (ctx, idx) {
                  final r = idx ~/ 4;
                  final c = idx % 4;
                  final val = grid[r][c];
                  return Container(
                    decoration: BoxDecoration(
                      color: val == 0 ? const Color(0xFF3B3B52) : _getTileColor(val),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: val > 0
                        ? Text(
                            '$val',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          )
                        : null,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Color _getTileColor(int val) {
    switch (val) {
      case 2: return const Color(0xFF6366F1);
      case 4: return const Color(0xFF00F5A0);
      case 8: return const Color(0xFF06B6D4);
      case 16: return const Color(0xFFF59E0B);
      case 32: return const Color(0xFFEC4899);
      case 64: return const Color(0xFFA855F7);
      case 128: return const Color(0xFF10B981);
      case 256: return const Color(0xFFEF4444);
      default: return const Color(0xFFFBBF24);
    }
  }
}

enum Direction { left, right, up, down }
