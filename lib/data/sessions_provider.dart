import 'dart:async';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/foundation.dart';

/// SessionsProvider — 多端实时工作区与会话同步管理器
/// 订阅桌面端 workspace/follow 与 session/control 推送，支持断流自动重订阅、
/// 0ms 原地投影更新以及防抖快速同步。
class SessionsProvider extends ChangeNotifier {
  static const List<int> _reconnectBackoffSeconds = [1, 2, 5];

  DshClient _client;

  List<SessionSummary> _sessions = const [];
  List<Workspace> _workspaces = const [];
  Set<String> _archivedSessionIds = const {};
  Set<String> _pinnedSessionIds = const {};
  bool _isLoading = false;
  String? _error;

  StreamSubscription<WorkspaceUpdate>? _workspaceSub;
  StreamSubscription<SessionControlUpdate>? _controlSub;
  Timer? _debounceTimer;
  Timer? _workspaceReconnectTimer;
  Timer? _controlReconnectTimer;
  int _workspaceRetryAttempts = 0;
  int _controlRetryAttempts = 0;
  DateTime? _lastRefreshAt;

  bool _started = false;
  bool _disposed = false;

  SessionsProvider({required DshClient client}) : _client = client;

  DshClient get client => _client;

  List<Workspace> get workspaces => _workspaces;
  Set<String> get archivedSessionIds => _archivedSessionIds;
  Set<String> get pinnedSessionIds => _pinnedSessionIds;
  bool get isLoading => _isLoading;
  String? get error => _error;

  List<SessionSummary> get activeSessions => _sessions
      .where((s) => !_archivedSessionIds.contains(s.sessionId))
      .toList(growable: false);

  List<SessionSummary> get archivedSessions => _sessions
      .where((s) => _archivedSessionIds.contains(s.sessionId))
      .toList(growable: false);

  List<SessionSummary> sessionsInWorkspace(Workspace ws) {
    final ids = ws.sessionIds.toSet();
    final list = activeSessions
        .where((s) => ids.contains(s.sessionId))
        .toList(growable: false);
    return _sortWithPins(list);
  }

  List<SessionSummary> get ungroupedSessions {
    final grouped = <String>{
      for (final ws in _workspaces) ...ws.sessionIds,
    };
    final list = activeSessions
        .where((s) => !grouped.contains(s.sessionId))
        .toList(growable: false);
    return _sortWithPins(list);
  }

