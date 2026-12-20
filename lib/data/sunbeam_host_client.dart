import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import '../utils/logger.dart';
import 'host_profile.dart';
import 'sunbeam_protocol.dart';
import 'tls_client.dart';

enum SunbeamConnectionPhase {
  disconnected,
  connecting,
  connected,
  reconnecting,
  failed,
}

/// 管理单条与 Windows 桌面伴侣的 WSS 加密通道（自签证书指纹锁定）。
class SunbeamHostClient extends ChangeNotifier {
  final HostProfile profile;
  final HostEndpoint endpoint;

  WebSocket? _ws;
  Timer? _pingTimer;
  Timer? _reconnectTimer;
  int _reconnectAttempts = 0;
  bool _disposed = false;
  bool _manualClose = false;

  SunbeamConnectionPhase _phase = SunbeamConnectionPhase.disconnected;
  int? _rttMs;
  bool _keepAwake = true;
  bool _paused = false;
  bool _elevated = false;
  String? _lastError;
  String? _notifyFeedback;

  List<RemoteWindowInfo> _windows = const [];
  String _activeTarget = kPrimaryDesktopTarget;
  VideoQuality _quality;
  Uint8List? _latestFrame;
  OffsetNormalized? _cursorPos;

  List<RemotePtySession> _ptySessions = const [];
  final StreamController<({int sessionId, Uint8List bytes})> _ptyOutController =
      StreamController<({int sessionId, Uint8List bytes})>.broadcast();

  SunbeamHostClient({
    required this.profile,
    required this.endpoint,
  })  : _quality = profile.quality,
        _keepAwake = profile.keepAwake;

  SunbeamConnectionPhase get phase => _phase;
  bool get isConnected => _phase == SunbeamConnectionPhase.connected;
  int? get rttMs => _rttMs;
  bool get keepAwake => _keepAwake;
  bool get paused => _paused;
  bool get elevated => _elevated;
  String? get lastError => _lastError;
  String? get notifyFeedback => _notifyFeedback;

  List<RemoteWindowInfo> get windows => _windows;
  String get activeTarget => _activeTarget;
  VideoQuality get quality => _quality;
  Uint8List? get latestFrame => _latestFrame;
  OffsetNormalized? get cursorPos => _cursorPos;

  List<RemotePtySession> get ptySessions => _ptySessions;
  Stream<({int sessionId, Uint8List bytes})> get ptyOutput =>
      _ptyOutController.stream;

  Future<void> connect() async {
    if (_disposed || _manualClose) return;
    _reconnectTimer?.cancel();
    _phase = _reconnectAttempts == 0
        ? SunbeamConnectionPhase.connecting
        : SunbeamConnectionPhase.reconnecting;
    _lastError = null;
    notifyListeners();

    final httpClient = createPinnedHttpClient(
      expectedFingerprint: profile.fingerprint,
      timeout: const Duration(seconds: 6),
    );
    try {
      final ws = await WebSocket.connect(
        endpoint.wssUrl,
        customClient: httpClient,
      );
      if (_disposed || _manualClose) {
        await ws.close();
        return;
      }
      _ws = ws;
      ws.listen(
        _onMessage,
        onError: (Object err) {
          SunbeamLogger.error('WSS error', err);
          _handleDisconnect('连接异常: $err');
        },
        onDone: () {
          _handleDisconnect('与桌面伴侣的连接已断开');
        },
        cancelOnError: false,
      );

      // 首帧认证
      _sendJson({
        'type': 'auth',
        'token': profile.token,
        'device_name': 'Sunbeam iOS',
      });
    } catch (e) {
      httpClient.close(force: true);
      SunbeamLogger.error('WSS connect failed', e);
      _handleDisconnect('连接失败: $e');
    }
  }

