import 'dart:convert';

enum ChecklistItemStatus {
  pending,
  done,
  unavailable;

  static ChecklistItemStatus fromDynamic(dynamic raw, {bool fallbackDone = false}) {
    if (raw is String) {
      switch (raw.trim().toLowerCase()) {
        case 'done':
        case 'found':
        case 'bought':
          return ChecklistItemStatus.done;
        case 'unavailable':
        case 'out_of_stock':
        case 'missing':
        case 'x':
          return ChecklistItemStatus.unavailable;
        case 'pending':
        case 'open':
          return ChecklistItemStatus.pending;
      }
    }
    return fallbackDone ? ChecklistItemStatus.done : ChecklistItemStatus.pending;
  }
}

enum ListCurrency {
  usd('USD', 'USD', '\$'),
  zar('ZAR', 'Rand', 'R'),
  zwg('ZWG', 'ZWG', 'ZWG');

  final String code;
  final String label;
  final String symbol;

  const ListCurrency(this.code, this.label, this.symbol);

  String format(double amount) {
    final fixed = amount.toStringAsFixed(2);
    switch (this) {
      case ListCurrency.usd:
        return '\$$fixed';
      case ListCurrency.zar:
        return 'R $fixed';
      case ListCurrency.zwg:
        return 'ZWG $fixed';
    }
  }

  static ListCurrency fromCode(String? raw) {
    switch ((raw ?? '').trim().toUpperCase()) {
      case 'ZAR':
      case 'RAND':
      case 'R':
        return ListCurrency.zar;
      case 'ZWG':
      case 'ZIG':
        return ListCurrency.zwg;
      case 'USD':
      case '\$':
      default:
        return ListCurrency.usd;
    }
  }
}

class ChecklistItem {
  final String id;
  final String title;
  final ChecklistItemStatus status;
  final double? price;

  ChecklistItem({
    required this.id,
    required this.title,
    bool isDone = false,
    ChecklistItemStatus? status,
    this.price,
  }) : status = status ??
            (isDone ? ChecklistItemStatus.done : ChecklistItemStatus.pending);

  bool get isDone => status == ChecklistItemStatus.done;
  bool get isUnavailable => status == ChecklistItemStatus.unavailable;
  bool get isPending => status == ChecklistItemStatus.pending;
  bool get hasPrice => price != null && price! > 0;

  ChecklistItem copyWith({
    String? title,
    bool? isDone,
    ChecklistItemStatus? status,
    double? price,
    bool clearPrice = false,
  }) {
    final nextStatus = status ??
        (isDone != null
            ? (isDone ? ChecklistItemStatus.done : ChecklistItemStatus.pending)
            : this.status);
    return ChecklistItem(
      id: id,
      title: title ?? this.title,
      status: nextStatus,
      price: clearPrice ? null : (price ?? this.price),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'is_done': isDone,
        'status': status.name,
        if (price != null) 'price': price,
      };

  factory ChecklistItem.fromMap(Map<String, dynamic> map) {
    final legacyDone = map['is_done'] == true || map['is_done'] == 1;
    final rawPrice = map['price'];
    double? parsedPrice;
    if (rawPrice is num) {
      parsedPrice = rawPrice.toDouble();
    } else if (rawPrice is String && rawPrice.trim().isNotEmpty) {
      parsedPrice = double.tryParse(rawPrice.trim());
    }
    return ChecklistItem(
      id: map['id']?.toString() ?? '',
      title: map['title']?.toString() ?? '',
      status: ChecklistItemStatus.fromDynamic(
        map['status'],
        fallbackDone: legacyDone,
      ),
      price: parsedPrice,
    );
  }
}

/// Rich structured payload persisted inside `TaskModel.docContent` (`checklist:{...}`)
/// for upgraded Okum Shopping Lists. Backward-compatible with legacy `checklist:[...]` arrays.
class ShoppingListData {
  final List<ChecklistItem> items;
  final String currencyCode; // 'USD', 'ZAR', 'ZWG'
  final List<String> imageHashes; // max 2 CAS blob hashes
  final String? receiptId;
  final String? receiptTitle;
  final String? receiptBlobHash;
  final DateTime? closedAt;

  const ShoppingListData({
    this.items = const [],
    this.currencyCode = 'USD',
    this.imageHashes = const [],
    this.receiptId,
    this.receiptTitle,
    this.receiptBlobHash,
    this.closedAt,
  });

  ListCurrency get currency => ListCurrency.fromCode(currencyCode);

  int get doneCount => items.where((i) => i.isDone).length;
  int get unavailableCount => items.where((i) => i.isUnavailable).length;
  int get pendingCount => items.where((i) => i.isPending).length;

