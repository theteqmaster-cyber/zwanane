class PeerDevice {
  final String id;
  final String name;
  final String platform; // 'android', 'linux', 'macos', 'windows', 'ios'
  final String ip;
  final int port;
  final String clusterId;
  String appVersion;
  int buildNumber;
  DateTime lastSeen;
  bool isOnline;

  PeerDevice({
    required this.id,
    required this.name,
    required this.platform,
    required this.ip,
    required this.port,
    required this.clusterId,
    this.appVersion = '1.0.0',
    this.buildNumber = 1,
    required this.lastSeen,
    this.isOnline = true,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'platform': platform,
      'ip': ip,
      'port': port,
      'cluster_id': clusterId,
      'app_version': appVersion,
      'build_number': buildNumber,
      'last_seen': lastSeen.toIso8601String(),
    };
  }

  factory PeerDevice.fromJson(Map<String, dynamic> json) {
    return PeerDevice(
      id: json['id'] as String,
      name: json['name'] as String? ?? 'Unnamed Peer',
      platform: json['platform'] as String? ?? 'unknown',
      ip: json['ip'] as String? ?? '127.0.0.1',
      port: json['port'] as int? ?? 41821,
      clusterId: json['cluster_id'] as String? ?? '',
      appVersion: json['app_version'] as String? ?? '1.0.0',
      buildNumber: json['build_number'] as int? ?? 1,
      lastSeen: json['last_seen'] != null
          ? DateTime.tryParse(json['last_seen'] as String) ?? DateTime.now()
          : DateTime.now(),
      isOnline: true,
    );
  }

  PeerDevice copyWith({
    String? name,
    String? ip,
    int? port,
    String? appVersion,
    int? buildNumber,
    DateTime? lastSeen,
    bool? isOnline,
  }) {
    return PeerDevice(
      id: id,
      name: name ?? this.name,
      platform: platform,
      ip: ip ?? this.ip,
      port: port ?? this.port,
      clusterId: clusterId,
      appVersion: appVersion ?? this.appVersion,
      buildNumber: buildNumber ?? this.buildNumber,
      lastSeen: lastSeen ?? this.lastSeen,
      isOnline: isOnline ?? this.isOnline,
    );
  }
}
