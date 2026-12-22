import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';

import '../constants/constants.dart';
import '../storage/app_storage.dart';
import '../storage/blob_storage.dart';

class AppUpdateInfo {
  final String fileName;
  final String platform; // 'android', 'linux', etc.
  final String version;
  final int buildNumber;
  final int fileSize;
  final String fileHash;
  final String downloadUrl;
  final String? localPath;
  final bool isDownloaded;
  final String? updateName;
  final List<String> changelog;

  AppUpdateInfo({
    required this.fileName,
    required this.platform,
    required this.version,
    required this.buildNumber,
    required this.fileSize,
    required this.fileHash,
    required this.downloadUrl,
    this.localPath,
    this.isDownloaded = false,
    this.updateName,
    this.changelog = const [],
  });

  Map<String, dynamic> toJson() {
    return {
      'file_name': fileName,
      'platform': platform,
      'version': version,
      'build_number': buildNumber,
      'file_size': fileSize,
      'file_hash': fileHash,
      'download_url': downloadUrl,
      'local_path': localPath,
      'is_downloaded': isDownloaded,
      'update_name': updateName,
      'changelog': changelog,
    };
  }

  factory AppUpdateInfo.fromJson(Map<String, dynamic> json) {
    List<String> parsedChangelog = [];
    if (json['changelog'] is List) {
      parsedChangelog = (json['changelog'] as List).map((e) => e.toString()).toList();
    }

    return AppUpdateInfo(
      fileName: json['file_name'] as String? ?? 'update.apk',
      platform: json['platform'] as String? ?? 'android',
      version: json['version'] as String? ?? AppConstants.appVersion,
      buildNumber: json['build_number'] as int? ?? AppConstants.appBuildNumber,
      fileSize: json['file_size'] as int? ?? 0,
      fileHash: json['file_hash'] as String? ?? '',
      downloadUrl: json['download_url'] as String? ?? '',
      localPath: json['local_path'] as String?,
      isDownloaded: json['is_downloaded'] as bool? ?? false,
      updateName: json['update_name'] as String?,
      changelog: parsedChangelog,
    );
  }

  AppUpdateInfo copyWith({
    String? localPath,
    bool? isDownloaded,
    String? updateName,
    List<String>? changelog,
  }) {
    return AppUpdateInfo(
      fileName: fileName,
      platform: platform,
      version: version,
      buildNumber: buildNumber,
      fileSize: fileSize,
      fileHash: fileHash,
      downloadUrl: downloadUrl,
      localPath: localPath ?? this.localPath,
      isDownloaded: isDownloaded ?? this.isDownloaded,
      updateName: updateName ?? this.updateName,
      changelog: changelog ?? this.changelog,
    );
  }
}

class UpdateManager {
  static final UpdateManager instance = UpdateManager._internal();

  UpdateManager._internal();

