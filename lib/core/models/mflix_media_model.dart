// ──────────────────────────────────────────────
//  MFlix Local Media Model
// ──────────────────────────────────────────────

class MFlixMedia {
  final String id;
  final String title;
  final String fileName;
  final String filePath;
  final int fileSize;
  final bool isWatched;
  final DateTime addedAt;

  MFlixMedia({
    required this.id,
    required this.title,
    required this.fileName,
    required this.filePath,
    required this.fileSize,
    this.isWatched = false,
    required this.addedAt,
  });

  String get formattedSize {
    if (fileSize < 1024 * 1024) {
      return '${(fileSize / 1024).toStringAsFixed(1)} KB';
    } else if (fileSize < 1024 * 1024 * 1024) {
      return '${(fileSize / (1024 * 1024)).toStringAsFixed(1)} MB';
    } else {
      return '${(fileSize / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }
  }

  /// Automatically beautifies ugly filenames like:
  /// "[SubsPlease] One Piece - 1120 (1080p) [98BC12].mkv" -> "One Piece - Ep 1120"
  static String cleanTitle(String rawName) {
    var cleaned = rawName;
    // Strip file extensions
    cleaned = cleaned.replaceAll(RegExp(r'\.(mkv|mp4|avi|webm|mov|m4v)$', caseSensitive: false), '');
    // Strip bracketed release tags like [SubsPlease], [Erai-raws], [1080p], (720p), etc.
    cleaned = cleaned.replaceAll(RegExp(r'\[.*?\]|\(.*?\)', caseSensitive: false), '');
    // Replace underscores or multiple dots with spaces
    cleaned = cleaned.replaceAll(RegExp(r'[_.]+'), ' ');
    // Clean up double dashes or extra whitespace
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();
    
    // Add "Ep" if it matches "Title - 1120"
    cleaned = cleaned.replaceAllMapped(RegExp(r'-\s*(\d+)\b'), (match) => '- Ep ${match.group(1)}');
    return cleaned.isNotEmpty ? cleaned : rawName;
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'file_name': fileName,
      'file_path': filePath,
      'file_size': fileSize,
      'is_watched': isWatched ? 1 : 0,
      'added_at': addedAt.millisecondsSinceEpoch,
    };
  }

  factory MFlixMedia.fromMap(Map<String, dynamic> map) {
    return MFlixMedia(
      id: map['id'] as String,
      title: map['title'] as String? ?? 'Untitled Video',
      fileName: map['file_name'] as String? ?? '',
      filePath: map['file_path'] as String? ?? '',
      fileSize: map['file_size'] as int? ?? 0,
      isWatched: (map['is_watched'] as int? ?? 0) == 1,
      addedAt: DateTime.fromMillisecondsSinceEpoch(map['added_at'] as int? ?? DateTime.now().millisecondsSinceEpoch),
    );
  }

  MFlixMedia copyWith({
    String? title,
    String? filePath,
    int? fileSize,
    bool? isWatched,
  }) {
    return MFlixMedia(
      id: id,
      title: title ?? this.title,
      fileName: fileName,
      filePath: filePath ?? this.filePath,
      fileSize: fileSize ?? this.fileSize,
      isWatched: isWatched ?? this.isWatched,
      addedAt: addedAt,
    );
  }
}
