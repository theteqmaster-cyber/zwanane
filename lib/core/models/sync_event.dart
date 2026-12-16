import 'dart:convert';

class SyncEvent {
  final String id;
  final String entityType; // 'note', 'task', 'document'
  final String entityId;
  final String operation; // 'insert', 'update', 'delete'
  final Map<String, dynamic> payload;
  final String originDeviceId;
  final int timestamp; // UTC milliseconds
  final int seqNum;

  SyncEvent({
    required this.id,
    required this.entityType,
    required this.entityId,
    required this.operation,
    required this.payload,
    required this.originDeviceId,
    required this.timestamp,
    required this.seqNum,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'entity_type': entityType,
      'entity_id': entityId,
      'operation': operation,
      'payload': jsonEncode(payload),
      'origin_device_id': originDeviceId,
      'timestamp': timestamp,
      'seq_num': seqNum,
    };
  }

  factory SyncEvent.fromMap(Map<String, dynamic> map) {
    dynamic rawPayload = map['payload'];
    Map<String, dynamic> parsedPayload;
    if (rawPayload is String) {
      try {
        parsedPayload = jsonDecode(rawPayload) as Map<String, dynamic>;
      } catch (_) {
        parsedPayload = {};
      }
    } else if (rawPayload is Map<String, dynamic>) {
      parsedPayload = rawPayload;
    } else {
      parsedPayload = {};
    }

    return SyncEvent(
      id: map['id'] as String,
      entityType: map['entity_type'] as String,
      entityId: map['entity_id'] as String,
      operation: map['operation'] as String,
      payload: parsedPayload,
      originDeviceId: map['origin_device_id'] as String,
      timestamp: map['timestamp'] as int,
      seqNum: map['seq_num'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toJson() => toMap();

  factory SyncEvent.fromJson(Map<String, dynamic> json) => SyncEvent.fromMap(json);
}
