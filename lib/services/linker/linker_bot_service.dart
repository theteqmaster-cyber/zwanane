import 'package:uuid/uuid.dart';

import '../../core/database/database_helper.dart';
import '../../core/models/document_model.dart';
import '../../core/models/linker_models.dart';
import '../../core/models/note_model.dart';
import '../../core/models/print_job_model.dart';
import '../../core/models/receipt_model.dart';
import '../../core/models/task_model.dart';
import '../../core/p2p/device_identity.dart';
import '../../core/p2p/sync_engine.dart';
import '../okum/okum_screen.dart';

enum LinkerFlowStep {
  root,
  awaitTaskInput,
  awaitNoteTitle,
  awaitNoteBody,
  awaitListTitle,
  awaitListItems,
  awaitPrintClient,
  awaitPrintService,
  awaitPrintQuantity,
  awaitPrintConfirm,
  awaitSearchNotes,
  awaitSearchDocs,
}

class LinkerTurnOutput {
  final LinkerMessage userMessage;
  final LinkerMessage botMessage;

  const LinkerTurnOutput({
    required this.userMessage,
    required this.botMessage,
  });
}

/// Fast, 100% offline menu-driven action & search engine backed by SQLite.
class LinkerBotService {
  static const Uuid _uuid = Uuid();

  LinkerFlowStep step = LinkerFlowStep.root;
  String? _draftNoteTitle;
  String? _draftListTitle;
  String? _draftPrintClient;
  String? _draftPrintPhone;
  PrintServiceType? _draftPrintService;
  int _draftPrintQty = 1;

  static const List<LinkerQuickChip> rootChips = [
    LinkerQuickChip(command: 'cmd:task', label: 'Quick Task', iconKey: 'check'),
    LinkerQuickChip(command: 'cmd:note', label: 'Quick Note', iconKey: 'note'),
    LinkerQuickChip(command: 'cmd:list', label: 'Shopping List', iconKey: 'cart'),
    LinkerQuickChip(command: 'cmd:print', label: 'Qprint Job', iconKey: 'print'),
    LinkerQuickChip(
      command: 'cmd:search_notes',
      label: 'Find Note',
      iconKey: 'search_note',
    ),
    LinkerQuickChip(
      command: 'cmd:search_docs',
      label: 'Find Ulwazi Doc',
      iconKey: 'search_doc',
    ),
  ];

  void resetFlow() {
    step = LinkerFlowStep.root;
    _draftNoteTitle = null;
    _draftListTitle = null;
    _draftPrintClient = null;
    _draftPrintPhone = null;
    _draftPrintService = null;
    _draftPrintQty = 1;
  }

  /// Synchronously builds the instant 0ms welcome turn for a fresh chat.
  LinkerMessage createInitialGreeting(String sessionId) {
    return LinkerMessage(
      id: _uuid.v4(),
      sessionId: sessionId,
      role: 'bot',
      text:
          'Offline Linker ready. Pick a shortcut below or type anything to find notes & Ulwazi docs.',
      chips: rootChips,
      timestamp: DateTime.now(),
    );
  }

  Future<LinkerTurnOutput> processInput({
    required String sessionId,
    required String commandOrText,
    String? displayLabel,
    bool persistToHistory = true,
  }) async {
    final trimmed = commandOrText.trim();
    final now = DateTime.now();
    final userMsg = LinkerMessage(
      id: _uuid.v4(),
      sessionId: sessionId,
      role: 'user',
      text: displayLabel ?? trimmed,
      timestamp: now,
    );

    final botMsg = await _route(sessionId: sessionId, raw: trimmed);

    if (persistToHistory) {
      await DatabaseHelper.instance.createLinkerTurn([userMsg, botMsg]);
    }

    return LinkerTurnOutput(userMessage: userMsg, botMessage: botMsg);
  }

