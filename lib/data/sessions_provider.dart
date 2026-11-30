import 'dart:async';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/foundation.dart';

/// SessionsProvider — 多端实时工作区与会话同步管理器
/// 订阅桌面端 workspace/follow 与 session/control 推送，实时同步工作区结构、置顶、归档、标题与运行状态。
class SessionsProvider extends ChangeNotifier {
  final DshClient client;

  List<SessionSummary> _sessions = const [];
  List<Workspace> _workspaces = const [];
  Set<String> _archivedSessionIds = const {};
  Set<String> _pinnedSessionIds = const {};
  bool _isLoading = false;
  String? _error;

  StreamSubscription<WorkspaceUpdate>? _workspaceSub;
  StreamSubscription<SessionControlUpdate>? _controlSub;
  Timer? _debounceTimer;
  bool _started = false;
  bool _disposed = false;

  SessionsProvider({required this.client});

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
    if (_started) return;
    _started = true;
    unawaited(refresh());

    _workspaceSub = client.watchWorkspaces().listen(
      _handleWorkspaceUpdate,
      onError: (Object error) {
        debugPrint('[SessionsProvider] watchWorkspaces error: $error');
      },
    );

    _controlSub = client.watchSessionControl().listen(
      _handleControlUpdate,
      onError: (Object error) {
        debugPrint('[SessionsProvider] watchSessionControl error: $error');
      },
    );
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
      case SessionControlProjection(:final sessionId, :final key):
        final known = _sessions.any((s) => s.sessionId == sessionId);
        if (!known || key == 'title' || key == 'running') {
          _scheduleRefresh();
        }
    }
  }

  void _scheduleRefresh() {
    if (_disposed) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      if (!_disposed) {
        unawaited(refresh(silent: true));
      }
    });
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
    _workspaceSub?.cancel();
    _controlSub?.cancel();
    super.dispose();
  }
}
