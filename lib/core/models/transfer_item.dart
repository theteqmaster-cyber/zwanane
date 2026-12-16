enum TransferDirection { outgoing, incoming }
enum TransferStatus { queued, transferring, completed, failed, cancelled }

class TransferItem {
  final String id;
  final String fileName;
  final int fileSize;
  final String fileHash;
  final String peerId;
  final String peerName;
  final TransferDirection direction;
  TransferStatus status;
  double progress; // 0.0 to 1.0
  String? localPath;
  String? error;
  DateTime timestamp;

  TransferItem({
    required this.id,
    required this.fileName,
    required this.fileSize,
    required this.fileHash,
    required this.peerId,
    required this.peerName,
    required this.direction,
    this.status = TransferStatus.queued,
    this.progress = 0.0,
    this.localPath,
    this.error,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'file_name': fileName,
      'file_size': fileSize,
      'file_hash': fileHash,
      'peer_id': peerId,
      'peer_name': peerName,
      'direction': direction.name,
      'status': status.name,
      'local_path': localPath,
      'timestamp': timestamp.millisecondsSinceEpoch,
    };
  }

  factory TransferItem.fromMap(Map<String, dynamic> map) {
    return TransferItem(
      id: map['id'] as String,
      fileName: map['file_name'] as String? ?? 'file',
      fileSize: map['file_size'] as int? ?? 0,
      fileHash: map['file_hash'] as String? ?? '',
      peerId: map['peer_id'] as String? ?? '',
      peerName: map['peer_name'] as String? ?? 'Peer',
      direction: map['direction'] == 'incoming' ? TransferDirection.incoming : TransferDirection.outgoing,
      status: TransferStatus.values.firstWhere(
        (e) => e.name == map['status'],
        orElse: () => TransferStatus.completed,
      ),
      localPath: map['local_path'] as String?,
      timestamp: DateTime.fromMillisecondsSinceEpoch(map['timestamp'] as int? ?? DateTime.now().millisecondsSinceEpoch),
    );
  }
}