  Future<LinkerMessage> _route({
    required String sessionId,
    required String raw,
  }) async {
    final lower = raw.toLowerCase();

    // Global Menu / Cancel reset
    if (lower == 'menu:root' ||
        lower == 'cmd:cancel' ||
        lower == 'menu' ||
        lower == 'cancel') {
      resetFlow();
      return createInitialGreeting(sessionId);
    }

    // Global menu entry shortcuts from anywhere
    if (lower == 'cmd:task') {
      resetFlow();
      step = LinkerFlowStep.awaitTaskInput;
      return _botReply(
        sessionId,
        'What task do you want in Okum? (supports #tag, !high, tomorrow)',
        chips: const [
          LinkerQuickChip(command: 'menu:root', label: 'Back to Menu', iconKey: 'menu'),
        ],
      );
    }

    if (lower == 'cmd:note') {
      resetFlow();
      step = LinkerFlowStep.awaitNoteTitle;
      return _botReply(
        sessionId,
        'Enter note title (or "Title - body details" on one line to save in one step):',
        chips: const [
          LinkerQuickChip(command: 'menu:root', label: 'Back to Menu', iconKey: 'menu'),
        ],
      );
    }

    if (lower == 'cmd:list') {
      resetFlow();
      step = LinkerFlowStep.awaitListTitle;
      return _botReply(
        sessionId,
        'What should we name this Shopping List?',
        chips: const [
          LinkerQuickChip(command: 'cmd:list_title:Groceries', label: 'Groceries', iconKey: 'cart'),
          LinkerQuickChip(command: 'cmd:list_title:Campus Supplies', label: 'Campus Supplies', iconKey: 'cart'),
          LinkerQuickChip(command: 'cmd:list_title:Hardware', label: 'Hardware', iconKey: 'cart'),
          LinkerQuickChip(command: 'menu:root', label: 'Cancel', iconKey: 'menu'),
        ],
      );
    }

    if (lower == 'cmd:print') {
      resetFlow();
      return await _enterPrintClientStep(sessionId);
    }

    if (lower == 'cmd:search_notes') {
      resetFlow();
      step = LinkerFlowStep.awaitSearchNotes;
      return _botReply(
        sessionId,
        'Type any keyword, course code, or topic to find your notes:',
        chips: const [
          LinkerQuickChip(command: 'cmd:show_recent_notes', label: 'Recent Notes', iconKey: 'note'),
          LinkerQuickChip(command: 'menu:root', label: 'Back to Menu', iconKey: 'menu'),
        ],
      );
    }

    if (lower == 'cmd:search_docs') {
      resetFlow();
      step = LinkerFlowStep.awaitSearchDocs;
      return _botReply(
        sessionId,
        'Type document name or course code from Ulwazi Library (e.g. mguni care):',
        chips: const [
          LinkerQuickChip(command: 'cmd:show_recent_docs', label: 'Recent Files', iconKey: 'search_doc'),
          LinkerQuickChip(command: 'menu:root', label: 'Back to Menu', iconKey: 'menu'),
        ],
      );
    }

    if (lower == 'cmd:show_recent_notes') {
      resetFlow();
      return await _searchNotesReply(sessionId, '');
    }

    if (lower == 'cmd:show_recent_docs') {
      resetFlow();
      return await _searchDocsReply(sessionId, '');
    }

    if (raw.startsWith('cmd:quick_task:')) {
      final text = raw.substring('cmd:quick_task:'.length).trim();
      return await _createOkumTask(sessionId, text);
    }

    if (raw.startsWith('cmd:quick_note:')) {
      final text = raw.substring('cmd:quick_note:'.length).trim();
      return await _createNotakNote(sessionId, title: text, body: '');
    }

    // Active guided flows
    switch (step) {
      case LinkerFlowStep.awaitTaskInput:
        return await _createOkumTask(sessionId, raw);

      case LinkerFlowStep.awaitNoteTitle:
        if (raw.contains(' - ') || raw.contains('\n')) {
          final sepIdx = raw.contains(' - ') ? raw.indexOf(' - ') : raw.indexOf('\n');
          final title = raw.substring(0, sepIdx).trim();
          final body = raw
              .substring(sepIdx + (raw.contains(' - ') ? 3 : 1))
              .trim();
          return await _createNotakNote(sessionId, title: title, body: body);
        }
        _draftNoteTitle = raw;
        step = LinkerFlowStep.awaitNoteBody;
        return _botReply(
          sessionId,
          'Got "$_draftNoteTitle". Type note content below or save immediately:',
          chips: const [
            LinkerQuickChip(
              command: 'cmd:note_save_only',
              label: 'Save with title only',
              iconKey: 'check',
            ),
            LinkerQuickChip(command: 'menu:root', label: 'Cancel', iconKey: 'menu'),
          ],
        );

      case LinkerFlowStep.awaitNoteBody:
        final title = _draftNoteTitle ?? 'Quick Note';
        final body = raw == 'cmd:note_save_only' ? '' : raw;
        return await _createNotakNote(sessionId, title: title, body: body);

      case LinkerFlowStep.awaitListTitle:
        final chosenTitle = raw.startsWith('cmd:list_title:')
            ? raw.substring('cmd:list_title:'.length).trim()
            : raw;
        _draftListTitle = chosenTitle.isEmpty ? 'Shopping List' : chosenTitle;
        step = LinkerFlowStep.awaitListItems;
        return _botReply(
          sessionId,
          'List: "$_draftListTitle". Now type items separated by commas or new lines (e.g. bread, milk, eggs):',
          chips: const [
            LinkerQuickChip(command: 'menu:root', label: 'Cancel', iconKey: 'menu'),
          ],
        );

      case LinkerFlowStep.awaitListItems:
        final listTitle = _draftListTitle ?? 'Shopping List';
        return await _createShoppingList(sessionId, listTitle, raw);

      case LinkerFlowStep.awaitPrintClient:
        final clientName = raw.startsWith('cmd:pclient:')
            ? raw.substring('cmd:pclient:'.length).trim()
            : raw;
        _draftPrintClient = clientName.isEmpty ? 'Walk-in Client' : clientName;
        // Look up known phone if existing client
        final knownClients = await DatabaseHelper.instance.getAllPrintClients();
        final match = knownClients.where(
          (c) => c.name.trim().toLowerCase() == _draftPrintClient!.toLowerCase(),
        );
        _draftPrintPhone = match.isNotEmpty ? match.first.phone : null;
        step = LinkerFlowStep.awaitPrintService;
        return _botReply(
          sessionId,
          'Client: $_draftPrintClient. Pick service type:',
          chips: [
            for (final svc in PrintServiceType.values)
              LinkerQuickChip(
                command: 'cmd:pservice:${svc.name}',
                label: '${svc.label} (R${svc.defaultPriceZar.toStringAsFixed(0)})',
                iconKey: 'print',
              ),
            const LinkerQuickChip(command: 'menu:root', label: 'Cancel', iconKey: 'menu'),
          ],
        );

      case LinkerFlowStep.awaitPrintService:
        final selected = _parseServiceType(raw);
        if (selected == null) {
          return _botReply(
            sessionId,
            'Tap one of the service types below:',
            chips: [
              for (final svc in PrintServiceType.values)
                LinkerQuickChip(
                  command: 'cmd:pservice:${svc.name}',
                  label: svc.label,
                  iconKey: 'print',
                ),
              const LinkerQuickChip(command: 'menu:root', label: 'Cancel', iconKey: 'menu'),
            ],
          );
        }
        _draftPrintService = selected;
        step = LinkerFlowStep.awaitPrintQuantity;
        return _botReply(
          sessionId,
          'Service: ${selected.label}. How many copies / units?',
          chips: const [
            LinkerQuickChip(command: 'cmd:pqty:1', label: '1', iconKey: 'tag'),
            LinkerQuickChip(command: 'cmd:pqty:2', label: '2', iconKey: 'tag'),
            LinkerQuickChip(command: 'cmd:pqty:5', label: '5', iconKey: 'tag'),
            LinkerQuickChip(command: 'cmd:pqty:10', label: '10', iconKey: 'tag'),
            LinkerQuickChip(command: 'cmd:pqty:20', label: '20', iconKey: 'tag'),
            LinkerQuickChip(command: 'cmd:pqty:50', label: '50', iconKey: 'tag'),
            LinkerQuickChip(command: 'menu:root', label: 'Cancel', iconKey: 'menu'),
          ],
        );

      case LinkerFlowStep.awaitPrintQuantity:
        final qtyStr = raw.startsWith('cmd:pqty:')
            ? raw.substring('cmd:pqty:'.length).trim()
            : raw;
        final qty = int.tryParse(qtyStr.replaceAll(RegExp(r'[^0-9]'), ''));
        if (qty == null || qty <= 0) {
          return _botReply(
            sessionId,
            'Enter a valid quantity number (or pick a quick count below):',
            chips: const [
              LinkerQuickChip(command: 'cmd:pqty:1', label: '1', iconKey: 'tag'),
              LinkerQuickChip(command: 'cmd:pqty:5', label: '5', iconKey: 'tag'),
              LinkerQuickChip(command: 'cmd:pqty:10', label: '10', iconKey: 'tag'),
              LinkerQuickChip(command: 'menu:root', label: 'Cancel', iconKey: 'menu'),
            ],
          );
        }
        _draftPrintQty = qty;
        final svc = _draftPrintService ?? PrintServiceType.blackPrint;
        final total = qty * svc.defaultPriceZar;
        step = LinkerFlowStep.awaitPrintConfirm;
        return _botReply(
          sessionId,
          'Confirm job: ${_draftPrintClient ?? "Walk-in"} • ${svc.label} × $qty = R ${total.toStringAsFixed(2)}',
          chips: const [
            LinkerQuickChip(
              command: 'cmd:pconfirm:paid',
              label: 'Confirm (Paid)',
              iconKey: 'check',
            ),
            LinkerQuickChip(
              command: 'cmd:pconfirm:unpaid',
              label: 'Confirm (Credit/Debt)',
              iconKey: 'print',
            ),
            LinkerQuickChip(command: 'menu:root', label: 'Cancel', iconKey: 'menu'),
          ],
        );

      case LinkerFlowStep.awaitPrintConfirm:
        final isPaid = lower == 'cmd:pconfirm:paid' ||
            lower == 'paid' ||
            lower == 'confirm';
        final isDebt = lower == 'cmd:pconfirm:unpaid' ||
            lower == 'unpaid' ||
            lower == 'debt' ||
            lower == 'credit';
        if (!isPaid && !isDebt) {
          return _botReply(
            sessionId,
            'Tap Confirm (Paid) or Confirm (Credit/Debt) to save to Qprint:',
            chips: const [
              LinkerQuickChip(
                command: 'cmd:pconfirm:paid',
                label: 'Confirm (Paid)',
                iconKey: 'check',
              ),
              LinkerQuickChip(
                command: 'cmd:pconfirm:unpaid',
                label: 'Confirm (Credit/Debt)',
                iconKey: 'print',
              ),
              LinkerQuickChip(command: 'menu:root', label: 'Cancel', iconKey: 'menu'),
            ],
          );
        }
        return await _savePrintJob(sessionId, isPaid: isPaid);

      case LinkerFlowStep.awaitSearchNotes:
        resetFlow();
        return await _searchNotesReply(sessionId, raw);

      case LinkerFlowStep.awaitSearchDocs:
        resetFlow();
        return await _searchDocsReply(sessionId, raw);

      case LinkerFlowStep.root:
        return await _handleRootFreeText(sessionId, raw);
    }
  }

