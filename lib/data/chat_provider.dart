import 'dart:async';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/foundation.dart';

/// ChatProvider — 通过 DshClient.watch(sessionId) 与 ChatTranscript 驱动单个会话的实时 UI 更新
class ChatProvider extends ChangeNotifier {
  static const List<int> _watchBackoffSeconds = [1, 2, 5];

  DshClient _client;
  final String sessionId;
  final ChatTranscript _transcript = ChatTranscript();

  StreamSubscription<DshEvent>? _watchSub;
  Timer? _streamThrottleTimer;
  Timer? _watchReconnectTimer;
  int _watchReconnectAttempts = 0;
  bool _streamDirty = false;
  bool _disposed = false;

  String? _errorMessage;
  bool _isWatching = false;
  bool _isSending = false;
  bool _isLoadingMetadata = false;
  bool _isLoadingHistory = false;

  ModelCatalog? _modelCatalog;
  ModelSelection? _selectedModelOverride;
  List<({String value, String name, String? description})> _permissionOptions =
      const [];
  String? _defaultPermissionPreset;
  String? _permissionPresetOverride;
  List<SkillInfo> _skills = const [];

  ChatProvider({
    required DshClient client,
    required this.sessionId,
  }) : _client = client;

  DshClient get client => _client;

  List<ChatItem> get items => _transcript.items;
  List<ApprovalRequest> get pendingApprovals =>
      _transcript.pendingApprovals.values.toList(growable: false);
  List<UserQuestionRequest> get pendingQuestions =>
      _transcript.pendingQuestions.values.toList(growable: false);
  List<TodoItem> get todos => _transcript.todos ?? const [];

  /// 仅保留真实用户发出的排队消息，过滤桌面端写入的权限变更等系统上下文消息。
  List<QueuedPrompt> get inbox => _transcript.inbox
      .where(
        (q) =>
            q.message.source.kind == 'user' && q.text.trim().isNotEmpty,
      )
      .toList(growable: false);

  bool get isRunning => _transcript.running;
  bool get isSending => _isSending;
  bool get isLoadingMetadata => _isLoadingMetadata;
  bool get hasMoreHistory => _transcript.hasMoreHistory;
  bool get isLoadingHistory => _isLoadingHistory;
  String get title => _transcript.title ?? '新对话';
  DshConnectionState? get connectionState => _transcript.connectionState;
  String? get errorMessage => _errorMessage;

  ModelCatalog? get modelCatalog => _modelCatalog;
  ModelSelection? get selectedModel =>
      _selectedModelOverride ??
      _transcript.projections.nextModel ??
      _modelCatalog?.defaultSelection;

  List<({String value, String name, String? description})>
      get permissionOptions => _permissionOptions;
  String? get permissionPreset =>
      _permissionPresetOverride ??
      _transcript.projections.permissionPreset ??
      _defaultPermissionPreset;
  List<SkillInfo> get skills => _skills;

  bool get isConnected {
    final state = _transcript.connectionState;
    if (state != null) {
      return state == DshConnectionState.connected;
    }
    return _isWatching && _errorMessage == null;
  }

  void applySharedMetadata({
    ModelCatalog? catalog,
    List<({String value, String name, String? description})>? permissionOptions,
    String? defaultPermissionPreset,
    List<SkillInfo>? skills,
  }) {
    if (_disposed) return;
    var changed = false;
    if (catalog != null && !identical(_modelCatalog, catalog)) {
      _modelCatalog = catalog;
      changed = true;
    }
    if (permissionOptions != null && permissionOptions.isNotEmpty) {
      _permissionOptions = permissionOptions;
      changed = true;
    }
    if (defaultPermissionPreset != null &&
        _defaultPermissionPreset != defaultPermissionPreset) {
      _defaultPermissionPreset = defaultPermissionPreset;
      changed = true;
    }
    if (skills != null && skills.isNotEmpty) {
      _skills = skills;
      changed = true;
    }
    if (changed) {
      notifyListeners();
    }
  }

  void start() {
    if (_watchSub != null || _disposed) return;
    _watchReconnectTimer?.cancel();
    _watchReconnectTimer = null;
    _errorMessage = null;
    _isWatching = true;
    notifyListeners();

    _watchSub = client.watch(sessionId).listen(
      (event) {
        _watchReconnectAttempts = 0;
        _onEvent(event);
      },
      onError: (Object error) {
        if (_disposed) return;
        _cancelStreamThrottle();
        _watchSub = null;
        _isWatching = false;
        _errorMessage = error.toString();
        notifyListeners();
        _scheduleWatchReconnect();
      },
      onDone: () {
        if (_disposed) return;
        _cancelStreamThrottle();
        _watchSub = null;
        _isWatching = false;
        notifyListeners();
        _scheduleWatchReconnect();
      },
    );
  }

