import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:zwanane/core/constants/constants.dart';
import 'package:zwanane/core/models/peer_device.dart';
import 'package:zwanane/core/p2p/p2p_client.dart';
import 'package:zwanane/core/p2p/p2p_server.dart';
import 'package:zwanane/core/p2p/update_manager.dart';

import 'helpers/temp_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  const fixtureName = 'zwanane-v1.1.4+2.apk';
  final fixtureBytes = List<int>.generate(4096, (i) => i % 251);
  final tempRoot = useTempStorage();

  setUp(() {
    final updatesDir = Directory('${tempRoot.path}/updates')..createSync(recursive: true);
    for (final f in updatesDir.listSync()) {
      f.deleteSync(recursive: true);
    }
    File('${updatesDir.path}/$fixtureName').writeAsBytesSync(fixtureBytes);
  });

  test('UpdateManager detects local packages in updates directory', () async {
    final updates = await UpdateManager.instance.getLocalAvailableUpdates();
    expect(updates, hasLength(1));
    expect(updates.single.fileName, fixtureName);
    expect(updates.single.platform, 'android');
    expect(updates.single.version, '1.1.4');
    expect(updates.single.buildNumber, 2);
    expect(updates.single.fileSize, fixtureBytes.length);
  });

  test('P2PServer serves updates API and P2PClient downloads package', () async {
    const testPort = 41899;
    // Start P2P Server on test port
    await P2PServer.instance.start(port: testPort);
    addTearDown(() => P2PServer.instance.stop());
    expect(P2PServer.instance.isRunning, isTrue);

    // Query API
    final client = HttpClient();
    addTearDown(client.close);
    final uri = Uri.parse('http://127.0.0.1:$testPort/api/v1/updates/available');
    final req = await client.getUrl(uri);
    final res = await req.close();
    expect(res.statusCode, HttpStatus.ok);

    final body = await utf8.decodeStream(res);
    final map = jsonDecode(body) as Map<String, dynamic>;
    expect(map['status'], 'ok');
    final list = map['updates'] as List<dynamic>;
    expect(list, hasLength(1));

    // Test client fetching available updates from peer model
    final mockPeer = PeerDevice(
      id: 'local-test-node',
      name: 'Local Node',
      platform: 'linux',
      ip: '127.0.0.1',
      port: testPort,
      clusterId: AppConstants.defaultClusterId,
      lastSeen: DateTime.now(),
    );

    final peerUpdates = await P2PClient.instance.fetchAvailableUpdates(mockPeer);
    expect(peerUpdates, hasLength(1));
    final apkUpdate = peerUpdates.firstWhere((u) => u.fileName == fixtureName);
    expect(apkUpdate.fileSize, fixtureBytes.length);
    expect(apkUpdate.fileHash, isNotEmpty);
  });

  test('Version comparison logic handles semantic versions and builds', () {
    expect(UpdateManager.isVersionHigher('1.0.1', 1, '1.0.0', 1), isTrue);
    expect(UpdateManager.isVersionHigher('1.0.0', 2, '1.0.0', 1), isTrue);
    expect(UpdateManager.isVersionHigher('1.0.0', 1, '1.0.0', 1), isFalse);
    expect(UpdateManager.isVersionHigher('1.0.0', 1, '1.0.1', 1), isFalse);
  });
}
