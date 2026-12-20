import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sunbeam/data/draft_history_store.dart';
import 'package:sunbeam/data/host_profile.dart';
import 'package:sunbeam/data/sunbeam_protocol.dart';
import 'package:sunbeam/data/tls_client.dart';

void main() {
  group('SunbeamBinaryFrame', () {
    test('roundtrip video frame', () {
      final payload = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);
      final encoded = SunbeamBinaryFrame.encode(kBinFrameVideo, 0, payload);
      final decoded = SunbeamBinaryFrame.decode(encoded);
      expect(decoded, isNotNull);
      expect(decoded!.type, kBinFrameVideo);
      expect(decoded.sessionId, 0);
      expect(decoded.payload, payload);
    });

    test('roundtrip pty session id', () {
      final payload = Uint8List.fromList([104, 105]);
      final encoded = SunbeamBinaryFrame.encode(kBinFramePtyOut, 99, payload);
      final decoded = SunbeamBinaryFrame.decode(encoded)!;
      expect(decoded.type, kBinFramePtyOut);
      expect(decoded.sessionId, 99);
      expect(decoded.payload, payload);
    });

    test('rejects short frame', () {
      expect(SunbeamBinaryFrame.decode(Uint8List.fromList([1, 2])), isNull);
    });
  });

  group('PairingPayload & Tailscale', () {
    test('parses valid sunbeam://pair URI', () {
      final raw =
          'sunbeam://pair?host=sb-1&name=Work%20PC&ips=192.168.1.5,100.80.2.3&port=9420&pin=123456&fp=AA%3ABB';
      final p = PairingPayload.tryParse(raw)!;
      expect(p.hostId, 'sb-1');
      expect(p.hostName, 'Work PC');
      expect(p.ips, ['192.168.1.5', '100.80.2.3']);
      expect(p.port, 9420);
      expect(p.pin, '123456');
      expect(p.fingerprint, 'AA:BB');
    });

    test('rejects invalid scheme or pin', () {
      expect(PairingPayload.tryParse('https://example.com'), isNull);
      expect(
        PairingPayload.tryParse(
          'sunbeam://pair?host=sb-1&ips=192.168.1.5&pin=12&fp=AA',
        ),
        isNull,
      );
    });

    test('classifies Tailscale CIDR correctly', () {
      expect(isTailscaleIp('100.64.0.1'), isTrue);
      expect(isTailscaleIp('100.127.255.1'), isTrue);
      expect(isTailscaleIp('100.63.0.1'), isFalse);
      expect(isTailscaleIp('192.168.1.10'), isFalse);
    });
  });

  group('TLS fingerprint & DraftHistoryStore', () {
    test('formats SHA-256 fingerprint as colon-separated uppercase hex', () {
      final fp = formatCertFingerprint([1, 2, 3, 4]);
      expect(fp.split(':').length, 32);
      expect(fp, equals(fp.toUpperCase()));
    });

    test('persists and searches draft entries', () async {
      SharedPreferences.setMockInitialValues({});
      final store = DraftHistoryStore.instance;
      await store.initialize();
      await store.clearAll();
      await store.record('帮我重构登录模块', DraftEntryKind.voice);
      await store.record('git status', DraftEntryKind.sent);
      expect(store.entries.length, 2);
      expect(store.search('重构').length, 1);
    });
  });
}
