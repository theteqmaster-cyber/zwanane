import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:zwanane/core/p2p/update_manager.dart';
import 'package:zwanane/core/storage/app_storage.dart';

import '../helpers/temp_storage.dart';

void main() {
  useTempStorage();

  test('AppUpdateInfo serializes and deserializes changelog and update_name correctly', () {
    final info = AppUpdateInfo(
      fileName: 'zwanane-v1.1.0+3.apk',
      platform: 'android',
      version: '1.1.0',
      buildNumber: 3,
      fileSize: 62877670,
      fileHash: 'test_hash',
      downloadUrl: '/api/v1/updates/download?file=zwanane-v1.1.0+3.apk',
      updateName: 'FR Update',
      changelog: [
        'Added Federal Reserve',
        'Updated update feature',
      ],
    );

    final jsonMap = info.toJson();
    expect(jsonMap['update_name'], equals('FR Update'));
    expect(jsonMap['changelog'], equals(['Added Federal Reserve', 'Updated update feature']));

    final fromJson = AppUpdateInfo.fromJson(jsonMap);
    expect(fromJson.updateName, equals('FR Update'));
    expect(fromJson.changelog.length, equals(2));
    expect(fromJson.changelog[0], equals('Added Federal Reserve'));
    expect(fromJson.changelog[1], equals('Updated update feature'));
  });

  group('UpdateManager scanning of the updates directory', () {
    late Directory updatesDir;

    setUp(() async {
      updatesDir = await AppStorage.instance.updatesDir;
      for (final f in updatesDir.listSync()) {
        f.deleteSync(recursive: true);
      }
    });

    test('falls back to built-in FR Update metadata when no manifest exists', () async {
      File(p.join(updatesDir.path, 'zwanane-v1.1.0+3.apk')).writeAsBytesSync([1, 2, 3, 4]);

      final updates = await UpdateManager.instance.getLocalAvailableUpdates();
      expect(updates, hasLength(1));

      final frApk = updates.single;
      expect(frApk.fileName, equals('zwanane-v1.1.0+3.apk'));
      expect(frApk.platform, equals('android'));
      expect(frApk.version, equals('1.1.0'));
      expect(frApk.buildNumber, equals(3));
      expect(frApk.updateName, equals('FR Update'));
      expect(frApk.changelog, contains('Added Federal Reserve'));
      expect(frApk.changelog, contains('Updated update feature'));
    });

    test('falls back to built-in Decentralized Catch-Up metadata for 1.1.4+2 when no manifest exists', () async {
      File(p.join(updatesDir.path, 'zwanane-v1.1.4+2.apk')).writeAsBytesSync([1, 2, 3, 4]);

      final updates = await UpdateManager.instance.getLocalAvailableUpdates();
      expect(updates, hasLength(1));

      final apk = updates.single;
      expect(apk.fileName, equals('zwanane-v1.1.4+2.apk'));
      expect(apk.platform, equals('android'));
      expect(apk.version, equals('1.1.4'));
      expect(apk.buildNumber, equals(2));
      expect(apk.updateName, equals('Decentralized Catch-Up & Resilient Mesh Update'));
      expect(apk.changelog, contains('Catch-up Pipeline: Seamless auto-sync on launch fast-forwards records and missing media if 5+ days behind'));
    });

    test('falls back to built-in Ulwazi Local Library & Samsung A17 MShare metadata for 1.1.4+6 when no manifest exists', () async {
      File(p.join(updatesDir.path, 'zwanane-v1.1.4+6.apk')).writeAsBytesSync([1, 2, 3, 4]);

      final updates = await UpdateManager.instance.getLocalAvailableUpdates();
      expect(updates, hasLength(1));

      final apk = updates.single;
      expect(apk.fileName, equals('zwanane-v1.1.4+6.apk'));
      expect(apk.platform, equals('android'));
      expect(apk.version, equals('1.1.4'));
      expect(apk.buildNumber, equals(6));
      expect(apk.updateName, equals('Ulwazi Local Library & Samsung A17 MShare Update'));
      expect(apk.changelog, hasLength(3));
    });

    test('falls back to built-in Unified Dashboard, GNRE Visual Canvas & Kinetic Splash metadata for 1.1.4+7 when no manifest exists', () async {
      File(p.join(updatesDir.path, 'zwanane-v1.1.4+7.apk')).writeAsBytesSync([1, 2, 3, 4]);

      final updates = await UpdateManager.instance.getLocalAvailableUpdates();
      expect(updates, hasLength(1));

      final apk = updates.single;
      expect(apk.fileName, equals('zwanane-v1.1.4+7.apk'));
      expect(apk.platform, equals('android'));
      expect(apk.version, equals('1.1.4'));
      expect(apk.buildNumber, equals(7));
      expect(apk.updateName, equals('Unified Dashboard, GNRE Visual Canvas & Kinetic Splash Update'));
      expect(apk.changelog, hasLength(3));
    });

    test('falls back to built-in Notak Diary Ruled Paper & Okum Shopping Lists metadata for 1.1.4+8 when no manifest exists', () async {
      File(p.join(updatesDir.path, 'zwanane-v1.1.4+8.apk')).writeAsBytesSync([1, 2, 3, 4]);

      final updates = await UpdateManager.instance.getLocalAvailableUpdates();
      expect(updates, hasLength(1));

      final apk = updates.single;
      expect(apk.fileName, equals('zwanane-v1.1.4+8.apk'));
      expect(apk.platform, equals('android'));
      expect(apk.version, equals('1.1.4'));
      expect(apk.buildNumber, equals(8));
      expect(apk.updateName, equals('Notak Diary Paper, Okum Shopping Lists & Ulwazi Bookshelf Update'));
      expect(apk.changelog, hasLength(3));
    });

    test('falls back to built-in Performance, Instant Sync & Focusy Vault metadata for 1.1.4+9 when no manifest exists', () async {
      File(p.join(updatesDir.path, 'zwanane-v1.1.4+9.apk')).writeAsBytesSync([1, 2, 3, 4]);

      final updates = await UpdateManager.instance.getLocalAvailableUpdates();
      expect(updates, hasLength(1));

      final apk = updates.single;
      expect(apk.fileName, equals('zwanane-v1.1.4+9.apk'));
      expect(apk.platform, equals('android'));
      expect(apk.version, equals('1.1.4'));
      expect(apk.buildNumber, equals(9));
      expect(apk.updateName, equals('Performance Boost, Instant List Sync & Focusy Vault Update'));
      expect(apk.changelog, hasLength(3));
    });

    test('falls back to built-in Theme Toggle, Qprint Clients CRM & Linker Bot metadata for 1.1.4+10 when no manifest exists', () async {
      File(p.join(updatesDir.path, 'zwanane-v1.1.4+10.apk')).writeAsBytesSync([1, 2, 3, 4]);

      final updates = await UpdateManager.instance.getLocalAvailableUpdates();
      expect(updates, hasLength(1));

      final apk = updates.single;
      expect(apk.fileName, equals('zwanane-v1.1.4+10.apk'));
      expect(apk.platform, equals('android'));
      expect(apk.version, equals('1.1.4'));
      expect(apk.buildNumber, equals(10));
      expect(apk.updateName, equals('Theme Toggle, Qprint Clients CRM & Quick Linker Bot Update'));
      expect(apk.changelog, hasLength(3));
    });

    test('falls back to built-in mReceipt & Smart Notak Lines metadata for 1.1.4+11 when no manifest exists', () async {
      File(p.join(updatesDir.path, 'zwanane-v1.1.4+11.apk')).writeAsBytesSync([1, 2, 3, 4]);

      final updates = await UpdateManager.instance.getLocalAvailableUpdates();
      expect(updates, hasLength(1));

      final apk = updates.single;
      expect(apk.fileName, equals('zwanane-v1.1.4+11.apk'));
      expect(apk.platform, equals('android'));
      expect(apk.version, equals('1.1.4'));
      expect(apk.buildNumber, equals(11));
      expect(apk.updateName, equals('mReceipt Camera Vault, Smart Notak Lines & Dedicated Okum Pages Update'));
      expect(apk.changelog, hasLength(3));
    });

    test('falls back to built-in Timio, PDF Share & Resilient mReceipt Sync metadata for 1.1.4+12 when no manifest exists', () async {
      File(p.join(updatesDir.path, 'zwanane-v1.1.4+12.apk')).writeAsBytesSync([1, 2, 3, 4]);

      final updates = await UpdateManager.instance.getLocalAvailableUpdates();
      expect(updates, hasLength(1));

      final apk = updates.single;
      expect(apk.fileName, equals('zwanane-v1.1.4+12.apk'));
      expect(apk.platform, equals('android'));
      expect(apk.version, equals('1.1.4'));
      expect(apk.buildNumber, equals(12));
      expect(apk.updateName, equals('Timio 48h Timeline, Print-Ready PDF Share & Resilient mReceipt Sync Update'));
      expect(apk.changelog, hasLength(3));
    });

    test('falls back to built-in Focus Room Studio & Gateway Morning Press metadata for 1.1.4+13 when no manifest exists', () async {
      File(p.join(updatesDir.path, 'zwanane-v1.1.4+13.apk')).writeAsBytesSync([1, 2, 3, 4]);

      final updates = await UpdateManager.instance.getLocalAvailableUpdates();
      expect(updates, hasLength(1));

      final apk = updates.single;
      expect(apk.fileName, equals('zwanane-v1.1.4+13.apk'));
      expect(apk.platform, equals('android'));
      expect(apk.version, equals('1.1.4'));
      expect(apk.buildNumber, equals(13));
      expect(apk.updateName, equals('Focus Room Studio, Gateway Morning Press & Activity Tracking Update'));
      expect(apk.changelog, hasLength(3));
    });

    test('companion manifest overrides filename/defaults and caps changelog at 3', () async {
      File(p.join(updatesDir.path, 'zwanane-v1.2.0+1.apk')).writeAsBytesSync([9, 9, 9]);
      File(p.join(updatesDir.path, 'zwanane-v1.2.0+1.apk.json')).writeAsStringSync(jsonEncode({
        'version': '1.2.0',
        'build_number': 7,
        'platform': 'android',
        'update_name': 'Manifest Update',
        'changelog': ['one', 'two', 'three', 'four'],
      }));

      final updates = await UpdateManager.instance.getLocalAvailableUpdates();
      expect(updates, hasLength(1));
      expect(updates.single.version, equals('1.2.0'));
      expect(updates.single.buildNumber, equals(7));
      expect(updates.single.updateName, equals('Manifest Update'));
      expect(updates.single.changelog, equals(['one', 'two', 'three']));
    });

    test('keeps only the single latest package per platform', () async {
      File(p.join(updatesDir.path, 'zwanane-v1.1.3+1.apk')).writeAsBytesSync([1]);
      File(p.join(updatesDir.path, 'zwanane-v1.1.4+2.apk')).writeAsBytesSync([2]);
      File(p.join(updatesDir.path, 'zwanane-v1.1.4+1.apk')).writeAsBytesSync([3]);
      File(p.join(updatesDir.path, 'zwanane-linux-v1.1.4+2.tar.gz')).writeAsBytesSync([4]);

      final updates = await UpdateManager.instance.getLocalAvailableUpdates();
      final byPlatform = {for (final u in updates) u.platform: u};

      expect(updates, hasLength(2));
      expect(byPlatform['android']!.fileName, equals('zwanane-v1.1.4+2.apk'));
      expect(byPlatform['linux']!.fileName, equals('zwanane-linux-v1.1.4+2.tar.gz'));
    });
  });
}