  bool get hasAnyPrice => items.any((i) => i.price != null && i.price! > 0);
  double get foundTotal => items
      .where((i) => i.isDone && i.price != null)
      .fold<double>(0.0, (sum, i) => sum + (i.price ?? 0.0));
  double get pendingTotal => items
      .where((i) => i.isPending && i.price != null)
      .fold<double>(0.0, (sum, i) => sum + (i.price ?? 0.0));
  double get unavailableTotal => items
      .where((i) => i.isUnavailable && i.price != null)
      .fold<double>(0.0, (sum, i) => sum + (i.price ?? 0.0));
  double get activeTotal => foundTotal + pendingTotal;

  bool get hasLinkedReceipt =>
      (receiptId != null && receiptId!.trim().isNotEmpty) ||
      (receiptBlobHash != null && receiptBlobHash!.trim().isNotEmpty);

  bool get isClosed => closedAt != null;

  ShoppingListData copyWith({
    List<ChecklistItem>? items,
    String? currencyCode,
    List<String>? imageHashes,
    String? receiptId,
    String? receiptTitle,
    String? receiptBlobHash,
    bool clearReceipt = false,
    DateTime? closedAt,
    bool clearClosedAt = false,
  }) {
    final cleanedImages = (imageHashes ?? this.imageHashes)
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .take(TaskModel.maxListImages)
        .toList();
    return ShoppingListData(
      items: items ?? this.items,
      currencyCode: ListCurrency.fromCode(currencyCode ?? this.currencyCode).code,
      imageHashes: cleanedImages,
      receiptId: clearReceipt ? null : (receiptId ?? this.receiptId),
      receiptTitle: clearReceipt ? null : (receiptTitle ?? this.receiptTitle),
      receiptBlobHash:
          clearReceipt ? null : (receiptBlobHash ?? this.receiptBlobHash),
      closedAt: clearClosedAt ? null : (closedAt ?? this.closedAt),
    );
  }

  Map<String, dynamic> toMap() => {
        'v': 2,
        'currency': currency.code,
        'image_hashes':
            imageHashes.take(TaskModel.maxListImages).toList(),
        if (receiptId != null && receiptId!.isNotEmpty) 'receipt_id': receiptId,
        if (receiptTitle != null && receiptTitle!.isNotEmpty)
          'receipt_title': receiptTitle,
        if (receiptBlobHash != null && receiptBlobHash!.isNotEmpty)
          'receipt_blob_hash': receiptBlobHash,
        if (closedAt != null) 'closed_at': closedAt!.millisecondsSinceEpoch,
        'items': items.map((i) => i.toMap()).toList(),
      };

