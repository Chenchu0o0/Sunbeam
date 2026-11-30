import 'dart:async';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/foundation.dart';

/// SessionsProvider — 多端实时会话同步管理器
/// 订阅桌面端 workspace/follow 与 session/control 推送，自动同步新建、改名、归档与运行状态。
class SessionsProvider extends ChangeNotifier {
  final DshClient client;

  List<SessionSummary> _sessions = const [];
  bool _isLoading = false;
  String? _error;

  StreamSubscription<WorkspaceUpdate>? _workspaceSub;
  StreamSubscription<SessionControlUpdate>? _controlSub;
  Timer? _debounceTimer;
  bool _started = false;
  bool _disposed = false;

  SessionsProvider({required this.client});

  List<SessionSummary> get sessions => _sessions;
  bool get isLoading => _isLoading;
  String? get error => _error;

  void start() {
    if (_started) return;
    _started = true;
    unawaited(refresh());

    _workspaceSub = client.watchWorkspaces().listen(
      (_) => _scheduleRefresh(),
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

  Future<SessionCreated> createSession() async {
    final created = await client.createSession();
    _scheduleRefresh();
    return created;
  }

  Future<void> renameSession(String sessionId, String title) async {
    await client.renameSession(sessionId, title);
    await refresh(silent: true);
  }

  Future<void> archiveSession(String sessionId) async {
    await client.archiveSession(sessionId, stopActivity: false);
    await refresh(silent: true);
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