  /// 切走其他会话时暂停事件订阅与节流器，保留内存中的消息历史以实现切回 0ms 秒开。
  void pauseWatch() {
    if (_disposed) return;
    _cancelStreamThrottle();
    _watchReconnectTimer?.cancel();
    _watchReconnectTimer = null;
    unawaited(_watchSub?.cancel());
    _watchSub = null;
    _isWatching = false;
  }

  /// 切回已缓存会话时恢复实时事件流订阅（若尚未监听）。
  void resumeWatch() {
    if (_disposed) return;
    if (_watchSub == null) {
      start();
    }
  }

  /// 同主机热重连时原位换绑客户端；仅活跃会话立即恢复 watch，其余保留缓存按需恢复。
  void rebindClient(DshClient nextClient, {required bool active}) {
    if (_disposed || identical(_client, nextClient)) return;
    pauseWatch();
    _client = nextClient;
    _watchReconnectAttempts = 0;
    if (active) {
      start();
    }
  }

  void _scheduleWatchReconnect() {
    if (_disposed || _watchSub != null) return;
    _watchReconnectTimer?.cancel();
    final delay = Duration(
      seconds: _watchBackoffSeconds[
          _watchReconnectAttempts.clamp(0, _watchBackoffSeconds.length - 1)],
    );
    _watchReconnectAttempts++;
    _watchReconnectTimer = Timer(delay, () {
      _watchReconnectTimer = null;
      if (!_disposed && _watchSub == null) {
        start();
      }
    });
  }

  void _onEvent(DshEvent event) {
    if (_disposed) return;
    _errorMessage = null;
    final changed = _transcript.apply(event);
    if (!changed) return;

    if (event is AssistantChunkEvent) {
      // 流式 token 合并到 33ms (~30fps) 刷新一次，显著降低列表重建与 GC 开销
      _streamDirty = true;
      _streamThrottleTimer ??= Timer(const Duration(milliseconds: 33), () {
        _streamThrottleTimer = null;
        if (!_disposed && _streamDirty) {
          _streamDirty = false;
          notifyListeners();
        }
      });
      return;
    }

    _cancelStreamThrottle();
    notifyListeners();
  }

  void _cancelStreamThrottle() {
    _streamThrottleTimer?.cancel();
    _streamThrottleTimer = null;
    _streamDirty = false;
  }

  Future<void> loadMetadata() async {
    if (_isLoadingMetadata || _disposed) return;
    _isLoadingMetadata = true;
    notifyListeners();

    try {
      await Future.wait([
        () async {
          try {
            _modelCatalog = await client.listModels();
          } catch (e) {
            debugPrint('[ChatProvider] listModels failed: $e');
          }
        }(),
        () async {
          try {
            final catalog = await client.permissionPresets();
            _permissionOptions = catalog.options;
            _defaultPermissionPreset = catalog.defaultPreset;
          } catch (e) {
            debugPrint('[ChatProvider] permissionPresets failed: $e');
          }
        }(),
        () async {
          try {
            _skills = await client.listSkills(sessionId);
          } catch (e) {
            debugPrint('[ChatProvider] listSkills failed: $e');
          }
        }(),
      ]);
    } finally {
      if (!_disposed) {
        _isLoadingMetadata = false;
        notifyListeners();
      }
    }
  }

  void restart() {
    if (_disposed) return;
    _cancelStreamThrottle();
    _watchReconnectTimer?.cancel();
    _watchReconnectTimer = null;
    _watchReconnectAttempts = 0;
    unawaited(_watchSub?.cancel());
    _watchSub = null;
    start();
  }

  Future<void> loadOlderHistory() async {
    if (_isLoadingHistory || !_transcript.hasMoreHistory || _disposed) return;
    final oldest = _transcript.oldestSeq;
    final cursor = _transcript.cursor;
    if (oldest == null || cursor < 0) return;

    _isLoadingHistory = true;
    notifyListeners();
    try {
      final page = await client.history(
        sessionId,
        throughSeq: cursor,
        beforeSeq: oldest,
        maxMessages: 30,
      );
      if (!_disposed) {
        _transcript.prependHistory(page);
      }
    } catch (e) {
      debugPrint('[ChatProvider] loadOlderHistory failed: $e');
    } finally {
      if (!_disposed) {
        _isLoadingHistory = false;
        notifyListeners();
      }
    }
  }

