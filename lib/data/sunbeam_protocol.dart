import 'dart:typed_data';

/// 与 Rust `desktop/src/protocol.rs` 字节级对齐的二进制帧定义
const int kBinFrameVideo = 0x01;
const int kBinFramePtyOut = 0x02;
const int kBinFramePtyIn = 0x03;
const int kBinHeaderLen = 5;
const String kPrimaryDesktopTarget = 'desktop:primary';

class SunbeamBinaryFrame {
  final int type;
  final int sessionId;
  final Uint8List payload;

  const SunbeamBinaryFrame({
    required this.type,
    required this.sessionId,
    required this.payload,
  });

  static Uint8List encode(int type, int sessionId, Uint8List payload) {
    final out = Uint8List(kBinHeaderLen + payload.length);
    final bd = ByteData.sublistView(out);
    bd.setUint8(0, type);
    bd.setUint32(1, sessionId, Endian.big);
    out.setRange(kBinHeaderLen, out.length, payload);
    return out;
  }

  static SunbeamBinaryFrame? decode(Uint8List bytes) {
    if (bytes.length < kBinHeaderLen) return null;
    final bd = ByteData.sublistView(bytes);
    final type = bd.getUint8(0);
    final sessionId = bd.getUint32(1, Endian.big);
    final payload = Uint8List.sublistView(bytes, kBinHeaderLen);
    return SunbeamBinaryFrame(
      type: type,
      sessionId: sessionId,
      payload: payload,
    );
  }
}

class RemoteWindowInfo {
  final String id;
  final String title;
  final String processName;
  final int width;
  final int height;
  final bool isDesktop;

  const RemoteWindowInfo({
    required this.id,
    required this.title,
    required this.processName,
    required this.width,
    required this.height,
    required this.isDesktop,
  });

  factory RemoteWindowInfo.fromJson(Map<String, Object?> json) =>
      RemoteWindowInfo(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? '未命名窗口',
        processName: json['process_name'] as String? ?? '',
        width: (json['width'] as num?)?.toInt() ?? 0,
        height: (json['height'] as num?)?.toInt() ?? 0,
        isDesktop: json['is_desktop'] as bool? ?? false,
      );
}

class RemotePtySession {
  final int id;
  final String title;
  final String shell;
  final int cols;
  final int rows;

  const RemotePtySession({
    required this.id,
    required this.title,
    required this.shell,
    required this.cols,
    required this.rows,
  });

  factory RemotePtySession.fromJson(Map<String, Object?> json) =>
      RemotePtySession(
        id: (json['id'] as num?)?.toInt() ?? 0,
        title: json['title'] as String? ?? '终端',
        shell: json['shell'] as String? ?? 'powershell.exe',
        cols: (json['cols'] as num?)?.toInt() ?? 80,
        rows: (json['rows'] as num?)?.toInt() ?? 24,
      );
}
