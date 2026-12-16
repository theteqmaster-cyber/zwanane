import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/constants.dart';
import '../models/peer_device.dart';
import 'background_service.dart';
import 'device_identity.dart';
import 'p2p_client.dart';
import 'p2p_server.dart';

class DiscoveryService extends ChangeNotifier {
  static final DiscoveryService instance = DiscoveryService._internal();

  DiscoveryService._internal();

  RawDatagramSocket? _socket;
  Timer? _broadcastTimer;
  Timer? _cleanupTimer;
  Timer? _subnetProbeTimer;
  
  final Map<String, PeerDevice> _peers = {};
  final Set<String> _cachedPeerIps = {};
  bool _isRunning = false;
  bool _isTurboScanning = false;
  bool _isSubnetProbing = false;
  Timer? _turboTimer;

  bool get isRunning => _isRunning;
  bool get isTurboScanning => _isTurboScanning;
  List<PeerDevice> get onlinePeers => _peers.values.where((p) => p.isOnline).toList();
  List<PeerDevice> get allPeers => _peers.values.toList();
  List<String> get cachedPeerIps => _cachedPeerIps.toList();

  /// Registers or refreshes a peer learned via HTTP /api/v1/announce or QR scan.
  PeerDevice registerAnnouncedPeer({
    required String deviceId,
    required String name,
    required String platform,
    required String ip,
    required int port,
    required String clusterId,
    required String appVersion,
    required int buildNumber,
  }) {
    _registerOrUpdatePeer(
      deviceId: deviceId,
      name: name,
      platform: platform,
      ip: ip,
      port: port,
      clusterId: clusterId,
      appVersion: appVersion,
      buildNumber: buildNumber,
    );
    return _peers[deviceId]!;
  }

  /// Immediate non-blocking probe of cached peers (called on app resume).
  Future<void> probeCachedPeersNow() async {
    await P2PServer.instance.ensureRunning();
    _broadcastPresence();
    await _probeCachedPeers();
  }

  /// Picks the best physical LAN IPv4 address for QR display.
  Future<String> getBestLocalIpv4() async {
    final ips = await _collectLocalIpv4s();
    for (final ip in ips) {
      if (ip.startsWith('10.') ||
          ip.startsWith('192.168.') ||
          RegExp(r'^172\.(1[6-9]|2\d|3[0-1])\.').hasMatch(ip)) {
        return ip;
      }
    }
    return ips.isNotEmpty ? ips.first : '';
  }

  /// Builds a scannable `zwanane://pair?...` URI for this node.
  Future<String?> buildSelfQrUri() async {
    final ip = await getBestLocalIpv4();
    if (ip.isEmpty) return null;
    final identity = DeviceIdentity.instance;
    final port = P2PServer.instance.currentPort;
    return Uri(
      scheme: 'zwanane',
      host: 'pair',
      queryParameters: {
        'h': ip,
        'p': port.toString(),
        'c': identity.clusterId,
        'id': identity.deviceId,
        'n': identity.deviceName,
      },
    ).toString();
  }

  /// Parses `zwanane://pair?...`, `gateway://pair?...`, `http://...`, or bare `ip[:port]`.
  static Map<String, dynamic>? parseDirectTarget(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    if (trimmed.contains('://')) {
      final uri = Uri.tryParse(trimmed);
      if (uri != null) {
        final scheme = uri.scheme.toLowerCase();
        if (scheme == 'zwanane' || scheme == 'gateway') {
          final host = (uri.queryParameters['h'] ?? uri.queryParameters['host'] ?? '').trim();
          if (host.isEmpty) return null;
          final port = int.tryParse(uri.queryParameters['p'] ?? '') ?? AppConstants.p2pServerPort;
          return {
            'host': host,
            'port': port,
            'cluster': (uri.queryParameters['c'] ?? '').trim(),
          };
        }
        if ((scheme == 'http' || scheme == 'https') && uri.host.isNotEmpty) {
          final port = uri.hasPort ? uri.port : AppConstants.p2pServerPort;
          return {'host': uri.host, 'port': port, 'cluster': ''};
        }
      }
    }

    final bare = trimmed.split('/').first.trim();
    final parts = bare.split(':');
    final host = parts.first.trim();
    final port = parts.length > 1
        ? (int.tryParse(parts[1]) ?? AppConstants.p2pServerPort)
        : AppConstants.p2pServerPort;
    final validHost = RegExp(r'^[a-zA-Z0-9._-]+$');
    if (validHost.hasMatch(host) && host.contains('.')) {
      return {'host': host, 'port': port, 'cluster': ''};
    }
    return null;
  }

