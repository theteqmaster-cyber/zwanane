import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import 'package:zwanane/core/database/database_helper.dart';
import 'package:zwanane/core/models/course_model.dart';
import 'package:zwanane/core/models/document_model.dart';
import 'package:zwanane/core/models/lecture_log_model.dart';
import 'package:zwanane/core/models/study_log_model.dart';

import '../helpers/temp_storage.dart';

void main() {
  useTempStorage();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('LTrack & STrack Core Suite', () {
    test('CourseModel active status toggle works correctly', () {
      final now = DateTime.now();
      final course = CourseModel(
        id: 'c1',
        code: 'SCS 2212',
        name: 'Algorithms',
        isActive: true,
        createdAt: now,
        updatedAt: now,
      );

      expect(course.isActive, isTrue);
      final toggled = course.copyWith(isActive: false);
      expect(toggled.isActive, isFalse);
      expect(toggled.toMap()['is_active'], 0);

      final fromMap = CourseModel.fromMap(toggled.toMap());
      expect(fromMap.isActive, isFalse);
    });

    test('LectureLog CRUD and SQLite persistence', () async {
      final now = DateTime.now();
      final log = LectureLog(
        id: const Uuid().v4(),
        courseCode: 'SCS 2212',
        topic: 'Dynamic Programming Memoization',
        description: 'Bottom-up vs Top-down with Fibonacci and Knapsack',
        venue: 'Lab 4',
        lecturerName: 'Dr. Nyathi',
        lectureDate: now,
        createdAt: now,
        updatedAt: now,
      );

      await DatabaseHelper.instance.insertLectureLog(log);

      final fetched = await DatabaseHelper.instance.getAllLectureLogs(courseCode: 'SCS 2212');
      expect(fetched.length, 1);
      expect(fetched.first.topic, 'Dynamic Programming Memoization');
      expect(fetched.first.venue, 'Lab 4');
      expect(fetched.first.lecturerName, 'Dr. Nyathi');

      // Update
      final updated = fetched.first.copyWith(topic: 'DP: Longest Common Subsequence');
      await DatabaseHelper.instance.updateLectureLog(updated);

      final afterUpdate = await DatabaseHelper.instance.getLectureLogById(log.id);
      expect(afterUpdate?.topic, 'DP: Longest Common Subsequence');

      // Delete
      await DatabaseHelper.instance.deleteLectureLog(log.id);
      final afterDelete = await DatabaseHelper.instance.getAllLectureLogs(courseCode: 'SCS 2212');
      expect(afterDelete.isEmpty, isTrue);
    });

    test('StudyLog day vs night classification and analytics', () async {
      final now = DateTime.now();
      final dayLog = StudyLog(
        id: const Uuid().v4(),
        documentId: 'doc_1',
        docTitle: 'Algorithms Module 1',
        courseCode: 'SCS 2212',
        timestamp: DateTime(2026, 10, 15, 14, 30), // 2:30 PM (Day)
        sessionType: 'day',
        createdAt: now,
      );

      final nightLog = StudyLog(
        id: const Uuid().v4(),
        documentId: 'doc_2',
        docTitle: 'Calculus Notes',
        courseCode: 'SCS 2203',
        timestamp: DateTime(2026, 10, 15, 23, 15), // 11:15 PM (Night)
        sessionType: 'night',
        createdAt: now,
      );

      expect(dayLog.isDayStudy, isTrue);
      expect(dayLog.isNightStudy, isFalse);
      expect(nightLog.isNightStudy, isTrue);
      expect(nightLog.isDayStudy, isFalse);

      final doc = DocumentModel(
        id: 'doc_real',
        title: 'Distributed Systems Slide Pack',
        fileName: 'dist_systems.pdf',
        fileSize: 1024,
        mimeType: 'application/pdf',
        fileHash: 'hash123',
        courseCode: 'SCS 2210',
        topic: 'Consensus',
        category: 'Slides',
        isDownloaded: true,
        createdAt: now,
        updatedAt: now,
      );

      // Record study session via helper
      final recorded = await DatabaseHelper.instance.recordStudySession(doc);
      expect(recorded, isTrue);

      final analytics = await DatabaseHelper.instance.getStudyAnalytics();
      expect(analytics['totalOpens'], greaterThanOrEqualTo(1));
      expect(analytics['daily'], isNotEmpty);
    });
  });
}