  void _onMessage(dynamic raw) {
    if (_disposed) return;
    if (raw is List<int>) {
      final bytes = raw is Uint8List ? raw : Uint8List.fromList(raw);
      final frame = SunbeamBinaryFrame.decode(bytes);
      if (frame == null) return;
      if (frame.type == kBinFrameVideo) {
        _latestFrame = frame.payload;
        notifyListeners();
      } else if (frame.type == kBinFramePtyOut) {
        _ptyOutController.add((sessionId: frame.sessionId, bytes: frame.payload));
      }
      return;
    }
    if (raw is! String) return;

    try {
      final json = jsonDecode(raw);
      if (json is! Map) return;
      final map = json.cast<String, Object?>();
      final type = map['type'] as String? ?? '';
      switch (type) {
        case 'auth.ok':
          _phase = SunbeamConnectionPhase.connected;
          _reconnectAttempts = 0;
          _keepAwake = map['keep_awake'] as bool? ?? _keepAwake;
          _paused = map['paused'] as bool? ?? false;
          _lastError = null;
          _startPingLoop();
          startCapture(_activeTarget, quality: _quality);
          notifyListeners();
          break;
        case 'auth.error':
          _phase = SunbeamConnectionPhase.failed;
          _lastError = map['message'] as String? ?? '认证失败，请重新配对';
          _manualClose = true;
          _stopPingLoop();
          notifyListeners();
          break;
        case 'window.list.result':
          final list = map['windows'];
          if (list is List) {
            _windows = list
                .whereType<Map>()
                .map((m) =>
                    RemoteWindowInfo.fromJson(m.cast<String, Object?>()))
                .toList(growable: false);
            notifyListeners();
          }
          break;
        case 'pty.list.result':
          final list = map['sessions'];
          if (list is List) {
            _ptySessions = list
                .whereType<Map>()
                .map((m) =>
                    RemotePtySession.fromJson(m.cast<String, Object?>()))
                .toList(growable: false);
            notifyListeners();
          }
          break;
        case 'pty.created':
          final s = map['session'];
          if (s is Map) {
            final info = RemotePtySession.fromJson(s.cast<String, Object?>());
            _ptySessions = [..._ptySessions, info];
            notifyListeners();
          }
          break;
        case 'pty.closed':
          final id = (map['id'] as num?)?.toInt();
          if (id != null) {
            _ptySessions =
                _ptySessions.where((s) => s.id != id).toList(growable: false);
            notifyListeners();
          }
          break;
        case 'cursor.pos':
          final nx = (map['nx'] as num?)?.toDouble();
          final ny = (map['ny'] as num?)?.toDouble();
          if (nx != null && ny != null) {
            _cursorPos = OffsetNormalized(nx, ny);
            notifyListeners();
          }
          break;
        case 'host.status':
          _keepAwake = map['keep_awake'] as bool? ?? _keepAwake;
          _paused = map['paused'] as bool? ?? _paused;
          _elevated = map['elevated'] as bool? ?? _elevated;
          notifyListeners();
          break;
        case 'notify.result':
          _notifyFeedback = map['message'] as String?;
          notifyListeners();
          break;
        case 'pong':
          final ts = (map['ts'] as num?)?.toInt();
          if (ts != null) {
            final now = DateTime.now().millisecondsSinceEpoch;
            _rttMs = (now - ts).clamp(0, 9999);
            notifyListeners();
          }
          break;
        case 'error':
          _lastError = map['message'] as String?;
          notifyListeners();
          break;
      }
    } catch (e) {
      SunbeamLogger.error('Decode control frame failed', e);
    }
  }

