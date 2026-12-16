import 'package:flutter_test/flutter_test.dart';
import 'package:zwanane/core/models/faith_verse_model.dart';
import 'package:zwanane/core/models/game_score_model.dart';
import 'package:zwanane/core/models/mflix_media_model.dart';
import 'package:zwanane/core/models/print_job_model.dart';
import 'package:zwanane/core/models/task_model.dart';

void main() {
  group('v1.1.4+5 Features & Architecture Decoupling Tests', () {
    test('TaskModel unification with docContent and satisfactionPercent', () {
      final now = DateTime.now();
      final task = TaskModel(
        id: 'task-101',
        title: 'Complete Distributed Systems Assignment',
        docContent: '# System Architecture\n\n- Node election\n- Paxos quorum',
        satisfactionPercent: 95,
        priority: 'high',
        createdAt: now,
        updatedAt: now,
      );

      final map = task.toMap();
      expect(map['doc_content'], '# System Architecture\n\n- Node election\n- Paxos quorum');
      expect(map['satisfaction_percent'], 95);
      expect(task.wordCount, 9);

      final revived = TaskModel.fromMap(map);
      expect(revived.id, 'task-101');
      expect(revived.docContent, '# System Architecture\n\n- Node election\n- Paxos quorum');
      expect(revived.satisfactionPercent, 95);
      expect(revived.priority, 'high');
    });

    test('PrintJob dual currency and debt calculation', () {
      final now = DateTime.now();
      final job = PrintJob(
        id: 'job-001',
        clientName: 'NUST Student Union',
        serviceType: PrintServiceType.blackPrint,
        quantity: 50,
        pricePerUnit: 2.0,
        totalPrice: 100.0,
        amountPaid: 60.0,
        status: PrintJobStatus.printing,
        paymentStatus: PrintPaymentStatus.partiallyPaid,
        createdAt: now,
        updatedAt: now,
      );

      expect(job.balance, 40.0);
      expect(job.isFullyPaid, isFalse);

      final map = job.toMap();
      expect(map['client_name'], 'NUST Student Union');
      expect(map['total_price'], 100.0);
      expect(map['amount_paid'], 60.0);

      final revived = PrintJob.fromMap(map);
      expect(revived.id, 'job-001');
      expect(revived.balance, 40.0);

      final paidJob = job.copyWith(
        amountPaid: 100.0,
        paymentStatus: PrintPaymentStatus.paid,
      );
      expect(paidJob.balance, 0.0);
      expect(paidJob.isFullyPaid, isTrue);
    });

    test('MFlixMedia cleanTitle parses anime release tags properly', () {
      final raw1 = '[SubsPlease] One Piece - 1122 (1080p) [F28B809E].mkv';
      final raw2 = '[Judas] Jujutsu Kaisen - S02E15 [1080p][HEVC x265 10bit][Multi-Subs].mp4';
      final raw3 = 'Solo Leveling Episode 12.mkv';

      expect(MFlixMedia.cleanTitle(raw1), 'One Piece - Ep 1122');
      expect(MFlixMedia.cleanTitle(raw2), 'Jujutsu Kaisen - S02E15');
      expect(MFlixMedia.cleanTitle(raw3), 'Solo Leveling Episode 12');

      final media = MFlixMedia(
        id: 'm1',
        title: MFlixMedia.cleanTitle(raw1),
        fileName: raw1,
        filePath: '/storage/emulated/0/Zwanane/mflix/$raw1',
        fileSize: 1400000000, // ~1.3 GB
        addedAt: DateTime.now(),
      );

      expect(media.formattedSize, '1.30 GB');
      final map = media.toMap();
      expect(map['title'], 'One Piece - Ep 1122');
      final revived = MFlixMedia.fromMap(map);
      expect(revived.title, 'One Piece - Ep 1122');
    });

    test('FaithVerse dateKey format and reflection serialization', () {
      final date = DateTime(2026, 10, 24, 19, 30);
      final verse = FaithVerse(
        id: 'fv-01',
        verseReference: 'Joshua 1:9',
        verseText: 'Be strong and courageous. Do not be afraid; do not be discouraged.',
        reflection: 'Stepping forward into architectural upgrades with boldness.',
        dateKey: '2026-10-24',
        timestamp: date,
        createdAt: date,
        updatedAt: date,
      );

      final map = verse.toMap();
      expect(map['verse_reference'], 'Joshua 1:9');
      expect(map['date_key'], '2026-10-24');

      final revived = FaithVerse.fromMap(map);
      expect(revived.verseReference, 'Joshua 1:9');
      expect(revived.reflection, 'Stepping forward into architectural upgrades with boldness.');
      expect(revived.dateKey, '2026-10-24');
    });

    test('GameScore high score serialization', () {
      final now = DateTime.now();
      final score = GameScore(
        gameId: 'snake',
        highScore: 340,
        updatedAt: now,
      );

      final map = score.toMap();
      expect(map['game_id'], 'snake');
      expect(map['high_score'], 340);

      final revived = GameScore.fromMap(map);
      expect(revived.gameId, 'snake');
      expect(revived.highScore, 340);
    });
  });
}