  factory ShoppingListData.fromMap(Map<String, dynamic> map) {
    final rawItems = map['items'] as List<dynamic>? ?? const [];
    final rawImages = map['image_hashes'] as List<dynamic>? ?? const [];
    final rawClosed = map['closed_at'];
    DateTime? parsedClosed;
    if (rawClosed is int && rawClosed > 0) {
      parsedClosed = DateTime.fromMillisecondsSinceEpoch(rawClosed);
    }

    return ShoppingListData(
      items: rawItems
          .whereType<Map>()
          .map((m) => ChecklistItem.fromMap(Map<String, dynamic>.from(m)))
          .toList(),
      currencyCode: ListCurrency.fromCode(map['currency']?.toString()).code,
      imageHashes: rawImages
          .map((e) => e.toString().trim())
          .where((s) => s.isNotEmpty)
          .take(TaskModel.maxListImages)
          .toList(),
      receiptId: map['receipt_id']?.toString(),
      receiptTitle: map['receipt_title']?.toString(),
      receiptBlobHash: map['receipt_blob_hash']?.toString(),
      closedAt: parsedClosed,
    );
  }
}

class TaskModel {
  final String id;
  final String title;
  final String description;
  final bool isCompleted;
  final bool isQuickNote; // quick scratch note vs action task
  final String priority; // 'high', 'medium', 'low', 'list'
  final DateTime? dueDate;
  final String docContent;
  final int satisfactionPercent;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  TaskModel({
    required this.id,
    required this.title,
    this.description = '',
    this.isCompleted = false,
    this.isQuickNote = false,
    this.priority = 'medium',
    this.dueDate,
    this.docContent = '',
    this.satisfactionPercent = 80,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  static const String gnrePicsPrefix = 'gnre_pics:';
  static const int maxGnreImages = 4;
  static const int maxListImages = 2;
  static const String checklistPrefix = 'checklist:';

  bool get isList => priority == 'list';

  /// Parses upgraded v2 `checklist:{...}` payloads AND legacy `checklist:[...]` arrays seamlessly.
  ShoppingListData get shoppingListData {
    final raw = docContent.trim();
    if (!raw.startsWith(checklistPrefix)) {
      return const ShoppingListData();
    }
    final jsonStr = raw.substring(checklistPrefix.length).trim();
    if (jsonStr.isEmpty) return const ShoppingListData();
    try {
      final decoded = jsonDecode(jsonStr);
      if (decoded is Map) {
        return ShoppingListData.fromMap(Map<String, dynamic>.from(decoded));
      }
      if (decoded is List) {
        final items = decoded
            .whereType<Map>()
            .map((e) => ChecklistItem.fromMap(Map<String, dynamic>.from(e)))
            .toList();
        return ShoppingListData(items: items);
      }
    } catch (_) {}
    return const ShoppingListData();
  }

  static String encodeShoppingListData(ShoppingListData data) {
    return '$checklistPrefix${jsonEncode(data.toMap())}';
  }

  List<ChecklistItem> get checklistItems => shoppingListData.items;

  static String encodeChecklistItems(List<ChecklistItem> items) {
    if (items.isEmpty) return '';
    final list = items.map((i) => i.toMap()).toList();
    return '$checklistPrefix${jsonEncode(list)}';
  }

  int get completedChecklistCount => shoppingListData.doneCount;
  int get unavailableChecklistCount => shoppingListData.unavailableCount;
  int get pendingChecklistCount => shoppingListData.pendingCount;
  bool get isListClosed => isList && (isCompleted || shoppingListData.isClosed);

  List<String> get listImageHashes => shoppingListData.imageHashes;

  List<String> get gnreImageHashes {
    final raw = docContent.trim();
    if (!raw.startsWith(gnrePicsPrefix)) return const [];
    final payload = raw.substring(gnrePicsPrefix.length).trim();
    if (payload.isEmpty) return const [];
    return payload
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .take(maxGnreImages)
        .toList();
  }

  /// All CAS image blob hashes referenced by this task or shopping list
  /// (used by SyncEngine to replicate photos seamlessly across peers).
  List<String> get allAttachmentBlobHashes {
    final hashes = <String>{
      ...gnreImageHashes,
      ...listImageHashes,
    };
    final recHash = shoppingListData.receiptBlobHash;
    if (recHash != null && recHash.trim().isNotEmpty) {
      hashes.add(recHash.trim());
    }
    return hashes.toList();
  }

  static String encodeGnreImageHashes(List<String> hashes) {
    final clean = hashes
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .take(maxGnreImages)
        .toList();
    if (clean.isEmpty) return '';
    return '$gnrePicsPrefix${clean.join(',')}';
  }

  int get wordCount {
    if (docContent.trim().isEmpty) return 0;
    return docContent.trim().split(RegExp(r'\s+')).length;
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'description': description,
      'is_completed': isCompleted ? 1 : 0,
      'is_quick_note': isQuickNote ? 1 : 0,
      'priority': priority,
      'due_date': dueDate?.millisecondsSinceEpoch,
      'doc_content': docContent,
      'satisfaction_percent': satisfactionPercent,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
      'is_deleted': isDeleted ? 1 : 0,
    };
  }

  factory TaskModel.fromMap(Map<String, dynamic> map) {
    return TaskModel(
      id: map['id'] as String,
      title: map['title'] as String? ?? '',
      description: map['description'] as String? ?? '',
      isCompleted: (map['is_completed'] as int? ?? 0) == 1,
      isQuickNote: (map['is_quick_note'] as int? ?? 0) == 1,
      priority: map['priority'] as String? ?? 'medium',
      dueDate: map['due_date'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['due_date'] as int)
          : null,
      docContent: map['doc_content'] as String? ?? '',
      satisfactionPercent: (map['satisfaction_percent'] as int?) ?? 80,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        map['created_at'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        map['updated_at'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }

  TaskModel copyWith({
    String? title,
    String? description,
    bool? isCompleted,
    bool? isQuickNote,
    String? priority,
    DateTime? dueDate,
    String? docContent,
    int? satisfactionPercent,
    DateTime? updatedAt,
    bool? isDeleted,
  }) {
    return TaskModel(
      id: id,
      title: title ?? this.title,
      description: description ?? this.description,
      isCompleted: isCompleted ?? this.isCompleted,
      isQuickNote: isQuickNote ?? this.isQuickNote,
      priority: priority ?? this.priority,
      dueDate: dueDate ?? this.dueDate,
      docContent: docContent ?? this.docContent,
      satisfactionPercent: satisfactionPercent ?? this.satisfactionPercent,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}