  Future<LinkerMessage> _handleRootFreeText(
    String sessionId,
    String raw,
  ) async {
    final lower = raw.toLowerCase();

    // Direct power-user text prefixes
    if (lower.startsWith('task:') || lower.startsWith('todo:')) {
      final body = raw.substring(raw.indexOf(':') + 1).trim();
      if (body.isNotEmpty) return await _createOkumTask(sessionId, body);
    }
    if (lower.startsWith('note:')) {
      final body = raw.substring(5).trim();
      if (body.isNotEmpty) {
        return await _createNotakNote(sessionId, title: body, body: '');
      }
    }
    if (lower.startsWith('doc ') || lower.startsWith('doc:')) {
      final q = raw.substring(4).trim();
      return await _searchDocsReply(sessionId, q);
    }

    // Unified offline smart linker search across Notes + Ulwazi Docs + Okum Tasks
    final cards = <LinkerCardData>[];
    final tokens = _tokenizeQuery(raw);

    final notes = await DatabaseHelper.instance.getAllNotes();
    for (final note in notes) {
      final haystack =
          '${note.title} ${note.content} ${note.courseCode} ${note.topic} ${note.tags.join(" ")}'
              .toLowerCase();
      if (_matchesTokens(haystack, tokens)) {
        cards.add(_noteToCard(note));
      }
      if (cards.length >= 4) break;
    }

    final docs = await DatabaseHelper.instance.getAllDocuments();
    int docCount = 0;
    for (final doc in docs) {
      final haystack =
          '${doc.title} ${doc.fileName} ${doc.courseCode} ${doc.topic} ${doc.category}'
              .toLowerCase();
      if (_matchesTokens(haystack, tokens)) {
        cards.add(_docToCard(doc));
        docCount++;
      }
      if (docCount >= 4) break;
    }

    final tasks = await DatabaseHelper.instance.getAllTasks();
    int taskCount = 0;
    for (final task in tasks) {
      final haystack = '${task.title} ${task.description} ${task.docContent}'.toLowerCase();
      if (_matchesTokens(haystack, tokens)) {
        cards.add(_taskToCard(task));
        taskCount++;
      }
      if (taskCount >= 3) break;
    }

    final receipts = await DatabaseHelper.instance.getAllReceipts();
    int receiptCount = 0;
    for (final r in receipts) {
      final haystack =
          '${r.title} ${r.merchant} ${r.groupName} ${r.notes} ${r.totalAmount}'
              .toLowerCase();
      if (_matchesTokens(haystack, tokens)) {
        cards.add(_receiptToCard(r));
        receiptCount++;
      }
      if (receiptCount >= 3) break;
    }

    if (cards.isEmpty) {
      return _botReply(
        sessionId,
        'No notes, docs, or tasks matched "$raw". Want to capture it right now?',
        chips: [
          LinkerQuickChip(
            command: 'cmd:quick_task:$raw',
            label: 'Save as Task',
            iconKey: 'check',
          ),
          LinkerQuickChip(
            command: 'cmd:quick_note:$raw',
            label: 'Save as Note',
            iconKey: 'note',
          ),
          ...rootChips.take(4),
        ],
      );
    }

    return LinkerMessage(
      id: _uuid.v4(),
      sessionId: sessionId,
      role: 'bot',
      text: 'Found ${cards.length} direct link${cards.length == 1 ? "" : "s"} for "$raw":',
      cards: cards,
      chips: [
        LinkerQuickChip(
          command: 'cmd:quick_task:$raw',
          label: 'Also save as Task',
          iconKey: 'check',
        ),
        const LinkerQuickChip(
          command: 'menu:root',
          label: 'Main Menu',
          iconKey: 'menu',
        ),
      ],
      timestamp: DateTime.now(),
    );
  }

