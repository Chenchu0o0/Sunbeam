import 'dart:async';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/foundation.dart';

/// ChatProvider — 通过 DshClient.watch(sessionId) 与 ChatTranscript 驱动单个会话的实时 UI 更新
class ChatProvider extends ChangeNotifier {
  final DshClient client;
  final String sessionId;
  final ChatTranscript _transcript = ChatTranscript();

  StreamSubscription<DshEvent>? _watchSub;
  String? _errorMessage;
  bool _isWatching = false;
  bool _isSending = false;

  ChatProvider({
    required this.client,
    required this.sessionId,
  });

  List<ChatItem> get items => _transcript.items;
  List<ApprovalRequest> get pendingApprovals =>
      _transcript.pendingApprovals.values.toList(growable: false);
  bool get isRunning => _transcript.running;
  bool get isSending => _isSending;
  String get title => _transcript.title ?? '新对话';
  DshConnectionState? get connectionState => _transcript.connectionState;
  String? get errorMessage => _errorMessage;

  bool get isConnected {
    final state = _transcript.connectionState;
    if (state != null) {
      return state == DshConnectionState.connected;
    }
    return _isWatching && _errorMessage == null;
  }

  void start() {
    if (_watchSub != null) return;
    _errorMessage = null;
    _isWatching = true;
    notifyListeners();

    _watchSub = client.watch(sessionId).listen(
      (event) {
        _errorMessage = null;
        if (_transcript.apply(event)) {
          notifyListeners();
        }
      },
      onError: (Object error) {
        _isWatching = false;
        _errorMessage = error.toString();
        notifyListeners();
      },
      onDone: () {
        _isWatching = false;
        notifyListeners();
      },
    );
  }

  void restart() {
    _watchSub?.cancel();
    _watchSub = null;
    start();
  }

  Future<void> sendMessage(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    _isSending = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await client.prompt(sessionId, trimmed);
    } catch (e) {
      _errorMessage = '发送失败: $e';
      rethrow;
    } finally {
      _isSending = false;
      notifyListeners();
    }
  }

  Future<void> cancelRun() async {
    try {
      await client.cancel(sessionId);
    } catch (e) {
      _errorMessage = '停止失败: $e';
      notifyListeners();
    }
  }

  Future<void> respondApproval(
    ApprovalRequest request,
    ApprovalDecision decision,
  ) async {
    try {
      await client.respondApproval(request, decision);
    } catch (e) {
      _errorMessage = '审批响应失败: $e';
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _watchSub?.cancel();
    _watchSub = null;
    super.dispose();
  }
}