  void _startPingLoop() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _sendJson({
        'type': 'ping',
        'ts': DateTime.now().millisecondsSinceEpoch,
      });
    });
  }

  void _stopPingLoop() {
    _pingTimer?.cancel();
    _pingTimer = null;
  }

  void _handleDisconnect(String reason) {
    _stopPingLoop();
    _ws = null;
    if (_disposed || _manualClose) return;
    _lastError = reason;
    _phase = SunbeamConnectionPhase.reconnecting;
    notifyListeners();

    const delays = [1, 2, 4, 8];
    final sec = delays[_reconnectAttempts.clamp(0, delays.length - 1)];
    _reconnectAttempts++;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(seconds: sec), () {
      if (!_disposed && !_manualClose) {
        unawaited(connect());
      }
    });
  }

  void _sendJson(Map<String, Object?> payload) {
    final ws = _ws;
    if (ws == null) return;
    try {
      ws.add(jsonEncode(payload));
    } catch (e) {
      SunbeamLogger.error('Send JSON failed', e);
    }
  }

  void refreshWindows() => _sendJson({'type': 'window.list'});

  void startCapture(String target, {VideoQuality? quality}) {
    _activeTarget = target;
    if (quality != null) _quality = quality;
    _sendJson({
      'type': 'capture.start',
      'target': _activeTarget,
      'quality': _quality.wire,
    });
    notifyListeners();
  }

  void stopCapture() => _sendJson({'type': 'capture.stop'});

  void sendMouse({
    required String kind,
    String? target,
    double? nx,
    double? ny,
    double? dx,
    double? dy,
    String? button,
    int? delta,
  }) {
    _sendJson({
      'type': 'input.mouse',
      'kind': kind,
      'target': target ?? _activeTarget,
      if (nx != null) 'nx': nx,
      if (ny != null) 'ny': ny,
      if (dx != null) 'dx': dx,
      if (dy != null) 'dy': dy,
      if (button != null) 'button': button,
      if (delta != null) 'delta': delta,
    });
  }

  void sendKey({
    required int vk,
    List<String> modifiers = const [],
    bool? down,
    String? target,
  }) {
    _sendJson({
      'type': 'input.key',
      'target': target ?? _activeTarget,
      'vk': vk,
      'modifiers': modifiers,
      if (down != null) 'down': down,
    });
  }

  void sendText(String text, {bool submitEnter = false, String? target}) {
    _sendJson({
      'type': 'input.text',
      'target': target ?? _activeTarget,
      'text': text,
      'submit_enter': submitEnter,
    });
  }

  void createPty({
    String? shell,
    String? title,
    int cols = 80,
    int rows = 24,
  }) {
    _sendJson({
      'type': 'pty.create',
      if (shell != null) 'shell': shell,
      if (title != null) 'title': title,
      'cols': cols,
      'rows': rows,
    });
  }

  void subscribePty(int id) => _sendJson({'type': 'pty.subscribe', 'id': id});

  void closePty(int id) => _sendJson({'type': 'pty.close', 'id': id});

  void resizePty(int id, int cols, int rows) {
    _sendJson({
      'type': 'pty.resize',
      'id': id,
      'cols': cols,
      'rows': rows,
    });
  }

  void sendPtyInput(int id, String text) {
    final ws = _ws;
    if (ws == null) return;
    final bytes = Uint8List.fromList(utf8.encode(text));
    ws.add(SunbeamBinaryFrame.encode(kBinFramePtyIn, id, bytes));
  }

  void setKeepAwake(bool enabled) {
    _keepAwake = enabled;
    _sendJson({'type': 'power.keep_awake', 'enabled': enabled});
    notifyListeners();
  }

  void updateNotifyConfig({
    String? barkUrl,
    String? ntfyUrl,
    int? idleSecs,
  }) {
    _sendJson({
      'type': 'notify.config',
      'bark_url': barkUrl,
      'ntfy_url': ntfyUrl,
      if (idleSecs != null) 'idle_secs': idleSecs,
    });
  }

  void sendNotifyTest() {
    _notifyFeedback = null;
    _sendJson({'type': 'notify.test'});
    notifyListeners();
  }

  void clearNotifyFeedback() {
    _notifyFeedback = null;
    notifyListeners();
  }

  Future<void> disconnect() async {
    _manualClose = true;
    _stopPingLoop();
    _reconnectTimer?.cancel();
    final ws = _ws;
    _ws = null;
    if (ws != null) {
      await ws.close();
    }
    _phase = SunbeamConnectionPhase.disconnected;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _manualClose = true;
    _stopPingLoop();
    _reconnectTimer?.cancel();
    final ws = _ws;
    _ws = null;
    if (ws != null) {
      unawaited(ws.close());
    }
    unawaited(_ptyOutController.close());
    super.dispose();
  }
}

class OffsetNormalized {
  final double nx;
  final double ny;
  const OffsetNormalized(this.nx, this.ny);
}