  Future<LinkerMessage> _enterPrintClientStep(String sessionId) async {
    step = LinkerFlowStep.awaitPrintClient;
    final clients = await DatabaseHelper.instance.getAllPrintClients();
    final recentNames = <String>[];
    final seen = <String>{};

    for (final c in clients) {
      final key = c.name.trim().toLowerCase();
      if (key.isEmpty || seen.contains(key)) continue;
      seen.add(key);
      recentNames.add(c.name.trim());
      if (recentNames.length >= 5) break;
    }

    if (recentNames.length < 5) {
      final jobs = await DatabaseHelper.instance.getAllPrintJobs();
      for (final j in jobs) {
        final key = j.clientName.trim().toLowerCase();
        if (key.isEmpty || seen.contains(key)) continue;
        seen.add(key);
        recentNames.add(j.clientName.trim());
        if (recentNames.length >= 5) break;
      }
    }

    return _botReply(
      sessionId,
      'Log Qprint Job — tap a recent client or type client name:',
      chips: [
        for (final name in recentNames)
          LinkerQuickChip(
            command: 'cmd:pclient:$name',
            label: name,
            iconKey: 'person',
          ),
        const LinkerQuickChip(command: 'menu:root', label: 'Cancel', iconKey: 'menu'),
      ],
    );
  }

