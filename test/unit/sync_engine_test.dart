import 'package:flutter_test/flutter_test.dart';
import 'package:zwanane/core/models/document_model.dart';
import 'package:zwanane/core/models/note_model.dart';
import 'package:zwanane/core/models/peer_device.dart';
import 'package:zwanane/core/models/sync_event.dart';
import 'package:zwanane/core/models/task_model.dart';

void main() {
  group('Model Serialization Tests', () {
    test('SyncEvent serialization and parsing', () {
      final event = SyncEvent(
        id: 'event-123',
        entityType: 'note',
        entityId: 'note-456',
        operation: 'update',
        payload: {'title': 'Distributed Systems', 'content': 'CAP theorem notes'},
        originDeviceId: 'dev-1',
        timestamp: 1726750000000,
        seqNum: 42,
      );

      final map = event.toMap();
      final fromMap = SyncEvent.fromMap(map);

      expect(fromMap.id, 'event-123');
      expect(fromMap.entityType, 'note');
      expect(fromMap.payload['title'], 'Distributed Systems');
      expect(fromMap.seqNum, 42);
    });

    test('NoteModel serialization and tags', () {
      final now = DateTime.now();
      final note = NoteModel(
        id: 'note-1',
        title: 'Operating Systems',
        content: '# Processes vs Threads\n\nNotes here...',
        courseCode: 'SCS 2201',
        topic: 'Concurrency',
        lecturer: 'Dr. Moyo',
        tags: ['exam', 'concurrency', 'revision'],
        createdAt: now,
        updatedAt: now,
      );

      final map = note.toMap();
      final parsed = NoteModel.fromMap(map);

      expect(parsed.title, 'Operating Systems');
      expect(parsed.courseCode, 'SCS 2201');
      expect(parsed.tags.length, 3);
      expect(parsed.tags.contains('concurrency'), isTrue);
      expect(parsed.isDeleted, isFalse);
    });

    test('TaskModel quick note and priority', () {
      final now = DateTime.now();
      final task = TaskModel(
        id: 'task-1',
        title: 'Revise Discrete Math Phase 1',
        description: 'Practice graph theory problem sets',
        isCompleted: false,
        isQuickNote: false,
        priority: 'high',
        dueDate: now.add(const Duration(days: 2)),
        createdAt: now,
        updatedAt: now,
      );

      final map = task.toMap();
      final parsed = TaskModel.fromMap(map);

      expect(parsed.title, 'Revise Discrete Math Phase 1');
      expect(parsed.priority, 'high');
      expect(parsed.isCompleted, isFalse);
    });

    test('DocumentModel for Ulwazi local library', () {
      final now = DateTime.now();
      final doc = DocumentModel(
        id: 'doc-1',
        title: 'Computer Networks 6th Ed',
        fileName: 'tanenbaum_networks.pdf',
        fileSize: 15400200,
        mimeType: 'application/pdf',
        fileHash: 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
        courseCode: 'SCS 2204',
        topic: 'Transport Layer',
        category: 'textbook',
        isDownloaded: true,
        createdAt: now,
        updatedAt: now,
      );

      final map = doc.toMap();
      final parsed = DocumentModel.fromMap(map);

      expect(parsed.fileName, 'tanenbaum_networks.pdf');
      expect(parsed.fileHash, 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855');
      expect(parsed.category, 'textbook');
      expect(parsed.isDownloaded, isTrue);
    });

    test('PeerDevice beacon parsing', () {
      final now = DateTime.now();
      final peer = PeerDevice(
        id: 'peer-phone-1',
        name: 'Galaxy Note',
        platform: 'android',
        ip: '192.168.1.105',
        port: 41821,
        clusterId: 'mpas_zwanane_cluster_22',
        lastSeen: now,
      );

      final jsonMap = peer.toJson();
      final fromJson = PeerDevice.fromJson(jsonMap);

      expect(fromJson.name, 'Galaxy Note');
      expect(fromJson.platform, 'android');
      expect(fromJson.ip, '192.168.1.105');
      expect(fromJson.isOnline, isTrue);
    });
  });
}
