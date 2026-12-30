import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import '../models/app_review_model.dart';
import '../models/debt_model.dart';
import '../models/debtor_model.dart';
import '../models/document_model.dart';
import '../models/focusy_quiz_model.dart';
import '../models/uplite_models.dart';
import '../models/grocery_model.dart';
import '../models/inflow_model.dart';
import '../models/investment_model.dart';
import '../models/note_model.dart';
import '../models/sync_event.dart';
import '../models/task_model.dart';
import '../models/transfer_item.dart';
import '../models/wardrobe_model.dart';
import '../models/wishlist_model.dart';
import '../models/season_model.dart';
import '../models/grocery_trip_model.dart';
import '../models/monthly_buy_model.dart';
import '../models/focus_model.dart';
import '../models/course_model.dart';
import '../models/lecturer_model.dart';
import '../models/lecture_log_model.dart';
import '../models/study_log_model.dart';
import '../models/print_job_model.dart';
import '../models/print_client_model.dart';
import '../models/receipt_model.dart';
import '../models/timio_model.dart';
import '../models/linker_models.dart';
import '../models/faith_verse_model.dart';
import '../models/focusy_message.dart';
import '../models/focusy_session.dart';
import '../models/mflix_media_model.dart';
import '../models/game_score_model.dart';

import '../p2p/device_identity.dart';
import '../storage/app_storage.dart';
import '../storage/vault_service.dart';
import '../../services/timio/analytics/timio_analytics_service.dart';

class NetWorthSummary {
  final double totalInflows;
  final double totalReceivables; // Money owed to me (debtors)
  final double totalLiabilities; // Money I owe (debts)
  final double totalInvestments; // Current value of investments

  NetWorthSummary({
    required this.totalInflows,
    required this.totalReceivables,
    required this.totalLiabilities,
    required this.totalInvestments,
  });