  Future<LinkerMessage> _createOkumTask(String sessionId, String raw) async {
    resetFlow();
    final cleanText = raw.trim();
    if (cleanText.isEmpty) return createInitialGreeting(sessionId);

    final lower = cleanText.toLowerCase();
    String priority = 'medium';
    if (lower.contains('!high') || lower.contains('urgent')) {
      priority = 'high';
    } else if (lower.contains('!low')) {
      priority = 'low';
    }

    DateTime? dueDate;
    if (lower.contains('tomorrow')) {
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      dueDate = DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 18, 0);
    } else if (lower.contains('today')) {
      final now = DateTime.now();
      dueDate = DateTime(now.year, now.month, now.day, 20, 0);
    }

    final tags = OkumScreen.extractTags(cleanText);
    final now = DateTime.now();
    final task = TaskModel(
      id: _uuid.v4(),
      title: cleanText,
      description: tags.map((t) => '#$t').join(' '),
      priority: priority,
      dueDate: dueDate,
      isQuickNote: false,
      createdAt: now,
      updatedAt: now,
    );

    await DatabaseHelper.instance.upsertTask(
      task,
      DeviceIdentity.instance.deviceId,
    );
    SyncEngine.instance.notifyLocalMutation();
    SyncEngine.instance.triggerQuickSync();

