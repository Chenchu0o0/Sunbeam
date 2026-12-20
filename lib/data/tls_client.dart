import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';

/// 计算 X.509 DER 证书的 SHA-256 指纹（格式 `AA:BB:...`，与 Rust 端一致）
String formatCertFingerprint(List<int> derBytes) {
  final digest = sha256.convert(derBytes).bytes;
  return digest
      .map((b) => b.toRadixString(16).toUpperCase().padLeft(2, '0'))
      .join(':');
}

String normalizeFingerprint(String fp) =>
    fp.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');

/// 创建绑定预期自签证书 SHA-256 指纹的 HttpClient
HttpClient createPinnedHttpClient({
  required String expectedFingerprint,
  Duration timeout = const Duration(seconds: 6),
}) {
  final targetFp = normalizeFingerprint(expectedFingerprint);
  final client = HttpClient()..connectionTimeout = timeout;
  client.badCertificateCallback = (X509Certificate cert, String host, int port) {
    if (targetFp.isEmpty) return false;
    final actualFp = formatCertFingerprint(cert.der);
    return actualFp == targetFp;
  };
  return client;
}

class HostProbeInfo {
  final String hostId;
  final String hostName;
  final String fingerprint;
  final List<String> lanIps;
  final String? tailscaleIp;
  final int port;

  const HostProbeInfo({
    required this.hostId,
    required this.hostName,
    required this.fingerprint,
    required this.lanIps,
    required this.tailscaleIp,
    required this.port,
  });
}

/// 在非扫码配对（mDNS 点击 / 手动输入 IP）时先探测远端自签证书指纹供用户肉眼核对
Future<HostProbeInfo> probeHostForPairing(String address, int port) async {
  String? capturedFingerprint;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  client.badCertificateCallback = (X509Certificate cert, String host, int p) {
    capturedFingerprint = formatCertFingerprint(cert.der);
    return true;
  };
  try {
    final req = await client.getUrl(Uri.parse('https://$address:$port/api/info'));
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) {
      throw HttpException('主机返回异常状态码 ${res.statusCode}');
    }
    final json = jsonDecode(body) as Map<String, Object?>;
    final serverFp = json['fingerprint'] as String?;
    final fp = capturedFingerprint ?? serverFp ?? '';
    if (fp.isEmpty) {
      throw const FormatException('未能获取到服务端 TLS 证书指纹');
    }
    final ipsRaw = json['lan_ips'];
    return HostProbeInfo(
      hostId: json['host_id'] as String? ?? '',
      hostName: json['host_name'] as String? ?? address,
      fingerprint: normalizeFingerprint(fp),
      lanIps: ipsRaw is List
          ? ipsRaw.whereType<String>().toList(growable: false)
          : const [],
      tailscaleIp: json['tailscale_ip'] as String?,
      port: (json['port'] as num?)?.toInt() ?? port,
    );
  } finally {
    client.close(force: true);
  }
}

/// 并发探测某个端点是否可达并返回 RTT 毫秒数
Future<int?> measureEndpointRtt(
  String address,
  int port,
  String expectedFingerprint, {
  Duration timeout = const Duration(milliseconds: 1400),
}) async {
  final client = createPinnedHttpClient(
    expectedFingerprint: expectedFingerprint,
    timeout: timeout,
  );
  final sw = Stopwatch()..start();
  try {
    final req =
        await client.getUrl(Uri.parse('https://$address:$port/api/health'));
    final res = await req.close().timeout(timeout);
    await res.drain<void>();
    sw.stop();
    if (res.statusCode == 200) {
      return sw.elapsedMilliseconds;
    }
    return null;
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}