  /// Directly connects to a peer from QR URI or typed IP, validates cluster,
  /// performs bidirectional HTTP announce (bypassing UDP broadcast drops), and triggers sync.
  Future<Map<String, dynamic>> connectDirectPeer(String rawInput) async {
    final parsed = parseDirectTarget(rawInput);
    if (parsed == null) {
      return {'ok': false, 'error': 'Unrecognized Zwanane QR code or IP address'};
    }
    final host = parsed['host'] as String;
    final port = parsed['port'] as int;
    final identity = DeviceIdentity.instance;

    await P2PServer.instance.ensureRunning();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      // 1. Direct TCP/HTTP Ping handshake
      final pingUri = Uri.parse('http://$host:$port/api/v1/ping');
      final pingReq = await client.getUrl(pingUri);
      final pingResp = await pingReq.close().timeout(const Duration(seconds: 5));
      if (pingResp.statusCode != HttpStatus.ok) {
        return {'ok': false, 'error': 'Peer returned HTTP ${pingResp.statusCode}'};
      }
      final pingBody = await utf8.decodeStream(pingResp);
      final map = jsonDecode(pingBody) as Map<String, dynamic>;

      final clusterId = (map['cluster_id'] ?? '').toString();
      final deviceId = (map['device_id'] ?? '').toString();
      if (clusterId != identity.clusterId) {
        return {'ok': false, 'error': 'Cluster mismatch ($clusterId)'};
      }
      if (deviceId.isEmpty || deviceId == identity.deviceId) {
        return {'ok': false, 'error': 'That QR belongs to this same device'};
      }

      final peer = registerAnnouncedPeer(
        deviceId: deviceId,
        name: (map['name'] ?? 'Peer $deviceId').toString(),
        platform: (map['platform'] ?? 'unknown').toString(),
        ip: host,
        port: port,
        clusterId: clusterId,
        appVersion: (map['app_version'] ?? '1.0.0').toString(),
        buildNumber: (map['build_number'] as num?)?.toInt() ?? 1,
      );

      // 2. Bidirectional HTTP Announce so remote peer registers us immediately even if UDP is blocked
      try {
        final myIp = await getBestLocalIpv4();
        final annUri = Uri.parse('http://$host:$port/api/v1/announce');
        final annReq = await client.postUrl(annUri);
        annReq.headers.contentType = ContentType.json;
        annReq.write(jsonEncode({
          'cluster_id': identity.clusterId,
          'device_id': identity.deviceId,
          'name': identity.deviceName,
          'platform': identity.platformName,
          'app_version': AppConstants.appVersion,
          'build_number': AppConstants.appBuildNumber,
          'tcp_port': P2PServer.instance.currentPort,
          'ip': myIp,
        }));
        final annResp = await annReq.close().timeout(const Duration(seconds: 4));
        await annResp.drain<void>().catchError((_) {});
      } catch (_) {}

      // 3. Also send unicast UDP hello for backward compatibility with older builds
      try {
        final udpPayload = jsonEncode({
          'cluster_id': identity.clusterId,
          'device_id': identity.deviceId,
          'name': identity.deviceName,
          'platform': identity.platformName,
          'app_version': AppConstants.appVersion,
          'build_number': AppConstants.appBuildNumber,
          'tcp_port': P2PServer.instance.currentPort,
          'timestamp': DateTime.now().toUtc().millisecondsSinceEpoch,
        });
        _socket?.send(utf8.encode(udpPayload), InternetAddress(host), AppConstants.discoveryPort);
      } catch (_) {}

      return {
        'ok': true,
        'peer': peer,
        'name': peer.name,
        'ip': host,
      };
    } catch (_) {
      return {'ok': false, 'error': 'Cannot reach Zwanane peer at $host:$port. Check same Wi-Fi.'};
    } finally {
      client.close(force: true);
    }
  }

  /// High-speed discovery burst: sends beacons every 300ms for 5 seconds
  /// and initiates an immediate active subnet probe.
  void triggerTurboScan() {
    _turboTimer?.cancel();
    _broadcastPresence();
    triggerSubnetScan();

    _isTurboScanning = true;
    notifyListeners();

    int burstCount = 0;
    _turboTimer = Timer.periodic(const Duration(milliseconds: 300), (timer) {
      _broadcastPresence();
      burstCount++;
      if (burstCount >= 16) {
        timer.cancel();
        _isTurboScanning = false;
        notifyListeners();
      }
    });
  }

  Future<void> start() async {
    if (_isRunning) return;

    await _loadCachedPeerIps();

    try {
      _socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        AppConstants.discoveryPort,
        reuseAddress: true,
        reusePort: !Platform.isWindows,
      );
      _socket?.broadcastEnabled = true;

      // Join UDP Multicast group for routers that filter standard broadcast
      try {
        _socket?.multicastLoopback = false;
        _socket?.joinMulticast(InternetAddress(AppConstants.multicastAddress));
      } catch (e) {
        debugPrint('Multicast join note: $e');
      }

      _socket?.listen(
        (RawSocketEvent event) {
          if (event == RawSocketEvent.read) {
            _handleIncomingPacket();
          }
        },
        onError: (e) {
          debugPrint('Discovery socket error: $e');
        },
      );

      _isRunning = true;

      // Start periodic beacon
      _broadcastTimer = Timer.periodic(AppConstants.discoveryInterval, (_) {
        _broadcastPresence();
      });

      // Peer health check & cleanup timer (checks every 5s)
      _cleanupTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        _cleanupStalePeers();
      });

      // Background self-healing subnet prober when in standby:
      // Probes cached peer IPs frequently and only does a full /24 scan every 3 minutes
      // (manual Turbo Scan still scans immediately on demand).
      int probeTick = 0;
      _subnetProbeTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        if (onlinePeers.isEmpty) {
          probeTick++;
          if (probeTick % 6 == 0) {
            triggerSubnetScan();
          } else {
            _probeCachedPeers();
          }
        }
      });

      // Immediate first broadcast and quick probe of cached peers
      _broadcastPresence();
      _probeCachedPeers();
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to start DiscoveryService: $e');
    }
  }

  void stop() {
    _turboTimer?.cancel();
    _broadcastTimer?.cancel();
    _cleanupTimer?.cancel();
    _subnetProbeTimer?.cancel();
    _socket?.close();
    _socket = null;
    _isRunning = false;
    _peers.clear();
    notifyListeners();
  }

  /// Sends discovery beacons via:
  /// 1. Global broadcast (255.255.255.255)
  /// 2. Multicast group (239.255.255.250)
  /// 3. Directed subnet broadcast (x.x.x.255 for each active interface)
  /// 4. Direct unicast UDP to known peer IPs (routers never drop unicast)
  Future<void> _broadcastPresence() async {
    if (_socket == null) return;

    try {
      final identity = DeviceIdentity.instance;
      final payload = jsonEncode({
        'cluster_id': identity.clusterId,
        'device_id': identity.deviceId,
        'name': identity.deviceName,
        'platform': identity.platformName,
        'app_version': AppConstants.appVersion,
        'build_number': AppConstants.appBuildNumber,
        'tcp_port': AppConstants.p2pServerPort,
        'timestamp': DateTime.now().toUtc().millisecondsSinceEpoch,
      });

      final data = utf8.encode(payload);

      // 1. Global broadcast
      try {
        _socket?.send(data, InternetAddress('255.255.255.255'), AppConstants.discoveryPort);
      } catch (_) {}

      // 2. Multicast
      try {
        _socket?.send(data, InternetAddress(AppConstants.multicastAddress), AppConstants.discoveryPort);
      } catch (_) {}

      // 3. Subnet directed broadcasts for active network interfaces
      try {
        final localIps = await _collectLocalIpv4s();
        for (final addr in localIps) {
          final parts = addr.split('.');
          if (parts.length == 4) {
            final subnetBrd = '${parts[0]}.${parts[1]}.${parts[2]}.255';
            try {
              _socket?.send(data, InternetAddress(subnetBrd), AppConstants.discoveryPort);
            } catch (_) {}
          }
        }
      } catch (_) {}

      // 4. Direct unicast to known/cached peer IPs
      for (final peerIp in _cachedPeerIps) {
        try {
          _socket?.send(data, InternetAddress(peerIp), AppConstants.discoveryPort);
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('Error broadcasting presence: $e');
    }
  }

  void _handleIncomingPacket() {
    final datagram = _socket?.receive();
    if (datagram == null) return;

    try {
      final raw = utf8.decode(datagram.data);
      final map = jsonDecode(raw) as Map<String, dynamic>;

      final identity = DeviceIdentity.instance;
      final clusterId = map['cluster_id'] as String? ?? '';
      final deviceId = map['device_id'] as String? ?? '';

      // Ignore if different cluster or own device
      if (clusterId != identity.clusterId || deviceId == identity.deviceId) {
        return;
      }

      final senderIp = datagram.address.address;
      final tcpPort = map['tcp_port'] as int? ?? AppConstants.p2pServerPort;
      final name = map['name'] as String? ?? 'Peer $deviceId';
      final platform = map['platform'] as String? ?? 'unknown';
      final appVersion = map['app_version'] as String? ?? '1.0.0';
      final buildNumber = map['build_number'] as int? ?? 1;

      _registerOrUpdatePeer(
        deviceId: deviceId,
        name: name,
        platform: platform,
        ip: senderIp,
        port: tcpPort,
        clusterId: clusterId,
        appVersion: appVersion,
        buildNumber: buildNumber,
      );
    } catch (e) {
      debugPrint('Error parsing incoming discovery packet: $e');
    }
  }

  void _registerOrUpdatePeer({
    required String deviceId,
    required String name,
    required String platform,
    required String ip,
    required int port,
    required String clusterId,
    required String appVersion,
    required int buildNumber,
  }) {
    final existing = _peers[deviceId];
    bool shouldNotify = false;

    if (existing != null) {
      final wasOffline = !existing.isOnline;
      final metaChanged = existing.ip != ip ||
          existing.port != port ||
          existing.name != name ||
          existing.appVersion != appVersion ||
          existing.buildNumber != buildNumber;

      existing.lastSeen = DateTime.now();
      existing.isOnline = true;
      existing.appVersion = appVersion;
      existing.buildNumber = buildNumber;
      if (metaChanged) {
        _peers[deviceId] = existing.copyWith(
          name: name,
          ip: ip,
          port: port,
          appVersion: appVersion,
          buildNumber: buildNumber,
          isOnline: true,
        );
      }
      shouldNotify = wasOffline || metaChanged;
    } else {
      _peers[deviceId] = PeerDevice(
        id: deviceId,
        name: name,
        platform: platform,
        ip: ip,
        port: port,
        clusterId: clusterId,
        appVersion: appVersion,
        buildNumber: buildNumber,
        lastSeen: DateTime.now(),
        isOnline: true,
      );
      shouldNotify = true;
    }

    _rememberPeerIp(ip);
    if (shouldNotify) {
      notifyListeners();
    }
  }

  /// Collects local IPv4 addresses across both Dart NetworkInterface and Android native ConnectivityManager
  Future<List<String>> _collectLocalIpv4s() async {
    final Set<String> ips = {};
    try {
      final nativeIps = await BackgroundService.instance.getLocalIps();
      ips.addAll(nativeIps);
    } catch (_) {}

    try {
      final interfaces = await NetworkInterface.list();
      for (final iface in interfaces) {
        final name = iface.name.toLowerCase();
        if (name.startsWith('rmnet') ||
            name.startsWith('ccmni') ||
            name.startsWith('dummy') ||
            name.startsWith('docker') ||
            name.startsWith('br-') ||
            name.startsWith('veth') ||
            name.startsWith('virbr') ||
            name.startsWith('tun') ||
            name.startsWith('tap') ||
            name.startsWith('wg') ||
            name.startsWith('tailscale')) {
          continue;
        }
        for (final addr in iface.addresses) {
          if (addr.type == InternetAddressType.IPv4 && !addr.isLoopback) {
            ips.add(addr.address);
          }
        }
      }
    } catch (_) {}

    return ips.toList();
  }

  /// Active Subnet Probing: Solves router client isolation & dropped UDP broadcasts.
  /// Probes local /24 subnet addresses via quick async TCP requests on port 41821 (/api/v1/ping).
  Future<void> triggerSubnetScan() async {
    if (_isSubnetProbing) return;
    _isSubnetProbing = true;

    try {
      await P2PServer.instance.ensureRunning();
      await _probeCachedPeers();

      final localIps = await _collectLocalIpv4s();

      for (final localIp in localIps) {
        final parts = localIp.split('.');
        if (parts.length != 4) continue;
        final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
        final ownLastOctet = int.tryParse(parts[3]) ?? -1;

        // Probe /24 subnet in chunks of 24 concurrent probes
        const int chunkSize = 24;
        final List<int> hostOctets = List.generate(254, (i) => i + 1)
            .where((i) => i != ownLastOctet)
            .toList();

        for (int i = 0; i < hostOctets.length; i += chunkSize) {
          final end = (i + chunkSize < hostOctets.length) ? i + chunkSize : hostOctets.length;
          final chunk = hostOctets.sublist(i, end);

          await Future.wait(
            chunk.map((octet) => _probeHost('$prefix.$octet')),
            eagerError: false,
          );
        }
      }
    } catch (e) {
      debugPrint('Subnet probe error: $e');
    } finally {
      _isSubnetProbing = false;
    }
  }

  Future<void> _probeCachedPeers() async {
    for (final ip in _cachedPeerIps.toList()) {
      await _probeHost(ip);
    }
  }

  Future<void> _probeHost(String ip) async {
    final client = HttpClient()..connectionTimeout = const Duration(milliseconds: 1800);
    try {
      final uri = Uri.parse('http://$ip:${AppConstants.p2pServerPort}/api/v1/ping');
      final request = await client.getUrl(uri);
      final response = await request.close().timeout(const Duration(milliseconds: 2500));

      if (response.statusCode == HttpStatus.ok) {
        final body = await utf8.decodeStream(response);
        final map = jsonDecode(body) as Map<String, dynamic>;

        final identity = DeviceIdentity.instance;
        final clusterId = map['cluster_id'] as String? ?? '';
        final deviceId = map['device_id'] as String? ?? '';

        if (clusterId == identity.clusterId && deviceId.isNotEmpty && deviceId != identity.deviceId) {
          _registerOrUpdatePeer(
            deviceId: deviceId,
            name: map['name'] as String? ?? 'Peer $deviceId',
            platform: map['platform'] as String? ?? 'unknown',
            ip: ip,
            port: AppConstants.p2pServerPort,
            clusterId: clusterId,
            appVersion: map['app_version'] as String? ?? '1.0.0',
            buildNumber: map['build_number'] as int? ?? 1,
          );

          // Mutual recognition: ping back our presence directly via unicast UDP so they add us too
          try {
            final payload = jsonEncode({
              'cluster_id': identity.clusterId,
              'device_id': identity.deviceId,
              'name': identity.deviceName,
              'platform': identity.platformName,
              'app_version': AppConstants.appVersion,
              'build_number': AppConstants.appBuildNumber,
              'tcp_port': AppConstants.p2pServerPort,
              'timestamp': DateTime.now().toUtc().millisecondsSinceEpoch,
            });
            _socket?.send(utf8.encode(payload), InternetAddress(ip), AppConstants.discoveryPort);
          } catch (_) {}
        }
      } else {
        await response.drain<void>().catchError((_) {});
      }
    } catch (_) {
      // Host unreachable or not a Zwanane node
    } finally {
      client.close(force: true);
    }
  }

  /// Peer Health Check with Anti-Flapping Hysteresis:
  /// Avoids falsely marking peers offline due to transient Wi-Fi UDP packet loss.
  /// If no UDP packet was received recently, fires an active TCP ping to verify before dropping.
  Future<void> _cleanupStalePeers() async {
    await P2PServer.instance.ensureRunning();
    final now = DateTime.now();
    bool changed = false;

    for (final peer in _peers.values.toList()) {
      if (peer.isOnline) {
        final silentDuration = now.difference(peer.lastSeen);

        // If silent for 10+ seconds, do an active TCP ping health check
        if (silentDuration > AppConstants.tcpHealthCheckInterval) {
          final pingResult = await P2PClient.instance.ping(peer);
          if (pingResult != null) {
            peer.lastSeen = DateTime.now();
            continue;
          }
        }

        // Only mark offline if both UDP and TCP verification have failed beyond peerTimeout
        if (silentDuration > AppConstants.peerTimeout) {
          peer.isOnline = false;
          changed = true;
        }
      }
    }

    if (changed) {
      notifyListeners();
    }
  }

  Future<void> _loadCachedPeerIps() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(AppConstants.prefCachedPeerIps) ?? [];
      _cachedPeerIps.addAll(list);
    } catch (_) {}
  }

  Future<void> _rememberPeerIp(String ip) async {
    if (_cachedPeerIps.contains(ip)) return;
    _cachedPeerIps.add(ip);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(AppConstants.prefCachedPeerIps, _cachedPeerIps.toList());
    } catch (_) {}
  }
}