    return LinkerMessage(
      id: _uuid.v4(),
      sessionId: sessionId,
      role: 'bot',
      text: 'Task saved to Okum (${priority.toUpperCase()} priority).',
      cards: [_taskToCard(task)],
      chips: const [
        LinkerQuickChip(command: 'cmd:task', label: 'Add Another Task', iconKey: 'check'),
        LinkerQuickChip(command: 'menu:root', label: 'Main Menu', iconKey: 'menu'),
      ],
      timestamp: DateTime.now(),
    );
  }

  Future<LinkerMessage> _createNotakNote(
    String sessionId, {
    required String title,
    required String body,
  }) async {
    resetFlow();
    final cleanTitle = title.trim().isEmpty ? 'Quick Note' : title.trim();
    final now = DateTime.now();
    final tags = OkumScreen.extractTags('$cleanTitle $body');
    final note = NoteModel(
      id: _uuid.v4(),
      title: cleanTitle,
      content: body.trim(),
      tags: tags,
      createdAt: now,
      updatedAt: now,
    );

    await DatabaseHelper.instance.upsertNote(
      note,
      DeviceIdentity.instance.deviceId,
    );
    SyncEngine.instance.notifyLocalMutation();
    SyncEngine.instance.triggerQuickSync();

    return LinkerMessage(
      id: _uuid.v4(),
      sessionId: sessionId,
      role: 'bot',
      text: 'Note saved to Notak. Tap card to open editor:',
      cards: [_noteToCard(note)],
      chips: const [
        LinkerQuickChip(command: 'cmd:note', label: 'New Note', iconKey: 'note'),
        LinkerQuickChip(command: 'menu:root', label: 'Main Menu', iconKey: 'menu'),
      ],
      timestamp: DateTime.now(),
    );
  }

  Future<LinkerMessage> _createShoppingList(
    String sessionId,
    String title,
    String rawItems,
  ) async {
    resetFlow();
    final parts = rawItems
        .split(RegExp(r'[,\n]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final items = [
      for (final item in parts)
        ChecklistItem(id: _uuid.v4(), title: item, isDone: false),
    ];

    final now = DateTime.now();
    final task = TaskModel(
      id: _uuid.v4(),
      title: title,
      priority: 'list',
      docContent: TaskModel.encodeChecklistItems(items),
      createdAt: now,
      updatedAt: now,
    );

    await DatabaseHelper.instance.upsertTask(
      task,
      DeviceIdentity.instance.deviceId,
    );
    SyncEngine.instance.notifyLocalMutation();
    SyncEngine.instance.triggerQuickSync();

    return LinkerMessage(
      id: _uuid.v4(),
      sessionId: sessionId,
      role: 'bot',
      text: 'Shopping list "$title" (${items.length} items) saved to Okum Lists.',
      cards: [_taskToCard(task)],
      chips: const [
        LinkerQuickChip(command: 'cmd:list', label: 'Another List', iconKey: 'cart'),
        LinkerQuickChip(command: 'menu:root', label: 'Main Menu', iconKey: 'menu'),
      ],
      timestamp: DateTime.now(),
    );
  }

  Future<LinkerMessage> _savePrintJob(
    String sessionId, {
    required bool isPaid,
  }) async {
    final client = (_draftPrintClient ?? 'Walk-in Client').trim();
    final phone = _draftPrintPhone;
    final service = _draftPrintService ?? PrintServiceType.blackPrint;
    final qty = _draftPrintQty > 0 ? _draftPrintQty : 1;
    final unitPrice = service.defaultPriceZar;
    final total = qty * unitPrice;
    final now = DateTime.now();

    final job = PrintJob(
      id: _uuid.v4(),
      clientName: client,
      clientPhone: phone,
      serviceType: service,
      quantity: qty,
      pricePerUnit: unitPrice,
      totalPrice: total,
      status: PrintJobStatus.printing,
      paymentStatus:
          isPaid ? PrintPaymentStatus.paid : PrintPaymentStatus.debtAllowed,
      amountPaid: isPaid ? total : 0.0,
      isDebtAllowed: !isPaid,
      createdAt: now,
      updatedAt: now,
    );

    resetFlow();
    await DatabaseHelper.instance.upsertPrintJob(
      job,
      DeviceIdentity.instance.deviceId,
    );
    SyncEngine.instance.notifyLocalMutation();
    SyncEngine.instance.triggerQuickSync();

    return LinkerMessage(
      id: _uuid.v4(),
      sessionId: sessionId,
      role: 'bot',
      text: 'Qprint job logged and live across your app (${isPaid ? "Paid" : "Credit/Debt"}).',
      cards: [
        LinkerCardData(
          type: LinkerCardType.printJob,
          entityId: job.id,
          title: '${job.clientName} — ${job.serviceType.label}',
          subtitle:
              '${job.quantity} units • R ${job.totalPrice.toStringAsFixed(2)} • ${job.paymentStatus.label}',
          badge: isPaid ? 'PAID' : 'DEBT',
        ),
      ],
      chips: const [
        LinkerQuickChip(command: 'cmd:print', label: 'Log Another Job', iconKey: 'print'),
        LinkerQuickChip(command: 'menu:root', label: 'Main Menu', iconKey: 'menu'),
      ],
      timestamp: DateTime.now(),
    );
  }

  Future<LinkerMessage> _searchNotesReply(String sessionId, String query) async {
    final tokens = _tokenizeQuery(query);
    final notes = await DatabaseHelper.instance.getAllNotes();
    final tasks = await DatabaseHelper.instance.getAllTasks();

    final cards = <LinkerCardData>[];
    for (final note in notes) {
      final hay =
          '${note.title} ${note.content} ${note.courseCode} ${note.topic} ${note.tags.join(" ")}'
              .toLowerCase();
      if (tokens.isEmpty || _matchesTokens(hay, tokens)) {
        cards.add(_noteToCard(note));
      }
      if (cards.length >= 6) break;
    }

    for (final t in tasks.where((t) => t.isQuickNote)) {
      final hay = '${t.title} ${t.description}'.toLowerCase();
      if (tokens.isEmpty || _matchesTokens(hay, tokens)) {
        cards.add(_taskToCard(t));
      }
      if (cards.length >= 8) break;
    }

    return LinkerMessage(
      id: _uuid.v4(),
      sessionId: sessionId,
      role: 'bot',
      text: cards.isEmpty
          ? 'No notes matched "$query".'
          : tokens.isEmpty
              ? 'Recent notes — tap any card to open directly:'
              : 'Found ${cards.length} matching note${cards.length == 1 ? "" : "s"}:',
      cards: cards,
      chips: [
        if (query.trim().isNotEmpty && cards.isEmpty)
          LinkerQuickChip(
            command: 'cmd:quick_note:${query.trim()}',
            label: 'Create Note "$query"',
            iconKey: 'note',
          ),
        const LinkerQuickChip(
          command: 'cmd:search_notes',
          label: 'Search Again',
          iconKey: 'search_note',
        ),
        const LinkerQuickChip(command: 'menu:root', label: 'Main Menu', iconKey: 'menu'),
      ],
      timestamp: DateTime.now(),
    );
  }

  Future<LinkerMessage> _searchDocsReply(String sessionId, String query) async {
    final tokens = _tokenizeQuery(query);
    final docs = await DatabaseHelper.instance.getAllDocuments();

    final cards = <LinkerCardData>[];
    for (final doc in docs) {
      final hay =
          '${doc.title} ${doc.fileName} ${doc.courseCode} ${doc.topic} ${doc.category}'
              .toLowerCase();
      if (tokens.isEmpty || _matchesTokens(hay, tokens)) {
        cards.add(_docToCard(doc));
      }
      if (cards.length >= 8) break;
    }

    return LinkerMessage(
      id: _uuid.v4(),
      sessionId: sessionId,
      role: 'bot',
      text: cards.isEmpty
          ? 'No Ulwazi files matched "$query".'
          : tokens.isEmpty
              ? 'Recent Ulwazi files — tap any card to open directly:'
              : 'Found ${cards.length} Ulwazi file${cards.length == 1 ? "" : "s"} — tap to open:',
      cards: cards,
      chips: const [
        LinkerQuickChip(
          command: 'cmd:search_docs',
          label: 'Search Another File',
          iconKey: 'search_doc',
        ),
        LinkerQuickChip(command: 'menu:root', label: 'Main Menu', iconKey: 'menu'),
      ],
      timestamp: DateTime.now(),
    );
  }

  PrintServiceType? _parseServiceType(String raw) {
    if (raw.startsWith('cmd:pservice:')) {
      final name = raw.substring('cmd:pservice:'.length).trim();
      for (final svc in PrintServiceType.values) {
        if (svc.name == name) return svc;
      }
    }
    final lower = raw.toLowerCase();
    if (lower.contains('col')) return PrintServiceType.colourPrint;
    if (lower.contains('typ')) return PrintServiceType.typing;
    if (lower.contains('cv')) return PrintServiceType.cvWriting;
    if (lower.contains('pic') || lower.contains('photo')) {
      return PrintServiceType.picture;
    }
    if (lower.contains('bw') || lower.contains('black') || lower.contains('print')) {
      return PrintServiceType.blackPrint;
    }
    if (lower.contains('custom')) return PrintServiceType.custom;
    return null;
  }

  List<String> _tokenizeQuery(String query) {
    return query
        .toLowerCase()
        .split(RegExp(r'[\s_\-/]+'))
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
  }

  bool _matchesTokens(String haystack, List<String> tokens) {
    if (tokens.isEmpty) return true;
    for (final token in tokens) {
      if (!haystack.contains(token)) return false;
    }
    return true;
  }

  LinkerCardData _noteToCard(NoteModel note) {
    final snippet = note.content.trim().replaceAll('\n', ' ');
    final shortBody = snippet.length > 70 ? '${snippet.substring(0, 70)}...' : snippet;
    final subParts = <String>[
      if (note.courseCode.trim().isNotEmpty) note.courseCode.trim(),
      if (shortBody.isNotEmpty) shortBody,
    ];
    return LinkerCardData(
      type: LinkerCardType.note,
      entityId: note.id,
      title: note.title.trim().isEmpty ? 'Untitled Note' : note.title.trim(),
      subtitle: subParts.isEmpty ? 'Open note in Notak' : subParts.join(' • '),
      badge: 'NOTAK',
    );
  }

  LinkerCardData _docToCard(DocumentModel doc) {
    final sizeMb = doc.fileSize / (1024 * 1024);
    final sizeStr = sizeMb >= 1
        ? '${sizeMb.toStringAsFixed(1)} MB'
        : '${(doc.fileSize / 1024).ceil()} KB';
    final subParts = <String>[
      if (doc.courseCode.trim().isNotEmpty) doc.courseCode.trim(),
      doc.category,
      sizeStr,
    ];
    return LinkerCardData(
      type: LinkerCardType.document,
      entityId: doc.id,
      title: doc.title.trim().isEmpty ? doc.fileName : doc.title.trim(),
      subtitle: subParts.join(' • '),
      badge: doc.isDownloaded ? 'CACHED' : 'ULWAZI',
    );
  }

  LinkerCardData _taskToCard(TaskModel task) {
    final isList = task.isList;
    final subtitle = isList
        ? '${task.checklistItems.length} item(s) • Shopping List'
        : (task.isQuickNote ? 'Okum Idea / Note' : 'Okum Task • ${task.priority}');
    return LinkerCardData(
      type: LinkerCardType.task,
      entityId: task.id,
      title: task.title,
      subtitle: subtitle,
      badge: isList ? 'LIST' : (task.isQuickNote ? 'IDEA' : 'TASK'),
      extra: {'is_list': isList, 'is_note': task.isQuickNote},
    );
  }

  LinkerCardData _receiptToCard(ReceiptModel r) {
    final pricePart =
        r.totalAmount > 0 ? '${r.currency} ${r.totalAmount.toStringAsFixed(2)}' : null;
    final sub = [
      if (r.merchant.isNotEmpty) r.merchant,
      r.groupName,
      ?pricePart,
    ].join(' • ');
    return LinkerCardData(
      type: LinkerCardType.receipt,
      entityId: r.id,
      title: r.title,
      subtitle: sub,
      badge: 'RECEIPT',
    );
  }

  LinkerMessage _botReply(
    String sessionId,
    String text, {
    List<LinkerCardData> cards = const [],
    List<LinkerQuickChip> chips = const [],
  }) {
    return LinkerMessage(
      id: _uuid.v4(),
      sessionId: sessionId,
      role: 'bot',
      text: text,
      cards: cards,
      chips: chips,
      timestamp: DateTime.now(),
    );
  }
}
