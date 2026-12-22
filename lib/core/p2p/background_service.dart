import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

class BackgroundService {
  static final BackgroundService instance = BackgroundService._internal();

  BackgroundService._internal() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSharedFilesUpdated') {
        sharedFilesSignal.value++;
      } else if (call.method == 'onPendingReceiptsUpdated') {
        pendingReceiptsSignal.value++;
      }
    });
  }

  static const MethodChannel _channel =
      MethodChannel('com.mpas.zwanane/background_service');
  bool _isServiceStarted = false;

  /// Fires whenever Android receives new files via the system Share Sheet ("Share to Zwanane")
  final ValueNotifier<int> sharedFilesSignal = ValueNotifier<int>(0);

  /// Fires whenever Android recovers a receipt photo captured across OS process death.
  final ValueNotifier<int> pendingReceiptsSignal = ValueNotifier<int>(0);

  bool get isServiceStarted => _isServiceStarted;

  /// Starts the persistent background foreground service on Android
  Future<void> start({String status = 'Mesh active', int peerCount = 0}) async {
    if (!Platform.isAndroid) return;
    try {
      final success = await _channel.invokeMethod<bool>('startService', {
        'status': status,
        'peerCount': peerCount,
      });
      _isServiceStarted = success ?? false;
    } catch (e) {
      debugPrint('Error starting background service: $e');
    }
  }

  /// Updates the ongoing Android notification with latest peer and sync status
  Future<void> updateNotification(
      {required String status, required int peerCount}) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('updateNotification', {
        'status': status,
        'peerCount': peerCount,
      });
    } catch (e) {
      debugPrint('Error updating notification: $e');
    }
  }

  /// Stops the background service
  Future<void> stop() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('stopService');
      _isServiceStarted = false;
    } catch (e) {
      debugPrint('Error stopping background service: $e');
    }
  }

  /// Queries native Android ConnectivityManager/WifiManager for local LAN/Hotspot IPv4 addresses.
  Future<List<String>> getLocalIps() async {
    if (!Platform.isAndroid) return const [];
    try {
      final res = await _channel.invokeListMethod<String>('getLocalIps');
      return res ?? const [];
    } catch (e) {
      debugPrint('Error getting native local IPs: $e');
      return const [];
    }
  }

  /// Ensures Android routes local LAN traffic over Wi-Fi even if Wi-Fi has no internet and Mobile Data is on.
  Future<void> bindToLocalWifi() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('bindToLocalWifi');
    } catch (_) {}
  }

  /// Retrieves and clears any files shared to Zwanane from the Android Share Sheet.
  Future<List<String>> consumeSharedFiles() async {
    if (!Platform.isAndroid) return const [];
    try {
      final res =
          await _channel.invokeListMethod<String>('consumeSharedFiles');
      return res ?? const [];
    } catch (e) {
      debugPrint('Error consuming shared files: $e');
      return const [];
    }
  }

  /// Saves a file with its real filename into the user's device Downloads folder
  /// (`MediaStore.Downloads` / `/storage/emulated/0/Download` on Android, `~/Downloads` on Linux/Desktop).
  Future<String?> saveFileToDownloads({
    required String sourcePath,
    required String fileName,
    String mimeType = 'application/octet-stream',
  }) async {
    final srcFile = File(sourcePath);
    if (!await srcFile.exists()) return null;

    if (Platform.isAndroid) {
      try {
        final saved = await _channel.invokeMethod<String>('saveToDownloads', {
          'sourcePath': sourcePath,
          'fileName': fileName,
          'mimeType': mimeType,
        });
        if (saved != null && saved.isNotEmpty) return saved;
      } catch (e) {
        debugPrint('Android native saveToDownloads error: $e');
      }
    }

    // Desktop / Linux (or Android fallback)
    try {
      String? downloadsDirPath;
      if (Platform.isAndroid) {
        downloadsDirPath = '/storage/emulated/0/Download';
      } else {
        final home = Platform.environment['HOME'] ??
            Platform.environment['USERPROFILE'];
        if (home != null && home.isNotEmpty) {
          downloadsDirPath = p.join(home, 'Downloads');
        }
      }

      if (downloadsDirPath == null) return null;
      final dlDir = Directory(downloadsDirPath);
      if (!await dlDir.exists()) {
        await dlDir.create(recursive: true);
      }

      final safeName =
          fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
      final effectiveName =
          safeName.isNotEmpty ? safeName : p.basename(sourcePath);

      File target = File(p.join(dlDir.path, effectiveName));
      if (await target.exists()) {
        final ext = p.extension(effectiveName);
        final base = p.basenameWithoutExtension(effectiveName);
        int i = 1;
        while (await target.exists()) {
          target = File(p.join(dlDir.path, '$base ($i)$ext'));
          i++;
        }
      }

      await srcFile.copy(target.path);
      return 'Downloads/${p.basename(target.path)}';
    } catch (e) {
      debugPrint('Error saving file to Downloads: $e');
      return null;
    }
  }

  /// Launches the native Android camera to snap a physical receipt or document photo
  /// and returns the captured JPEG file path (or `null` if cancelled).
  /// Passes [groupName] so if Android kills the app while the camera is open, the photo
  /// is durably recovered into that group on restart.
  Future<String?> captureCameraPhoto({String groupName = 'General'}) async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('captureCameraPhoto', {
        'groupName': groupName,
      });
    } catch (e) {
      debugPrint('Error capturing camera photo: $e');
      return null;
    }
  }

  /// Retrieves and clears any camera receipt captures recovered after Android OS process death.
  /// Each map contains `{ 'path': String, 'group': String }`.
  Future<List<Map<String, String>>> consumePendingCapturedReceipts() async {
    if (!Platform.isAndroid) return const [];
    try {
      final raw = await _channel
          .invokeListMethod<dynamic>('consumePendingCapturedReceipts');
      if (raw == null || raw.isEmpty) return const [];
      return raw
          .whereType<Map>()
          .map(
            (m) => {
              'path': m['path']?.toString() ?? '',
              'group': m['group']?.toString() ?? 'General',
            },
          )
          .where((m) => m['path']!.isNotEmpty)
          .toList();
    } catch (e) {
      debugPrint('Error consuming pending captured receipts: $e');
      return const [];
    }
  }

  /// Opens the Android system share sheet (or saves to Downloads on desktop) for [sourcePath].
  Future<bool> shareFile({
    required String sourcePath,
    String mimeType = 'image/jpeg',
    String? subject,
  }) async {
    final file = File(sourcePath);
    if (!await file.exists()) return false;

    if (Platform.isAndroid) {
      try {
        final ok = await _channel.invokeMethod<bool>('shareFile', {
          'sourcePath': sourcePath,
          'mimeType': mimeType,
          'subject': subject ?? 'Zwanane Receipt',
        });
        return ok ?? false;
      } catch (e) {
        debugPrint('Error sharing file on Android: $e');
        return false;
      }
    }

    final saved = await saveFileToDownloads(
      sourcePath: sourcePath,
      fileName: p.basename(sourcePath),
      mimeType: mimeType,
    );
    return saved != null;
  }

  /// Opens Android Print Manager (or opens with system viewer on Linux for printing).
  Future<bool> printFile({
    required String sourcePath,
    String title = 'Zwanane Receipt',
    String mimeType = 'image/jpeg',
  }) async {
    final file = File(sourcePath);
    if (!await file.exists()) return false;

    if (Platform.isAndroid) {
      try {
        final ok = await _channel.invokeMethod<bool>('printFile', {
          'sourcePath': sourcePath,
          'title': title,
          'mimeType': mimeType,
        });
        return ok ?? false;
      } catch (e) {
        debugPrint('Error printing file on Android: $e');
        return false;
      }
    }

    try {
      await Process.start('xdg-open', [sourcePath]);
      return true;
    } catch (e) {
      debugPrint('Error opening file for print on desktop: $e');
      return false;
    }
  }

  /// Opens an external HTTP/HTTPS link cleanly in the platform browser.
  Future<bool> openExternalUrl(String url) async {
    final clean = url.trim();
    if (clean.isEmpty) return false;
    if (Platform.isAndroid) {
      try {
        final ok = await _channel.invokeMethod<bool>('openUrl', {'url': clean});
        return ok ?? false;
      } catch (e) {
        debugPrint('Error opening URL on Android: $e');
        return false;
      }
    }
    try {
      await Process.start('xdg-open', [clean]);
      return true;
    } catch (e) {
      debugPrint('Error opening URL on desktop: $e');
      return false;
    }
  }

  /// Syncs Timio's 48h timeline schedule + settings to Android's native background
  /// notification & AlarmManager engine so lockscreen anchor + exact start alerts
  /// fire even when the app is closed or screen is off.
  Future<void> syncTimioSchedule({
    required String scheduleJson,
    required String anchorTitle,
    required String anchorBody,
    required bool showAnchor,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('syncTimioSchedule', {
        'scheduleJson': scheduleJson,
        'anchorTitle': anchorTitle,
        'anchorBody': anchorBody,
        'showAnchor': showAnchor,
      });
    } catch (e) {
      debugPrint('Error syncing Timio schedule to Android: $e');
    }
  }

  /// Fires an intrusive high-priority Timio notification on Android (heads-up channel)
  /// or Linux (`notify-send` desktop notification).
  Future<void> showTimioAlert({
    required String title,
    required String body,
    int notificationId = 41890,
  }) async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod<bool>('showTimioAlert', {
          'title': title,
          'body': body,
          'id': notificationId,
        });
      } catch (e) {
        debugPrint('Error firing Android Timio alert: $e');
      }
      return;
    }
    if (Platform.isLinux) {
      try {
        await Process.start('notify-send', [
          '-a',
          'Timio • Zwanane',
          '-u',
          'normal',
          title,
          body,
        ]);
      } catch (_) {}
    }
  }

  /// Fires a calm Uplite study nudge notification on Android (reusing heads-up channel)
  /// or Linux (`notify-send`).
  Future<void> showUpliteAlert({
    required String title,
    required String body,
    int notificationId = 42890,
  }) async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod<bool>('showTimioAlert', {
          'title': title,
          'body': body,
          'id': notificationId,
        });
      } catch (e) {
        debugPrint('Error firing Android Uplite alert: $e');
      }
      return;
    }
    if (Platform.isLinux) {
      try {
        await Process.start('notify-send', [
          '-a',
          'Uplite • Zwanane',
          '-u',
          'normal',
          title,
          body,
        ]);
      } catch (_) {}
    }
  }

  /// Cleanly terminates the application on all platforms
  Future<void> exitApp() async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod<bool>('exitApp');
      } catch (_) {}
    }
    exit(0);
  }
}
