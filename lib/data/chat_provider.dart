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
  bool _isLoadingMetadata = false;
  bool _isLoadingHistory = false;

  ModelCatalog? _modelCatalog;
  ModelSelection? _selectedModelOverride;
  List<({String value, String name, String? description})> _permissionOptions =
      const [];
  String? _defaultPermissionPreset;
  String? _permissionPresetOverride;

  ChatProvider({
    required this.client,
    required this.sessionId,
  });

  List<ChatItem> get items => _transcript.items;
  List<ApprovalRequest> get pendingApprovals =>
      _transcript.pendingApprovals.values.toList(growable: false);
  List<UserQuestionRequest> get pendingQuestions =>
      _transcript.pendingQuestions.values.toList(growable: false);
  List<TodoItem> get todos => _transcript.todos ?? const [];
  List<QueuedPrompt> get inbox => _transcript.inbox;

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

    unawaited(loadMetadata());
  }

  Future<void> loadMetadata() async {
    if (_isLoadingMetadata) return;
    _isLoadingMetadata = true;
    notifyListeners();

    try {
      try {
        _modelCatalog = await client.listModels();
      } catch (e) {
        debugPrint('[ChatProvider] listModels failed: $e');
      }

      try {
        final catalog = await client.permissionPresets();
        _permissionOptions = catalog.options;
        _defaultPermissionPreset = catalog.defaultPreset;
      } catch (e) {
        debugPrint('[ChatProvider] permissionPresets failed: $e');
      }
    } finally {
      _isLoadingMetadata = false;
      notifyListeners();
    }
  }

  void restart() {
    _watchSub?.cancel();
    _watchSub = null;
    start();
  }

  Future<void> loadOlderHistory() async {
    if (_isLoadingHistory || !_transcript.hasMoreHistory) return;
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
      _transcript.prependHistory(page);
    } catch (e) {
      debugPrint('[ChatProvider] loadOlderHistory failed: $e');
    } finally {
      _isLoadingHistory = false;
      notifyListeners();
    }
  }

  void onAppResumed() {
    if (!isConnected) {
      restart();
    } else {
      unawaited(loadMetadata());
    }
  }

  Future<void> selectModel({
    required String provider,
    required String model,
    String? reasoningEffort,
  }) async {
    try {
      final result = await client.setModelResult(
        sessionId,
        provider: provider,
        model: model,
        reasoningEffort: reasoningEffort,
      );
      _selectedModelOverride = result.selected;
      _errorMessage = null;
      notifyListeners();
    } catch (e) {
      _errorMessage = '切换模型失败: $e';
      notifyListeners();
      rethrow;
    }
  }

  Future<void> selectPermissionPreset(String preset) async {
    try {
      await client.setPermissionPreset(sessionId, preset);
      _permissionPresetOverride = preset;
      _errorMessage = null;
      notifyListeners();
    } catch (e) {
      _errorMessage = '切换权限失败: $e';
      notifyListeners();
      rethrow;
    }
  }

  Future<void> sendMessage(
    String text, {
    PromptMode mode = PromptMode.queue,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    _isSending = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await client.prompt(sessionId, trimmed, mode: mode);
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

  Future<void> answerQuestion(
    UserQuestionRequest request,
    List<QuestionAnswer> answers,
  ) async {
    try {
      await client.answerQuestion(request, answers);
    } catch (e) {
      _errorMessage = '提交回答失败: $e';
      notifyListeners();
      rethrow;
    }
  }

  Future<void> rejectQuestion(UserQuestionRequest request) async {
    try {
      await client.rejectQuestion(request);
    } catch (e) {
      _errorMessage = '拒绝提问失败: $e';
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