  double get netWorth => (totalInflows + totalReceivables + totalInvestments) - totalLiabilities;
  double get netReceivablesMinusLiabilities => totalReceivables - totalLiabilities;
}

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._internal();
  static Database? _database;
  static bool _initializedFfi = false;

  DatabaseHelper._internal();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    if ((Platform.isLinux || Platform.isWindows || Platform.isMacOS) && !_initializedFfi) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      _initializedFfi = true;
    }

    final dbFile = await AppStorage.instance.dbFile;
    return await openDatabase(
      dbFile.path,
      version: 4,
      onConfigure: (db) async {
        await db.rawQuery('PRAGMA journal_mode = WAL;');
        await db.rawQuery('PRAGMA busy_timeout = 10000;');
        await db.rawQuery('PRAGMA synchronous = NORMAL;');
        await db.rawQuery('PRAGMA temp_store = MEMORY;');
        await db.rawQuery('PRAGMA cache_size = -16000;');
      },
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      onOpen: (db) async {
        await _createFederalReserveTables(db);
        await _createNewV4Tables(db);
        await _createFocusyAiTables(db);
        await _createLinkerBotTables(db);
        await _createFinaleV114Tables(db);
        await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_sync_entity ON sync_events(entity_type, entity_id)',
        );
      },
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    // 1. Notes table (Notak)
    await db.execute('''
      CREATE TABLE notes (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        content TEXT NOT NULL,
        course_code TEXT,
        topic TEXT,
        lecturer TEXT,
        tags TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    // 2. Tasks table (Okum + Merged GNRE Focus)
    await db.execute('''
      CREATE TABLE tasks (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        description TEXT,
        is_completed INTEGER DEFAULT 0,
        is_quick_note INTEGER DEFAULT 0,
        priority TEXT DEFAULT 'medium',
        due_date INTEGER,
        doc_content TEXT DEFAULT '',
        satisfaction_percent INTEGER DEFAULT 80,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    // 3. Documents table (Ulwazi)
    await db.execute('''
      CREATE TABLE documents (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        file_name TEXT NOT NULL,
        file_size INTEGER NOT NULL,
        mime_type TEXT NOT NULL,
        file_hash TEXT NOT NULL,
        course_code TEXT,
        topic TEXT,
        category TEXT DEFAULT 'other',
        is_downloaded INTEGER DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    // 4. Sync journal
    await db.execute('''
      CREATE TABLE sync_events (
        id TEXT PRIMARY KEY,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        operation TEXT NOT NULL,
        payload TEXT NOT NULL,
        origin_device_id TEXT NOT NULL,
        timestamp INTEGER NOT NULL,
        seq_num INTEGER NOT NULL
      )
    ''');

    // 5. Known peer devices
    await db.execute('''
      CREATE TABLE devices (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        platform TEXT,
        last_sync_time INTEGER,
        last_seq_num INTEGER DEFAULT 0
      )
    ''');

    // 6. Transfer history (MShare)
    await db.execute('''
      CREATE TABLE transfers (
        id TEXT PRIMARY KEY,
        file_name TEXT NOT NULL,
        file_size INTEGER NOT NULL,
        file_hash TEXT NOT NULL,
        peer_id TEXT NOT NULL,
        peer_name TEXT NOT NULL,
        direction TEXT NOT NULL,
        status TEXT NOT NULL,
        local_path TEXT,
        timestamp INTEGER NOT NULL
      )
    ''');

    // Indexes for fast lookup
    await db.execute('CREATE INDEX idx_notes_course ON notes(course_code)');
    await db.execute('CREATE INDEX idx_notes_updated ON notes(updated_at)');
    await db.execute('CREATE INDEX idx_tasks_due ON tasks(due_date)');
    await db.execute('CREATE INDEX idx_docs_hash ON documents(file_hash)');
    await db.execute('CREATE INDEX idx_sync_time ON sync_events(timestamp)');
    await db.execute('CREATE INDEX idx_sync_seq ON sync_events(seq_num)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_sync_entity ON sync_events(entity_type, entity_id)');

    // 7. Federal Reserve Vault Tables
    await _createFederalReserveTables(db);

    // 8. V4 Tables (PrintCraft, Faith Word, MFlix, Mini-Games)
    await _createNewV4Tables(db);
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 3) {
      await _createFederalReserveTables(db);
    }
    if (oldVersion < 4) {
      await _createNewV4Tables(db);
    }
  }

  static Future<void> _createFederalReserveTables(DatabaseExecutor db) async {
    // 1. Inflows (Income)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS inflows (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        amount REAL NOT NULL,
        category TEXT NOT NULL,
        source TEXT,
        payment_method TEXT,
        notes TEXT,
        receipt_hash TEXT,
        date INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    // 2. Grocery Shopping Checklist
    await db.execute('''
      CREATE TABLE IF NOT EXISTS grocery_items (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        category TEXT NOT NULL,
        quantity REAL DEFAULT 1.0,
        unit TEXT DEFAULT 'items',
        estimated_price REAL DEFAULT 0.0,
        actual_price REAL DEFAULT 0.0,
        is_bought INTEGER DEFAULT 0,
        store_tag TEXT,
        photo_hash TEXT,
        notes TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    // 3. Debtors (Money Owed to Me)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS debtors (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        phone TEXT,
        total_lent REAL NOT NULL,
        date_lent INTEGER NOT NULL,
        expected_due_date INTEGER,
        notes TEXT,
        agreement_hash TEXT,
        status TEXT DEFAULT 'active',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS debtor_payments (
        id TEXT PRIMARY KEY,
        debtor_id TEXT NOT NULL,
        amount REAL NOT NULL,
        payment_date INTEGER NOT NULL,
        payment_method TEXT,
        notes TEXT,
        receipt_hash TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    // 4. Creditors & Debts (Money I Owe)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS debts (
        id TEXT PRIMARY KEY,
        creditor_name TEXT NOT NULL,
        total_borrowed REAL NOT NULL,
        borrow_date INTEGER NOT NULL,
        due_date INTEGER,
        priority TEXT DEFAULT 'Medium Priority',
        notes TEXT,
        agreement_hash TEXT,
        status TEXT DEFAULT 'active',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS debt_payments (
        id TEXT PRIMARY KEY,
        debt_id TEXT NOT NULL,
        amount REAL NOT NULL,
        payment_date INTEGER NOT NULL,
        payment_method TEXT,
        notes TEXT,
        receipt_hash TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    // 5. Wardrobe / Clothes Tracker
    await db.execute('''
      CREATE TABLE IF NOT EXISTS wardrobe_items (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        category TEXT NOT NULL,
        price REAL NOT NULL,
        purchase_date INTEGER NOT NULL,
        store_or_brand TEXT,
        photo_hash TEXT,
        wear_count INTEGER DEFAULT 0,
        condition TEXT DEFAULT 'new',
        notes TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    // 6. Wishlist / Spending Targets
    await db.execute('''
      CREATE TABLE IF NOT EXISTS wishlist_items (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        target_price REAL NOT NULL,
        saved_amount REAL DEFAULT 0.0,
        category TEXT DEFAULT 'General',
        priority TEXT DEFAULT 'Desire / Want',
        target_date INTEGER,
        photo_hash TEXT,
        url_or_store TEXT,
        cool_off_start INTEGER NOT NULL,
        status TEXT DEFAULT 'planning',
        notes TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    // 7. Investment Portfolio
    await db.execute('''
      CREATE TABLE IF NOT EXISTS investments (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        asset_class TEXT NOT NULL,
        initial_cost REAL NOT NULL,
        current_value REAL NOT NULL,
        purchase_date INTEGER NOT NULL,
        document_hash TEXT,
        notes TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    // Performance indexes
    await db.execute('CREATE INDEX IF NOT EXISTS idx_inflows_date ON inflows(date)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_grocery_bought ON grocery_items(is_bought)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_debtor_payments_id ON debtor_payments(debtor_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_debt_payments_id ON debt_payments(debt_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_wardrobe_cat ON wardrobe_items(category)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_wishlist_prio ON wishlist_items(priority)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_investments_class ON investments(asset_class)');

    // --- 8. Income Seasons (Zero-Bleed Financial Cycles) ---
    await db.execute('''
      CREATE TABLE IF NOT EXISTS income_seasons (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        starting_balance REAL NOT NULL,
        current_balance REAL NOT NULL,
        start_date INTEGER NOT NULL,
        end_date INTEGER,
        is_active INTEGER DEFAULT 1,
        notes TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS season_expenses (
        id TEXT PRIMARY KEY,
        season_id TEXT NOT NULL,
        category TEXT NOT NULL,
        amount REAL NOT NULL,
        description TEXT,
        date INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS season_topups (
        id TEXT PRIMARY KEY,
        season_id TEXT NOT NULL,
        amount REAL NOT NULL,
        source TEXT,
        date INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    // --- 9. Smart Grocery Trips & Live Cart Items ---
    await db.execute('''
      CREATE TABLE IF NOT EXISTS grocery_trips (
        id TEXT PRIMARY KEY,
        store_name TEXT NOT NULL,
        date INTEGER NOT NULL,
        total_amount REAL DEFAULT 0.0,
        budget_limit REAL DEFAULT 0.0,
        is_completed INTEGER DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS grocery_trip_items (
        id TEXT PRIMARY KEY,
        trip_id TEXT NOT NULL,
        name TEXT NOT NULL,
        quantity REAL DEFAULT 1.0,
        unit_price REAL DEFAULT 0.0,
        is_in_cart INTEGER DEFAULT 0,
        category TEXT DEFAULT 'General',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    // --- 10. Monthly Buys (Month-Scoped Wishlist) ---
    await db.execute('''
      CREATE TABLE IF NOT EXISTS monthly_buys (
        id TEXT PRIMARY KEY,
        month_key TEXT NOT NULL,
        name TEXT NOT NULL,
        estimated_price REAL DEFAULT 0.0,
        is_bought INTEGER DEFAULT 0,
        bought_date INTEGER,
        notes TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    // --- 11. Focus Tasks & Micro-Logs (GNResearch Core) ---
    await db.execute('''
      CREATE TABLE IF NOT EXISTS focus_tasks (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        status TEXT DEFAULT 'in_progress',
        satisfaction_percent INTEGER DEFAULT 80,
        doc_content TEXT DEFAULT '',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS focus_logs (
        id TEXT PRIMARY KEY,
        task_id TEXT NOT NULL,
        timestamp INTEGER NOT NULL,
        message TEXT NOT NULL
      )
    ''');

    await db.execute('CREATE INDEX IF NOT EXISTS idx_season_exp ON season_expenses(season_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_season_top ON season_topups(season_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_trip_items ON grocery_trip_items(trip_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_monthly_buys ON monthly_buys(month_key)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_focus_logs_task ON focus_logs(task_id)');

    // --- 12. Courses & Lecturers (Academic Housekeeping) ---
    await db.execute('''
      CREATE TABLE IF NOT EXISTS courses (
        id TEXT PRIMARY KEY,
        code TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        color_value INTEGER DEFAULT 4284704497,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS lecturers (
        id TEXT PRIMARY KEY,
        course_id TEXT NOT NULL,
        name TEXT NOT NULL,
        office_or_email TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    await db.execute('CREATE INDEX IF NOT EXISTS idx_courses_code ON courses(code)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_lecturers_course ON lecturers(course_id)');

    // Upgrade courses table to include is_active column if missing
    try {
      await db.execute('ALTER TABLE courses ADD COLUMN is_active INTEGER DEFAULT 1');
    } catch (_) {}

    // --- 13. Lecture Logs (LTrack: Topic, Syllabus Timeline & Venue Tracking) ---
    await db.execute('''
      CREATE TABLE IF NOT EXISTS lecture_logs (
        id TEXT PRIMARY KEY,
        course_code TEXT NOT NULL,
        topic TEXT NOT NULL,
        description TEXT DEFAULT '',
        venue TEXT DEFAULT '',
        lecturer_name TEXT DEFAULT '',
        lecture_date INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_lecture_date ON lecture_logs(lecture_date)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_lecture_course ON lecture_logs(course_code)');

    // --- 14. Study Logs (STrack: Zero-Friction Day vs Night Study Sessions) ---
    await db.execute('''
      CREATE TABLE IF NOT EXISTS study_logs (
        id TEXT PRIMARY KEY,
        document_id TEXT NOT NULL,
        doc_title TEXT NOT NULL,
        course_code TEXT DEFAULT 'GENERAL',
        timestamp INTEGER NOT NULL,
        session_type TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_study_ts ON study_logs(timestamp)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_study_doc ON study_logs(document_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_study_type ON study_logs(session_type)');

    // Seed initial default courses if courses table is empty
    final countRes = await db.rawQuery('SELECT COUNT(*) FROM courses WHERE is_deleted = 0');
    final existingCoursesCount = (countRes.isNotEmpty && countRes.first.values.isNotEmpty)
        ? (countRes.first.values.first as int? ?? 0)
        : 0;

    if (existingCoursesCount == 0) {
      final now = DateTime.now().millisecondsSinceEpoch;
      final defaultSeed = [
        {'id': 'c_scs2203', 'code': 'SCS 2203', 'name': 'Adv. Math Structures', 'color_value': 0xFF6366F1},
        {'id': 'c_scs2209', 'code': 'SCS 2209', 'name': 'Computational Modelling', 'color_value': 0xFF00F5A0},
        {'id': 'c_scs2210', 'code': 'SCS 2210', 'name': 'Mobile App Dev', 'color_value': 0xFF06B6D4},
        {'id': 'c_scs2211', 'code': 'SCS 2211', 'name': 'Software Project Mgmt', 'color_value': 0xFFF59E0B},
        {'id': 'c_scs2212', 'code': 'SCS 2212', 'name': 'Algorithms Design & Analysis', 'color_value': 0xFFEC4899},
        {'id': 'c_scs2214', 'code': 'SCS 2214', 'name': 'Group Project', 'color_value': 0xFFA855F7},
      ];
      for (final s in defaultSeed) {
        await db.rawInsert(
          'INSERT OR IGNORE INTO courses (id, code, name, color_value, is_active, created_at, updated_at, is_deleted) VALUES (?, ?, ?, ?, 1, ?, ?, 0)',
          [s['id'], s['code'], s['name'], s['color_value'], now, now],
        );
      }
    }
  }

  static Future<void> _createNewV4Tables(DatabaseExecutor db) async {
    // 1. Upgrade tasks table with doc_content and satisfaction_percent for unified Task + GNRE
    try {
      await db.execute('ALTER TABLE tasks ADD COLUMN doc_content TEXT DEFAULT ""');
    } catch (_) {}
    try {
      await db.execute('ALTER TABLE tasks ADD COLUMN satisfaction_percent INTEGER DEFAULT 80');
    } catch (_) {}

    // 2. PrintCraft (QPrint) Tables
    await db.execute('''
      CREATE TABLE IF NOT EXISTS print_jobs (
        id TEXT PRIMARY KEY,
        client_name TEXT NOT NULL,
        client_phone TEXT,
        service_type INTEGER NOT NULL,
        quantity INTEGER NOT NULL,
        price_per_unit REAL NOT NULL,
        total_price REAL NOT NULL,
        status INTEGER NOT NULL,
        payment_status INTEGER NOT NULL,
        amount_paid REAL DEFAULT 0.0,
        notes TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_debt_allowed INTEGER DEFAULT 0,
        lost_reason TEXT,
        is_deleted INTEGER DEFAULT 0,
        doc_source TEXT DEFAULT 'phone',
        original_returned INTEGER DEFAULT 1
      )
    ''');
    try {
      await db.execute("ALTER TABLE print_jobs ADD COLUMN doc_source TEXT DEFAULT 'phone'");
    } catch (_) {}
    try {
      await db.execute('ALTER TABLE print_jobs ADD COLUMN original_returned INTEGER DEFAULT 1');
    } catch (_) {}

    await db.execute('''
      CREATE TABLE IF NOT EXISTS print_resources (
        id TEXT PRIMARY KEY,
        resource_type INTEGER NOT NULL,
        quantity INTEGER NOT NULL,
        unit_cost REAL NOT NULL,
        total_cost REAL NOT NULL,
        notes TEXT,
        purchased_at INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS print_withdrawals (
        id TEXT PRIMARY KEY,
        amount REAL NOT NULL,
        reason TEXT NOT NULL,
        withdrawn_at INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS print_clients (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        phone TEXT,
        notes TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_print_clients_name ON print_clients(name)',
    );

    await db.execute('''
      CREATE TABLE IF NOT EXISTS receipts (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        merchant TEXT DEFAULT '',
        group_name TEXT DEFAULT 'General',
        total_amount REAL DEFAULT 0.0,
        currency TEXT DEFAULT 'R',
        blob_hash TEXT NOT NULL,
        mime_type TEXT DEFAULT 'image/jpeg',
        notes TEXT DEFAULT '',
        purchased_at INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_receipts_group ON receipts(group_name)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_receipts_purchased ON receipts(purchased_at)',
    );

    await db.execute('''
      CREATE TABLE IF NOT EXISTS timio_blocks (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        category TEXT DEFAULT 'study',
        notes TEXT DEFAULT '',
        start_time INTEGER NOT NULL,
        end_time INTEGER NOT NULL,
        status TEXT DEFAULT 'scheduled',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_timio_start_end ON timio_blocks(start_time, end_time)',
    );

    // 3. Faith Word Table (1 Verse a Day + Reflections + Streak)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS faith_verses (
        id TEXT PRIMARY KEY,
        verse_reference TEXT NOT NULL,
        verse_text TEXT NOT NULL,
        reflection TEXT DEFAULT '',
        date_key TEXT NOT NULL,
        timestamp INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    // 4. MFlix Local Shelf Table (No Sync, Local Device Storage)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS mflix_media (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        file_name TEXT NOT NULL,
        file_path TEXT NOT NULL,
        file_size INTEGER NOT NULL,
        is_watched INTEGER DEFAULT 0,
        added_at INTEGER NOT NULL
      )
    ''');

    // 5. Arcade Mini-Games Table (High Scores)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS game_high_scores (
        game_id TEXT PRIMARY KEY,
        high_score INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      )
    ''');

    // Indexes for high performance
    await db.execute('CREATE INDEX IF NOT EXISTS idx_print_jobs_status ON print_jobs(status)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_print_jobs_payment ON print_jobs(payment_status)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_faith_date ON faith_verses(date_key)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_mflix_watched ON mflix_media(is_watched)');

    // 6. Migrate any existing focus_tasks into tasks table so not a single scrap of data is lost!
    try {
      await db.execute('''
        INSERT OR IGNORE INTO tasks (
          id, title, description, is_completed, is_quick_note, priority, due_date, doc_content, satisfaction_percent, created_at, updated_at, is_deleted
        )
        SELECT id, title, '', CASE WHEN status = 'completed' THEN 1 ELSE 0 END, 0, 'medium', NULL, doc_content, satisfaction_percent, created_at, updated_at, is_deleted
        FROM focus_tasks
      ''');
    } catch (_) {}
  }

  // --- Sequence Number Generator ---
  Future<int> getNextSeqNum([DatabaseExecutor? executor]) async {
    final exec = executor ?? await database;
    final res = await exec.rawQuery('SELECT MAX(seq_num) as max_seq FROM sync_events');
    int maxSeq = res.first['max_seq'] as int? ?? 0;
    return maxSeq + 1;
  }

  // --- Record Sync Event ---
  Future<void> recordSyncEvent({
    required String entityType,
    required String entityId,
    required String operation,
    required Map<String, dynamic> payload,
    String? originDeviceId,
    Transaction? txn,
  }) async {
    final devId = (originDeviceId != null && originDeviceId.isNotEmpty)
        ? originDeviceId
        : DeviceIdentity.instance.deviceId;
    final nextSeq = await getNextSeqNum(txn);
    final event = SyncEvent(
      id: const Uuid().v4(),
      entityType: entityType,
      entityId: entityId,
      operation: operation,
      payload: payload,
      originDeviceId: devId,
      timestamp: DateTime.now().toUtc().millisecondsSinceEpoch,
      seqNum: nextSeq,
    );

    if (txn != null) {
      await txn.insert('sync_events', event.toMap());
    } else {
      final db = await database;
      await db.insert('sync_events', event.toMap());
    }
  }

  /// Records a compiled Focusy CourseVault JSON into `sync_events` so peers
  /// receive updated study vaults and quiz mastery status automatically over LAN.
  Future<void> recordCourseVaultSyncEvent({
    required String courseCode,
    required String jsonContent,
    required int updatedAtMs,
    String? deviceId,
  }) async {
    await recordSyncEvent(
      entityType: 'course_vault',
      entityId: VaultService.normalizeCode(courseCode),
      operation: 'update',
      payload: {
        'course_code': courseCode,
        'json_content': jsonContent,
        'updated_at': updatedAtMs,
      },
      originDeviceId: deviceId,
    );
  }

  /// Records a curated Timio Analytics Blueprint JSON into `sync_events` so peers
  /// receive updated zero-rebuild analytics dashboards automatically over LAN.
  Future<void> recordTimioBlueprintSyncEvent({
    required String editionId,
    required String jsonContent,
    required int updatedAtMs,
    String? deviceId,
  }) async {
    await recordSyncEvent(
      entityType: 'timio_analytics_blueprint',
      entityId: 'active_blueprint',
      operation: 'update',
      payload: {
        'edition_id': editionId,
        'json_content': jsonContent,
        'updated_at': updatedAtMs,
      },
      originDeviceId: deviceId,
    );
  }

  // =================== NOTAK (NOTES) ===================
  Future<List<NoteModel>> getAllNotes({bool includeDeleted = false}) async {
    final db = await database;
    final maps = await db.query(
      'notes',
      where: includeDeleted ? null : 'is_deleted = 0',
      orderBy: 'updated_at DESC',
    );
    return maps.map((m) => NoteModel.fromMap(m)).toList();
  }

  Future<NoteModel?> getNoteById(String id) async {
    final db = await database;
    final maps = await db.query('notes', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return NoteModel.fromMap(maps.first);
  }

  Future<void> upsertNote(NoteModel note, String deviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert(
        'notes',
        note.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await recordSyncEvent(
        entityType: 'note',
        entityId: note.id,
        operation: 'update',
        payload: note.toMap(),
        originDeviceId: deviceId,
        txn: txn,
      );
    });
    try {
      await AppStorage.instance.exportNoteToMarkdown(note);
    } catch (e) {
      debugPrint('Warning: Could not export note markdown: $e');
    }
  }

  Future<void> softDeleteNote(String id, String deviceId) async {
    final db = await database;
    final note = await getNoteById(id);
    if (note == null) return;

    final updated = note.copyWith(
      isDeleted: true,
      updatedAt: DateTime.now(),
    );

    await db.transaction((txn) async {
      await txn.update(
        'notes',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [id],
      );
      await recordSyncEvent(
        entityType: 'note',
        entityId: id,
        operation: 'delete',
        payload: updated.toMap(),
        originDeviceId: deviceId,
        txn: txn,
      );
    });
  }

  // =================== OKUM (TASKS) ===================
  Future<List<TaskModel>> getAllTasks({bool includeDeleted = false}) async {
    final db = await database;
    final maps = await db.query(
      'tasks',
      where: includeDeleted ? null : 'is_deleted = 0',
      orderBy: 'updated_at DESC',
    );
    final tasks = <TaskModel>[];
    for (final m in maps) {
      try {
        tasks.add(TaskModel.fromMap(m));
      } catch (e) {
        debugPrint('Skipping malformed task row (${m['id']}): $e');
      }
    }
    return tasks;
  }

  Future<TaskModel?> getTaskById(String id) async {
    final db = await database;
    final maps = await db.query('tasks', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return TaskModel.fromMap(maps.first);
  }

  Future<void> upsertTask(TaskModel task, String deviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert(
        'tasks',
        task.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await recordSyncEvent(
        entityType: 'task',
        entityId: task.id,
        operation: 'update',
        payload: task.toMap(),
        originDeviceId: deviceId,
        txn: txn,
      );
    });
    try {
      await AppStorage.instance.exportTaskToMarkdown(task);
    } catch (e) {
      debugPrint('Warning: Could not export task markdown: $e');
    }
  }

  Future<void> softDeleteTask(String id, String deviceId) async {
    final db = await database;
    final task = await getTaskById(id);
    if (task == null) return;

    final updated = task.copyWith(
      isDeleted: true,
      updatedAt: DateTime.now(),
    );

    await db.transaction((txn) async {
      await txn.update(
        'tasks',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [id],
      );
      await recordSyncEvent(
        entityType: 'task',
        entityId: id,
        operation: 'delete',
        payload: updated.toMap(),
        originDeviceId: deviceId,
        txn: txn,
      );
    });
  }

  // =================== ULWAZI (DOCUMENTS) ===================
  Future<List<DocumentModel>> getAllDocuments({bool includeDeleted = false}) async {
    final db = await database;
    final maps = await db.query(
      'documents',
      where: includeDeleted ? null : 'is_deleted = 0',
      orderBy: 'updated_at DESC',
    );
    return maps.map((m) => DocumentModel.fromMap(m)).toList();
  }

  Future<DocumentModel?> getDocumentById(String id) async {
    final db = await database;
    final maps = await db.query('documents', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return DocumentModel.fromMap(maps.first);
  }

  Future<void> upsertDocument(DocumentModel doc, String deviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert(
        'documents',
        doc.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await recordSyncEvent(
        entityType: 'document',
        entityId: doc.id,
        operation: 'update',
        payload: doc.toMap(),
        originDeviceId: deviceId,
        txn: txn,
      );
    });
  }

  Future<void> updateDocumentDownloadedStatus(String docId, bool isDownloaded) async {
    final db = await database;
    await db.update(
      'documents',
      {'is_downloaded': isDownloaded ? 1 : 0},
      where: 'id = ?',
      whereArgs: [docId],
    );
  }

  // =================== FEDERAL RESERVE: INFLOWS ===================
  Future<List<InflowItem>> getAllInflows() async {
    final db = await database;
    final maps = await db.query('inflows', where: 'is_deleted = 0', orderBy: 'date DESC');
    return maps.map((m) => InflowItem.fromMap(m)).toList();
  }

  Future<InflowItem?> getInflowById(String id) async {
    final db = await database;
    final maps = await db.query('inflows', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return InflowItem.fromMap(maps.first);
  }

  Future<void> insertInflow(InflowItem item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('inflows', item.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'inflow',
        entityId: item.id,
        operation: 'insert',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> updateInflow(InflowItem item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('inflows', item.toMap(), where: 'id = ?', whereArgs: [item.id]);
      await recordSyncEvent(
        entityType: 'inflow',
        entityId: item.id,
        operation: 'update',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> deleteInflow(String id, String originDeviceId) async {
    final item = await getInflowById(id);
    if (item == null) return;
    final deletedItem = item.copyWith(isDeleted: true, updatedAt: DateTime.now());
    await updateInflow(deletedItem, originDeviceId);
  }

  // =================== FEDERAL RESERVE: GROCERIES ===================
  Future<List<GroceryItem>> getAllGroceryItems() async {
    final db = await database;
    final maps = await db.query('grocery_items', where: 'is_deleted = 0', orderBy: 'is_bought ASC, created_at DESC');
    return maps.map((m) => GroceryItem.fromMap(m)).toList();
  }

  Future<GroceryItem?> getGroceryItemById(String id) async {
    final db = await database;
    final maps = await db.query('grocery_items', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return GroceryItem.fromMap(maps.first);
  }

  Future<void> insertGroceryItem(GroceryItem item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('grocery_items', item.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'grocery_item',
        entityId: item.id,
        operation: 'insert',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> updateGroceryItem(GroceryItem item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('grocery_items', item.toMap(), where: 'id = ?', whereArgs: [item.id]);
      await recordSyncEvent(
        entityType: 'grocery_item',
        entityId: item.id,
        operation: 'update',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> toggleGroceryBought(String id, bool isBought, double actualPrice, String originDeviceId) async {
    final item = await getGroceryItemById(id);
    if (item == null) return;
    final updated = item.copyWith(
      isBought: isBought,
      actualPrice: actualPrice > 0 ? actualPrice : item.estimatedPrice,
      updatedAt: DateTime.now(),
    );
    await updateGroceryItem(updated, originDeviceId);
  }

  Future<void> deleteGroceryItem(String id, String originDeviceId) async {
    final item = await getGroceryItemById(id);
    if (item == null) return;
    final deleted = item.copyWith(isDeleted: true, updatedAt: DateTime.now());
    await updateGroceryItem(deleted, originDeviceId);
  }

  // =================== FEDERAL RESERVE: DEBTORS ===================
  Future<List<Debtor>> getAllDebtors() async {
    final db = await database;
    final maps = await db.query('debtors', where: 'is_deleted = 0', orderBy: 'date_lent DESC');
    return maps.map((m) => Debtor.fromMap(m)).toList();
  }

  Future<Debtor?> getDebtorById(String id) async {
    final db = await database;
    final maps = await db.query('debtors', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return Debtor.fromMap(maps.first);
  }

  Future<List<DebtorPayment>> getPaymentsForDebtor(String debtorId) async {
    final db = await database;
    final maps = await db.query(
      'debtor_payments',
      where: 'debtor_id = ? AND is_deleted = 0',
      whereArgs: [debtorId],
      orderBy: 'payment_date DESC',
    );
    return maps.map((m) => DebtorPayment.fromMap(m)).toList();
  }

  Future<double> getDebtorPaidTotal(String debtorId) async {
    final payments = await getPaymentsForDebtor(debtorId);
    return payments.fold<double>(0.0, (double sum, p) => sum + p.amount);
  }

  Future<void> insertDebtor(Debtor item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('debtors', item.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'debtor',
        entityId: item.id,
        operation: 'insert',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> updateDebtor(Debtor item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('debtors', item.toMap(), where: 'id = ?', whereArgs: [item.id]);
      await recordSyncEvent(
        entityType: 'debtor',
        entityId: item.id,
        operation: 'update',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> deleteDebtor(String id, String originDeviceId) async {
    final item = await getDebtorById(id);
    if (item == null) return;
    final deleted = item.copyWith(isDeleted: true, updatedAt: DateTime.now());
    await updateDebtor(deleted, originDeviceId);
  }

  Future<void> insertDebtorPayment(DebtorPayment payment, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('debtor_payments', payment.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'debtor_payment',
        entityId: payment.id,
        operation: 'insert',
        payload: payment.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  // =================== FEDERAL RESERVE: DEBTS ===================
  Future<List<CreditorDebt>> getAllDebts() async {
    final db = await database;
    final maps = await db.query('debts', where: 'is_deleted = 0', orderBy: 'borrow_date DESC');
    return maps.map((m) => CreditorDebt.fromMap(m)).toList();
  }

  Future<CreditorDebt?> getDebtById(String id) async {
    final db = await database;
    final maps = await db.query('debts', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return CreditorDebt.fromMap(maps.first);
  }

  Future<List<DebtPayment>> getPaymentsForDebt(String debtId) async {
    final db = await database;
    final maps = await db.query(
      'debt_payments',
      where: 'debt_id = ? AND is_deleted = 0',
      whereArgs: [debtId],
      orderBy: 'payment_date DESC',
    );
    return maps.map((m) => DebtPayment.fromMap(m)).toList();
  }

  Future<double> getDebtPaidTotal(String debtId) async {
    final payments = await getPaymentsForDebt(debtId);
    return payments.fold<double>(0.0, (double sum, p) => sum + p.amount);
  }

  Future<void> insertDebt(CreditorDebt item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('debts', item.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'debt',
        entityId: item.id,
        operation: 'insert',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> updateDebt(CreditorDebt item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('debts', item.toMap(), where: 'id = ?', whereArgs: [item.id]);
      await recordSyncEvent(
        entityType: 'debt',
        entityId: item.id,
        operation: 'update',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> deleteDebt(String id, String originDeviceId) async {
    final item = await getDebtById(id);
    if (item == null) return;
    final deleted = item.copyWith(isDeleted: true, updatedAt: DateTime.now());
    await updateDebt(deleted, originDeviceId);
  }

  Future<void> insertDebtPayment(DebtPayment payment, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('debt_payments', payment.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'debt_payment',
        entityId: payment.id,
        operation: 'insert',
        payload: payment.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  // =================== FEDERAL RESERVE: WARDROBE ===================
  Future<List<WardrobeItem>> getAllWardrobeItems() async {
    final db = await database;
    final maps = await db.query('wardrobe_items', where: 'is_deleted = 0', orderBy: 'purchase_date DESC');
    return maps.map((m) => WardrobeItem.fromMap(m)).toList();
  }

  Future<WardrobeItem?> getWardrobeItemById(String id) async {
    final db = await database;
    final maps = await db.query('wardrobe_items', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return WardrobeItem.fromMap(maps.first);
  }

  Future<void> insertWardrobeItem(WardrobeItem item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('wardrobe_items', item.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'wardrobe_item',
        entityId: item.id,
        operation: 'insert',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> updateWardrobeItem(WardrobeItem item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('wardrobe_items', item.toMap(), where: 'id = ?', whereArgs: [item.id]);
      await recordSyncEvent(
        entityType: 'wardrobe_item',
        entityId: item.id,
        operation: 'update',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> incrementWardrobeWear(String id, String originDeviceId) async {
    final item = await getWardrobeItemById(id);
    if (item == null) return;
    final updated = item.copyWith(
      wearCount: item.wearCount + 1,
      updatedAt: DateTime.now(),
    );
    await updateWardrobeItem(updated, originDeviceId);
  }

  Future<void> deleteWardrobeItem(String id, String originDeviceId) async {
    final item = await getWardrobeItemById(id);
    if (item == null) return;
    final deleted = item.copyWith(isDeleted: true, updatedAt: DateTime.now());
    await updateWardrobeItem(deleted, originDeviceId);
  }

  // =================== FEDERAL RESERVE: WISHLIST ===================
  Future<List<WishlistItem>> getAllWishlistItems() async {
    final db = await database;
    final maps = await db.query('wishlist_items', where: 'is_deleted = 0', orderBy: 'cool_off_start DESC');
    return maps.map((m) => WishlistItem.fromMap(m)).toList();
  }

  Future<WishlistItem?> getWishlistItemById(String id) async {
    final db = await database;
    final maps = await db.query('wishlist_items', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return WishlistItem.fromMap(maps.first);
  }

  Future<void> insertWishlistItem(WishlistItem item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('wishlist_items', item.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'wishlist_item',
        entityId: item.id,
        operation: 'insert',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> updateWishlistItem(WishlistItem item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('wishlist_items', item.toMap(), where: 'id = ?', whereArgs: [item.id]);
      await recordSyncEvent(
        entityType: 'wishlist_item',
        entityId: item.id,
        operation: 'update',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> updateWishlistSavings(String id, double newSavedAmount, String originDeviceId) async {
    final item = await getWishlistItemById(id);
    if (item == null) return;
    final updated = item.copyWith(
      savedAmount: newSavedAmount,
      updatedAt: DateTime.now(),
    );
    await updateWishlistItem(updated, originDeviceId);
  }

  Future<void> deleteWishlistItem(String id, String originDeviceId) async {
    final item = await getWishlistItemById(id);
    if (item == null) return;
    final deleted = item.copyWith(isDeleted: true, updatedAt: DateTime.now());
    await updateWishlistItem(deleted, originDeviceId);
  }

  // =================== FEDERAL RESERVE: INVESTMENTS ===================
  Future<List<InvestmentAsset>> getAllInvestments() async {
    final db = await database;
    final maps = await db.query('investments', where: 'is_deleted = 0', orderBy: 'current_value DESC');
    return maps.map((m) => InvestmentAsset.fromMap(m)).toList();
  }

  Future<InvestmentAsset?> getInvestmentById(String id) async {
    final db = await database;
    final maps = await db.query('investments', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return InvestmentAsset.fromMap(maps.first);
  }

  Future<void> insertInvestment(InvestmentAsset item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('investments', item.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'investment',
        entityId: item.id,
        operation: 'insert',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> updateInvestment(InvestmentAsset item, String originDeviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('investments', item.toMap(), where: 'id = ?', whereArgs: [item.id]);
      await recordSyncEvent(
        entityType: 'investment',
        entityId: item.id,
        operation: 'update',
        payload: item.toMap(),
        originDeviceId: originDeviceId,
        txn: txn,
      );
    });
  }

  Future<void> updateInvestmentValuation(String id, double newValuation, String originDeviceId) async {
    final item = await getInvestmentById(id);
    if (item == null) return;
    final updated = item.copyWith(
      currentValue: newValuation,
      updatedAt: DateTime.now(),
    );
    await updateInvestment(updated, originDeviceId);
  }

  Future<void> deleteInvestment(String id, String originDeviceId) async {
    final item = await getInvestmentById(id);
    if (item == null) return;
    final deleted = item.copyWith(isDeleted: true, updatedAt: DateTime.now());
    await updateInvestment(deleted, originDeviceId);
  }

  // =================== FEDERAL RESERVE: NET WORTH SUMMARY ===================
  Future<NetWorthSummary> calculateNetWorth() async {
    final db = await database;

    // 1. Inflows
    final inflowRes = await db.rawQuery('SELECT SUM(amount) as total FROM inflows WHERE is_deleted = 0');
    final totalInflows = (inflowRes.first['total'] as num?)?.toDouble() ?? 0.0;

    // 2. Debtors (Money owed to me)
    final debtors = await getAllDebtors();
    double totalReceivables = 0.0;
    for (final d in debtors) {
      final paid = await getDebtorPaidTotal(d.id);
      final remaining = (d.totalLent - paid).clamp(0.0, double.infinity);
      totalReceivables += remaining;
    }

    // 3. Creditors / Debts (Money I owe)
    final debts = await getAllDebts();
    double totalLiabilities = 0.0;
    for (final d in debts) {
      final paid = await getDebtPaidTotal(d.id);
      final remaining = (d.totalBorrowed - paid).clamp(0.0, double.infinity);
      totalLiabilities += remaining;
    }

    // 4. Investments
    final investRes = await db.rawQuery('SELECT SUM(current_value) as total FROM investments WHERE is_deleted = 0');
    final totalInvestments = (investRes.first['total'] as num?)?.toDouble() ?? 0.0;

    return NetWorthSummary(
      totalInflows: totalInflows,
      totalReceivables: totalReceivables,
      totalLiabilities: totalLiabilities,
      totalInvestments: totalInvestments,
    );
  }

  // =================== SYNC JOURNAL OPERATIONS ===================
  Future<List<SyncEvent>> getEventsSince({int timestamp = 0, int limit = 200}) async {
    final db = await database;
    const orderBy = 'timestamp ASC, seq_num ASC, id ASC';
    final maps = await db.query(
      'sync_events',
      where: 'timestamp > ?',
      whereArgs: [timestamp],
      orderBy: orderBy,
      limit: limit,
    );
    final events = maps.map((m) => SyncEvent.fromMap(m)).toList();

    // The caller advances its watermark to the last timestamp it received and
    // then asks for 'timestamp > watermark'. If the page was cut in the middle of
    // a run of events sharing one timestamp, the remainder would be skipped
    // forever, so complete that run here.
    if (events.length >= limit && events.isNotEmpty) {
      final lastTs = events.last.timestamp;
      final seenIds = events.map((e) => e.id).toSet();
      final ties = await db.query(
        'sync_events',
        where: 'timestamp = ?',
        whereArgs: [lastTs],
        orderBy: orderBy,
      );
      for (final m in ties) {
        final e = SyncEvent.fromMap(m);
        if (seenIds.add(e.id)) events.add(e);
      }
    }
    return events;
  }

  Future<int> getLatestSyncTimestamp() async {
    final db = await database;
    final res = await db.rawQuery('SELECT MAX(timestamp) as max_ts FROM sync_events');
    return res.first['max_ts'] as int? ?? 0;
  }

  /// Ensures that all local notes, tasks, documents, financial entities, focus workbenches,
  /// courses, and housekeeping items have an entry in `sync_events`.
  Future<int> ensureSyncEventsForExistingEntities(String deviceId) async {
    final db = await database;
    int backfilled = 0;

    await db.transaction((txn) async {
      // Single indexed read to build O(1) lookup set instead of N*M unindexed table scans
      final existingRows = await txn.rawQuery(
        'SELECT DISTINCT entity_type, entity_id FROM sync_events',
      );
      final existingKeys = <String>{
        for (final r in existingRows) "${r['entity_type']}:${r['entity_id']}",
      };

      // Normalize legacy Ulwazi categories cleanly
      await txn.rawUpdate("UPDATE documents SET category = 'Slides' WHERE category = 'Course Slides'");
      await txn.rawUpdate("UPDATE documents SET category = 'Papers' WHERE category = 'Past Exams'");

      Future<void> backfill({
        required String table,
        required String entityType,
        required String defaultOp,
        required Map<String, dynamic> Function(Map<String, dynamic>) toPayload,
        bool Function(Map<String, dynamic>)? isDeletedFn,
      }) async {
        final rows = await txn.query(table);
        for (final row in rows) {
          final id = row['id']?.toString() ?? '';
          if (id.isEmpty || existingKeys.contains('$entityType:$id')) continue;
          try {
            final deleted = isDeletedFn != null && isDeletedFn(row);
            await recordSyncEvent(
              entityType: entityType,
              entityId: id,
              operation: deleted ? 'delete' : defaultOp,
              payload: toPayload(row),
              originDeviceId: deviceId,
              txn: txn,
            );
            existingKeys.add('$entityType:$id');
            backfilled++;
          } catch (e) {
            debugPrint('Backfill skipped malformed $table row ($id): $e');
          }
        }
      }

      await backfill(
        table: 'notes',
        entityType: 'note',
        defaultOp: 'update',
        toPayload: (r) => NoteModel.fromMap(r).toMap(),
        isDeletedFn: (r) => (r['is_deleted'] as int? ?? 0) == 1,
      );
      await backfill(
        table: 'tasks',
        entityType: 'task',
        defaultOp: 'update',
        toPayload: (r) => TaskModel.fromMap(r).toMap(),
        isDeletedFn: (r) => (r['is_deleted'] as int? ?? 0) == 1,
      );
      await backfill(
        table: 'documents',
        entityType: 'document',
        defaultOp: 'update',
        toPayload: (r) => DocumentModel.fromMap(r).toMap(),
      );
      await backfill(
        table: 'debtors',
        entityType: 'debtor',
        defaultOp: 'insert',
        toPayload: (r) => Debtor.fromMap(r).toMap(),
        isDeletedFn: (r) => (r['is_deleted'] as int? ?? 0) == 1,
      );
      await backfill(
        table: 'debtor_payments',
        entityType: 'debtor_payment',
        defaultOp: 'insert',
        toPayload: (r) => DebtorPayment.fromMap(r).toMap(),
        isDeletedFn: (r) => (r['is_deleted'] as int? ?? 0) == 1,
      );
      await backfill(
        table: 'debts',
        entityType: 'debt',
        defaultOp: 'insert',
        toPayload: (r) => CreditorDebt.fromMap(r).toMap(),
        isDeletedFn: (r) => (r['is_deleted'] as int? ?? 0) == 1,
      );
      await backfill(
        table: 'debt_payments',
        entityType: 'debt_payment',
        defaultOp: 'insert',
        toPayload: (r) => DebtPayment.fromMap(r).toMap(),
        isDeletedFn: (r) => (r['is_deleted'] as int? ?? 0) == 1,
      );
      await backfill(
        table: 'focus_tasks',
        entityType: 'focus_task',
        defaultOp: 'insert',
        toPayload: (r) => FocusTask.fromMap(r).toMap(),
        isDeletedFn: (r) => (r['is_deleted'] as int? ?? 0) == 1,
      );
      await backfill(
        table: 'focus_logs',
        entityType: 'focus_log',
        defaultOp: 'insert',
        toPayload: (r) => FocusLog.fromMap(r).toMap(),
      );
      await backfill(
        table: 'courses',
        entityType: 'course',
        defaultOp: 'insert',
        toPayload: (r) => CourseModel.fromMap(r).toMap(),
        isDeletedFn: (r) => (r['is_deleted'] as int? ?? 0) == 1,
      );
      await backfill(
        table: 'lecturers',
        entityType: 'lecturer',
        defaultOp: 'insert',
        toPayload: (r) => LecturerModel.fromMap(r).toMap(),
        isDeletedFn: (r) => (r['is_deleted'] as int? ?? 0) == 1,
      );
      await backfill(
        table: 'lecture_logs',
        entityType: 'lecture_log',
        defaultOp: 'insert',
        toPayload: (r) => LectureLog.fromMap(r).toMap(),
        isDeletedFn: (r) => (r['is_deleted'] as int? ?? 0) == 1,
      );
      await backfill(
        table: 'study_logs',
        entityType: 'study_log',
        defaultOp: 'insert',
        toPayload: (r) => StudyLog.fromMap(r).toMap(),
      );
      await backfill(
        table: 'print_jobs',
        entityType: 'print_job',
        defaultOp: 'insert',
        toPayload: (r) => PrintJob.fromMap(r).toMap(),
        isDeletedFn: (r) => (r['is_deleted'] as int? ?? 0) == 1,
      );
      await backfill(
        table: 'print_resources',
        entityType: 'print_resource',
        defaultOp: 'insert',
        toPayload: (r) => PrintResource.fromMap(r).toMap(),
        isDeletedFn: (r) => (r['is_deleted'] as int? ?? 0) == 1,
      );
      await backfill(
        table: 'print_withdrawals',
        entityType: 'print_withdrawal',
        defaultOp: 'insert',
        toPayload: (r) => PrintWithdrawal.fromMap(r).toMap(),
        isDeletedFn: (r) => (r['is_deleted'] as int? ?? 0) == 1,
      );
      await backfill(
        table: 'print_clients',
        entityType: 'print_client',
        defaultOp: 'insert',
        toPayload: (r) => PrintClient.fromMap(r).toMap(),
        isDeletedFn: (r) => (r['is_deleted'] as int? ?? 0) == 1,
      );
      await backfill(
        table: 'receipts',
        entityType: 'receipt',
        defaultOp: 'insert',
        toPayload: (r) => ReceiptModel.fromMap(r).toMap(),
        isDeletedFn: (r) => (r['is_deleted'] as int? ?? 0) == 1,
      );
      await backfill(
        table: 'timio_blocks',
        entityType: 'timio_block',
        defaultOp: 'insert',
        toPayload: (r) => TimioBlock.fromMap(r).toMap(),
        isDeletedFn: (r) => (r['is_deleted'] as int? ?? 0) == 1,
      );
    });

    if (backfilled > 0) {
      debugPrint('Sync journal backfilled $backfilled existing entities');
    }
    return backfilled;
  }

  /// Applies an incoming remote sync event using Last-Write-Wins (LWW) conflict resolution.
  Future<bool> applyRemoteEvent(SyncEvent event) async {
    final db = await database;
    
    // Save to our sync journal so we know we have seen this event
    await db.insert(
      'sync_events',
      event.toMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );

    switch (event.entityType) {
      case 'note':
        final local = await getNoteById(event.entityId);
        final remoteNote = NoteModel.fromMap(event.payload);
        if (local == null || remoteNote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
          await db.insert('notes', remoteNote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          try {
            await AppStorage.instance.exportNoteToMarkdown(remoteNote);
          } catch (e) {
            debugPrint('Warning: Could not export note markdown: $e');
          }
          return true;
        }
        break;

      case 'task':
        final local = await getTaskById(event.entityId);
        final remoteTask = TaskModel.fromMap(event.payload);
        if (local == null || remoteTask.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
          await db.insert('tasks', remoteTask.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          try {
            await AppStorage.instance.exportTaskToMarkdown(remoteTask);
          } catch (e) {
            debugPrint('Warning: Could not export task markdown: $e');
          }
          return true;
        }
        break;

      case 'document':
        final local = await getDocumentById(event.entityId);
        final remoteDoc = DocumentModel.fromMap(event.payload);
        final bool alreadyDownloaded = local?.isDownloaded ?? false;
        final mergedDoc = remoteDoc.copyWith(isDownloaded: alreadyDownloaded);
        if (local == null || remoteDoc.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
          await db.insert('documents', mergedDoc.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        }
        break;

      case 'inflow':
        final local = await getInflowById(event.entityId);
        final remote = InflowItem.fromMap(event.payload);
        if (local == null || remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
          await db.insert('inflows', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        }
        break;

      case 'grocery_item':
        final local = await getGroceryItemById(event.entityId);
        final remote = GroceryItem.fromMap(event.payload);
        if (local == null || remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
          await db.insert('grocery_items', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        }
        break;

      case 'debtor':
        final local = await getDebtorById(event.entityId);
        final remote = Debtor.fromMap(event.payload);
        if (local == null || remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
          await db.insert('debtors', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        }
        break;

      case 'debtor_payment':
        final maps = await db.query('debtor_payments', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = DebtorPayment.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('debtor_payments', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = DebtorPayment.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('debtor_payments', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'debt':
        final local = await getDebtById(event.entityId);
        final remote = CreditorDebt.fromMap(event.payload);
        if (local == null || remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
          await db.insert('debts', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        }
        break;

      case 'debt_payment':
        final maps = await db.query('debt_payments', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = DebtPayment.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('debt_payments', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = DebtPayment.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('debt_payments', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'wardrobe_item':
        final local = await getWardrobeItemById(event.entityId);
        final remote = WardrobeItem.fromMap(event.payload);
        if (local == null || remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
          await db.insert('wardrobe_items', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        }
        break;

      case 'wishlist_item':
        final local = await getWishlistItemById(event.entityId);
        final remote = WishlistItem.fromMap(event.payload);
        if (local == null || remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
          await db.insert('wishlist_items', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        }
        break;

      case 'investment':
        final local = await getInvestmentById(event.entityId);
        final remote = InvestmentAsset.fromMap(event.payload);
        if (local == null || remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
          await db.insert('investments', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        }
        break;

      case 'focus_task':
        final maps = await db.query('focus_tasks', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = FocusTask.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('focus_tasks', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = FocusTask.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('focus_tasks', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'focus_log':
        await db.insert('focus_logs', event.payload, conflictAlgorithm: ConflictAlgorithm.replace);
        return true;

      case 'course':
        final maps = await db.query('courses', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = CourseModel.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('courses', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = CourseModel.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('courses', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'lecturer':
        final maps = await db.query('lecturers', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = LecturerModel.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('lecturers', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = LecturerModel.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('lecturers', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'monthly_buy':
        final maps = await db.query('monthly_buys', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = MonthlyBuyItem.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('monthly_buys', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = MonthlyBuyItem.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('monthly_buys', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'grocery_trip':
        final maps = await db.query('grocery_trips', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = GroceryTrip.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('grocery_trips', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = GroceryTrip.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('grocery_trips', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'grocery_trip_item':
        final maps = await db.query('grocery_trip_items', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = GroceryTripItem.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('grocery_trip_items', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = GroceryTripItem.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('grocery_trip_items', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'income_season':
        final maps = await db.query('income_seasons', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = IncomeSeason.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('income_seasons', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = IncomeSeason.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('income_seasons', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'season_expense':
        final maps = await db.query('season_expenses', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = SeasonExpense.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('season_expenses', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = SeasonExpense.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('season_expenses', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'season_topup':
        final maps = await db.query('season_topups', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = SeasonTopUp.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('season_topups', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = SeasonTopUp.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('season_topups', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'lecture_log':
        final maps = await db.query('lecture_logs', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = LectureLog.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('lecture_logs', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = LectureLog.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('lecture_logs', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'study_log':
        await db.insert('study_logs', event.payload, conflictAlgorithm: ConflictAlgorithm.ignore);
        return true;

      case 'print_job':
        final maps = await db.query('print_jobs', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = PrintJob.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('print_jobs', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = PrintJob.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('print_jobs', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'print_resource':
        final maps = await db.query('print_resources', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = PrintResource.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('print_resources', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = PrintResource.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('print_resources', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'print_withdrawal':
        final maps = await db.query('print_withdrawals', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = PrintWithdrawal.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('print_withdrawals', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = PrintWithdrawal.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('print_withdrawals', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'print_client':
        final maps = await db.query('print_clients', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = PrintClient.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('print_clients', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = PrintClient.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('print_clients', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'receipt':
        final maps = await db.query('receipts', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = ReceiptModel.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('receipts', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = ReceiptModel.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('receipts', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'timio_block':
        final maps = await db.query('timio_blocks', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = TimioBlock.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('timio_blocks', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = TimioBlock.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('timio_blocks', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'faith_verse':
        final maps = await db.query('faith_verses', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = FaithVerse.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('faith_verses', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = FaithVerse.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('faith_verses', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'course_vault':
        return await VaultService.instance.applyRemoteVaultPayload(event.payload);

      case 'timio_analytics_blueprint':
        return await TimioAnalyticsService.instance
            .applyRemoteBlueprintPayload(event.payload);

      case 'app_review':
        final maps = await db.query('app_reviews', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = AppReviewModel.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('app_reviews', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = AppReviewModel.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('app_reviews', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;

      case 'focusy_quiz':
        final maps = await db.query('focusy_quizzes', where: 'id = ?', whereArgs: [event.entityId]);
        final remote = FocusyQuizSet.fromMap(event.payload);
        if (maps.isEmpty) {
          await db.insert('focusy_quizzes', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
          return true;
        } else {
          final local = FocusyQuizSet.fromMap(maps.first);
          if (remote.updatedAt.millisecondsSinceEpoch >= local.updatedAt.millisecondsSinceEpoch) {
            await db.insert('focusy_quizzes', remote.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
            return true;
          }
        }
        break;
    }

    return false;
  }

  // =================== MSHARE TRANSFERS ===================
  Future<void> saveTransfer(TransferItem item) async {
    final db = await database;
    await db.insert(
      'transfers',
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<TransferItem>> getRecentTransfers({int limit = 20}) async {
    final db = await database;
    final maps = await db.query(
      'transfers',
      orderBy: 'timestamp DESC',
      limit: limit,
    );
    return maps.map((m) => TransferItem.fromMap(m)).toList();
  }

  Future<void> deleteTransfer(String id) async {
    final db = await database;
    await db.delete(
      'transfers',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // =================== SEASONS (FEDERAL RESERVE PILLAR 1) ===================
  Future<IncomeSeason?> getActiveSeason() async {
    final db = await database;
    final res = await db.query(
      'income_seasons',
      where: 'is_active = 1 AND is_deleted = 0',
      orderBy: 'created_at DESC',
      limit: 1,
    );
    if (res.isEmpty) return null;
    return IncomeSeason.fromMap(res.first);
  }

  Future<List<IncomeSeason>> getAllSeasons() async {
    final db = await database;
    final res = await db.query(
      'income_seasons',
      where: 'is_deleted = 0',
      orderBy: 'created_at DESC',
    );
    return res.map((m) => IncomeSeason.fromMap(m)).toList();
  }

  Future<void> insertSeason(IncomeSeason season, [String? originDeviceId]) async {
    final db = await database;
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      // Deactivate any existing active season
      await txn.update(
        'income_seasons',
        {'is_active': 0, 'updated_at': DateTime.now().millisecondsSinceEpoch},
        where: 'is_active = 1',
      );
      await txn.insert('income_seasons', season.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'income_season',
        entityId: season.id,
        operation: 'insert',
        payload: season.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<void> updateSeason(IncomeSeason season, [String? originDeviceId]) async {
    final db = await database;
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      await txn.update(
        'income_seasons',
        season.toMap(),
        where: 'id = ?',
        whereArgs: [season.id],
      );
      await recordSyncEvent(
        entityType: 'income_season',
        entityId: season.id,
        operation: 'update',
        payload: season.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<void> closeSeason(String seasonId, [String? originDeviceId]) async {
    final db = await database;
    final now = DateTime.now();
    final res = await db.query('income_seasons', where: 'id = ?', whereArgs: [seasonId]);
    if (res.isEmpty) return;
    final season = IncomeSeason.fromMap(res.first);
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    final updated = IncomeSeason(
      id: season.id,
      title: season.title,
      startingBalance: season.startingBalance,
      currentBalance: season.currentBalance,
      startDate: season.startDate,
      endDate: now,
      isActive: false,
      notes: season.notes,
      createdAt: season.createdAt,
      updatedAt: now,
      isDeleted: season.isDeleted,
    );
    await db.transaction((txn) async {
      await txn.update(
        'income_seasons',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [seasonId],
      );
      await recordSyncEvent(
        entityType: 'income_season',
        entityId: seasonId,
        operation: 'update',
        payload: updated.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<void> insertSeasonExpense(SeasonExpense expense, [String? originDeviceId]) async {
    final db = await database;
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      await txn.insert('season_expenses', expense.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      // Deduct from season current balance
      await txn.rawUpdate(
        'UPDATE income_seasons SET current_balance = current_balance - ?, updated_at = ? WHERE id = ?',
        [expense.amount, DateTime.now().millisecondsSinceEpoch, expense.seasonId],
      );
      await recordSyncEvent(
        entityType: 'season_expense',
        entityId: expense.id,
        operation: 'insert',
        payload: expense.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<List<SeasonExpense>> getSeasonExpenses(String seasonId) async {
    final db = await database;
    final res = await db.query(
      'season_expenses',
      where: 'season_id = ? AND is_deleted = 0',
      whereArgs: [seasonId],
      orderBy: 'date DESC',
    );
    return res.map((m) => SeasonExpense.fromMap(m)).toList();
  }

  Future<void> deleteSeasonExpense(String expenseId, String seasonId, double amount, [String? originDeviceId]) async {
    final db = await database;
    final now = DateTime.now();
    final res = await db.query('season_expenses', where: 'id = ?', whereArgs: [expenseId]);
    if (res.isEmpty) return;
    final expense = SeasonExpense.fromMap(res.first);
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      await txn.update(
        'season_expenses',
        {'is_deleted': 1, 'updated_at': now.millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: [expenseId],
      );
      // Restore balance
      await txn.rawUpdate(
        'UPDATE income_seasons SET current_balance = current_balance + ?, updated_at = ? WHERE id = ?',
        [amount, now.millisecondsSinceEpoch, seasonId],
      );
      await recordSyncEvent(
        entityType: 'season_expense',
        entityId: expenseId,
        operation: 'delete',
        payload: {...expense.toMap(), 'is_deleted': 1, 'updated_at': now.millisecondsSinceEpoch},
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<void> insertSeasonTopUp(SeasonTopUp topUp, [String? originDeviceId]) async {
    final db = await database;
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      await txn.insert('season_topups', topUp.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      // Add to season current balance
      await txn.rawUpdate(
        'UPDATE income_seasons SET current_balance = current_balance + ?, updated_at = ? WHERE id = ?',
        [topUp.amount, DateTime.now().millisecondsSinceEpoch, topUp.seasonId],
      );
      await recordSyncEvent(
        entityType: 'season_topup',
        entityId: topUp.id,
        operation: 'insert',
        payload: topUp.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<List<SeasonTopUp>> getSeasonTopUps(String seasonId) async {
    final db = await database;
    final res = await db.query(
      'season_topups',
      where: 'season_id = ? AND is_deleted = 0',
      whereArgs: [seasonId],
      orderBy: 'date DESC',
    );
    return res.map((m) => SeasonTopUp.fromMap(m)).toList();
  }

  // =================== GROCERY TRIPS (FEDERAL RESERVE PILLAR 2) ===================
  Future<GroceryTrip?> getActiveGroceryTrip() async {
    final db = await database;
    final res = await db.query(
      'grocery_trips',
      where: 'is_completed = 0 AND is_deleted = 0',
      orderBy: 'date DESC',
      limit: 1,
    );
    if (res.isEmpty) return null;
    return GroceryTrip.fromMap(res.first);
  }

  Future<List<GroceryTrip>> getGroceryTrips({bool onlyCompleted = false}) async {
    final db = await database;
    final where = onlyCompleted ? 'is_completed = 1 AND is_deleted = 0' : 'is_deleted = 0';
    final res = await db.query(
      'grocery_trips',
      where: where,
      orderBy: 'date DESC',
    );
    return res.map((m) => GroceryTrip.fromMap(m)).toList();
  }

  Future<void> insertGroceryTrip(GroceryTrip trip, [String? originDeviceId]) async {
    final db = await database;
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      await txn.insert('grocery_trips', trip.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'grocery_trip',
        entityId: trip.id,
        operation: 'insert',
        payload: trip.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<void> updateGroceryTrip(GroceryTrip trip, [String? originDeviceId]) async {
    final db = await database;
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      await txn.update('grocery_trips', trip.toMap(), where: 'id = ?', whereArgs: [trip.id]);
      await recordSyncEvent(
        entityType: 'grocery_trip',
        entityId: trip.id,
        operation: 'update',
        payload: trip.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<void> completeGroceryTrip(String tripId, double finalTotal, [String? originDeviceId]) async {
    final db = await database;
    final now = DateTime.now();
    final res = await db.query('grocery_trips', where: 'id = ?', whereArgs: [tripId]);
    if (res.isEmpty) return;
    final trip = GroceryTrip.fromMap(res.first);
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;

    final updated = GroceryTrip(
      id: trip.id,
      storeName: trip.storeName,
      date: trip.date,
      totalAmount: finalTotal,
      budgetLimit: trip.budgetLimit,
      isCompleted: true,
      createdAt: trip.createdAt,
      updatedAt: now,
      isDeleted: trip.isDeleted,
    );

    await db.transaction((txn) async {
      await txn.update(
        'grocery_trips',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [tripId],
      );
      await recordSyncEvent(
        entityType: 'grocery_trip',
        entityId: tripId,
        operation: 'update',
        payload: updated.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<List<GroceryTripItem>> getGroceryTripItems(String tripId) async {
    final db = await database;
    final res = await db.query(
      'grocery_trip_items',
      where: 'trip_id = ? AND is_deleted = 0',
      whereArgs: [tripId],
      orderBy: 'is_in_cart ASC, created_at ASC',
    );
    return res.map((m) => GroceryTripItem.fromMap(m)).toList();
  }

  Future<void> insertGroceryTripItem(GroceryTripItem item, [String? originDeviceId]) async {
    final db = await database;
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      await txn.insert('grocery_trip_items', item.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'grocery_trip_item',
        entityId: item.id,
        operation: 'insert',
        payload: item.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<void> updateGroceryTripItem(GroceryTripItem item, [String? originDeviceId]) async {
    final db = await database;
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      await txn.update('grocery_trip_items', item.toMap(), where: 'id = ?', whereArgs: [item.id]);
      await recordSyncEvent(
        entityType: 'grocery_trip_item',
        entityId: item.id,
        operation: 'update',
        payload: item.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<void> toggleGroceryTripItemCart(String itemId, bool isInCart, [String? originDeviceId]) async {
    final db = await database;
    final now = DateTime.now();
    final res = await db.query('grocery_trip_items', where: 'id = ?', whereArgs: [itemId]);
    if (res.isEmpty) return;
    final item = GroceryTripItem.fromMap(res.first);
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;

    final updated = GroceryTripItem(
      id: item.id,
      tripId: item.tripId,
      name: item.name,
      quantity: item.quantity,
      unitPrice: item.unitPrice,
      isInCart: isInCart,
      category: item.category,
      createdAt: item.createdAt,
      updatedAt: now,
      isDeleted: item.isDeleted,
    );

    await db.transaction((txn) async {
      await txn.update(
        'grocery_trip_items',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [itemId],
      );
      await recordSyncEvent(
        entityType: 'grocery_trip_item',
        entityId: itemId,
        operation: 'update',
        payload: updated.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<void> deleteGroceryTripItem(String itemId, [String? originDeviceId]) async {
    final db = await database;
    final now = DateTime.now();
    final res = await db.query('grocery_trip_items', where: 'id = ?', whereArgs: [itemId]);
    if (res.isEmpty) return;
    final item = GroceryTripItem.fromMap(res.first);
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;

    await db.transaction((txn) async {
      await txn.update(
        'grocery_trip_items',
        {'is_deleted': 1, 'updated_at': now.millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: [itemId],
      );
      await recordSyncEvent(
        entityType: 'grocery_trip_item',
        entityId: itemId,
        operation: 'delete',
        payload: {...item.toMap(), 'is_deleted': 1, 'updated_at': now.millisecondsSinceEpoch},
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<String> duplicateGroceryTrip(String sourceTripId, String newStoreName, [String? originDeviceId]) async {
    const uuid = Uuid();
    final newTripId = uuid.v4();
    final now = DateTime.now();
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    final newTrip = GroceryTrip(
      id: newTripId,
      storeName: newStoreName,
      date: now,
      totalAmount: 0.0,
      budgetLimit: 0.0,
      createdAt: now,
      updatedAt: now,
    );
    await insertGroceryTrip(newTrip, devId);

    final items = await getGroceryTripItems(sourceTripId);
    for (final it in items) {
      final newItem = GroceryTripItem(
        id: uuid.v4(),
        tripId: newTripId,
        name: it.name,
        quantity: it.quantity,
        unitPrice: it.unitPrice,
        isInCart: false,
        category: it.category,
        createdAt: now,
        updatedAt: now,
      );
      await insertGroceryTripItem(newItem, devId);
    }
    return newTripId;
  }

  // =================== MONTHLY BUYS (FEDERAL RESERVE PILLAR 3) ===================
  Future<List<MonthlyBuyItem>> getMonthlyBuys(String monthKey) async {
    final db = await database;
    final res = await db.query(
      'monthly_buys',
      where: 'month_key = ? AND is_deleted = 0',
      whereArgs: [monthKey],
      orderBy: 'is_bought ASC, created_at ASC',
    );
    return res.map((m) => MonthlyBuyItem.fromMap(m)).toList();
  }

  Future<void> insertMonthlyBuyItem(MonthlyBuyItem item, [String? originDeviceId]) async {
    final db = await database;
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      await txn.insert('monthly_buys', item.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'monthly_buy',
        entityId: item.id,
        operation: 'insert',
        payload: item.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<void> toggleMonthlyBuyBought(String itemId, bool isBought, [String? originDeviceId]) async {
    final db = await database;
    final now = DateTime.now();
    final res = await db.query('monthly_buys', where: 'id = ?', whereArgs: [itemId]);
    if (res.isEmpty) return;
    final item = MonthlyBuyItem.fromMap(res.first);
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;

    final updated = MonthlyBuyItem(
      id: item.id,
      monthKey: item.monthKey,
      name: item.name,
      estimatedPrice: item.estimatedPrice,
      isBought: isBought,
      boughtDate: isBought ? now : null,
      notes: item.notes,
      createdAt: item.createdAt,
      updatedAt: now,
      isDeleted: item.isDeleted,
    );

    await db.transaction((txn) async {
      await txn.update(
        'monthly_buys',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [itemId],
      );
      await recordSyncEvent(
        entityType: 'monthly_buy',
        entityId: itemId,
        operation: 'update',
        payload: updated.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<void> deleteMonthlyBuyItem(String itemId, [String? originDeviceId]) async {
    final db = await database;
    final now = DateTime.now();
    final res = await db.query('monthly_buys', where: 'id = ?', whereArgs: [itemId]);
    if (res.isEmpty) return;
    final item = MonthlyBuyItem.fromMap(res.first);
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;

    await db.transaction((txn) async {
      await txn.update(
        'monthly_buys',
        {'is_deleted': 1, 'updated_at': now.millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: [itemId],
      );
      await recordSyncEvent(
        entityType: 'monthly_buy',
        entityId: itemId,
        operation: 'delete',
        payload: {...item.toMap(), 'is_deleted': 1, 'updated_at': now.millisecondsSinceEpoch},
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<int> carryOverUnboughtToNextMonth(String fromMonthKey, String toMonthKey, [String? originDeviceId]) async {
    const uuid = Uuid();
    final items = await getMonthlyBuys(fromMonthKey);
    final unbought = items.where((i) => !i.isBought).toList();
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    for (final it in unbought) {
      final newItem = it.copyWithMonth(toMonthKey);
      final newItemWithId = MonthlyBuyItem(
        id: uuid.v4(),
        monthKey: newItem.monthKey,
        name: newItem.name,
        estimatedPrice: newItem.estimatedPrice,
        isBought: newItem.isBought,
        boughtDate: newItem.boughtDate,
        notes: newItem.notes,
        createdAt: newItem.createdAt,
        updatedAt: newItem.updatedAt,
        isDeleted: false,
      );
      await insertMonthlyBuyItem(newItemWithId, devId);
    }
    return unbought.length;
  }

  // =================== FOCUS TASKS & LOGS (GNRESEARCH FOCUS ROOM) ===================
  Future<List<FocusTask>> getFocusTasks({bool? onlyActive}) async {
    final db = await database;
    String? where = 'is_deleted = 0';
    if (onlyActive != null) {
      where += onlyActive ? " AND status = 'in_progress'" : " AND status = 'completed'";
    }
    final res = await db.query(
      'focus_tasks',
      where: where,
      orderBy: 'updated_at DESC',
    );
    return res.map((m) => FocusTask.fromMap(m)).toList();
  }

  Future<FocusTask?> getFocusTaskById(String id) async {
    final db = await database;
    final res = await db.query('focus_tasks', where: 'id = ? AND is_deleted = 0', whereArgs: [id]);
    if (res.isEmpty) return null;
    return FocusTask.fromMap(res.first);
  }

  Future<void> insertFocusTask(FocusTask task, [String? originDeviceId]) async {
    final db = await database;
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      await txn.insert('focus_tasks', task.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'focus_task',
        entityId: task.id,
        operation: 'insert',
        payload: task.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<void> updateFocusTask(FocusTask task, [String? originDeviceId]) async {
    final db = await database;
    task.updatedAt = DateTime.now();
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      await txn.update('focus_tasks', task.toMap(), where: 'id = ?', whereArgs: [task.id]);
      await txn.update(
        'tasks',
        {
          'doc_content': task.docContent,
          'satisfaction_percent': task.satisfactionPercent,
          'updated_at': task.updatedAt.millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [task.id],
      );
      await recordSyncEvent(
        entityType: 'focus_task',
        entityId: task.id,
        operation: 'update',
        payload: task.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<void> deleteFocusTask(String id, [String? originDeviceId]) async {
    final db = await database;
    final now = DateTime.now();
    final res = await db.query('focus_tasks', where: 'id = ?', whereArgs: [id]);
    if (res.isEmpty) return;
    final task = FocusTask.fromMap(res.first);
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    final payload = {
      ...task.toMap(),
      'is_deleted': 1,
      'updated_at': now.millisecondsSinceEpoch,
    };
    await db.transaction((txn) async {
      await txn.update(
        'focus_tasks',
        {'is_deleted': 1, 'updated_at': now.millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: [id],
      );
      await recordSyncEvent(
        entityType: 'focus_task',
        entityId: id,
        operation: 'delete',
        payload: payload,
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<void> insertFocusLog(FocusLog log, [String? originDeviceId]) async {
    final db = await database;
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      await txn.insert('focus_logs', log.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'focus_log',
        entityId: log.id,
        operation: 'insert',
        payload: log.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<List<FocusLog>> getFocusLogs(String taskId) async {
    final db = await database;
    final res = await db.query(
      'focus_logs',
      where: 'task_id = ?',
      whereArgs: [taskId],
      orderBy: 'timestamp ASC',
    );
    return res.map((m) => FocusLog.fromMap(m)).toList();
  }

  // =================== COURSES & LECTURERS (HOUSEKEEPING) ===================
  Future<List<CourseModel>> getAllCourses({bool includeDeleted = false, bool? onlyActive}) async {
    final db = await database;
    String? where = includeDeleted ? null : 'is_deleted = 0';
    if (onlyActive != null) {
      final activeClause = onlyActive ? 'is_active = 1' : 'is_active = 0';
      where = (where == null) ? activeClause : '$where AND $activeClause';
    }
    final res = await db.query(
      'courses',
      where: where,
      orderBy: 'code ASC',
    );
    return res.map((m) => CourseModel.fromMap(m)).toList();
  }

  Future<void> setCourseActiveStatus(String id, bool isActive, [String? originDeviceId]) async {
    final db = await database;
    final res = await db.query('courses', where: 'id = ?', whereArgs: [id]);
    if (res.isEmpty) return;
    final course = CourseModel.fromMap(res.first).copyWith(
      isActive: isActive,
      updatedAt: DateTime.now(),
    );
    await updateCourse(course, originDeviceId);
  }

  Future<CourseModel?> getCourseById(String id) async {
    final db = await database;
    final res = await db.query('courses', where: 'id = ? AND is_deleted = 0', whereArgs: [id]);
    if (res.isEmpty) return null;
    return CourseModel.fromMap(res.first);
  }

  Future<CourseModel?> getCourseByCode(String code) async {
    final db = await database;
    final norm = code.trim().toUpperCase();
    final res = await db.query('courses', where: 'UPPER(code) = ? AND is_deleted = 0', whereArgs: [norm]);
    if (res.isEmpty) return null;
    return CourseModel.fromMap(res.first);
  }

  Future<void> insertCourse(CourseModel course, [String? originDeviceId]) async {
    final db = await database;
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      await txn.insert('courses', course.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'course',
        entityId: course.id,
        operation: 'insert',
        payload: course.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<void> updateCourse(CourseModel course, [String? originDeviceId]) async {
    final db = await database;
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      await txn.update(
        'courses',
        course.toMap(),
        where: 'id = ?',
        whereArgs: [course.id],
      );
      await recordSyncEvent(
        entityType: 'course',
        entityId: course.id,
        operation: 'update',
        payload: course.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<void> deleteCourse(String id, [String? originDeviceId]) async {
    final db = await database;
    final now = DateTime.now();
    final res = await db.query('courses', where: 'id = ?', whereArgs: [id]);
    if (res.isEmpty) return;
    final course = CourseModel.fromMap(res.first);
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;

    await db.transaction((txn) async {
      await txn.update('courses', {'is_deleted': 1, 'updated_at': now.millisecondsSinceEpoch}, where: 'id = ?', whereArgs: [id]);
      await txn.update('lecturers', {'is_deleted': 1, 'updated_at': now.millisecondsSinceEpoch}, where: 'course_id = ?', whereArgs: [id]);

      await recordSyncEvent(
        entityType: 'course',
        entityId: id,
        operation: 'delete',
        payload: {...course.toMap(), 'is_deleted': 1, 'updated_at': now.millisecondsSinceEpoch},
        originDeviceId: devId,
        txn: txn,
      );

      final lecturerRows = await txn.query('lecturers', where: 'course_id = ?', whereArgs: [id]);
      for (final lRow in lecturerRows) {
        final lecturer = LecturerModel.fromMap(lRow);
        await recordSyncEvent(
          entityType: 'lecturer',
          entityId: lecturer.id,
          operation: 'delete',
          payload: {...lecturer.toMap(), 'is_deleted': 1, 'updated_at': now.millisecondsSinceEpoch},
          originDeviceId: devId,
          txn: txn,
        );
      }
    });
  }

  Future<List<LecturerModel>> getLecturersForCourse(String courseId, {bool includeDeleted = false}) async {
    final db = await database;
    final res = await db.query(
      'lecturers',
      where: includeDeleted ? 'course_id = ?' : 'course_id = ? AND is_deleted = 0',
      whereArgs: [courseId],
      orderBy: 'name ASC',
    );
    return res.map((m) => LecturerModel.fromMap(m)).toList();
  }

  Future<List<LecturerModel>> getAllLecturers({bool includeDeleted = false}) async {
    final db = await database;
    final res = await db.query(
      'lecturers',
      where: includeDeleted ? null : 'is_deleted = 0',
      orderBy: 'name ASC',
    );
    return res.map((m) => LecturerModel.fromMap(m)).toList();
  }

  Future<void> insertLecturer(LecturerModel lecturer, [String? originDeviceId]) async {
    final db = await database;
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      await txn.insert('lecturers', lecturer.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'lecturer',
        entityId: lecturer.id,
        operation: 'insert',
        payload: lecturer.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<void> updateLecturer(LecturerModel lecturer, [String? originDeviceId]) async {
    final db = await database;
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      await txn.update(
        'lecturers',
        lecturer.toMap(),
        where: 'id = ?',
        whereArgs: [lecturer.id],
      );
      await recordSyncEvent(
        entityType: 'lecturer',
        entityId: lecturer.id,
        operation: 'update',
        payload: lecturer.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<void> deleteLecturer(String id, [String? originDeviceId]) async {
    final db = await database;
    final now = DateTime.now();
    final res = await db.query('lecturers', where: 'id = ?', whereArgs: [id]);
    if (res.isEmpty) return;
    final lecturer = LecturerModel.fromMap(res.first);
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;

    await db.transaction((txn) async {
      await txn.update('lecturers', {'is_deleted': 1, 'updated_at': now.millisecondsSinceEpoch}, where: 'id = ?', whereArgs: [id]);
      await recordSyncEvent(
        entityType: 'lecturer',
        entityId: id,
        operation: 'delete',
        payload: {...lecturer.toMap(), 'is_deleted': 1, 'updated_at': now.millisecondsSinceEpoch},
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  // =================== LTRACK (LECTURE TRACKER) ===================
  Future<List<LectureLog>> getAllLectureLogs({String? courseCode, bool includeDeleted = false}) async {
    final db = await database;
    String? where = includeDeleted ? null : 'is_deleted = 0';
    List<dynamic>? whereArgs;
    if (courseCode != null && courseCode.isNotEmpty && courseCode != 'All') {
      final norm = courseCode.trim().toUpperCase();
      where = (where == null) ? 'UPPER(course_code) = ?' : '$where AND UPPER(course_code) = ?';
      whereArgs = [norm];
    }
    final res = await db.query(
      'lecture_logs',
      where: where,
      whereArgs: whereArgs,
      orderBy: 'lecture_date DESC',
    );
    return res.map((m) => LectureLog.fromMap(m)).toList();
  }

  Future<LectureLog?> getLectureLogById(String id) async {
    final db = await database;
    final res = await db.query('lecture_logs', where: 'id = ? AND is_deleted = 0', whereArgs: [id]);
    if (res.isEmpty) return null;
    return LectureLog.fromMap(res.first);
  }

  Future<void> insertLectureLog(LectureLog log, [String? originDeviceId]) async {
    final db = await database;
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      await txn.insert('lecture_logs', log.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'lecture_log',
        entityId: log.id,
        operation: 'insert',
        payload: log.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<void> updateLectureLog(LectureLog log, [String? originDeviceId]) async {
    final db = await database;
    log.updatedAt = DateTime.now();
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      await txn.update('lecture_logs', log.toMap(), where: 'id = ?', whereArgs: [log.id]);
      await recordSyncEvent(
        entityType: 'lecture_log',
        entityId: log.id,
        operation: 'update',
        payload: log.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  Future<void> deleteLectureLog(String id, [String? originDeviceId]) async {
    final db = await database;
    final now = DateTime.now();
    final res = await db.query('lecture_logs', where: 'id = ?', whereArgs: [id]);
    if (res.isEmpty) return;
    final log = LectureLog.fromMap(res.first);
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      await txn.update('lecture_logs', {'is_deleted': 1, 'updated_at': now.millisecondsSinceEpoch}, where: 'id = ?', whereArgs: [id]);
      await recordSyncEvent(
        entityType: 'lecture_log',
        entityId: id,
        operation: 'delete',
        payload: {...log.toMap(), 'is_deleted': 1, 'updated_at': now.millisecondsSinceEpoch},
        originDeviceId: devId,
        txn: txn,
      );
    });
  }

  // =================== STRACK (STUDY SESSIONS: DAY VS NIGHT) ===================
  static final Map<String, DateTime> _studyDebounce = {};

  Future<bool> recordStudySession(DocumentModel doc, [String? originDeviceId]) async {
    final now = DateTime.now();
    final lastTime = _studyDebounce[doc.id];
    if (lastTime != null && now.difference(lastTime).inSeconds < 30) {
      return false; // Debounce rapid repeated taps within 30 seconds
    }
    _studyDebounce[doc.id] = now;

    final hour = now.hour;
    // Day Study: 06:00 to 17:59 (6am - 6pm), Night Study: 18:00 to 05:59 (6pm - 6am)
    final sessionType = (hour >= 6 && hour < 18) ? 'day' : 'night';

    final log = StudyLog(
      id: const Uuid().v4(),
      documentId: doc.id,
      docTitle: doc.title,
      courseCode: doc.courseCode.isNotEmpty ? doc.courseCode : 'GENERAL',
      timestamp: now,
      sessionType: sessionType,
      createdAt: now,
    );

    final db = await database;
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      await txn.insert('study_logs', log.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'study_log',
        entityId: log.id,
        operation: 'insert',
        payload: log.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
    TimioAnalyticsService.instance.logAppActivity(
      tool: 'ulwazi',
      action: 'doc_open',
      courseCode: log.courseCode,
      targetId: doc.id,
      targetTitle: doc.title,
    );
    return true;
  }

  DateTime? _lastFocusRoomOpenAt;

  @visibleForTesting
  void resetFocusRoomOpenDebounceForTesting() {
    _lastFocusRoomOpenAt = null;
  }

  /// Logs a Focus Room open event into the existing `study_logs` table
  /// (`session_type = 'focus_room'`) with 60s debounce and automatic P2P sync.
  Future<bool> recordFocusRoomOpen({
    String? courseCode,
    String? originDeviceId,
    bool bypassDebounce = false,
  }) async {
    final now = DateTime.now();
    if (!bypassDebounce &&
        _lastFocusRoomOpenAt != null &&
        now.difference(_lastFocusRoomOpenAt!).inSeconds < 60) {
      return false;
    }
    _lastFocusRoomOpenAt = now;

    final cleanCourse = (courseCode ?? '').trim().toUpperCase();
    final log = StudyLog(
      id: const Uuid().v4(),
      documentId: 'focus_room_open',
      docTitle: cleanCourse.isNotEmpty
          ? 'Focus Room · $cleanCourse'
          : 'Focus Room Session',
      courseCode: cleanCourse.isNotEmpty ? cleanCourse : 'FOCUS_ROOM',
      timestamp: now,
      sessionType: StudyLog.focusRoomSessionType,
      createdAt: now,
    );

    final db = await database;
    final devId = originDeviceId ?? DeviceIdentity.instance.deviceId;
    await db.transaction((txn) async {
      await txn.insert(
        'study_logs',
        log.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await recordSyncEvent(
        entityType: 'study_log',
        entityId: log.id,
        operation: 'insert',
        payload: log.toMap(),
        originDeviceId: devId,
        txn: txn,
      );
    });
    TimioAnalyticsService.instance.logAppActivity(
      tool: 'focus_room',
      action: cleanCourse.isNotEmpty ? 'course_enter' : 'open',
      courseCode: cleanCourse.isNotEmpty ? cleanCourse : null,
      targetId: cleanCourse.isNotEmpty ? cleanCourse : 'lobby',
      targetTitle: log.docTitle,
    );
    return true;
  }

  Future<List<StudyLog>> getAllStudyLogs({DateTime? since, String? courseCode}) async {
    final db = await database;
    String? where = 'is_deleted = 0';
    List<dynamic> whereArgs = [];
    if (since != null) {
      where += ' AND timestamp >= ?';
      whereArgs.add(since.millisecondsSinceEpoch);
    }
    if (courseCode != null && courseCode.isNotEmpty && courseCode != 'All') {
      where += ' AND UPPER(course_code) = ?';
      whereArgs.add(courseCode.trim().toUpperCase());
    }
    final res = await db.query(
      'study_logs',
      where: where,
      whereArgs: whereArgs.isNotEmpty ? whereArgs : null,
      orderBy: 'timestamp DESC',
    );
    return res.map((m) => StudyLog.fromMap(m)).toList();
  }

  Future<Map<String, dynamic>> getStudyAnalytics() async {
    final allLogs = await getAllStudyLogs();
    final docStudyLogs = allLogs.where((l) => !l.isFocusRoomOpen).toList();
    final focusRoomLogs = allLogs.where((l) => l.isFocusRoomOpen).toList();
    final totalOpens = docStudyLogs.length;
    final dayLogs = docStudyLogs.where((l) => l.isDayStudy).toList();
    final nightLogs = docStudyLogs.where((l) => l.isNightStudy).toList();

    // Top revisited materials (strictly real documents, excluding Focus Room opens)
    final docCounts = <String, Map<String, dynamic>>{};
    for (final l in docStudyLogs) {
      final key = l.documentId;
      if (!docCounts.containsKey(key)) {
        docCounts[key] = {
          'id': l.documentId,
          'title': l.docTitle,
          'course': l.courseCode,
          'count': 0,
        };
      }
      docCounts[key]!['count'] = (docCounts[key]!['count'] as int) + 1;
    }
    final topMaterials = docCounts.values.toList()
      ..sort((a, b) => (b['count'] as int).compareTo(a['count'] as int));

    bool inRange(DateTime ts, DateTime start, DateTime end) =>
        !ts.isBefore(start) && ts.isBefore(end);

    // Daily breakdown (last 7 days)
    final now = DateTime.now();
    final List<Map<String, dynamic>> dailyBreakdown = [];
    for (int i = 6; i >= 0; i--) {
      final d = DateTime(now.year, now.month, now.day).subtract(Duration(days: i));
      final nextD = d.add(const Duration(days: 1));
      final dayCount = dayLogs.where((l) => inRange(l.timestamp, d, nextD)).length;
      final nightCount = nightLogs.where((l) => inRange(l.timestamp, d, nextD)).length;
      final focusCount = focusRoomLogs.where((l) => inRange(l.timestamp, d, nextD)).length;
      dailyBreakdown.add({
        'date': d,
        'label': '${d.day}/${d.month}',
        'fullDate': '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}',
        'day': dayCount,
        'night': nightCount,
        'focusRoom': focusCount,
        'total': dayCount + nightCount,
      });
    }

    // Weekly breakdown (last 6 weeks)
    final List<Map<String, dynamic>> weeklyBreakdown = [];
    for (int i = 5; i >= 0; i--) {
      final weekStart = DateTime(now.year, now.month, now.day).subtract(Duration(days: (i * 7) + 6));
      final weekEnd = weekStart.add(const Duration(days: 7));
      final dayCount = dayLogs.where((l) => inRange(l.timestamp, weekStart, weekEnd)).length;
      final nightCount = nightLogs.where((l) => inRange(l.timestamp, weekStart, weekEnd)).length;
      final focusCount = focusRoomLogs.where((l) => inRange(l.timestamp, weekStart, weekEnd)).length;
      weeklyBreakdown.add({
        'label': 'W${6 - i}',
        'fullDate': 'Week ${6 - i}',
        'day': dayCount,
        'night': nightCount,
        'focusRoom': focusCount,
        'total': dayCount + nightCount,
      });
    }

    // Monthly breakdown (last 6 months)
    final List<Map<String, dynamic>> monthlyBreakdown = [];
    for (int i = 5; i >= 0; i--) {
      final m = DateTime(now.year, now.month - i, 1);
      final nextM = DateTime(now.year, now.month - i + 1, 1);
      final dayCount = dayLogs.where((l) => inRange(l.timestamp, m, nextM)).length;
      final nightCount = nightLogs.where((l) => inRange(l.timestamp, m, nextM)).length;
      final focusCount = focusRoomLogs.where((l) => inRange(l.timestamp, m, nextM)).length;
      monthlyBreakdown.add({
        'label': '${m.month}/${m.year.toString().substring(2)}',
        'fullDate': '${m.year}-${m.month.toString().padLeft(2, '0')}',
        'day': dayCount,
        'night': nightCount,
        'focusRoom': focusCount,
        'total': dayCount + nightCount,
      });
    }

    return {
      'totalOpens': totalOpens,
      'dayOpens': dayLogs.length,
      'nightOpens': nightLogs.length,
      'focusRoomOpens': focusRoomLogs.length,
      'dayPercent': totalOpens > 0 ? ((dayLogs.length / totalOpens) * 100).round() : 0,
      'nightPercent': totalOpens > 0 ? ((nightLogs.length / totalOpens) * 100).round() : 0,
      'topMaterials': topMaterials.take(5).toList(),
      'daily': dailyBreakdown,
      'weekly': weeklyBreakdown,
      'monthly': monthlyBreakdown,
      'recentLogs': allLogs.take(20).toList(),
    };
  }

  // =================== PRINTCRAFT (QPRINT) ===================
  Future<List<PrintJob>> getAllPrintJobs({bool includeDeleted = false}) async {
    final db = await database;
    final maps = await db.query(
      'print_jobs',
      where: includeDeleted ? null : 'is_deleted = 0',
      orderBy: 'created_at DESC',
    );
    return maps.map((m) => PrintJob.fromMap(m)).toList();
  }

  Future<PrintJob?> getPrintJobById(String id) async {
    final db = await database;
    final maps = await db.query('print_jobs', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return PrintJob.fromMap(maps.first);
  }

  Future<void> upsertPrintJob(PrintJob job, String deviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('print_jobs', job.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'print_job',
        entityId: job.id,
        operation: 'update',
        payload: job.toMap(),
        originDeviceId: deviceId,
        txn: txn,
      );
      if (!job.isDeleted && job.clientName.trim().isNotEmpty) {
        await _ensurePrintClientInTxn(
          txn: txn,
          clientName: job.clientName,
          clientPhone: job.clientPhone,
          deviceId: deviceId,
          timestamp: job.createdAt,
        );
      }
    });
  }

  Future<void> _ensurePrintClientInTxn({
    required Transaction txn,
    required String clientName,
    String? clientPhone,
    required String deviceId,
    DateTime? timestamp,
  }) async {
    final trimmed = clientName.trim();
    if (trimmed.isEmpty) return;
    final norm = PrintClient.normalizeKey(trimmed);
    final existingRows = await txn.query(
      'print_clients',
      where: 'LOWER(TRIM(name)) = ? AND is_deleted = 0',
      whereArgs: [norm],
      limit: 1,
    );
    final now = timestamp ?? DateTime.now();
    if (existingRows.isEmpty) {
      final client = PrintClient(
        id: 'pc_${norm.hashCode.toUnsigned(32)}',
        name: trimmed,
        phone: (clientPhone != null && clientPhone.trim().isNotEmpty)
            ? clientPhone.trim()
            : null,
        createdAt: now,
        updatedAt: now,
      );
      await txn.insert(
        'print_clients',
        client.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await recordSyncEvent(
        entityType: 'print_client',
        entityId: client.id,
        operation: 'insert',
        payload: client.toMap(),
        originDeviceId: deviceId,
        txn: txn,
      );
    } else if (clientPhone != null && clientPhone.trim().isNotEmpty) {
      final existing = PrintClient.fromMap(existingRows.first);
      if (existing.phone == null || existing.phone!.trim().isEmpty) {
        final updated = existing.copyWith(
          phone: clientPhone.trim(),
          updatedAt: DateTime.now(),
        );
        await txn.insert(
          'print_clients',
          updated.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await recordSyncEvent(
          entityType: 'print_client',
          entityId: updated.id,
          operation: 'update',
          payload: updated.toMap(),
          originDeviceId: deviceId,
          txn: txn,
        );
      }
    }
  }

  Future<List<PrintClient>> getAllPrintClients({bool includeDeleted = false}) async {
    final db = await database;
    final maps = await db.query(
      'print_clients',
      where: includeDeleted ? null : 'is_deleted = 0',
      orderBy: 'LOWER(name) ASC',
    );
    return maps.map((m) => PrintClient.fromMap(m)).toList();
  }

  Future<void> upsertPrintClient(PrintClient client, String deviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert(
        'print_clients',
        client.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await recordSyncEvent(
        entityType: 'print_client',
        entityId: client.id,
        operation: 'update',
        payload: client.toMap(),
        originDeviceId: deviceId,
        txn: txn,
      );
    });
  }

  Future<void> updatePrintClientAndPropagateJobs(
    PrintClient updatedClient, {
    required String previousName,
    required String deviceId,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert(
        'print_clients',
        updatedClient.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await recordSyncEvent(
        entityType: 'print_client',
        entityId: updatedClient.id,
        operation: 'update',
        payload: updatedClient.toMap(),
        originDeviceId: deviceId,
        txn: txn,
      );

      final prevNorm = PrintClient.normalizeKey(previousName);
      final nextNorm = updatedClient.normalizedKey;
      final jobMaps = await txn.query(
        'print_jobs',
        where: 'LOWER(TRIM(client_name)) = ? AND is_deleted = 0',
        whereArgs: [prevNorm],
      );
      final newPhone =
          (updatedClient.phone != null && updatedClient.phone!.trim().isNotEmpty)
              ? updatedClient.phone!.trim()
              : null;
      for (final row in jobMaps) {
        final job = PrintJob.fromMap(row);
        final needsName = prevNorm != nextNorm || job.clientName != updatedClient.name;
        final needsPhone = newPhone != null && job.clientPhone != newPhone;
        if (!needsName && !needsPhone) continue;
        final updatedJob = job.copyWith(
          clientName: updatedClient.name,
          clientPhone: newPhone ?? job.clientPhone,
          updatedAt: DateTime.now(),
        );
        await txn.insert(
          'print_jobs',
          updatedJob.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await recordSyncEvent(
          entityType: 'print_job',
          entityId: updatedJob.id,
          operation: 'update',
          payload: updatedJob.toMap(),
          originDeviceId: deviceId,
          txn: txn,
        );
      }
    });
  }

  Future<void> seedPrintClientsFromJobsIfMissing(String deviceId) async {
    final db = await database;
    final jobs = await getAllPrintJobs();
    if (jobs.isEmpty) return;
    await db.transaction((txn) async {
      for (final job in jobs) {
        if (job.clientName.trim().isEmpty) continue;
        await _ensurePrintClientInTxn(
          txn: txn,
          clientName: job.clientName,
          clientPhone: job.clientPhone,
          deviceId: deviceId,
          timestamp: job.createdAt,
        );
      }
    });
  }

  Future<void> softDeletePrintJob(String id, String deviceId) async {
    final job = await getPrintJobById(id);
    if (job == null) return;
    final updated = job.copyWith(isDeleted: true, updatedAt: DateTime.now());
    await upsertPrintJob(updated, deviceId);
  }

  Future<List<PrintResource>> getAllPrintResources({bool includeDeleted = false}) async {
    final db = await database;
    final maps = await db.query(
      'print_resources',
      where: includeDeleted ? null : 'is_deleted = 0',
      orderBy: 'purchased_at DESC',
    );
    return maps.map((m) => PrintResource.fromMap(m)).toList();
  }

  Future<void> upsertPrintResource(PrintResource res, String deviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('print_resources', res.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'print_resource',
        entityId: res.id,
        operation: 'update',
        payload: res.toMap(),
        originDeviceId: deviceId,
        txn: txn,
      );
    });
  }

  Future<List<PrintWithdrawal>> getAllPrintWithdrawals({bool includeDeleted = false}) async {
    final db = await database;
    final maps = await db.query(
      'print_withdrawals',
      where: includeDeleted ? null : 'is_deleted = 0',
      orderBy: 'withdrawn_at DESC',
    );
    return maps.map((m) => PrintWithdrawal.fromMap(m)).toList();
  }

  Future<void> upsertPrintWithdrawal(PrintWithdrawal withdr, String deviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('print_withdrawals', withdr.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'print_withdrawal',
        entityId: withdr.id,
        operation: 'update',
        payload: withdr.toMap(),
        originDeviceId: deviceId,
        txn: txn,
      );
    });
  }

  Future<Map<String, dynamic>> getPrintCraftStats() async {
    final jobs = await getAllPrintJobs();
    double totalRevenue = 0.0;
    double totalCollected = 0.0;
    double totalUnpaid = 0.0;
    int pendingCount = 0;

    for (final j in jobs) {
      if (j.status != PrintJobStatus.cancelled) {
        totalRevenue += j.totalPrice;
        totalCollected += j.amountPaid;
        if (!j.isFullyPaid) {
          totalUnpaid += j.balance;
        }
        if (j.status != PrintJobStatus.completed) {
          pendingCount++;
        }
      }
    }

    return {
      'totalJobs': jobs.length,
      'pendingJobs': pendingCount,
      'totalRevenue': totalRevenue,
      'totalCollected': totalCollected,
      'totalUnpaid': totalUnpaid,
      'recentJobs': jobs.take(5).toList(),
    };
  }

  // =================== FAITH WORD (FW) ===================
  Future<FaithVerse?> getTodayFaithVerse(String dateKey) async {
    final db = await database;
    final maps = await db.query(
      'faith_verses',
      where: 'date_key = ? AND is_deleted = 0',
      whereArgs: [dateKey],
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return FaithVerse.fromMap(maps.first);
  }

  Future<List<FaithVerse>> getAllFaithVerses({bool includeDeleted = false}) async {
    final db = await database;
    final maps = await db.query(
      'faith_verses',
      where: includeDeleted ? null : 'is_deleted = 0',
      orderBy: 'timestamp DESC',
    );
    return maps.map((m) => FaithVerse.fromMap(m)).toList();
  }

  Future<void> upsertFaithVerse(FaithVerse verse, String deviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('faith_verses', verse.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'faith_verse',
        entityId: verse.id,
        operation: 'update',
        payload: verse.toMap(),
        originDeviceId: deviceId,
        txn: txn,
      );
    });
  }

  Future<int> getFaithStreakDays() async {
    final verses = await getAllFaithVerses();
    if (verses.isEmpty) return 0;
    
    final dateKeys = verses.map((v) => v.dateKey).toSet().toList()..sort((a, b) => b.compareTo(a));
    if (dateKeys.isEmpty) return 0;

    final now = DateTime.now();
    final todayStr = "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
    final yesterday = now.subtract(const Duration(days: 1));
    final yesterdayStr = "${yesterday.year}-${yesterday.month.toString().padLeft(2, '0')}-${yesterday.day.toString().padLeft(2, '0')}";

    if (!dateKeys.contains(todayStr) && !dateKeys.contains(yesterdayStr)) {
      return 0;
    }

    int streak = 0;
    DateTime checkDate = dateKeys.contains(todayStr) ? now : yesterday;

    while (true) {
      final key = "${checkDate.year}-${checkDate.month.toString().padLeft(2, '0')}-${checkDate.day.toString().padLeft(2, '0')}";
      if (dateKeys.contains(key)) {
        streak++;
        checkDate = checkDate.subtract(const Duration(days: 1));
      } else {
        break;
      }
    }
    return streak;
  }

  // =================== MFLIX LOCAL MEDIA ===================
  Future<List<MFlixMedia>> getAllMFlixMedia() async {
    final db = await database;
    final maps = await db.query(
      'mflix_media',
      orderBy: 'added_at DESC',
    );
    return maps.map((m) => MFlixMedia.fromMap(m)).toList();
  }

  Future<void> upsertMFlixMedia(MFlixMedia media) async {
    final db = await database;
    await db.insert('mflix_media', media.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteMFlixMedia(String id) async {
    final db = await database;
    await db.delete('mflix_media', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> toggleMFlixWatched(String id, bool isWatched) async {
    final db = await database;
    await db.update(
      'mflix_media',
      {'is_watched': isWatched ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> getMFlixTotalStorageBytes() async {
    final db = await database;
    final res = await db.rawQuery('SELECT SUM(file_size) as total_bytes FROM mflix_media');
    if (res.isNotEmpty && res.first['total_bytes'] != null) {
      return (res.first['total_bytes'] as num).toInt();
    }
    return 0;
  }

  // =================== ARCADE MINI-GAMES ===================
  Future<int> getGameHighScore(String gameId) async {
    final db = await database;
    final maps = await db.query(
      'game_high_scores',
      where: 'game_id = ?',
      whereArgs: [gameId],
      limit: 1,
    );
    if (maps.isEmpty) return 0;
    return maps.first['high_score'] as int? ?? 0;
  }

  Future<void> saveGameHighScore(String gameId, int score) async {
    final db = await database;
    final current = await getGameHighScore(gameId);
    if (score > current) {
      await db.insert(
        'game_high_scores',
        {
          'game_id': gameId,
          'high_score': score,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  Future<List<GameScore>> getAllGameScores() async {
    final db = await database;
    final maps = await db.query('game_high_scores');
    return maps.map((m) => GameScore.fromMap(m)).toList();
  }

  // ==========================================
  // --- FOCUSY AI: FAST CONCISE AI ASSISTANT ---
  // ==========================================

  static Future<void> _createFocusyAiTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS focusy_sessions (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        message_count INTEGER DEFAULT 0,
        last_snippet TEXT,
        is_deleted INTEGER DEFAULT 0,
        course_code TEXT DEFAULT '',
        is_pinned INTEGER DEFAULT 0,
        rolling_summary TEXT DEFAULT ''
      )
    ''');
    try {
      await db.execute("ALTER TABLE focusy_sessions ADD COLUMN course_code TEXT DEFAULT ''");
    } catch (_) {}
    try {
      await db.execute('ALTER TABLE focusy_sessions ADD COLUMN is_pinned INTEGER DEFAULT 0');
    } catch (_) {}
    try {
      await db.execute("ALTER TABLE focusy_sessions ADD COLUMN rolling_summary TEXT DEFAULT ''");
    } catch (_) {}
    await db.execute('CREATE INDEX IF NOT EXISTS idx_focusy_session_updated ON focusy_sessions(updated_at)');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS focusy_messages (
        id TEXT PRIMARY KEY,
        role TEXT NOT NULL,
        content TEXT NOT NULL,
        model TEXT,
        search_query TEXT,
        sources TEXT,
        tokens INTEGER DEFAULT 0,
        timestamp INTEGER NOT NULL,
        session_id TEXT DEFAULT 'default',
        is_deleted INTEGER DEFAULT 0
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_focusy_timestamp ON focusy_messages(timestamp)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_focusy_session_id ON focusy_messages(session_id)');
  }

  Future<void> createFocusyMessage(FocusyMessage msg, {String? courseCode}) async {
    final db = await database;
    await db.insert(
      'focusy_messages',
      msg.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    // Auto-update or create parent session without locking onto "hi"/"hey" greetings
    final snippet = msg.content.trim().replaceAll(RegExp(r'\s+'), ' ');
    final cleanSnippet = snippet.length > 80 ? '${snippet.substring(0, 80)}...' : snippet;
    final cleanCourse = (courseCode ?? '').trim();

    String buildTitle(String raw) {
      final t = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (FocusySession.isLowSignalGreeting(t)) {
        return cleanCourse.isNotEmpty ? '$cleanCourse Study Chat' : 'New Study Chat';
      }
      return t.length > 44 ? '${t.substring(0, 44)}...' : t;
    }

    final existingSession = await getFocusySessionById(msg.sessionId);
    if (existingSession == null) {
      final title = msg.role == 'user' ? buildTitle(snippet) : 'New Study Chat';
      final newSession = FocusySession(
        id: msg.sessionId,
        title: title,
        createdAt: msg.timestamp,
        updatedAt: msg.timestamp,
        messageCount: 1,
        lastSnippet: cleanSnippet,
        courseCode: cleanCourse,
      );
      await db.insert('focusy_sessions', newSession.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
    } else {
      final shouldUpgradeTitle = msg.role == 'user' &&
          !FocusySession.isLowSignalGreeting(snippet) &&
          (existingSession.title == 'New Conversation' ||
              existingSession.title == 'New Study Chat' ||
              existingSession.title.endsWith(' Study Chat') ||
              FocusySession.isLowSignalGreeting(existingSession.title));
      final nextTitle = shouldUpgradeTitle ? buildTitle(snippet) : existingSession.title;
      final nextCourse = existingSession.courseCode.isNotEmpty ? existingSession.courseCode : cleanCourse;
      await db.rawUpdate('''
        UPDATE focusy_sessions
        SET title = ?,
            course_code = ?,
            updated_at = ?,
            message_count = message_count + 1,
            last_snippet = ?
        WHERE id = ?
      ''', [nextTitle, nextCourse, msg.timestamp.millisecondsSinceEpoch, cleanSnippet, msg.sessionId]);
    }
  }

  Future<List<FocusySession>> getAllFocusySessions() async {
    final db = await database;
    final maps = await db.query(
      'focusy_sessions',
      where: 'is_deleted = 0',
      orderBy: 'is_pinned DESC, updated_at DESC',
    );
    return maps.map((m) => FocusySession.fromMap(m)).toList();
  }

  Future<void> updateFocusySessionMeta(
    String sessionId, {
    String? title,
    String? courseCode,
    bool? isPinned,
    String? rollingSummary,
  }) async {
    final db = await database;
    final values = <String, dynamic>{};
    if (title != null) values['title'] = title;
    if (courseCode != null) values['course_code'] = courseCode;
    if (isPinned != null) values['is_pinned'] = isPinned ? 1 : 0;
    if (rollingSummary != null) values['rolling_summary'] = rollingSummary;
    if (values.isEmpty) return;
    await db.update('focusy_sessions', values, where: 'id = ?', whereArgs: [sessionId]);
  }

  Future<FocusySession?> getFocusySessionById(String sessionId) async {
    final db = await database;
    final maps = await db.query(
      'focusy_sessions',
      where: 'id = ? AND is_deleted = 0',
      whereArgs: [sessionId],
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return FocusySession.fromMap(maps.first);
  }

  Future<void> deleteFocusySession(String sessionId) async {
    final db = await database;
    await db.update(
      'focusy_sessions',
      {'is_deleted': 1},
      where: 'id = ?',
      whereArgs: [sessionId],
    );
    await db.update(
      'focusy_messages',
      {'is_deleted': 1},
      where: 'session_id = ?',
      whereArgs: [sessionId],
    );
  }

  Future<void> updateFocusySessionTitle(String sessionId, String newTitle) async {
    final db = await database;
    await db.update(
      'focusy_sessions',
      {'title': newTitle},
      where: 'id = ?',
      whereArgs: [sessionId],
    );
  }

  Future<List<FocusyMessage>> getFocusyMessages({int limit = 100}) async {
    final db = await database;
    final maps = await db.query(
      'focusy_messages',
      where: 'is_deleted = 0',
      orderBy: 'timestamp ASC',
      limit: limit,
    );
    return maps.map((m) => FocusyMessage.fromMap(m)).toList();
  }

  Future<List<FocusyMessage>> getFocusyMessagesBySession(String sessionId, {int limit = 300}) async {
    final db = await database;
    final maps = await db.query(
      'focusy_messages',
      where: 'session_id = ? AND is_deleted = 0',
      whereArgs: [sessionId],
      orderBy: 'timestamp ASC',
      limit: limit,
    );
    return maps.map((m) => FocusyMessage.fromMap(m)).toList();
  }

  Future<void> clearFocusyMessages() async {
    final db = await database;
    await db.update(
      'focusy_messages',
      {'is_deleted': 1},
    );
    await db.update(
      'focusy_sessions',
      {'is_deleted': 1},
    );
  }

  Future<void> deleteFocusyMessage(String id) async {
    final db = await database;
    await db.update(
      'focusy_messages',
      {'is_deleted': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ==========================================
  // --- OFFLINE LINKER BOT: FAST MENU & SEARCH ---
  // ==========================================

  static Future<void> _createLinkerBotTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS linker_sessions (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        message_count INTEGER DEFAULT 0,
        last_snippet TEXT,
        is_deleted INTEGER DEFAULT 0
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_linker_session_updated ON linker_sessions(updated_at)',
    );

    await db.execute('''
      CREATE TABLE IF NOT EXISTS linker_messages (
        id TEXT PRIMARY KEY,
        session_id TEXT NOT NULL,
        role TEXT NOT NULL,
        text TEXT NOT NULL,
        cards_json TEXT DEFAULT '[]',
        chips_json TEXT DEFAULT '[]',
        timestamp INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_linker_msg_session ON linker_messages(session_id, timestamp)',
    );
  }

  Future<void> createLinkerTurn(List<LinkerMessage> msgs) async {
    if (msgs.isEmpty) return;
    final db = await database;
    await db.transaction((txn) async {
      for (final msg in msgs) {
        await txn.insert(
          'linker_messages',
          msg.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      final first = msgs.first;
      final last = msgs.last;
      final firstClean = first.text.trim().replaceAll('\n', ' ');
      final lastClean = last.text.trim().replaceAll('\n', ' ');
      final snippet =
          lastClean.length > 80 ? '${lastClean.substring(0, 80)}...' : lastClean;

      final existingMaps = await txn.query(
        'linker_sessions',
        where: 'id = ? AND is_deleted = 0',
        whereArgs: [first.sessionId],
        limit: 1,
      );

      if (existingMaps.isEmpty) {
        final rawTitle = firstClean.isEmpty ? 'Quick Bot Session' : firstClean;
        final title =
            rawTitle.length > 36 ? '${rawTitle.substring(0, 36)}...' : rawTitle;
        final session = LinkerSession(
          id: first.sessionId,
          title: title,
          createdAt: first.timestamp,
          updatedAt: last.timestamp,
          messageCount: msgs.length,
          lastSnippet: snippet,
        );
        await txn.insert(
          'linker_sessions',
          session.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      } else {
        await txn.rawUpdate('''
          UPDATE linker_sessions
          SET updated_at = ?,
              message_count = message_count + ?,
              last_snippet = CASE WHEN ? != '' THEN ? ELSE last_snippet END
          WHERE id = ?
        ''', [
          last.timestamp.millisecondsSinceEpoch,
          msgs.length,
          snippet,
          snippet,
          first.sessionId,
        ]);
      }
    });
  }

  Future<void> createLinkerMessage(LinkerMessage msg) => createLinkerTurn([msg]);

  Future<List<LinkerSession>> getAllLinkerSessions() async {
    final db = await database;
    final maps = await db.query(
      'linker_sessions',
      where: 'is_deleted = 0',
      orderBy: 'updated_at DESC',
    );
    return maps.map((m) => LinkerSession.fromMap(m)).toList();
  }

  Future<LinkerSession?> getLinkerSessionById(String sessionId) async {
    final db = await database;
    final maps = await db.query(
      'linker_sessions',
      where: 'id = ? AND is_deleted = 0',
      whereArgs: [sessionId],
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return LinkerSession.fromMap(maps.first);
  }

  Future<List<LinkerMessage>> getLinkerMessagesBySession(
    String sessionId, {
    int limit = 300,
  }) async {
    final db = await database;
    final maps = await db.query(
      'linker_messages',
      where: 'session_id = ? AND is_deleted = 0',
      whereArgs: [sessionId],
      orderBy: 'timestamp ASC',
      limit: limit,
    );
    return maps.map((m) => LinkerMessage.fromMap(m)).toList();
  }

  Future<void> deleteLinkerSession(String sessionId) async {
    final db = await database;
    await db.update(
      'linker_sessions',
      {'is_deleted': 1},
      where: 'id = ?',
      whereArgs: [sessionId],
    );
    await db.update(
      'linker_messages',
      {'is_deleted': 1},
      where: 'session_id = ?',
      whereArgs: [sessionId],
    );
  }

  // ==========================================
  // --- MRECEIPT VAULT (CAMERA RECEIPTS) ---
  // ==========================================

  Future<List<ReceiptModel>> getAllReceipts({bool includeDeleted = false}) async {
    final db = await database;
    final maps = await db.query(
      'receipts',
      where: includeDeleted ? null : 'is_deleted = 0',
      orderBy: 'purchased_at DESC',
    );
    return maps.map((m) => ReceiptModel.fromMap(m)).toList();
  }

  Future<ReceiptModel?> getReceiptById(String id) async {
    final db = await database;
    final maps = await db.query('receipts', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return ReceiptModel.fromMap(maps.first);
  }

  Future<void> upsertReceipt(ReceiptModel receipt, String deviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert(
        'receipts',
        receipt.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await recordSyncEvent(
        entityType: 'receipt',
        entityId: receipt.id,
        operation: 'update',
        payload: receipt.toMap(),
        originDeviceId: deviceId,
        txn: txn,
      );
    });
  }

  Future<void> softDeleteReceipt(String id, String deviceId) async {
    final existing = await getReceiptById(id);
    if (existing == null) return;
    await upsertReceipt(
      existing.copyWith(isDeleted: true, updatedAt: DateTime.now()),
      deviceId,
    );
  }

  // ==========================================
  // --- TIMIO (48H TIMELINE BLOCKS) ---
  // ==========================================

  Future<List<TimioBlock>> getAllTimioBlocks({bool includeDeleted = false}) async {
    final db = await database;
    final maps = await db.query(
      'timio_blocks',
      where: includeDeleted ? null : 'is_deleted = 0',
      orderBy: 'start_time ASC',
    );
    return maps.map((m) => TimioBlock.fromMap(m)).toList();
  }

  Future<TimioBlock?> getTimioBlockById(String id) async {
    final db = await database;
    final maps = await db.query('timio_blocks', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return TimioBlock.fromMap(maps.first);
  }

  Future<void> upsertTimioBlock(TimioBlock block, String deviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert(
        'timio_blocks',
        block.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await recordSyncEvent(
        entityType: 'timio_block',
        entityId: block.id,
        operation: 'update',
        payload: block.toMap(),
        originDeviceId: deviceId,
        txn: txn,
      );
    });
  }

  Future<void> softDeleteTimioBlock(String id, String deviceId) async {
    final existing = await getTimioBlockById(id);
    if (existing == null) return;
    await upsertTimioBlock(
      existing.copyWith(isDeleted: true, updatedAt: DateTime.now()),
      deviceId,
    );
  }

  // ==========================================
  // --- v1.1.4 FINALE TABLES (REVIEWS, QUIZZES, UPLITE) ---
  // ==========================================

  static Future<void> _createFinaleV114Tables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_reviews (
        id TEXT PRIMARY KEY,
        feedback_type TEXT NOT NULL DEFAULT 'like',
        rating INTEGER NOT NULL DEFAULT 5,
        area TEXT NOT NULL DEFAULT 'Overall App',
        message TEXT NOT NULL,
        app_version TEXT DEFAULT '',
        device_name TEXT DEFAULT '',
        platform TEXT DEFAULT '',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_app_reviews_created ON app_reviews(created_at DESC)');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS focusy_quizzes (
        id TEXT PRIMARY KEY,
        course_code TEXT NOT NULL DEFAULT 'GENERAL',
        topic TEXT NOT NULL,
        source_origin TEXT NOT NULL DEFAULT 'my_notes',
        questions_json TEXT NOT NULL,
        best_score INTEGER DEFAULT 0,
        last_score INTEGER DEFAULT 0,
        attempt_count INTEGER DEFAULT 0,
        missed_ids_json TEXT DEFAULT '[]',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        is_deleted INTEGER DEFAULT 0
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_focusy_quizzes_course ON focusy_quizzes(course_code, updated_at DESC)');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS uplite_messages (
        id TEXT PRIMARY KEY,
        is_user INTEGER DEFAULT 0,
        kind TEXT NOT NULL,
        sender_label TEXT NOT NULL,
        title TEXT NOT NULL,
        body TEXT NOT NULL,
        target_type TEXT DEFAULT '',
        target_id TEXT DEFAULT '',
        course_code TEXT DEFAULT '',
        payload_json TEXT DEFAULT '{}',
        is_read INTEGER DEFAULT 0,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_uplite_created ON uplite_messages(created_at DESC)');
  }

  Future<void> softDeletePrintWithdrawal(String id, String deviceId) async {
    final db = await database;
    final maps = await db.query('print_withdrawals', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return;
    final w = PrintWithdrawal.fromMap(maps.first);
    final updated = PrintWithdrawal(
      id: w.id,
      amount: w.amount,
      reason: w.reason,
      withdrawnAt: w.withdrawnAt,
      createdAt: w.createdAt,
      updatedAt: DateTime.now(),
      isDeleted: true,
    );
    await db.transaction((txn) async {
      await txn.insert('print_withdrawals', updated.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'print_withdrawal',
        entityId: updated.id,
        operation: 'delete',
        payload: updated.toMap(),
        originDeviceId: deviceId,
        txn: txn,
      );
    });
  }

  Future<void> softDeletePrintResource(String id, String deviceId) async {
    final db = await database;
    final maps = await db.query('print_resources', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return;
    final r = PrintResource.fromMap(maps.first);
    final updated = PrintResource(
      id: r.id,
      resourceType: r.resourceType,
      quantity: r.quantity,
      unitCost: r.unitCost,
      totalCost: r.totalCost,
      notes: r.notes,
      purchasedAt: r.purchasedAt,
      createdAt: r.createdAt,
      updatedAt: DateTime.now(),
      isDeleted: true,
    );
    await db.transaction((txn) async {
      await txn.insert('print_resources', updated.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'print_resource',
        entityId: updated.id,
        operation: 'delete',
        payload: updated.toMap(),
        originDeviceId: deviceId,
        txn: txn,
      );
    });
  }

  // =================== APP REVIEWS & BUG FEEDBACK ===================
  Future<List<AppReviewModel>> getAllAppReviews({bool includeDeleted = false}) async {
    final db = await database;
    final maps = await db.query(
      'app_reviews',
      where: includeDeleted ? null : 'is_deleted = 0',
      orderBy: 'created_at DESC',
    );
    return maps.map((m) => AppReviewModel.fromMap(m)).toList();
  }

  Future<void> upsertAppReview(AppReviewModel review, String deviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('app_reviews', review.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'app_review',
        entityId: review.id,
        operation: 'update',
        payload: review.toMap(),
        originDeviceId: deviceId,
        txn: txn,
      );
    });
    await exportAppReviewsJson();
  }

  Future<void> exportAppReviewsJson() async {
    try {
      final reviews = await getAllAppReviews();
      final file = await AppStorage.instance.reviewsExportFile;
      final likes = reviews.where((r) => !r.isBug).toList();
      final bugs = reviews.where((r) => r.isBug).toList();
      final avgLike = likes.isEmpty
          ? 0.0
          : likes.fold<int>(0, (s, r) => s + r.rating) / likes.length;
      final payload = {
        'updated_at': DateTime.now().toIso8601String(),
        'total_reviews': reviews.length,
        'like_count': likes.length,
        'bug_count': bugs.length,
        'avg_experience_rating': double.parse(avgLike.toStringAsFixed(2)),
        'reviews': reviews.map((r) => r.toExportJson()).toList(),
      };
      await file.writeAsString(const JsonEncoder.withIndent('  ').convert(payload), flush: true);
    } catch (e) {
      debugPrint('exportAppReviewsJson error: $e');
    }
  }

  // =================== FOCUSY 5Q ASSIMILATION QUIZZES ===================
  Future<List<FocusyQuizSet>> getAllFocusyQuizzes({String? courseCode}) async {
    final db = await database;
    final maps = await db.query(
      'focusy_quizzes',
      where: 'is_deleted = 0',
      orderBy: 'updated_at DESC',
    );
    final list = maps.map((m) => FocusyQuizSet.fromMap(m)).toList();
    if (courseCode == null || courseCode.trim().isEmpty) return list;
    final needle = VaultService.normalizeCode(courseCode);
    return list
        .where((q) => VaultService.normalizeCode(q.courseCode) == needle)
        .toList();
  }

  Future<void> upsertFocusyQuiz(FocusyQuizSet quiz, String deviceId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('focusy_quizzes', quiz.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await recordSyncEvent(
        entityType: 'focusy_quiz',
        entityId: quiz.id,
        operation: 'update',
        payload: quiz.toMap(),
        originDeviceId: deviceId,
        txn: txn,
      );
    });
  }

  // =================== UPLITE PROACTIVE STUDY INBOX ===================
  Future<List<UpliteMessage>> getAllUpliteMessages({int limit = 160}) async {
    final db = await database;
    final maps = await db.query(
      'uplite_messages',
      orderBy: 'created_at ASC',
      limit: limit,
    );
    return maps.map((m) => UpliteMessage.fromMap(m)).toList();
  }

  Future<int> getUnreadUpliteCount() async {
    final db = await database;
    final res = await db.rawQuery(
      'SELECT COUNT(*) as c FROM uplite_messages WHERE is_user = 0 AND is_read = 0',
    );
    return (res.first['c'] as num?)?.toInt() ?? 0;
  }

  Future<UpliteMessage?> getLatestUpliteMessage() async {
    final db = await database;
    final maps = await db.query(
      'uplite_messages',
      where: 'is_user = 0',
      orderBy: 'created_at DESC',
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return UpliteMessage.fromMap(maps.first);
  }

  Future<void> insertUpliteMessage(UpliteMessage msg) async {
    final db = await database;
    await db.insert('uplite_messages', msg.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> markAllUpliteRead() async {
    final db = await database;
    await db.update('uplite_messages', {'is_read': 1}, where: 'is_read = 0');
  }

  Future<void> clearUpliteMessages() async {
    final db = await database;
    await db.delete('uplite_messages');
  }

  // =================== LOSSLESS FEDERAL RESERVE -> NOTAK MIGRATION ===================
  /// Migrates all legacy `debts` (+ `debt_payments`) and `debtors` (+ `debtor_payments`)
  /// into two clean, permanent Markdown Notak notes (`Debts` & `Debtors`) under `GENERAL`.
  /// Idempotent: checks deterministic note IDs (`migrated-fr-debts-v1`, `migrated-fr-debtors-v1`).
  Future<({bool migratedDebts, bool migratedDebtors})> migrateFederalReserveToNotakNotes(
    String deviceId,
  ) async {
    final db = await database;
    const debtsNoteId = 'migrated-fr-debts-v1';
    const debtorsNoteId = 'migrated-fr-debtors-v1';

    bool createdDebts = false;
    bool createdDebtors = false;

    String fmtDate(dynamic ms) {
      if (ms is! num || ms <= 0) return '-';
      final dt = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
      return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    }

    // 1. Migrate DEBTS (Who I Owe)
    final existingDebtsNote = await getNoteById(debtsNoteId);
    if (existingDebtsNote == null) {
      final debtRows = await db.query('debts', where: 'is_deleted = 0', orderBy: 'borrow_date DESC');
      final payRows = await db.query('debt_payments', where: 'is_deleted = 0', orderBy: 'payment_date ASC');

      if (debtRows.isNotEmpty) {
        final paymentsByDebt = <String, List<Map<String, dynamic>>>{};
        for (final p in payRows) {
          final did = (p['debt_id'] as String?) ?? '';
          paymentsByDebt.putIfAbsent(did, () => []).add(p);
        }

        final active = <Map<String, dynamic>>[];
        final settled = <Map<String, dynamic>>[];
        double activeTotal = 0.0;
        double settledTotal = 0.0;

        for (final row in debtRows) {
          final status = ((row['status'] as String?) ?? 'active').toLowerCase();
          final borrowed = (row['total_borrowed'] as num?)?.toDouble() ?? 0.0;
          final paid = (paymentsByDebt[row['id']] ?? const [])
              .fold<double>(0.0, (s, p) => s + ((p['amount'] as num?)?.toDouble() ?? 0.0));
          final remaining = (borrowed - paid).clamp(0.0, double.infinity);
          if (status == 'settled' || remaining <= 0.01) {
            settled.add({...row, '_paid': paid, '_rem': 0.0});
            settledTotal += borrowed;
          } else {
            active.add({...row, '_paid': paid, '_rem': remaining});
            activeTotal += remaining;
          }
        }

        final buf = StringBuffer()
          ..writeln('# Debts Ledger (Who I Owe)')
          ..writeln()
          ..writeln('> Migrated cleanly from Federal Reserve on ${fmtDate(DateTime.now().millisecondsSinceEpoch)}.')
          ..writeln()
          ..writeln('- **Active Outstanding Total:** \$${activeTotal.toStringAsFixed(2)} (${active.length} active)')
          ..writeln('- **Settled Historical Total:** \$${settledTotal.toStringAsFixed(2)} (${settled.length} settled)')
          ..writeln()
          ..writeln('## Active Debts')
          ..writeln();

        if (active.isEmpty) {
          buf.writeln('_No active debts remaining._\n');
        } else {
          buf.writeln('| Creditor | Borrowed | Paid | Remaining | Date | Notes |');
          buf.writeln('| --- | ---: | ---: | ---: | --- | --- |');
          for (final r in active) {
            final noteText = ((r['notes'] as String?) ?? '').replaceAll('|', '/').trim();
            buf.writeln(
              '| ${r['creditor_name']} | \$${((r['total_borrowed'] as num?) ?? 0).toStringAsFixed(2)} '
              '| \$${(r['_paid'] as double).toStringAsFixed(2)} '
              '| **\$${(r['_rem'] as double).toStringAsFixed(2)}** '
              '| ${fmtDate(r['borrow_date'])} | ${noteText.isEmpty ? "-" : noteText} |',
            );
          }
          buf.writeln();
        }

        buf.writeln('## Settled Debts History');
        buf.writeln();
        if (settled.isEmpty) {
          buf.writeln('_No settled debts recorded._\n');
        } else {
          buf.writeln('| Creditor | Amount | Borrowed Date | Notes / Payments |');
          buf.writeln('| --- | ---: | --- | --- |');
          for (final r in settled) {
            final baseNote = ((r['notes'] as String?) ?? '').replaceAll('|', '/').trim();
            final pays = paymentsByDebt[r['id']] ?? const [];
            final payInfo = pays
                .map((p) {
                  final pn = ((p['notes'] as String?) ?? '').trim();
                  return '\$${((p['amount'] as num?) ?? 0).toStringAsFixed(0)} on ${fmtDate(p['payment_date'])}${pn.isNotEmpty ? " ($pn)" : ""}';
                })
                .join('; ');
            final combined = [
              if (baseNote.isNotEmpty) baseNote,
              if (payInfo.isNotEmpty) 'Paid: $payInfo',
            ].join(' · ');
            buf.writeln(
              '| ${r['creditor_name']} | \$${((r['total_borrowed'] as num?) ?? 0).toStringAsFixed(2)} '
              '| ${fmtDate(r['borrow_date'])} | ${combined.isEmpty ? "-" : combined} |',
            );
          }
        }

        final now = DateTime.now();
        await upsertNote(
          NoteModel(
            id: debtsNoteId,
            title: 'Debts',
            content: buf.toString(),
            courseCode: 'GENERAL',
            topic: 'Finance Archive',
            tags: const ['debts', 'finance', 'migrated'],
            createdAt: now,
            updatedAt: now,
          ),
          deviceId,
        );
        createdDebts = true;
      }
    }

    // 2. Migrate DEBTORS (Who Owes Me)
    final existingDebtorsNote = await getNoteById(debtorsNoteId);
    if (existingDebtorsNote == null) {
      final debtorRows = await db.query('debtors', where: 'is_deleted = 0', orderBy: 'date_lent DESC');
      final debtorPayRows = await db.query('debtor_payments', where: 'is_deleted = 0', orderBy: 'payment_date ASC');

      if (debtorRows.isNotEmpty) {
        final paysByDebtor = <String, double>{};
        for (final p in debtorPayRows) {
          final id = (p['debtor_id'] as String?) ?? '';
          paysByDebtor[id] = (paysByDebtor[id] ?? 0.0) + ((p['amount'] as num?)?.toDouble() ?? 0.0);
        }

        final active = <Map<String, dynamic>>[];
        final settled = <Map<String, dynamic>>[];
        double activeTotal = 0.0;
        double settledTotal = 0.0;

        for (final row in debtorRows) {
          final status = ((row['status'] as String?) ?? 'active').toLowerCase();
          final lent = (row['total_lent'] as num?)?.toDouble() ?? 0.0;
          final paid = paysByDebtor[row['id']] ?? 0.0;
          final rem = (lent - paid).clamp(0.0, double.infinity);
          if (status == 'settled' || rem <= 0.01) {
            settled.add({...row, '_paid': paid, '_rem': 0.0});
            settledTotal += lent;
          } else {
            active.add({...row, '_paid': paid, '_rem': rem});
            activeTotal += rem;
          }
        }

        final buf = StringBuffer()
          ..writeln('# Debtors Ledger (Who Owes Me)')
          ..writeln()
          ..writeln('> Migrated cleanly from Federal Reserve on ${fmtDate(DateTime.now().millisecondsSinceEpoch)}.')
          ..writeln()
          ..writeln('- **Active Owed to Me:** \$${activeTotal.toStringAsFixed(2)} (${active.length} active)')
          ..writeln('- **Settled Historical Total:** \$${settledTotal.toStringAsFixed(2)} (${settled.length} settled)')
          ..writeln()
          ..writeln('## Active Debtors')
          ..writeln();

        if (active.isEmpty) {
          buf.writeln('_No active debtors remaining._\n');
        } else {
          buf.writeln('| Person | Lent | Repaid | Owed | Date Lent | Notes |');
          buf.writeln('| --- | ---: | ---: | ---: | --- | --- |');
          for (final r in active) {
            final noteText = ((r['notes'] as String?) ?? '').replaceAll('|', '/').trim();
            final phone = ((r['phone'] as String?) ?? '').trim();
            final who = phone.isNotEmpty ? '${r['name']} ($phone)' : '${r['name']}';
            buf.writeln(
              '| $who | \$${((r['total_lent'] as num?) ?? 0).toStringAsFixed(2)} '
              '| \$${(r['_paid'] as double).toStringAsFixed(2)} '
              '| **\$${(r['_rem'] as double).toStringAsFixed(2)}** '
              '| ${fmtDate(r['date_lent'])} | ${noteText.isEmpty ? "-" : noteText} |',
            );
          }
          buf.writeln();
        }

        buf.writeln('## Settled Debtors History');
        buf.writeln();
        if (settled.isEmpty) {
          buf.writeln('_No settled debtors recorded._\n');
        } else {
          buf.writeln('| Person | Amount | Date Lent | Notes |');
          buf.writeln('| --- | ---: | --- | --- |');
          for (final r in settled) {
            final noteText = ((r['notes'] as String?) ?? '').replaceAll('|', '/').trim();
            buf.writeln(
              '| ${r['name']} | \$${((r['total_lent'] as num?) ?? 0).toStringAsFixed(2)} '
              '| ${fmtDate(r['date_lent'])} | ${noteText.isEmpty ? "-" : noteText} |',
            );
          }
        }

        final now = DateTime.now();
        await upsertNote(
          NoteModel(
            id: debtorsNoteId,
            title: 'Debtors',
            content: buf.toString(),
            courseCode: 'GENERAL',
            topic: 'Finance Archive',
            tags: const ['debtors', 'finance', 'migrated'],
            createdAt: now,
            updatedAt: now,
          ),
          deviceId,
        );
        createdDebtors = true;
      }
    }

    return (migratedDebts: createdDebts, migratedDebtors: createdDebtors);
  }
}
