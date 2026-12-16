import 'package:flutter_test/flutter_test.dart';
import 'package:zwanane/core/constants/constants.dart';
import 'package:zwanane/core/models/peer_device.dart';

void main() {
  group('P2P Decentralized Update Checker & Version Tests', () {
    bool isPeerVersionHigher(String peerVer, int peerBuild, String localVer, int localBuild) {
      if (peerBuild > localBuild) return true;
      if (peerBuild < localBuild) return false;
      final p = peerVer.split('.').map((e) => int.tryParse(e) ?? 0).toList();
      final l = localVer.split('.').map((e) => int.tryParse(e) ?? 0).toList();
      for (int i = 0; i < 3; i++) {
        final pPart = i < p.length ? p[i] : 0;
        final lPart = i < l.length ? l[i] : 0;
        if (pPart > lPart) return true;
        if (pPart < lPart) return false;
      }
      return false;
    }

    test('Identical version and build number reports up to date', () {
      expect(
        isPeerVersionHigher(AppConstants.appVersion, AppConstants.appBuildNumber, AppConstants.appVersion, AppConstants.appBuildNumber),
        isFalse,
      );
    });

    test('Higher remote build number triggers update', () {
      expect(
        isPeerVersionHigher('1.0.0', 2, '1.0.0', 1),
        isTrue,
      );
    });

    test('Higher semver minor version triggers update', () {
      expect(
        isPeerVersionHigher('1.1.0', 1, '1.0.0', 1),
        isTrue,
      );
    });

    test('Lower or older peer version does not trigger update', () {
      expect(
        isPeerVersionHigher('0.9.5', 1, '1.0.0', 1),
        isFalse,
      );
    });

    test('PeerDevice serialization contains app_version and build_number', () {
      final peer = PeerDevice(
        id: 'node-xyz',
        name: 'Galaxy Test Node',
        platform: 'android',
        ip: '192.168.1.100',
        port: 41821,
        clusterId: AppConstants.defaultClusterId,
        appVersion: '1.2.0',
        buildNumber: 5,
        lastSeen: DateTime.now(),
      );

      final json = peer.toJson();
      expect(json['app_version'], '1.2.0');
      expect(json['build_number'], 5);

      final deserialized = PeerDevice.fromJson(json);
      expect(deserialized.appVersion, '1.2.0');
      expect(deserialized.buildNumber, 5);
      expect(deserialized.name, 'Galaxy Test Node');
    });
  });
}