  List<SessionSummary> _sortWithPins(List<SessionSummary> input) {
    final copy = List<SessionSummary>.from(input);
    copy.sort((a, b) {
      final aPinned = _pinnedSessionIds.contains(a.sessionId);
      final bPinned = _pinnedSessionIds.contains(b.sessionId);
      if (aPinned != bPinned) return aPinned ? -1 : 1;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return copy;
  }

  void start() {
    if (_started || _disposed) return;
    _started = true;
    unawaited(refresh());
    _subscribeWorkspaces();
    _subscribeControl();
  }

  /// 同主机重连后原位换绑客户端，保留现有侧边栏列表不闪白，仅重订阅实时推送并静默对齐。
  void rebindClient(DshClient nextClient) {
    if (_disposed || identical(_client, nextClient)) return;
    _workspaceReconnectTimer?.cancel();
    _workspaceReconnectTimer = null;
    _controlReconnectTimer?.cancel();
    _controlReconnectTimer = null;
    unawaited(_workspaceSub?.cancel());
    _workspaceSub = null;
    unawaited(_controlSub?.cancel());
    _controlSub = null;
    _workspaceRetryAttempts = 0;
    _controlRetryAttempts = 0;
    _client = nextClient;
    if (_started) {
      _subscribeWorkspaces();
      _subscribeControl();
      unawaited(refresh(silent: true));
    }
  }

  void _subscribeWorkspaces() {
    if (_disposed || _workspaceSub != null) return;
    _workspaceReconnectTimer?.cancel();
    _workspaceReconnectTimer = null;

    _workspaceSub = client.watchWorkspaces().listen(
      (update) {
        _workspaceRetryAttempts = 0;
        _handleWorkspaceUpdate(update);
      },
      onError: (Object error) {
        debugPrint('[SessionsProvider] watchWorkspaces error: $error');
        _onWorkspaceStreamEnded();
      },
      onDone: _onWorkspaceStreamEnded,
    );
  }

  void _onWorkspaceStreamEnded() {
    _workspaceSub = null;
    if (_disposed) return;
    final delay = Duration(
      seconds: _reconnectBackoffSeconds[
          _workspaceRetryAttempts.clamp(0, _reconnectBackoffSeconds.length - 1)],
    );
    _workspaceRetryAttempts++;
    _workspaceReconnectTimer?.cancel();
    _workspaceReconnectTimer = Timer(delay, () {
      _workspaceReconnectTimer = null;
      if (_disposed) return;
      _subscribeWorkspaces();
      _scheduleRefresh();
    });
  }

  void _subscribeControl() {
    if (_disposed || _controlSub != null) return;
    _controlReconnectTimer?.cancel();
    _controlReconnectTimer = null;

    _controlSub = client.watchSessionControl().listen(
      (update) {
        _controlRetryAttempts = 0;
        _handleControlUpdate(update);
      },
      onError: (Object error) {
        debugPrint('[SessionsProvider] watchSessionControl error: $error');
        _onControlStreamEnded();
      },
      onDone: _onControlStreamEnded,
    );
  }

  void _onControlStreamEnded() {
    _controlSub = null;
    if (_disposed) return;
    final delay = Duration(
      seconds: _reconnectBackoffSeconds[
          _controlRetryAttempts.clamp(0, _reconnectBackoffSeconds.length - 1)],
    );
    _controlRetryAttempts++;
    _controlReconnectTimer?.cancel();
    _controlReconnectTimer = Timer(delay, () {
      _controlReconnectTimer = null;
      if (_disposed) return;
      _subscribeControl();
      _scheduleRefresh();
    });
  }

  void _handleWorkspaceUpdate(WorkspaceUpdate update) {
    if (_disposed) return;

    switch (update) {
      case WorkspaceBaseline(
          :final workspaces,
          :final archivedSessionIds,
          :final pinnedSessionIds,
        ):
        _workspaces = workspaces;
        _archivedSessionIds = archivedSessionIds.toSet();
        _pinnedSessionIds = pinnedSessionIds.toSet();
        notifyListeners();
      case WorkspaceUpsert(:final workspace):
        final next = List<Workspace>.from(_workspaces);
        final idx =
            next.indexWhere((w) => w.workspaceId == workspace.workspaceId);
        if (idx >= 0) {
          next[idx] = workspace;
        } else {
          next.insert(0, workspace);
        }
        _workspaces = next;
        notifyListeners();
        _scheduleRefresh();
      case WorkspaceRemoved(:final workspaceId):
        _workspaces = _workspaces
            .where((w) => w.workspaceId != workspaceId)
            .toList(growable: false);
        notifyListeners();
      case WorkspaceOrder(:final workspaceIds):
        final byId = {for (final w in _workspaces) w.workspaceId: w};
        final reordered = <Workspace>[
          for (final id in workspaceIds)
            if (byId.containsKey(id)) byId.remove(id)!,
          ...byId.values,
        ];
        _workspaces = reordered;
        notifyListeners();
      case WorkspaceArchivedUpdate(:final archivedSessionIds):
        _archivedSessionIds = archivedSessionIds.toSet();
        notifyListeners();
      case WorkspacePinnedUpdate(:final pinnedSessionIds):
        _pinnedSessionIds = pinnedSessionIds.toSet();
        notifyListeners();
      case UnknownWorkspaceUpdate():
        break;
    }
  }

  void _handleControlUpdate(SessionControlUpdate update) {
    if (_disposed) return;

    switch (update) {
      case SessionControlBaseline(:final projections):
        var needFullRefresh = false;
        final updated = _sessions.map((s) {
          final nextProj = projections[s.sessionId];
          if (nextProj != null) {
            return s.copyWith(projections: nextProj);
          }
          return s;
        }).toList(growable: false);

        for (final id in projections.keys) {
          if (!_sessions.any((s) => s.sessionId == id)) {
            needFullRefresh = true;
            break;
          }
        }
        _sessions = updated;
        notifyListeners();
        if (needFullRefresh) {
          _scheduleRefresh();
        }
      case SessionControlProjection(
          :final sessionId,
          :final key,
          :final value,
          :final seq,
        ):
        final idx = _sessions.indexWhere((s) => s.sessionId == sessionId);
        if (idx < 0) {
          _scheduleRefresh();
          return;
        }

        // 原地直接更新 title / running 等投影字段，0ms 即时反馈到侧边栏，避免反复全量拉取
        final current = _sessions[idx];
        final nextValues = Map<String, Object?>.of(current.projections.values);
        if (value == null) {
          nextValues.remove(key);
        } else {
          nextValues[key] = value;
        }
        final nextProj = SessionProjections(
          seq >= 0 ? seq : current.projections.asOfSeq,
          nextValues,
        );
        final nextRunning = (key == 'running' && value is bool)
            ? value
            : current.running;
        final nextBlank = (key == 'title' || (key == 'running' && value == true))
            ? false
            : current.blank;
        final nextList = List<SessionSummary>.from(_sessions);
        nextList[idx] = current.copyWith(
          running: nextRunning,
          blank: nextBlank,
          updatedAt: DateTime.now(),
          projections: nextProj,
        );
        nextList.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        _sessions = nextList;
        notifyListeners();
        if (key == 'running' && value == false) {
          _scheduleRefresh(delay: const Duration(milliseconds: 300));
        }
    }
  }

  void _scheduleRefresh({
    Duration delay = const Duration(milliseconds: 120),
  }) {
    if (_disposed) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(delay, () {
      _debounceTimer = null;
      if (!_disposed) {
        unawaited(refresh(silent: true));
      }
    });
  }

  Future<void> refreshIfStale({
    Duration minInterval = const Duration(seconds: 2),
  }) async {
    if (_disposed || _isLoading) return;
    final last = _lastRefreshAt;
    if (last != null && DateTime.now().difference(last) < minInterval) {
      return;
    }
    await refresh(silent: true);
  }

  Future<void> refresh({bool silent = false}) async {
    if (_disposed) return;
    if (!silent) {
      _isLoading = true;
      _error = null;
      notifyListeners();
    }

    try {
      final list = await client.listSessions();
      if (_disposed) return;
      final filtered = list.where((s) => !s.isSubagent).toList(growable: false)
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      _sessions = filtered;
      _lastRefreshAt = DateTime.now();
      _error = null;
    } catch (e) {
      if (_disposed) return;
      if (!silent || _sessions.isEmpty) {
        _error = e.toString();
      }
    } finally {
      if (!_disposed) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<SessionCreated> createSession({String? workspaceId}) async {
    final created = await client.createSession(workspaceId: workspaceId);
    _scheduleRefresh();
    return created;
  }

  Future<void> renameSession(String sessionId, String title) async {
    await client.renameSession(sessionId, title);
    await refresh(silent: true);
  }

  Future<void> archiveSession(String sessionId) async {
    final next = await client.archiveSession(sessionId, stopActivity: false);
    _archivedSessionIds = next.toSet();
    notifyListeners();
  }

  Future<void> unarchiveSession(String sessionId) async {
    final next = await client.unarchiveSession(sessionId);
    _archivedSessionIds = next.toSet();
    notifyListeners();
  }

  Future<void> togglePin(String sessionId) async {
    final pinned = _pinnedSessionIds.contains(sessionId);
    final next = pinned
        ? await client.unpinSession(sessionId)
        : await client.pinSession(sessionId);
    _pinnedSessionIds = next.toSet();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _workspaceReconnectTimer?.cancel();
    _workspaceReconnectTimer = null;
    _controlReconnectTimer?.cancel();
    _controlReconnectTimer = null;
    unawaited(_workspaceSub?.cancel());
    _workspaceSub = null;
    unawaited(_controlSub?.cancel());
    _controlSub = null;
    super.dispose();
  }
}
