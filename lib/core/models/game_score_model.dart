// ──────────────────────────────────────────────
//  Mini-Games Arcade Data Model
// ──────────────────────────────────────────────

class GameScore {
  final String gameId;
  final int highScore;
  final DateTime updatedAt;

  GameScore({
    required this.gameId,
    required this.highScore,
    required this.updatedAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'game_id': gameId,
      'high_score': highScore,
      'updated_at': updatedAt.millisecondsSinceEpoch,
    };
  }

  factory GameScore.fromMap(Map<String, dynamic> map) {
    return GameScore(
      gameId: map['game_id'] as String,
      highScore: map['high_score'] as int? ?? 0,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
    );
  }
}
