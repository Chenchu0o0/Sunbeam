import 'dart:convert';

enum ConnectionRouteKind {
  lan('LAN'),
  tailscale('Tailscale'),
  custom('Custom');

  final String label;
  const ConnectionRouteKind(this.label);
}

enum VideoQuality {
  eco('eco', '省流', '960px · 12fps'),
  balanced('balanced', '均衡', '1280px · 20fps'),
  sharp('sharp', '清晰', '1440px · 24fps');

  final String wire;
  final String label;
  final String subtitle;

  const VideoQuality(this.wire, this.label, this.subtitle);

  static VideoQuality fromWire(String? raw) {
    for (final q in VideoQuality.values) {
      if (q.wire == raw) return q;
    }
    return VideoQuality.balanced;
  }
}

class HostEndpoint {
  final String address;
  final int port;
  final ConnectionRouteKind kind;

  const HostEndpoint({
    required this.address,
    required this.port,
    required this.kind,
  });

  String get authority => '$address:$port';
  String get httpsBase => 'https://$address:$port';
  String get wssUrl => 'wss://$address:$port/ws/host';
}

class HostProfile {
  final String hostId;
  final String name;
  final String? alias;
  final String fingerprint;
  final String token;
  final List<String> lanIps;
  final String? tailscaleIp;
  final String? customHost;
  final int port;
  final VideoQuality quality;
  final bool keepAwake;
  final String? barkUrl;
  final String? ntfyUrl;
  final int idleSecs;

  const HostProfile({
    required this.hostId,
    required this.name,
    this.alias,
    required this.fingerprint,
    required this.token,
    this.lanIps = const [],
    this.tailscaleIp,
    this.customHost,
    this.port = 9420,
    this.quality = VideoQuality.balanced,
    this.keepAwake = true,
    this.barkUrl,
    this.ntfyUrl,
    this.idleSecs = 8,
  });

  String get displayName {
    final a = alias?.trim();
    if (a != null && a.isNotEmpty) return a;
    return name.trim().isEmpty ? hostId : name.trim();
  }

  List<HostEndpoint> get candidateEndpoints {
    final list = <HostEndpoint>[];
    for (final ip in lanIps) {
      final t = ip.trim();
      if (t.isNotEmpty) {
        list.add(HostEndpoint(
            address: t, port: port, kind: ConnectionRouteKind.lan));
      }
    }
    final ts = tailscaleIp?.trim();
    if (ts != null && ts.isNotEmpty) {
      list.add(HostEndpoint(
          address: ts, port: port, kind: ConnectionRouteKind.tailscale));
    }
    final custom = customHost?.trim();
    if (custom != null && custom.isNotEmpty) {
      list.add(HostEndpoint(
          address: custom, port: port, kind: ConnectionRouteKind.custom));
    }
    return list;
  }

  HostProfile copyWith({
    String? name,
    String? alias,
    String? fingerprint,
    String? token,
    List<String>? lanIps,
    String? tailscaleIp,
    String? customHost,
    int? port,
    VideoQuality? quality,
    bool? keepAwake,
    String? barkUrl,
    String? ntfyUrl,
    int? idleSecs,
  }) {
    return HostProfile(
      hostId: hostId,
      name: name ?? this.name,
      alias: alias ?? this.alias,
      fingerprint: fingerprint ?? this.fingerprint,
      token: token ?? this.token,
      lanIps: lanIps ?? this.lanIps,
      tailscaleIp: tailscaleIp ?? this.tailscaleIp,
      customHost: customHost ?? this.customHost,
      port: port ?? this.port,
      quality: quality ?? this.quality,
      keepAwake: keepAwake ?? this.keepAwake,
      barkUrl: barkUrl ?? this.barkUrl,
      ntfyUrl: ntfyUrl ?? this.ntfyUrl,
      idleSecs: idleSecs ?? this.idleSecs,
    );
  }

  Map<String, Object?> toJson() => {
        'host_id': hostId,
        'name': name,
        'alias': alias,
        'fingerprint': fingerprint,
        'token': token,
        'lan_ips': lanIps,
        'tailscale_ip': tailscaleIp,
        'custom_host': customHost,
        'port': port,
        'quality': quality.wire,
        'keep_awake': keepAwake,
        'bark_url': barkUrl,
        'ntfy_url': ntfyUrl,
        'idle_secs': idleSecs,
      };

  factory HostProfile.fromJson(Map<String, Object?> json) {
    final ipsRaw = json['lan_ips'];
    final lanIps = ipsRaw is List
        ? ipsRaw.whereType<String>().toList(growable: false)
        : const <String>[];
    return HostProfile(
      hostId: json['host_id'] as String? ?? '',
      name: json['name'] as String? ?? 'Sunbeam Host',
      alias: json['alias'] as String?,
      fingerprint: json['fingerprint'] as String? ?? '',
      token: json['token'] as String? ?? '',
      lanIps: lanIps,
      tailscaleIp: json['tailscale_ip'] as String?,
      customHost: json['custom_host'] as String?,
      port: (json['port'] as num?)?.toInt() ?? 9420,
      quality: VideoQuality.fromWire(json['quality'] as String?),
      keepAwake: json['keep_awake'] as bool? ?? true,
      barkUrl: json['bark_url'] as String?,
      ntfyUrl: json['ntfy_url'] as String?,
      idleSecs: (json['idle_secs'] as num?)?.toInt() ?? 8,
    );
  }

  static String encodeList(List<HostProfile> hosts) =>
      jsonEncode(hosts.map((h) => h.toJson()).toList(growable: false));

  static List<HostProfile> decodeList(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map>()
        .map((m) => HostProfile.fromJson(m.cast<String, Object?>()))
        .where((h) => h.hostId.isNotEmpty)
        .toList(growable: false);
  }
}

class DiscoveredHost {
  final String hostId;
  final String name;
  final String address;
  final int port;
  final String version;

  const DiscoveredHost({
    required this.hostId,
    required this.name,
    required this.address,
    required this.port,
    required this.version,
  });
}

class PairingPayload {
  final String hostId;
  final String hostName;
  final List<String> ips;
  final int port;
  final String pin;
  final String fingerprint;

  const PairingPayload({
    required this.hostId,
    required this.hostName,
    required this.ips,
    required this.port,
    required this.pin,
    required this.fingerprint,
  });

  static PairingPayload? tryParse(String raw) {
    final trimmed = raw.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme != 'sunbeam' || uri.host != 'pair') {
      return null;
    }
    final qp = uri.queryParameters;
    final hostId = qp['host']?.trim() ?? '';
    final pin = qp['pin']?.trim() ?? '';
    final fp = qp['fp']?.trim() ?? '';
    final ipsRaw = qp['ips']?.trim() ?? '';
    final ips = ipsRaw
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
    final port = int.tryParse(qp['port'] ?? '') ?? 9420;
    if (hostId.isEmpty || pin.length != 6 || ips.isEmpty || fp.isEmpty) {
      return null;
    }
    return PairingPayload(
      hostId: hostId,
      hostName: qp['name']?.trim().isNotEmpty == true
          ? qp['name']!.trim()
          : hostId,
      ips: ips,
      port: port,
      pin: pin,
      fingerprint: fp,
    );
  }
}

/// 判断是否为 Tailscale CGNAT 网段 100.64.0.0/10
bool isTailscaleIp(String ip) {
  final parts = ip.split('.');
  if (parts.length != 4) return false;
  final a = int.tryParse(parts[0]);
  final b = int.tryParse(parts[1]);
  if (a == null || b == null) return false;
  return a == 100 && (b & 0xC0) == 64;
}
