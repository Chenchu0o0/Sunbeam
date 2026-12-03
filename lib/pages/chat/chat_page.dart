import 'dart:async';
import 'dart:collection';
import 'dart:ui';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../data/account_service.dart';
import '../../data/chat_provider.dart';
import '../../data/sessions_provider.dart';
import '../../data/theme_controller.dart';
import '../../theme/dsh_colors.dart';
import '../../utils/haptics.dart';
import '../../widgets/approval/approval_banner.dart';
import '../../widgets/chat/ambient_glow_backdrop.dart';
import '../../widgets/chat/chat_composer_bar.dart';
import '../../widgets/chat/chat_message_list.dart';
import '../../widgets/chat/model_picker_sheet.dart';
import '../../widgets/chat/permission_picker_sheet.dart';
import '../../widgets/chat/question_card.dart';
import '../../widgets/chat/session_drawer.dart';
import '../../widgets/chat/todo_progress_bar.dart';
import '../../widgets/common/dsh_brand_logo.dart';

class ChatPage extends StatefulWidget {
  final String? initialSessionId;
  final String? initialTitle;

  const ChatPage({
    super.key,
    this.initialSessionId,
    this.initialTitle,
  });

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> with WidgetsBindingObserver {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  final _focusNode = FocusNode();

  final Map<String, String> _draftsBySession = <String, String>{};
  static const String _blankDraftKey = '__blank__';
  static const int _maxCachedSessions = 4;

  final LinkedHashMap<String, ChatProvider> _sessionCache =
      LinkedHashMap<String, ChatProvider>();
  Timer? _deferredMetadataTimer;

  DshClient? _boundClient;
  String? _boundHostId;
  SessionsProvider? _sessionsProvider;
  ChatProvider? _chatProvider;

  String? _activeSessionId;
  String? _activeSessionTitle;
  String? _selectedWorkspaceId;
  bool _triedAutoReconnect = false;
  bool _scrollScheduled = false;
  int _lastItemCount = 0;

  // 全局共享元数据缓存（切主机时清理，延后闲时加载一次并分发给所有会话）
  ModelCatalog? _draftModelCatalog;
  ModelSelection? _draftSelectedModel;
  List<({String value, String name, String? description})> _draftPermOptions =
      const [];
  String? _draftPermPreset;
  List<SkillInfo> _sharedSkills = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _activeSessionId = widget.initialSessionId;
    _activeSessionTitle = widget.initialTitle;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final account = context.watch<AccountService>();

    if (!_triedAutoReconnect &&
        account.isLoggedIn &&
        account.activeClient == null) {
      _triedAutoReconnect = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(account.tryAutoReconnect());
        }
      });
    }

    final client = account.activeClient;
    final hostId = account.connectedHost?.id;
    if (client != _boundClient) {
      _onClientChanged(client, hostId, account.isLoggedIn);
    }
  }

  void _onClientChanged(DshClient? client, String? hostId, bool isLoggedIn) {
    _deferredMetadataTimer?.cancel();
    _deferredMetadataTimer = null;

    final prevHostId = _boundHostId;
    _boundClient = client;

    if (client == null) {
      _sessionsProvider?.dispose();
      _sessionsProvider = null;
      _disposeAllCachedChatProviders();
      if (!isLoggedIn) {
        _boundHostId = null;
        _activeSessionId = null;
        _activeSessionTitle = null;
      }
      _draftModelCatalog = null;
      _draftSelectedModel = null;
      _draftPermOptions = const [];
      _draftPermPreset = null;
      _sharedSkills = const [];
      return;
    }

    // 同主机无损热重连：保留当前聊天记录与侧边栏列表，原位换绑客户端不闪白
    if (hostId != null && prevHostId == hostId && _sessionsProvider != null) {
      _sessionsProvider!.rebindClient(client);
      for (final entry in _sessionCache.entries) {
        entry.value.rebindClient(client, active: entry.key == _activeSessionId);
      }
      if (_activeSessionId != null && _chatProvider == null) {
        _attachChatProvider(client, _activeSessionId!);
      }
      if (_draftModelCatalog == null || _draftPermOptions.isEmpty) {
        _scheduleDeferredHostMetadata(client);
      }
      return;
    }

    _sessionsProvider?.dispose();
    _sessionsProvider = null;
    _disposeAllCachedChatProviders();

    if (hostId != null && prevHostId != null && prevHostId != hostId) {
      _activeSessionId = null;
      _activeSessionTitle = null;
      _selectedWorkspaceId = null;
    }
    _draftModelCatalog = null;
    _draftSelectedModel = null;
    _draftPermOptions = const [];
    _draftPermPreset = null;
    _sharedSkills = const [];
    _boundHostId = hostId;

    _sessionsProvider = SessionsProvider(client: client)..start();

    if (_activeSessionId != null) {
      _attachChatProvider(client, _activeSessionId!);
    }

    // 延后 600ms 闲时加载一次共享元数据，避免与首屏主会话流抢占加密隧道
    _scheduleDeferredHostMetadata(client);
  }

  void _scheduleDeferredHostMetadata(DshClient client) {
    _deferredMetadataTimer?.cancel();
    _deferredMetadataTimer = Timer(const Duration(milliseconds: 600), () {
      _deferredMetadataTimer = null;
      if (mounted && identical(_boundClient, client)) {
        unawaited(_loadSharedHostMetadata(client));
      }
    });
  }

  Future<void> _loadSharedHostMetadata(DshClient client) async {
    final activeId = _activeSessionId;
    ModelCatalog? catalog;
    List<({String value, String name, String? description})>? permOptions;
    String? defaultPermPreset;
    List<SkillInfo>? skills;

    await Future.wait([
      () async {
        try {
          catalog = await client.listModels();
        } catch (e) {
          debugPrint('[ChatPage] shared listModels failed: $e');
        }
      }(),
      () async {
        try {
          final perms = await client.permissionPresets();
          permOptions = perms.options;
          defaultPermPreset = perms.defaultPreset;
        } catch (e) {
          debugPrint('[ChatPage] shared permissionPresets failed: $e');
        }
      }(),
      if (activeId != null)
        () async {
          try {
            skills = await client.listSkills(activeId);
          } catch (e) {
            debugPrint('[ChatPage] shared listSkills failed: $e');
          }
        }(),
    ]);

    if (!mounted || !identical(_boundClient, client)) return;

    var updated = false;
    final nextCatalog = catalog;
    if (nextCatalog != null) {
      _draftModelCatalog = nextCatalog;
      _draftSelectedModel ??= nextCatalog.defaultSelection;
      updated = true;
    }
    final nextPermOptions = permOptions;
    if (nextPermOptions != null) {
      _draftPermOptions = nextPermOptions;
      _draftPermPreset ??= defaultPermPreset;
      updated = true;
    }
    final nextSkills = skills;
    if (nextSkills != null) {
      _sharedSkills = nextSkills;
      updated = true;
    }

    if (updated) {
      for (final provider in _sessionCache.values) {
        provider.applySharedMetadata(
          catalog: _draftModelCatalog,
          permissionOptions: _draftPermOptions,
          defaultPermissionPreset: _draftPermPreset,
          skills: _sharedSkills,
        );
      }
      setState(() {});
    }
  }

  void _attachChatProvider(DshClient client, String sessionId) {
    final current = _chatProvider;
    if (current != null && current.sessionId == sessionId) {
      _sessionCache.remove(sessionId);
      _sessionCache[sessionId] = current;
      current.resumeWatch();
      return;
    }

    _detachActiveChatProvider();

    final cached = _sessionCache.remove(sessionId);
    final provider =
        cached ?? ChatProvider(client: client, sessionId: sessionId);
    _sessionCache[sessionId] = provider;
    provider.applySharedMetadata(
      catalog: _draftModelCatalog,
      permissionOptions: _draftPermOptions,
      defaultPermissionPreset: _draftPermPreset,
      skills: _sharedSkills,
    );
    provider.addListener(_onChatUpdate);
    provider.resumeWatch();
    _chatProvider = provider;
    _lastItemCount = provider.items.length;
    _evictLruSessionsIfNeeded();
  }

  void _detachActiveChatProvider() {
    _chatProvider?.removeListener(_onChatUpdate);
    _chatProvider?.pauseWatch();
    _chatProvider = null;
    _lastItemCount = 0;
  }

  void _disposeAllCachedChatProviders() {
    _detachActiveChatProvider();
    for (final provider in _sessionCache.values) {
      provider.dispose();
    }
    _sessionCache.clear();
  }

  void _evictLruSessionsIfNeeded() {
    while (_sessionCache.length > _maxCachedSessions) {
      String? victimKey;
      for (final key in _sessionCache.keys) {
        if (key != _activeSessionId) {
          victimKey = key;
          break;
        }
      }
      if (victimKey == null) break;
      final victim = _sessionCache.remove(victimKey);
      victim?.dispose();
    }
  }

  void _onChatUpdate() {
    final provider = _chatProvider;
    if (provider == null || _scrollScheduled) return;
    if (!_scrollController.hasClients) return;

    final pos = _scrollController.position;
    final nearBottom = (pos.maxScrollExtent - pos.pixels) < 120.0;
    final newItem = provider.items.length != _lastItemCount;
    _lastItemCount = provider.items.length;

    if (newItem || (provider.isRunning && nearBottom)) {
      _scrollScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollScheduled = false;
        if (!mounted || !_scrollController.hasClients) return;
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed) {
      _chatProvider?.onAppResumed();
      unawaited(_sessionsProvider?.refreshIfStale());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _deferredMetadataTimer?.cancel();
    _deferredMetadataTimer = null;
    _disposeAllCachedChatProviders();
    _sessionsProvider?.dispose();
    _inputController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  String _draftKeyFor(String? sessionId) => sessionId ?? _blankDraftKey;

  void _saveCurrentDraft() {
    final key = _draftKeyFor(_activeSessionId);
    final text = _inputController.text;
    if (text.trim().isEmpty) {
      _draftsBySession.remove(key);
    } else {
      _draftsBySession[key] = text;
    }
  }

  void _restoreDraftFor(String? sessionId) {
    final saved = _draftsBySession[_draftKeyFor(sessionId)] ?? '';
    _inputController.value = TextEditingValue(
      text: saved,
      selection: TextSelection.collapsed(offset: saved.length),
    );
  }

  void _switchToSession(String sessionId, String title) {
    final client = _boundClient;
    if (client == null) return;
    _dismissKeyboard();
    _saveCurrentDraft();
    setState(() {
      _activeSessionId = sessionId;
      _activeSessionTitle = title;
      _attachChatProvider(client, sessionId);
    });
    _restoreDraftFor(sessionId);
  }

  Future<void> _startNewBlankSession({String? workspaceId}) async {
    _dismissKeyboard();
    _saveCurrentDraft();
    setState(() {
      if (workspaceId != null) {
        _selectedWorkspaceId = workspaceId;
      }
      _activeSessionId = null;
      _activeSessionTitle = null;
      _detachActiveChatProvider();
    });
    _restoreDraftFor(null);
  }

  void _dismissKeyboard() {
    FocusManager.instance.primaryFocus?.unfocus();
  }

  String _deriveSessionTitle(String firstPrompt) {
    final normalized = firstPrompt
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .replaceFirst(RegExp(r'^[，。！？、,.!?:;"“”‘’/\s]+'), '')
        .trim();
    if (normalized.isEmpty) return '新对话';
    final runes = normalized.runes.toList(growable: false);
    if (runes.length <= 18) return normalized;
    return '${String.fromCharCodes(runes.take(18))}…';
  }

  Future<ChatProvider?> _ensureActiveChatProvider({
    String? initialTitle,
  }) async {
    final client = _boundClient;
    if (client == null) return null;
    if (_chatProvider != null) return _chatProvider;

    try {
      final created = await (_sessionsProvider?.createSession(
            workspaceId: _selectedWorkspaceId,
          ) ??
          client.createSession(workspaceId: _selectedWorkspaceId));
      if (!mounted) return null;

      final newProvider =
          ChatProvider(client: client, sessionId: created.sessionId)
            ..applySharedMetadata(
              catalog: _draftModelCatalog,
              permissionOptions: _draftPermOptions,
              defaultPermissionPreset: _draftPermPreset,
              skills: _sharedSkills,
            );
      _sessionCache[created.sessionId] = newProvider;
      newProvider.addListener(_onChatUpdate);
      newProvider.start();

      if (_draftSelectedModel != null) {
        unawaited(
          newProvider.selectModel(
            provider: _draftSelectedModel!.provider,
            model: _draftSelectedModel!.model,
            reasoningEffort: _draftSelectedModel!.reasoningEffort,
          ),
        );
      }
      if (_draftPermPreset != null) {
        unawaited(newProvider.selectPermissionPreset(_draftPermPreset!));
      }

      final resolvedTitle = (initialTitle != null && initialTitle.isNotEmpty)
          ? initialTitle
          : '新对话';
      if (initialTitle != null && initialTitle.isNotEmpty) {
        unawaited(
          client
              .renameSession(created.sessionId, initialTitle)
              .catchError((_) => initialTitle),
        );
      }

      setState(() {
        _activeSessionId = created.sessionId;
        _activeSessionTitle = resolvedTitle;
        _chatProvider = newProvider;
      });
      _evictLruSessionsIfNeeded();
      return newProvider;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('创建会话失败: $e')),
        );
      }
      return null;
    }
  }

  bool _isBuiltInImmediateCommand(String trimmed) {
    for (final opt in builtInSlashCommands) {
      if (trimmed == opt.command || trimmed.startsWith('${opt.command} ')) {
        return true;
      }
    }
    return false;
  }

  Future<void> _executeSlashCommand(String commandLine) async {
    final provider = await _ensureActiveChatProvider();
    if (provider == null || !mounted) return;

    try {
      final result = await provider.executeSlashCommand(commandLine);
      if (!mounted || result == null) return;
      final feedback = (result.text?.trim().isNotEmpty ?? false)
          ? result.text!.trim()
          : (result.success ? '命令已执行：$commandLine' : '命令执行失败：$commandLine');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(feedback)),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('执行命令失败: $e')),
        );
      }
    }
  }

  Future<void> _sendMessage({PromptMode mode = PromptMode.queue}) async {
    final client = _boundClient;
    final text = _inputController.text.trim();
    if (client == null || text.isEmpty) return;

    DshHaptics.light();
    _draftsBySession.remove(_draftKeyFor(_activeSessionId));
    _inputController.clear();
    _dismissKeyboard();

    if (_isBuiltInImmediateCommand(text)) {
      await _executeSlashCommand(text);
      return;
    }

    final wasBlank = _chatProvider == null;
    final derivedTitle = _deriveSessionTitle(text);
    final chatProvider = await _ensureActiveChatProvider(
      initialTitle: wasBlank ? derivedTitle : null,
    );
    if (chatProvider == null) return;

    if (!wasBlank &&
        chatProvider.items.isEmpty &&
        (_activeSessionTitle == null ||
            _activeSessionTitle == '新对话' ||
            _activeSessionTitle == '新会话')) {
      setState(() => _activeSessionTitle = derivedTitle);
      unawaited(
        client
            .renameSession(chatProvider.sessionId, derivedTitle)
            .catchError((_) => derivedTitle),
      );
    }

    try {
      await chatProvider.sendMessage(text, mode: mode);
    } catch (_) {
      // 错误已由 ChatProvider 记录并在 Banner 展示
    }
  }

  void _insertTextIntoComposer(String text) {
    final existing = _inputController.text;
    final nextText =
        existing.trim().isEmpty ? text : '${existing.trimRight()}\n$text';
    _inputController.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextText.length),
    );
    _focusNode.requestFocus();
  }

  void _openModelPicker() {
    _dismissKeyboard();
    final client = _boundClient;
    if (client == null) {
      context.push('/settings?tab=0');
      return;
    }

    final chatProvider = _chatProvider;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ModelPickerSheet(
        catalog: chatProvider?.modelCatalog ?? _draftModelCatalog,
        currentSelection: chatProvider?.selectedModel ?? _draftSelectedModel,
        onRefresh: () async {
          await _loadSharedHostMetadata(client);
          return _draftModelCatalog;
        },
        onSelect: ({
          required String provider,
          required String model,
          String? reasoningEffort,
        }) async {
          if (chatProvider != null) {
            await chatProvider.selectModel(
              provider: provider,
              model: model,
              reasoningEffort: reasoningEffort,
            );
          } else {
            setState(() {
              _draftSelectedModel = ModelSelection(
                provider: provider,
                model: model,
                reasoningEffort: reasoningEffort,
              );
            });
          }
        },
      ),
    );
  }

  void _openPermissionPicker() {
    _dismissKeyboard();
    final client = _boundClient;
    if (client == null) {
      context.push('/settings?tab=0');
      return;
    }

    final chatProvider = _chatProvider;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PermissionPickerSheet(
        options: chatProvider?.permissionOptions ?? _draftPermOptions,
        currentPreset: chatProvider?.permissionPreset ?? _draftPermPreset,
        onSelect: (preset) async {
          if (chatProvider != null) {
            await chatProvider.selectPermissionPreset(preset);
          } else {
            setState(() => _draftPermPreset = preset);
          }
        },
      ),
    );
  }

  void _openWorkspacePicker() {
    final sessions = _sessionsProvider;
    if (sessions == null) return;
    final workspaces = sessions.workspaces;
    final p = context.dsh;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.bgBase,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        final sheetPalette = ctx.dsh;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '选择工作区',
                  style: TextStyle(
                    color: sheetPalette.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                ListTile(
                  leading: Icon(
                    Icons.folder_open_outlined,
                    color: sheetPalette.textSecondary,
                  ),
                  title: Text(
                    '默认工作区',
                    style: TextStyle(color: sheetPalette.textPrimary),
                  ),
                  trailing: _selectedWorkspaceId == null
                      ? Icon(Icons.check_rounded, color: sheetPalette.accent)
                      : null,
                  onTap: () {
                    setState(() => _selectedWorkspaceId = null);
                    Navigator.of(ctx).pop();
                  },
                ),
                for (final ws in workspaces)
                  ListTile(
                    leading: Icon(
                      Icons.folder_outlined,
                      color: sheetPalette.textSecondary,
                    ),
                    title: Text(
                      ws.title.isNotEmpty ? ws.title : ws.path,
                      style: TextStyle(color: sheetPalette.textPrimary),
                    ),
                    subtitle: Text(
                      ws.path,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: sheetPalette.textSecondary,
                      ),
                    ),
                    trailing: _selectedWorkspaceId == ws.workspaceId
                        ? Icon(Icons.check_rounded, color: sheetPalette.accent)
                        : null,
                    onTap: () {
                      setState(() => _selectedWorkspaceId = ws.workspaceId);
                      Navigator.of(ctx).pop();
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _currentWorkspaceLabel() {
    final id = _selectedWorkspaceId;
    final workspaces = _sessionsProvider?.workspaces ?? const <Workspace>[];
    if (id != null) {
      for (final ws in workspaces) {
        if (ws.workspaceId == id) {
          return ws.title.isNotEmpty ? ws.title : ws.path;
        }
      }
    }
    return '默认工作区';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.dsh;
    final account = context.watch<AccountService>();
    final themeCtrl = context.watch<ThemeController>();
    final chatProvider = _chatProvider;

    if (chatProvider == null) {
      return _buildScaffold(
        p: p,
        account: account,
        themeCtrl: themeCtrl,
        chatProvider: null,
        isRunning: false,
      );
    }

    return ChangeNotifierProvider<ChatProvider>.value(
      value: chatProvider,
      child: Selector<ChatProvider, bool>(
        selector: (_, provider) => provider.isRunning,
        builder: (_, isRunning, _) => _buildScaffold(
          p: p,
          account: account,
          themeCtrl: themeCtrl,
          chatProvider: chatProvider,
          isRunning: isRunning,
        ),
      ),
    );
  }

  Widget _buildScaffold({
    required DshPalette p,
    required AccountService account,
    required ThemeController themeCtrl,
    required ChatProvider? chatProvider,
    required bool isRunning,
  }) {
    final appBarBg =
        p.bgBase.withValues(alpha: themeCtrl.glowEnabled ? 0.72 : 0.90);

    return ColoredBox(
      color: p.bgBase,
      child: AmbientGlowBackdrop(
        enabled: themeCtrl.glowEnabled,
        isActive: isRunning,
        isDark: p.isDark,
        colors: themeCtrl.glowPreset.colors,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          onDrawerChanged: (isOpened) {
            if (isOpened) {
              _dismissKeyboard();
              unawaited(_sessionsProvider?.refreshIfStale());
            }
          },
          drawer: SessionDrawer(
            sessionsProvider: _sessionsProvider,
            currentUser: account.currentUser,
            connectedHost: account.connectedHost,
            connectedHostName: account.connectedHost != null
                ? account.displayNameForHost(account.connectedHost!)
                : null,
            currentSessionId: _activeSessionId,
            onSelectSession: _switchToSession,
            onCreateSession: _startNewBlankSession,
            onOpenRemoteSettings: () => context.push('/settings?tab=0'),
            onOpenModelSettings: () => context.push('/settings?tab=1'),
            onOpenPluginsSettings: () => context.push('/settings?tab=2'),
            onOpenArchivedSessions: () => context.push('/settings?tab=3'),
            onOpenAppearanceSettings: () => context.push('/settings?tab=4'),
            onOpenGeneralSettings: () => context.push('/settings?tab=5'),
          ),
          appBar: AppBar(
            backgroundColor: appBarBg,
            flexibleSpace: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: const SizedBox.expand(),
              ),
            ),
            title: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _dismissKeyboard,
              child: _buildAppBarTitle(p, account, chatProvider),
            ),
            actions: [
              IconButton(
                onPressed: () {
                  _dismissKeyboard();
                  _startNewBlankSession();
                },
                icon: Icon(
                  Icons.add_comment_outlined,
                  color: p.textSecondary,
                  size: 20,
                ),
                tooltip: '新会话',
              ),
              IconButton(
                onPressed: () {
                  _dismissKeyboard();
                  context.push('/settings?tab=0');
                },
                icon: Icon(
                  Icons.tune_rounded,
                  color: p.textSecondary,
                  size: 20,
                ),
                tooltip: '设置与主机',
              ),
            ],
          ),
          body: chatProvider == null
              ? _buildIdleBody(p, account)
              : Column(
                  children: [
                    const _ConnectionBanner(),
                    const _TodoBarWrapper(),
                    const _ApprovalStack(),
                    const _QuestionStack(),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: _dismissKeyboard,
                        child: ChatMessageList(
                          scrollController: _scrollController,
                          emptyPlaceholder: _buildHeroCenter(p, account),
                          onQuoteOrReuse: _insertTextIntoComposer,
                        ),
                      ),
                    ),
                    _buildComposerArea(chatProvider),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildAppBarTitle(
    DshPalette p,
    AccountService account,
    ChatProvider? chatProvider,
  ) {
    if (chatProvider != null) {
      return Selector<ChatProvider, ({DshConnectionState? state, String title})>(
        selector: (_, provider) => (
          state: provider.connectionState,
          title: provider.title,
        ),
        builder: (_, slice, _) {
          final displayTitle = (slice.title != '新对话')
              ? slice.title
              : (_activeSessionTitle ?? '新对话');
          return Row(
            children: [
              _StatusDot(state: slice.state),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  displayTitle,
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          );
        },
      );
    }

    final host = account.connectedHost;
    return Row(
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: host != null ? DshColors.toolSuccess : p.textTertiary,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            host != null
                ? account.displayNameForHost(host)
                : (account.isAutoConnecting ? '正在重连桌面端…' : 'DeepSeek Harness'),
            style: TextStyle(
              color: p.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildIdleBody(DshPalette p, AccountService account) {
    return Column(
      children: [
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _dismissKeyboard,
            child: Center(
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: _buildHeroCenter(p, account),
              ),
            ),
          ),
        ),
        _buildComposerArea(null),
      ],
    );
  }

  Widget _buildHeroCenter(DshPalette p, AccountService account) {
    final connected = account.activeClient != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            DshBrandMark(size: 32, color: p.textPrimary),
            const SizedBox(width: 10),
            Text(
              '探索未至之境',
              style: TextStyle(
                color: p.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: p.accentSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '预览版',
                style: TextStyle(
                  color: p.accent,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        if (!connected) ...[
          const SizedBox(height: 18),
          Text(
            account.isAutoConnecting
                ? '正在自动连接上次的 Windows 桌面端…'
                : '尚未连接桌面端 DSH，前往配对或选择主机开始使用',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: p.textSecondary,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: () => context.push('/qr-pairing'),
                icon: const Icon(Icons.qr_code_scanner_rounded, size: 17),
                label: const Text('扫码配对电脑', style: TextStyle(fontSize: 13)),
              ),
              OutlinedButton.icon(
                onPressed: () => context.push('/settings?tab=0'),
                icon: const Icon(Icons.desktop_windows_outlined, size: 17),
                label: const Text('设置中连接主机', style: TextStyle(fontSize: 13)),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildComposerArea(ChatProvider? chatProvider) {
    if (chatProvider == null) {
      return ChatComposerBar(
        controller: _inputController,
        focusNode: _focusNode,
        isConnected: _boundClient != null,
        isRunning: false,
        isSending: false,
        selectedModel: _draftSelectedModel,
        permissionPreset: _draftPermPreset,
        workspaceLabel: _currentWorkspaceLabel(),
        inbox: const [],
        onTapWorkspace: _boundClient != null ? _openWorkspacePicker : null,
        onOpenModelPicker: _openModelPicker,
        onOpenPermissionPicker: _openPermissionPicker,
        onSendQueue: () => unawaited(_sendMessage(mode: PromptMode.queue)),
        onExecuteCommand: (cmd) => unawaited(_executeSlashCommand(cmd)),
        onCancel: null,
      );
    }

    return Selector<
        ChatProvider,
        ({
          bool isConnected,
          bool isRunning,
          bool isSending,
          ModelSelection? selectedModel,
          String? permissionPreset,
          List<QueuedPrompt> inbox,
          List<SkillInfo> skills,
        })>(
      selector: (_, p) => (
        isConnected: p.isConnected,
        isRunning: p.isRunning,
        isSending: p.isSending,
        selectedModel: p.selectedModel,
        permissionPreset: p.permissionPreset,
        inbox: p.inbox,
        skills: p.skills,
      ),
      builder: (_, slice, _) => ChatComposerBar(
        controller: _inputController,
        focusNode: _focusNode,
        isConnected: slice.isConnected,
        isRunning: slice.isRunning,
        isSending: slice.isSending,
        selectedModel: slice.selectedModel,
        permissionPreset: slice.permissionPreset,
        workspaceLabel: _currentWorkspaceLabel(),
        inbox: slice.inbox,
        skills: slice.skills,
        onTapWorkspace: _openWorkspacePicker,
        onOpenModelPicker: _openModelPicker,
        onOpenPermissionPicker: _openPermissionPicker,
        onSendQueue: () => unawaited(_sendMessage(mode: PromptMode.queue)),
        onExecuteCommand: (cmd) => unawaited(_executeSlashCommand(cmd)),
        onRemoveQueued: (id) => unawaited(chatProvider.removeQueuedPrompt(id)),
        onCancel: chatProvider.cancelRun,
      ),
    );
  }
}

class _ConnectionBanner extends StatelessWidget {
  const _ConnectionBanner();

  @override
  Widget build(BuildContext context) {
    final p = context.dsh;

    return Selector<ChatProvider,
        ({DshConnectionState? state, String? errorMessage})>(
      selector: (_, provider) => (
        state: provider.connectionState,
        errorMessage: provider.errorMessage,
      ),
      builder: (context, slice, _) {
        final state = slice.state;
        final error = slice.errorMessage;
        if (state == DshConnectionState.connected && error == null) {
          return const SizedBox.shrink();
        }

        final (label, color, showSpinner) = switch (state) {
          DshConnectionState.connecting =>
            ('正在同步会话…', DshColors.toolRunning, true),
          DshConnectionState.reconnecting =>
            ('连接波动，正在重连同步…', DshColors.toolRunning, true),
          DshConnectionState.unauthorized =>
            ('凭据已失效，请在设置中重新登录', DshColors.toolError, false),
          DshConnectionState.closed => ('连接已关闭', p.textSecondary, false),
          _ => error != null
              ? (error, DshColors.toolError, false)
              : ('', Colors.transparent, false),
        };

        if (label.isEmpty) return const SizedBox.shrink();

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
          color: color.withValues(alpha: 0.10),
          child: Row(
            children: [
              if (showSpinner)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.5,
                      valueColor: AlwaysStoppedAnimation<Color>(color),
                    ),
                  ),
                ),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(color: color, fontSize: 12),
                ),
              ),
              if (!showSpinner)
                TextButton(
                  onPressed: context.read<ChatProvider>().restart,
                  style: TextButton.styleFrom(
                    foregroundColor: p.accent,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 26),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('重连', style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _TodoBarWrapper extends StatelessWidget {
  const _TodoBarWrapper();

  @override
  Widget build(BuildContext context) {
    return Selector<ChatProvider, List<TodoItem>>(
      selector: (_, p) => p.todos,
      builder: (_, todos, _) => TodoProgressBar(todos: todos),
    );
  }
}

class _ApprovalStack extends StatelessWidget {
  const _ApprovalStack();

  @override
  Widget build(BuildContext context) {
    return Selector<ChatProvider, List<ApprovalRequest>>(
      selector: (_, p) => p.pendingApprovals,
      builder: (context, approvals, _) {
        if (approvals.isEmpty) return const SizedBox.shrink();
        final provider = context.read<ChatProvider>();
        return Column(
          children: approvals.map((request) {
            return ApprovalBanner(
              key: ValueKey(request.eventId),
              request: request,
              onApprove: () => provider.respondApproval(
                request,
                ApprovalDecision.allowOnce,
              ),
              onReject: () => provider.respondApproval(
                request,
                ApprovalDecision.reject,
              ),
            );
          }).toList(growable: false),
        );
      },
    );
  }
}

class _QuestionStack extends StatelessWidget {
  const _QuestionStack();

  @override
  Widget build(BuildContext context) {
    return Selector<ChatProvider, List<UserQuestionRequest>>(
      selector: (_, p) => p.pendingQuestions,
      builder: (context, questions, _) {
        if (questions.isEmpty) return const SizedBox.shrink();
        final provider = context.read<ChatProvider>();
        return Column(
          children: questions.map((request) {
            return QuestionCard(
              key: ValueKey(request.eventId),
              request: request,
              onSubmit: (answers) => provider.answerQuestion(request, answers),
              onReject: () => provider.rejectQuestion(request),
            );
          }).toList(growable: false),
        );
      },
    );
  }
}

class _StatusDot extends StatelessWidget {
  final DshConnectionState? state;

  const _StatusDot({required this.state});

  @override
  Widget build(BuildContext context) {
    final p = context.dsh;
    final color = switch (state) {
      DshConnectionState.connected => DshColors.toolSuccess,
      DshConnectionState.connecting ||
      DshConnectionState.reconnecting =>
        DshColors.toolRunning,
      DshConnectionState.unauthorized => DshColors.toolError,
      _ => p.textTertiary,
    };

    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}
