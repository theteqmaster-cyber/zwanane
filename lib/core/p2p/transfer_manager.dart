import 'dart:async';
import 'package:flutter/foundation.dart';

enum ActiveTransferDirection { outgoing, incoming }

enum ActiveTransferStatus {
  transferring,
  finalizing,
  completed,
  failed,
  cancelled,
}

class ActiveTransfer {
  final String id;
  final String fileName;
  final int fileSize;
  final String peerId;
  final String peerName;
  final ActiveTransferDirection direction;
  ActiveTransferStatus status;
  int bytesTransferred;
  double speedBps; // bytes per second
  double progress; // 0.0 to 1.0
  String? error;
  DateTime startTime;
  String? localPath;
  String? fileHash;

  ActiveTransfer({
    required this.id,
    required this.fileName,
    required this.fileSize,
    required this.peerId,
    required this.peerName,
    required this.direction,
    this.status = ActiveTransferStatus.transferring,
    this.bytesTransferred = 0,
    this.speedBps = 0.0,
    this.progress = 0.0,
    this.error,
    this.localPath,
    this.fileHash,
    DateTime? startTime,
  }) : startTime = startTime ?? DateTime.now();

  String get formattedSpeed {
    if (speedBps <= 0) return '-- MB/s';
    if (speedBps < 1024) return '${speedBps.toStringAsFixed(0)} B/s';
    if (speedBps < 1024 * 1024) return '${(speedBps / 1024).toStringAsFixed(1)} KB/s';
    return '${(speedBps / (1024 * 1024)).toStringAsFixed(1)} MB/s';
  }

  String get formattedTransferred {
    if (fileSize <= 0) {
      if (bytesTransferred < 1024 * 1024) {
        return '${(bytesTransferred / 1024).toStringAsFixed(1)} KB';
      }
      return '${(bytesTransferred / (1024 * 1024)).toStringAsFixed(1)} MB';
    }

    if (fileSize < 1024 * 1024) {
      return '${(bytesTransferred / 1024).toStringAsFixed(1)} KB / ${(fileSize / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytesTransferred / (1024 * 1024)).toStringAsFixed(1)} MB / ${(fileSize / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String get formattedTotalSize {
    if (fileSize < 1024) return '$fileSize B';
    if (fileSize < 1024 * 1024) return '${(fileSize / 1024).toStringAsFixed(1)} KB';
    return '${(fileSize / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

class TransferManager extends ChangeNotifier {
  static final TransferManager instance = TransferManager._internal();

  TransferManager._internal();

  final Map<String, ActiveTransfer> _transfers = {};
  final List<VoidCallback> _onTransferCompletedCallbacks = [];

  List<ActiveTransfer> get activeTransfers => _transfers.values.toList();
  bool get hasActiveTransfers => _transfers.isNotEmpty;

  void addCompletionListener(VoidCallback callback) {
    _onTransferCompletedCallbacks.add(callback);
  }

  void removeCompletionListener(VoidCallback callback) {
    _onTransferCompletedCallbacks.remove(callback);
  }

  ActiveTransfer? getTransfer(String id) => _transfers[id];

  void registerTransfer(ActiveTransfer transfer) {
    _transfers[transfer.id] = transfer;
    notifyListeners();
  }

  void updateProgress(String id, int transferred, int total, double speed) {
    final transfer = _transfers[id];
    if (transfer == null) return;

    transfer.bytesTransferred = transferred;
    transfer.speedBps = speed;
    if (total > 0) {
      // Keep within [0.0, 0.99] during stream; only hit 1.0 upon final verification
      transfer.progress = (transferred / total).clamp(0.0, 0.99);
    }
    notifyListeners();
  }

  void markFinalizing(String id) {
    final transfer = _transfers[id];
    if (transfer == null) return;

    transfer.status = ActiveTransferStatus.finalizing;
    transfer.progress = 0.99;
    notifyListeners();
  }

  void completeTransfer(String id, {String? localPath, String? fileHash}) {
    final transfer = _transfers[id];
    if (transfer == null) return;

    transfer.status = ActiveTransferStatus.completed;
    transfer.progress = 1.0;
    if (transfer.fileSize > 0) {
      transfer.bytesTransferred = transfer.fileSize;
    }
    if (localPath != null) transfer.localPath = localPath;
    if (fileHash != null) transfer.fileHash = fileHash;

    notifyListeners();

    // Trigger completion listeners so screens can reload DB history immediately
    for (final cb in _onTransferCompletedCallbacks) {
      try {
        cb();
      } catch (_) {}
    }

    // Auto-remove from active list after 5 seconds
    Timer(const Duration(seconds: 5), () {
      if (_transfers.containsKey(id) && _transfers[id]?.status == ActiveTransferStatus.completed) {
        _transfers.remove(id);
        notifyListeners();
      }
    });
  }

  void failTransfer(String id, String errorMessage) {
    final transfer = _transfers[id];
    if (transfer == null) return;

    transfer.status = ActiveTransferStatus.failed;
    transfer.error = errorMessage;
    notifyListeners();

    // Auto-remove failed transfer after 8 seconds
    Timer(const Duration(seconds: 8), () {
      if (_transfers.containsKey(id) && _transfers[id]?.status == ActiveTransferStatus.failed) {
        _transfers.remove(id);
        notifyListeners();
      }
    });
  }

  void cancelTransfer(String id) {
    final transfer = _transfers[id];
    if (transfer == null) return;

    transfer.status = ActiveTransferStatus.cancelled;
    notifyListeners();

    Timer(const Duration(seconds: 3), () {
      _transfers.remove(id);
      notifyListeners();
    });
  }
}