  void onAppResumed() {
    if (_disposed) return;
    if (!isConnected) {
      restart();
    }
  }

  Future<void> selectModel({
    required String provider,
    required String model,
    String? reasoningEffort,
  }) async {
    final prev = _selectedModelOverride;
    _selectedModelOverride = ModelSelection(
      provider: provider,
      model: model,
      reasoningEffort: reasoningEffort,
    );
    _errorMessage = null;
    notifyListeners();

    try {
      final result = await client.setModelResult(
        sessionId,
        provider: provider,
        model: model,
        reasoningEffort: reasoningEffort,
      );
      if (!_disposed) {
        _selectedModelOverride = result.selected;
        notifyListeners();
      }
    } catch (e) {
      if (!_disposed) {
        _selectedModelOverride = prev;
        _errorMessage = '切换模型失败: $e';
        notifyListeners();
      }
      rethrow;
    }
  }

  /// 乐观更新权限模式，确保切换瞬间响应、零等待卡顿
  Future<void> selectPermissionPreset(String preset) async {
    final prev = _permissionPresetOverride;
    _permissionPresetOverride = preset;
    _errorMessage = null;
    notifyListeners();

    try {
      await client.setPermissionPreset(sessionId, preset);
    } catch (e) {
      if (!_disposed) {
        _permissionPresetOverride = prev;
        _errorMessage = '切换权限失败: $e';
        notifyListeners();
      }
    }
  }

  Future<CommandResult?> executeSlashCommand(String line) async {
    final trimmed = line.trim();
    if (trimmed.isEmpty || _disposed) return null;

    _isSending = true;
    _errorMessage = null;
    notifyListeners();

    try {
      return await client.executeCommand(sessionId, trimmed);
    } catch (e) {
      if (!_disposed) {
        _errorMessage = '执行命令失败: $e';
      }
      rethrow;
    } finally {
      if (!_disposed) {
        _isSending = false;
        notifyListeners();
      }
    }
  }

  Future<void> steerQueuedPrompt(String itemId) async {
    try {
      await client.updateQueue(sessionId, itemId, steer: true);
    } catch (e) {
      if (!_disposed) {
        _errorMessage = '插队发送失败: $e';
        notifyListeners();
      }
    }
  }

  Future<void> removeQueuedPrompt(String itemId) async {
    try {
      await client.updateQueue(sessionId, itemId, remove: true);
    } catch (e) {
      if (!_disposed) {
        _errorMessage = '取消排队失败: $e';
        notifyListeners();
      }
    }
  }

  Future<void> sendMessage(
    String text, {
    PromptMode mode = PromptMode.queue,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _disposed) return;

    _isSending = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await client.prompt(sessionId, trimmed, mode: mode);
    } catch (e) {
      if (!_disposed) {
        _errorMessage = '发送失败: $e';
      }
      rethrow;
    } finally {
      if (!_disposed) {
        _isSending = false;
        notifyListeners();
      }
    }
  }

  Future<void> cancelRun() async {
    try {
      await client.cancel(sessionId);
    } catch (e) {
      if (!_disposed) {
        _errorMessage = '停止失败: $e';
        notifyListeners();
      }
    }
  }

  Future<void> respondApproval(
    ApprovalRequest request,
    ApprovalDecision decision,
  ) async {
    try {
      await client.respondApproval(request, decision);
    } catch (e) {
      if (!_disposed) {
        _errorMessage = '审批响应失败: $e';
        notifyListeners();
      }
    }
  }

  Future<void> answerQuestion(
    UserQuestionRequest request,
    List<QuestionAnswer> answers,
  ) async {
    try {
      await client.answerQuestion(request, answers);
    } catch (e) {
      if (!_disposed) {
        _errorMessage = '提交回答失败: $e';
        notifyListeners();
      }
      rethrow;
    }
  }

  Future<void> rejectQuestion(UserQuestionRequest request) async {
    try {
      await client.rejectQuestion(request);
    } catch (e) {
      if (!_disposed) {
        _errorMessage = '拒绝提问失败: $e';
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelStreamThrottle();
    _watchReconnectTimer?.cancel();
    _watchReconnectTimer = null;
    unawaited(_watchSub?.cancel());
    _watchSub = null;
    super.dispose();
  }
}