  /// Scans ~/Zwanane/updates/ (and root ~/Zwanane/) for any local update files (e.g. .apk or linux bundle)
  Future<List<AppUpdateInfo>> getLocalAvailableUpdates() async {
    final List<AppUpdateInfo> updates = [];
    final Set<String> seenNames = {};

    try {
      final updatesDir = await AppStorage.instance.updatesDir;
      final rootDir = await AppStorage.instance.rootDir;

      final dirsToScan = [updatesDir, rootDir];

      for (final dir in dirsToScan) {
        if (!await dir.exists()) continue;

        final entries = dir.listSync();
        for (final entry in entries) {
          if (entry is File) {
            final fileName = basename(entry.path);
            final ext = extension(entry.path).toLowerCase();

            // We look for .apk files (Android updates) or .deb/.tar.gz/.AppImage (Linux)
            if (ext == '.apk' || ext == '.appimage' || ext == '.deb' || (ext == '.gz' && fileName.endsWith('.tar.gz'))) {
              if (seenNames.contains(fileName)) continue;
              seenNames.add(fileName);

              final info = await _parseUpdateFile(entry);
              if (info != null) {
                updates.add(info);
              }
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Error scanning local updates: $e');
    }

    // Retain only the single latest update package per platform (clean space-saving rule)
    final Map<String, AppUpdateInfo> latestByPlatform = {};
    for (final u in updates) {
      final existing = latestByPlatform[u.platform];
      if (existing == null || isVersionHigher(u.version, u.buildNumber, existing.version, existing.buildNumber)) {
        latestByPlatform[u.platform] = u;
      }
    }
    return latestByPlatform.values.toList();
  }

  /// Resolves the local File handle for an update file by name
  Future<File?> getLocalUpdateFile(String fileName) async {
    final updatesDir = await AppStorage.instance.updatesDir;
    final fileInUpdates = File(join(updatesDir.path, fileName));
    if (await fileInUpdates.exists()) return fileInUpdates;

    final rootDir = await AppStorage.instance.rootDir;
    final fileInRoot = File(join(rootDir.path, fileName));
    if (await fileInRoot.exists()) return fileInRoot;

    return null;
  }

  /// Checks if a given update file is already present in ~/Zwanane/updates/
  Future<File?> getDownloadedFile(String fileName, {String? expectedHash}) async {
    final updatesDir = await AppStorage.instance.updatesDir;
    final file = File(join(updatesDir.path, fileName));
    if (await file.exists()) {
      if (expectedHash != null && expectedHash.isNotEmpty) {
        final hash = await BlobStorage.instance.calculateFileHash(file);
        if (hash == expectedHash) return file;
      } else {
        return file;
      }
    }
    return null;
  }

  /// Helper to compare whether v1+b1 is strictly newer than v2+b2
  static bool isVersionHigher(String v1, int b1, String v2, int b2) {
    final p1 = v1.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final p2 = v2.split('.').map((e) => int.tryParse(e) ?? 0).toList();

    for (int i = 0; i < 3; i++) {
      final part1 = i < p1.length ? p1[i] : 0;
      final part2 = i < p2.length ? p2[i] : 0;
      if (part1 > part2) return true;
      if (part1 < part2) return false;
    }

    if (b1 > b2) return true;
    if (b1 < b2) return false;
    return false;
  }

  Future<AppUpdateInfo?> _parseUpdateFile(File file) async {
    try {
      final fileName = basename(file.path);
      final fileSize = await file.length();
      if (fileSize <= 0) return null;

      final fileHash = await BlobStorage.instance.calculateFileHash(file);
      final ext = extension(file.path).toLowerCase();
      final platform = ext == '.apk' ? 'android' : 'linux';

      // Check for companion metadata json (e.g. file.apk.json, file.json, or file.tar.gz.json)
      File? companionJson;
      final candidates = [
        File('${file.path}.json'),
        File('${file.path.replaceAll(RegExp(r'\.tar\.gz$'), '')}.json'),
        File('${file.path.replaceAll(RegExp(r'\.[^.]+$'), '')}.json'),
      ];
      for (final cand in candidates) {
        if (await cand.exists()) {
          companionJson = cand;
          break;
        }
      }

      String version = AppConstants.appVersion;
      int buildNumber = AppConstants.appBuildNumber;
      String? updateName;
      List<String> changelog = [];

      if (companionJson != null && await companionJson.exists()) {
        try {
          final jsonStr = await companionJson.readAsString();
          final map = jsonDecode(jsonStr) as Map<String, dynamic>;
          version = map['version'] as String? ?? version;
          buildNumber = map['build_number'] as int? ?? buildNumber;
          updateName = map['update_name'] as String?;
          if (map['changelog'] is List) {
            changelog = (map['changelog'] as List).map((e) => e.toString()).take(3).toList();
          }
        } catch (_) {}
      } else {
        // Try regex match on filename e.g. "zwanane-v1.0.1+2.apk" or "zwanane-1.0.2.apk"
        final regex = RegExp(r'v?(\d+\.\d+(?:\.\d+)?)(?:\+(\d+))?');
        final match = regex.firstMatch(fileName);
        if (match != null) {
          version = match.group(1) ?? version;
          if (match.group(2) != null) {
            buildNumber = int.tryParse(match.group(2)!) ?? buildNumber;
          }
        }
      }

      // Default smart changelog if not explicitly present in JSON
      if (version == '1.1.4' && (buildNumber >= 18 || fileName.contains('+18'))) {
        updateName ??= 'Zwanane v1.1.4 Finale — Qprint Studio, Uplite, Focusy 5Q Quiz, All Courses, mReceipt Workbench & HD Splash';
        if (changelog.isEmpty) {
          changelog = [
            'Qprint Studio Clean-Canvas UI & iLearn Bridge: 2-column Print Desk cockpit, Master-Detail Clients CRM, 1-tap \$5 ink/paper restock Cashbox, Bento Analytics, studio craft modals, and live iLearn Bridge export',
            'Uplite Ambient Study Pulse & App Review: Replaced Federal Reserve with proactive study-nudge inbox (with lossless Debts/Debtors migration into Notak), plus dual-track Liked/Bug app feedback',
            'Focusy AI + 5Q Quiz, All-Courses Hub, mReceipt Workbench, HD Splash & Clean Focus Room Switcher: Multi-model streaming + 0-token offline brain, All-Courses workspace with LTrack drawer, zero-rebuild mReceipt sanitization, HD kinetic splash, and dedicated Focus Room pill beside Notes & Ulwazi Focus',
          ];
        }
      } else if (version == '1.1.4' && (buildNumber >= 17 || fileName.contains('+17'))) {
        updateName ??= 'Timio Netflix Marquee, 25m Quick Read & Dashboard Ulwazi Focus Update';
        if (changelog.isEmpty) {
          changelog = [
            'Netflix-Style Timio Lock Marquee & 25m Quick Read: Smooth 2s slideshow across Guard, 3 unpredictable active-course Ulwazi book cards (1-tap 25m unlock straight into Focus Room), and procedurally themed Active Course cards',
            'Active Courses & Upgraded Timio Categories: Replaced quick templates with General + Active Focus Room courses for 2-tap course tagging, added Assignment, Test & Research pills, and removed Deep Focus',
            'Landing Dashboard Ulwazi Focus Bookshelf: Compact Library-style active-course book grid beside Notes with smooth transitions and a smart 5-minute auto-switch from Notes to Ulwazi Focus',
          ];
        }
      } else if (version == '1.1.4' && (buildNumber >= 16 || fileName.contains('+16'))) {
        updateName ??= 'Smart AI Markdown, Scrollable Tables & Clean Notak/Okum Update';
        if (changelog.isEmpty) {
          changelog = [
            'Smart Auto-Detect AI Markdown in Notak & Focus Room: Plain handwritten notes stay pure ruled diary paper, while AI pastes render cleanly on PatrickHand paper with zero raw hashes and a 1-tap Edit toggle',
            'Bulletproof Scrollable Tables, Code & Checklists: Wide AI comparison tables scroll smoothly with Copy Table, code blocks get language tags + Copy, and interactive - [ ] checklists save & P2P-sync',
            'Clean Okum, Focusy AI & PDF Tables: Auto-detected Markdown in Okum tasks/notes, hash/pipe-free dashboard previews with hardened #tag parsing, matching Focusy tables, and bordered PDF table exports',
          ];
        }
      } else if (version == '1.1.4' && (buildNumber >= 15 || fileName.contains('+15'))) {
        updateName ??= 'Timio Interactive & Analytics, Focus Room v2 & Upgraded Lists Update';
        if (changelog.isEmpty) {
          changelog = [
            'Interactive 48h Timio, Analytics & Moment of Madness: Responsive drag/resize timeline, zero-rebuild curated Analytics with Focus x Zwanane tracking, and honest 5-min bypass unlocks',
            'Focus Room v2 & 1-Click NUST Navigation: Smooth curtain gestures, Focus launcher with embedded Focusy AI in LeftV/RightV, pure Notak diary paper, Ulwazi doc thumbnails + Cover Grid, and direct Dashboard links',
            'Upgraded Shopping Lists: USD/Rand/ZWG currencies with live auto-totals, Out-of-Stock (X) items, explicit Close/Reopen List, Created/Modified timestamps, max-2 P2P photos, and linked mReceipts',
          ];
        }
      } else if (version == '1.1.4' && (buildNumber >= 13 || fileName.contains('+13'))) {
        updateName ??= 'Focus Room Studio, Gateway Morning Press & Activity Tracking Update';
        if (changelog.isEmpty) {
          changelog = [
            'Hidden Focus Room & Dual-Pane Studio: Pull/scroll from Dashboard top to reveal active module workspaces with 3 expandable panels (Notak notes, Ulwazi in-pane PDF/doc reader, Okum #coursecode tasks) and resizable LeftV/RightV panes',
            'Gateway-Grade Morning Press: Reliable Groq daily briefs with key takeaways, editorial backdrop imagery, 5 clickable category tabs, Read Source links, and auto-advance play/pause',
            'Focus Room Activity Tracking: P2P-synced Focus Room open tracking line plotted in Emerald Mint alongside Day & Night study across Focus Room, STrack, and Ulwazi graphs',
          ];
        }
      } else if (version == '1.1.4' && (buildNumber >= 12 || fileName.contains('+12'))) {
        updateName ??= 'Timio 48h Timeline, Print-Ready PDF Share & Resilient mReceipt Sync Update';
        if (changelog.isEmpty) {
          changelog = [
            'Timio 48h Intrusive Timeline & Hourglass Engine: Replaces duplicate NUST dashboard with 5 academic icons atop Timio, persistent lockscreen/heads-up alerts, quiet hours, and intrusive takeover guard',
            'Print-Ready Zwanane PDF Generator: Export and share Notak notes, Okum tasks, shopping lists, and Timio schedules as crisp white A4 PDFs with metadata headers, smooth page breaks, page numbers, and Teqmaster colophon',
            'Resilient mReceipt Sync & Camera Recovery: Fixes cross-device receipt & photo blob replication and durably recovers camera captures across Android OS restarts',
          ];
        }
      } else if (version == '1.1.4' && (buildNumber >= 11 || fileName.contains('+11'))) {
        updateName ??= 'mReceipt Camera Vault, Smart Notak Lines & Dedicated Okum Pages Update';
        if (changelog.isEmpty) {
          changelog = [
            'mReceipt Vault & Camera Autosave: Capture physical receipts via camera with instant autosave, custom groups, price lookup, P2P sync, share, and print',
            'Morning Press Fixes & On-Demand New 4: Cleaned HTML/entity parsing, fixed partial offline cache locks, added reader sheet, and Added New 4 refresh button',
            'Smart Notak Ruled Lines & Dedicated Okum Workspace: Scroll-synced notebook rules and full-page Task/List/Note view linked directly from Okum and Linker Bot',
          ];
        }
      } else if (version == '1.1.4' && (buildNumber >= 10 || fileName.contains('+10'))) {
        updateName ??= 'Theme Toggle, Qprint Clients CRM & Quick Linker Bot Update';
        if (changelog.isEmpty) {
          changelog = [
            'Dark / Light Theme Toggle & Compact Headers: Live theme switcher beside the icon-only mesh indicator and space-saving Qprint exchange badge',
            'Qprint Clients CRM & Trends: Dedicated searchable Clients tab with editable profiles, visit frequency trends, and per-service print breakdowns',
            'Offline Quick Linker Bot: Full-screen menu chatbot beside Okum icons opening in fresh chats with persisted history, 0ms task/list/job logging, and direct Note/Ulwazi links',
          ];
        }
      } else if (version == '1.1.4' && (buildNumber >= 9 || fileName.contains('+9'))) {
        updateName ??= 'Performance Boost, Instant List Sync & Focusy Vault Update';
        if (changelog.isEmpty) {
          changelog = [
            'Performance & Instant Sync: Eliminated 20+ per-card blur passes, fixed 254-host battery scan, indexed startup DB, and added live P2P auto-sync for Shopping Lists',
            'Course Knowledge Vaults & Focusy AI v2: Auto-syncing zwanane_vault JSON bridge, token-budgeted workspace context, Clean Notes viewer, and Quick Quiz mastery drills',
            'Morning Press & Poetic Micro-Surveys: Collapsible doorway drawer with 4 daily RSS briefs cached once every 24h and telemetry-driven check-in reflections',
          ];
        }
      } else if (version == '1.1.4' && (buildNumber >= 8 || fileName.contains('+8'))) {
        updateName ??= 'Notak Diary Paper, Okum Shopping Lists & Ulwazi Bookshelf Update';
        if (changelog.isEmpty) {
          changelog = [
            'Notak Diary Ruled Paper & Patrick Hand Font: Dark notebook lines with left margin and 0ms offline handwriting font across Linux and Android',
            'Okum Shopping Lists & Clean Debts: Replaced fleeting ideas with interactive checklist cards and streamlined Federal Reserve strictly to Debts',
            'Ulwazi Bookshelf Grid & Clean LTrack: Transformed Materials Vault into an aesthetic book cover grid with 1-tap download and human-first LTrack summaries',
          ];
        }
      } else if (version == '1.1.4' && (buildNumber >= 7 || fileName.contains('+7'))) {
        updateName ??= 'Unified Dashboard, GNRE Visual Canvas & Kinetic Splash Update';
        if (changelog.isEmpty) {
          changelog = [
            'Unified Dashboard & Kinetic Splash: 2-row General + Academic dock on Desktop (swipeable on Mobile) and 3-stroke Z shimmer with service vectors',
            'GNRE 4-Pic Visual Canvas: Store up to 4 high-clarity compressed photos per task with internal zoom viewer and Yellow/Red GNRE status badges',
            'Ulwazi Download to Device & Android Share Sheet: 1-tap export to Downloads folder and direct Share-to-Zwanane import from Gallery/WhatsApp/Files',
          ];
        }
      } else if (version == '1.1.4' && (buildNumber >= 6 || fileName.contains('+6'))) {
        updateName ??= 'Ulwazi Local Library & Samsung A17 MShare Update';
        if (changelog.isEmpty) {
          changelog = [
            'Ulwazi Dashboard & STrack Graph: Compact single-row header, 50/50 STrack graph + Previous Reading shelf, and dot-color read counts (1x, 3x, 4x)',
            'Auto-LTrack in Notak & Compressed Thumbnails: Editing LTrack Title in Notak auto-logs lectures; lightweight 420px thumbnails sync across all peers',
            'Samsung A17 (Android 14/15+) MShare Fix: Native Wi-Fi/Hotspot LAN routing, typed ForegroundService, and zero-buffer TCP file streaming',
          ];
        }
      } else if (version == '1.1.4' && (buildNumber >= 5 || fileName.contains('+5'))) {
        updateName ??= 'Architecture Decoupling & Services Overhaul';
        if (changelog.isEmpty) {
          changelog = [
            'Architecture Decoupling: Executive Dashboard replaces cramped navigation; domains separated from P2P core',
            'PrintCraft Mini-ERP: Full printing business management with dual-currency (ZAR/USD) & real-time mesh sync',
            'MFlix Lounge & Faith Word: P2P anime/movie transfers with clean title parsing, daily scripture streak tracker, and offline arcade',
          ];
        }
      } else if (version == '1.1.4' && (buildNumber >= 3 || fileName.contains('+3'))) {
        updateName ??= 'Rock-Solid Mesh & Focus Room Sync';
        if (changelog.isEmpty) {
          changelog = [
            'Rock-Solid Mesh Sync: Paged event backlogs, eliminating sync stalls and 250-event limits',
            'Full Focus Room & Course Sync: Focus tasks, sprint logs, and courses now sync bi-directionally across devices',
            'CAS Cryptographic Verification: Strict SHA-256 validation prevents truncated or corrupted blob downloads',
          ];
        }
      } else if (version == '1.1.4' && (buildNumber >= 2 || fileName.contains('+2'))) {
        updateName ??= 'Decentralized Catch-Up & Resilient Mesh Update';
        if (changelog.isEmpty) {
          changelog = [
            'Catch-up Pipeline: Seamless auto-sync on launch fast-forwards records and missing media if 5+ days behind',
            'Chronological Mesh Journal: Paging order alignment and tie-breaking ensure zero skipped events across nodes',
            'Fail-Safe Network Handling: Liveness checks, retryable states, and graceful fallback to offline mode',
          ];
        }
      } else if (version == '1.1.4' || fileName.contains('1.1.4')) {
        updateName ??= 'Academic Housekeeping & Federal Reserve Fix Update';
        if (changelog.isEmpty) {
          changelog = [
            'Federal Reserve: Fixed Monthly Buys tab and unified 4 financial pillars (Seasons, Groceries Live-Math, Monthly Buys, Debts Ledger)',
            'Notak: Added Courses & Lecturers housekeeping with dropdown pickers to eliminate typo duplications',
            'Study Library: Removed course limitations; dynamic course additions throughout',
          ];
        }
      } else if (version == '1.1.3' || fileName.contains('1.1.3')) {
        updateName ??= 'Interactive Okum & Vault Security Update';
        if (changelog.isEmpty) {
          changelog = [
            'Expanded mobile search bar in Okum with smooth grow/collapse animation',
            'Suspended jumping spider companion with autonomous twitching legs animation',
            'Secure Vault PIN lock screen (PIN: 2026) with splash styling',
          ];
        }
      } else if (version == '1.1.2' || fileName.contains('1.1.2')) {
        updateName ??= 'Light Theme & Frosted Glass Update';
        if (changelog.isEmpty) {
          changelog = [
            'Switched to elegant light theme with frosted glass and ambient blur',
            'Added dynamic app version display below M.P.A.S on splash screen',
          ];
        }
      } else if (version == '1.1.1' || fileName.contains('1.1.1')) {
        updateName ??= 'Okum Breathing-Room Update';
        if (changelog.isEmpty) {
          changelog = [
            'Revamped Okum into Conversational Action Feed & Natural Language Omnibar',
            'Added centered breathing-room layout with animated jumping spider companion',
          ];
        }
      } else if (version == '1.1.0' || fileName.contains('1.1.0')) {
        updateName ??= 'FR Update';
        if (changelog.isEmpty) {
          changelog = [
            'Added Federal Reserve',
            'Updated update feature',
          ];
        }
      }

      return AppUpdateInfo(
        fileName: fileName,
        platform: platform,
        version: version,
        buildNumber: buildNumber,
        fileSize: fileSize,
        fileHash: fileHash,
        downloadUrl: '/api/v1/updates/download?file=${Uri.encodeComponent(fileName)}',
        localPath: file.path,
        isDownloaded: true,
        updateName: updateName,
        changelog: changelog.take(3).toList(),
      );
    } catch (e) {
      debugPrint('Failed to parse update file ${file.path}: $e');
      return null;
    }
  }
}
