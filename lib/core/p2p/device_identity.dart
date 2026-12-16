import 'dart:io';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../constants/constants.dart';

class DeviceIdentity {
  static final DeviceIdentity instance = DeviceIdentity._internal();
  String? _deviceId;
  String? _deviceName;
  String? _clusterId;

  DeviceIdentity._internal();

  String get deviceId => _deviceId ?? 'unknown-device';
  String get deviceName => _deviceName ?? 'Zwanane Peer';
  String get clusterId => _clusterId ?? AppConstants.defaultClusterId;

  String get platformName {
    if (Platform.isLinux) return 'linux';
    if (Platform.isAndroid) return 'android';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isWindows) return 'windows';
    if (Platform.isIOS) return 'ios';
    return 'unknown';
  }

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();

    // Persistent Device ID
    String? storedId = prefs.getString(AppConstants.prefDeviceId);
    if (storedId == null) {
      storedId = const Uuid().v4();
      await prefs.setString(AppConstants.prefDeviceId, storedId);
    }
    _deviceId = storedId;

    // Cluster ID
    _clusterId = prefs.getString(AppConstants.prefClusterKey) ?? AppConstants.defaultClusterId;

    // Device Name
    String? storedName = prefs.getString(AppConstants.prefDeviceName);
    if (storedName != null && storedName.isNotEmpty) {
      _deviceName = storedName;
    } else {
      _deviceName = await _detectDeviceName();
      await prefs.setString(AppConstants.prefDeviceName, _deviceName!);
    }
  }

  Future<void> updateDeviceName(String newName) async {
    _deviceName = newName;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.prefDeviceName, newName);
  }

  Future<void> updateClusterKey(String newKey) async {
    _clusterId = newKey;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.prefClusterKey, newKey);
  }

  Future<String> _detectDeviceName() async {
    final deviceInfo = DeviceInfoPlugin();
    try {
      if (Platform.isLinux) {
        final linuxInfo = await deviceInfo.linuxInfo;
        return linuxInfo.prettyName.isNotEmpty ? linuxInfo.prettyName : 'Linux PC';
      } else if (Platform.isAndroid) {
        final androidInfo = await deviceInfo.androidInfo;
        return '${androidInfo.manufacturer} ${androidInfo.model}'.trim();
      }
    } catch (_) {}
    return '${Platform.operatingSystem.toUpperCase()} Node';
  }
}
