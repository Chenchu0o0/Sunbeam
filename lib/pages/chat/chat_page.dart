import 'dart:async';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../data/account_service.dart';
import '../../data/chat_provider.dart';
import '../../data/sessions_provider.dart';
import '../../theme/dsh_colors.dart';
import '../../utils/haptics.dart';
import '../../widgets/approval/approval_banner.dart';
import '../../widgets/chat/model_picker_sheet.dart';
import '../../widgets/chat/permission_picker_sheet.dart';
import '../../widgets/chat/question_card.dart';
import '../../widgets/chat/session_drawer.dart';
import '../../widgets/chat/todo_progress_bar.dart';
import '../../widgets/common/dsh_brand_logo.dart';
import '../../widgets/common/loading_indicator.dart';
import '../../widgets/message/tool_group_card.dart';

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

  // 未建会话前的本地预选状态
  ModelCatalog? _draftModelCatalog;
  ModelSelection? _draftSelectedModel;
  List<({String value, String name, String? description})> _draftPermOptions =
      const [];
  String? _draftPermPreset;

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

    if (!_triedAutoReconnect && account.isLoggedIn && account.activeClient == null) {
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
    _boundClient = client;

    _sessionsProvider?.dispose();
    _sessionsProvider = null;
    _disposeChatProvider();

    if (client == null) {
      // 网络切换或断线重连期间保留当前会话 ID；仅在退出登录时清空
      if (!isLoggedIn) {
        _boundHostId = null;
        _activeSessionId = null;
        _activeSessionTitle = null;
      }
      _draftModelCatalog = null;
      _draftSelectedModel = null;
      _draftPermOptions = const [];
      _draftPermPreset = null;
      return;
    }

    if (hostId != null && _boundHostId != null && _boundHostId != hostId) {
      // 切换到了另一台不同的电脑，重置当前会话上下文
      _activeSessionId = null;
      _activeSessionTitle = null;
      _selectedWorkspaceId = null;
    }
    _boundHostId = hostId;

    _sessionsProvider = SessionsProvider(client: client)..start();
    unawaited(_loadDraftMetadata(client));

    if (_activeSessionId != null) {
      _attachChatProvider(client, _activeSessionId!);
    }
  }

  Future<void> _loadDraftMetadata(DshClient client) async {
    try {
      final catalog = await client.listModels();
      if (mounted && _boundClient == client) {
        setState(() {
          _draftModelCatalog = catalog;
          _draftSelectedModel ??= catalog.defaultSelection;
        });
      }
    } catch (e) {
      debugPrint('[ChatPage] draft listModels failed: $e');
    }

    try {
      final perms = await client.permissionPresets();
      if (mounted && _boundClient == client) {
        setState(() {
          _draftPermOptions = perms.options;
          _draftPermPreset ??= perms.defaultPreset;
        });
      }
    } catch (e) {
      debugPrint('[ChatPage] draft permissionPresets failed: $e');
    }
  }

  void _attachChatProvider(DshClient client, String sessionId) {
    _disposeChatProvider();
    final provider = ChatProvider(client: client, sessionId: sessionId);
    provider.addListener(_onChatUpdate);
    provider.start();
    _chatProvider = provider;
  }

  void _disposeChatProvider() {
    _chatProvider?.removeListener(_onChatUpdate);
    _chatProvider?.dispose();
    _chatProvider = null;
    _lastItemCount = 0;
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
    if (resumed || state == AppLifecycleState.paused) {
      context.read<AccountService>().setForeground(resumed);
    }
    if (resumed) {
      _chatProvider?.onAppResumed();
      _sessionsProvider?.refresh(silent: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposeChatProvider();
    _sessionsProvider?.dispose();
    _inputController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _switchToSession(String sessionId, String title) {
    final client = _boundClient;
    if (client == null) return;
    setState(() {
      _activeSessionId = sessionId;
      _activeSessionTitle = title;
      _attachChatProvider(client, sessionId);
    });
  }

  Future<void> _startNewBlankSession({String? workspaceId}) async {
    setState(() {
      if (workspaceId != null) {
        _selectedWorkspaceId = workspaceId;
      }
      _activeSessionId = null;
      _activeSessionTitle = null;
      _disposeChatProvider();
    });
  }

  Future<void> _sendMessage({PromptMode mode = PromptMode.queue}) async {
    final client = _boundClient;
    final text = _inputController.text.trim();
    if (client == null || text.isEmpty) return;

    DshHaptics.light();
    _inputController.clear();
    _focusNode.requestFocus();

    var chatProvider = _chatProvider;
    if (chatProvider == null) {
      try {
        final created = await (_sessionsProvider?.createSession(
              workspaceId: _selectedWorkspaceId,
            ) ??
            client.createSession(workspaceId: _selectedWorkspaceId));
        if (!mounted) return;

        final newProvider =
            ChatProvider(client: client, sessionId: created.sessionId);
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

        setState(() {
          _activeSessionId = created.sessionId;
          _activeSessionTitle = '新会话';
          _chatProvider = newProvider;
        });
        chatProvider = newProvider;
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('创建会话失败: $e')),
          );
        }
        return;
      }
    }

    try {
      await chatProvider.sendMessage(text, mode: mode);
    } catch (_) {
      // 错误已由 ChatProvider 记录
    }
  }

  void _openModelPicker() {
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
          if (chatProvider != null) {
            await chatProvider.loadMetadata();
            return chatProvider.modelCatalog;
          }
          await _loadDraftMetadata(client);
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
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: DshColors.bgBase,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '选择工作区',
                style: TextStyle(
                  color: DshColors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              ListTile(
                leading: const Icon(Icons.folder_open_outlined),
                title: const Text('默认工作区'),
                trailing: _selectedWorkspaceId == null
                    ? const Icon(Icons.check_rounded, color: DshColors.accent)
                    : null,
                onTap: () {
                  setState(() => _selectedWorkspaceId = null);
                  Navigator.of(ctx).pop();
                },
              ),
              for (final ws in workspaces)
                ListTile(
                  leading: const Icon(Icons.folder_outlined),
                  title: Text(ws.title.isNotEmpty ? ws.title : ws.path),
                  subtitle: Text(
                    ws.path,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11),
                  ),
                  trailing: _selectedWorkspaceId == ws.workspaceId
                      ? const Icon(Icons.check_rounded, color: DshColors.accent)
                      : null,
                  onTap: () {
                    setState(() => _selectedWorkspaceId = ws.workspaceId);
                    Navigator.of(ctx).pop();
                  },
                ),
            ],
          ),
        ),
      ),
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
    final account = context.watch<AccountService>();
    final chatProvider = _chatProvider;

    return Scaffold(
      backgroundColor: DshColors.bgBase,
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
        onOpenGeneralSettings: () => context.push('/settings?tab=4'),
      ),
      appBar: AppBar(
        backgroundColor: DshColors.bgBase,
        title: _buildAppBarTitle(account, chatProvider),
        actions: [
          IconButton(
            onPressed: () => _startNewBlankSession(),
            icon: const Icon(
              Icons.add_comment_outlined,
              color: DshColors.textSecondary,
              size: 20,
            ),
            tooltip: '新会话',
          ),
          IconButton(
            onPressed: () => context.push('/settings?tab=0'),
            icon: const Icon(
              Icons.tune_rounded,
              color: DshColors.textSecondary,
              size: 20,
            ),
            tooltip: '设置与主机',
          ),
        ],
      ),
      body: chatProvider == null
          ? _buildIdleBody(account)
          : ChangeNotifierProvider<ChatProvider>.value(
              value: chatProvider,
              child: Column(
                children: [
                  const _ConnectionBanner(),
                  const _TodoBarWrapper(),
                  const _ApprovalStack(),
                  const _QuestionStack(),
                  Expanded(
                    child: _MessageList(
                      scrollController: _scrollController,
                      emptyPlaceholder: _buildHeroCenter(account),
                    ),
                  ),
                  _buildComposerArea(chatProvider),
                ],
              ),
            ),
    );
  }

  Widget _buildAppBarTitle(AccountService account, ChatProvider? chatProvider) {
    if (chatProvider != null) {
      return ListenableBuilder(
        listenable: chatProvider,
        builder: (_, _) {
          final title = chatProvider.title != '新对话'
              ? chatProvider.title
              : (_activeSessionTitle ?? '新会话');
          return Row(
            children: [
              _StatusDot(state: chatProvider.connectionState),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: DshColors.textPrimary,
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
            color: host != null ? DshColors.toolSuccess : DshColors.textTertiary,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            host != null
                ? account.displayNameForHost(host)
                : (account.isAutoConnecting ? '正在重连桌面端…' : 'DeepSeek Harness'),
            style: const TextStyle(
              color: DshColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildIdleBody(AccountService account) {
    return Column(
      children: [
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: _buildHeroCenter(account),
            ),
          ),
        ),
        _buildComposerArea(null),
      ],
    );
  }

  Widget _buildHeroCenter(AccountService account) {
    final connected = account.activeClient != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const DshBrandMark(size: 32, color: DshColors.textPrimary),
            const SizedBox(width: 10),
            const Text(
              '探索未至之境',
              style: TextStyle(
                color: DshColors.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: DshColors.accentSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                '预览版',
                style: TextStyle(
                  color: DshColors.accent,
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
            style: const TextStyle(
              color: DshColors.textSecondary,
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
      return _ComposerIsland(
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
        onSendSteer: () => unawaited(_sendMessage(mode: PromptMode.steer)),
        onCancel: null,
      );
    }

    return Consumer<ChatProvider>(
      builder: (_, provider, _) => _ComposerIsland(
        controller: _inputController,
        focusNode: _focusNode,
        isConnected: provider.isConnected,
        isRunning: provider.isRunning,
        isSending: provider.isSending,
        selectedModel: provider.selectedModel,
        permissionPreset: provider.permissionPreset,
        workspaceLabel: _currentWorkspaceLabel(),
        inbox: provider.inbox,
        onTapWorkspace: _openWorkspacePicker,
        onOpenModelPicker: _openModelPicker,
        onOpenPermissionPicker: _openPermissionPicker,
        onSendQueue: () => unawaited(_sendMessage(mode: PromptMode.queue)),
        onSendSteer: () => unawaited(_sendMessage(mode: PromptMode.steer)),
        onCancel: provider.cancelRun,
      ),
    );
  }
}

class _ComposerIsland extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isConnected;
  final bool isRunning;
  final bool isSending;
  final ModelSelection? selectedModel;
  final String? permissionPreset;
  final String workspaceLabel;
  final List<QueuedPrompt> inbox;
  final VoidCallback? onTapWorkspace;
  final VoidCallback onOpenModelPicker;
  final VoidCallback onOpenPermissionPicker;
  final VoidCallback onSendQueue;
  final VoidCallback onSendSteer;
  final VoidCallback? onCancel;

  const _ComposerIsland({
    required this.controller,
    required this.focusNode,
    required this.isConnected,
    required this.isRunning,
    required this.isSending,
    required this.selectedModel,
    required this.permissionPreset,
    required this.workspaceLabel,
    required this.inbox,
    required this.onTapWorkspace,
    required this.onOpenModelPicker,
    required this.onOpenPermissionPicker,
    required this.onSendQueue,
    required this.onSendSteer,
    required this.onCancel,
  });

  String _permissionLabel(String? preset) {
    return switch (preset) {
      'read-only' => '只读',
      'workspace-write' => '工作区',
      'auto' => '自动',
      'danger-full-access' => '完全权限',
      null || '' => '权限',
      _ => preset,
    };
  }

  @override
  Widget build(BuildContext context) {
    final canSend = isConnected && !isSending;
    final effort = selectedModel?.reasoningEffort;
    final isDeepThinking = effort != null && effort.isNotEmpty && effort != 'off';
    final modelText = selectedModel?.model ?? '选择模型';

    return Padding(
      padding: EdgeInsets.fromLTRB(
        14,
        4,
        14,
        10 + MediaQuery.of(context).padding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (inbox.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: DshColors.bgElevated,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: DshColors.border),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.schedule_send_rounded,
                    size: 14,
                    color: DshColors.toolRunning,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '排队中 (${inbox.length})：${inbox.first.text}',
                      style: const TextStyle(
                        color: DshColors.textSecondary,
                        fontSize: 12,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          // 顶部工作区 & 模式行（复刻桌面端输入框上方）
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Row(
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: onTapWorkspace,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.folder_outlined,
                          size: 15,
                          color: DshColors.textPrimary,
                        ),
                        const SizedBox(width: 5),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 150),
                          child: Text(
                            workspaceLabel,
                            style: const TextStyle(
                              color: DshColors.textPrimary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (onTapWorkspace != null) ...[
                          const SizedBox(width: 2),
                          const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 15,
                            color: DshColors.textSecondary,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.lightbulb_outline_rounded,
                      size: 14,
                      color: DshColors.textSecondary,
                    ),
                    SizedBox(width: 4),
                    Text(
                      '创造模式',
                      style: TextStyle(
                        color: DshColors.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // 悬浮纯白圆角输入岛
          Container(
            decoration: BoxDecoration(
              color: DshColors.bgBase,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: DshColors.border),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            padding: const EdgeInsets.fromLTRB(14, 6, 10, 10),
            child: Column(
              children: [
                TextField(
                  controller: controller,
                  focusNode: focusNode,
                  enabled: canSend,
                  maxLines: 5,
                  minLines: 1,
                  style: const TextStyle(
                    color: DshColors.textPrimary,
                    fontSize: 14,
                  ),
                  decoration: InputDecoration(
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    hintText: isRunning
                        ? '输入内容以排队，或点插话立即执行…'
                        : (canSend
                            ? '描述你想要构建的内容，/ 调用指令，@ 文件或对话'
                            : '请先在设置中连接桌面端主机…'),
                    hintStyle: const TextStyle(
                      color: DshColors.textTertiary,
                      fontSize: 13.5,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 8,
                    ),
                  ),
                  textInputAction: TextInputAction.newline,
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () {
                                DshHaptics.selection();
                                context.push('/settings?tab=1');
                              },
                              child: const Padding(
                                padding: EdgeInsets.all(5),
                                child: Icon(
                                  Icons.add_rounded,
                                  size: 18,
                                  color: DshColors.textSecondary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 2),
                            InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () {
                                DshHaptics.selection();
                                onOpenPermissionPicker();
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 5,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.verified_user_outlined,
                                      size: 14,
                                      color: DshColors.textSecondary,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      _permissionLabel(permissionPreset),
                                      style: const TextStyle(
                                        color: DshColors.textPrimary,
                                        fontSize: 12,
                                      ),
                                    ),
                                    const Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 14,
                                      color: DshColors.textTertiary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () {
                                DshHaptics.selection();
                                onOpenModelPicker();
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: isDeepThinking
                                      ? DshColors.deepOrangeSoft
                                      : DshColors.bgElevated,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: isDeepThinking
                                        ? DshColors.deepOrangeBorder
                                        : DshColors.border,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color: isDeepThinking
                                            ? DshColors.deepOrange
                                            : DshColors.textTertiary,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      isDeepThinking ? '深度·$effort' : '深度模式',
                                      style: TextStyle(
                                        color: isDeepThinking
                                            ? DshColors.deepOrange
                                            : DshColors.textSecondary,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    // 右侧模型名称下拉
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        DshHaptics.selection();
                        onOpenModelPicker();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 5,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 96),
                              child: Text(
                                modelText,
                                style: const TextStyle(
                                  color: DshColors.textSecondary,
                                  fontSize: 11.5,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 14,
                              color: DshColors.textTertiary,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (isRunning) ...[
                      const SizedBox(width: 4),
                      _SteerButton(
                        canSend: canSend,
                        controller: controller,
                        onTap: onSendSteer,
                      ),
                      const SizedBox(width: 4),
                      IconButton.filled(
                        onPressed: () {
                          DshHaptics.medium();
                          onCancel?.call();
                        },
                        style: IconButton.styleFrom(
                          backgroundColor:
                              DshColors.toolError.withValues(alpha: 0.12),
                          foregroundColor: DshColors.toolError,
                          fixedSize: const Size(34, 34),
                          padding: EdgeInsets.zero,
                        ),
                        icon: const Icon(Icons.stop_rounded, size: 17),
                        tooltip: '停止执行',
                      ),
                    ],
                    const SizedBox(width: 6),
                    _SendButton(
                      canSend: canSend,
                      onSend: onSendQueue,
                      controller: controller,
                      isQueueMode: isRunning,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ConnectionBanner extends StatelessWidget {
  const _ConnectionBanner();

  @override
  Widget build(BuildContext context) {
    return Consumer<ChatProvider>(
      builder: (_, provider, _) {
        final state = provider.connectionState;
        final error = provider.errorMessage;
        if (state == DshConnectionState.connected && error == null) {
          return const SizedBox.shrink();
        }

        final (label, color, showSpinner) = switch (state) {
          DshConnectionState.connecting => ('正在同步会话…', DshColors.toolRunning, true),
          DshConnectionState.reconnecting =>
            ('连接波动，正在重连同步…', DshColors.toolRunning, true),
          DshConnectionState.unauthorized =>
            ('凭据已失效，请在设置中重新登录', DshColors.toolError, false),
          DshConnectionState.closed => ('连接已关闭', DshColors.textSecondary, false),
          _ => error != null
              ? (error, DshColors.toolError, false)
              : ('', Colors.transparent, false),
        };

        if (label.isEmpty) return const SizedBox.shrink();

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
          color: color.withValues(alpha: 0.08),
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
                  onPressed: provider.restart,
                  style: TextButton.styleFrom(
                    foregroundColor: DshColors.accent,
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
    return Consumer<ChatProvider>(
      builder: (_, provider, _) => TodoProgressBar(todos: provider.todos),
    );
  }
}

class _ApprovalStack extends StatelessWidget {
  const _ApprovalStack();

  @override
  Widget build(BuildContext context) {
    return Consumer<ChatProvider>(
      builder: (_, provider, _) {
        if (provider.pendingApprovals.isEmpty) return const SizedBox.shrink();

        return Column(
          children: provider.pendingApprovals.map((request) {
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
          }).toList(),
        );
      },
    );
  }
}

class _QuestionStack extends StatelessWidget {
  const _QuestionStack();

  @override
  Widget build(BuildContext context) {
    return Consumer<ChatProvider>(
      builder: (_, provider, _) {
        if (provider.pendingQuestions.isEmpty) return const SizedBox.shrink();

        return Column(
          children: provider.pendingQuestions.map((request) {
            return QuestionCard(
              key: ValueKey(request.eventId),
              request: request,
              onSubmit: (answers) => provider.answerQuestion(request, answers),
              onReject: () => provider.rejectQuestion(request),
            );
          }).toList(),
        );
      },
    );
  }
}

sealed class _RenderEntry {
  const _RenderEntry();
}

final class _SingleEntry extends _RenderEntry {
  final ChatItem item;
  const _SingleEntry(this.item);
}

final class _ToolGroupEntry extends _RenderEntry {
  final List<ToolChatItem> tools;
  const _ToolGroupEntry(this.tools);
}

List<_RenderEntry> _groupChatItems(List<ChatItem> items) {
  final entries = <_RenderEntry>[];
  var toolBuffer = <ToolChatItem>[];

  void flushTools() {
    if (toolBuffer.isNotEmpty) {
      entries.add(_ToolGroupEntry(toolBuffer));
      toolBuffer = <ToolChatItem>[];
    }
  }

  for (final item in items) {
    if (item is ToolChatItem) {
      toolBuffer.add(item);
    } else {
      flushTools();
      entries.add(_SingleEntry(item));
    }
  }
  flushTools();
  return entries;
}

class _MessageList extends StatelessWidget {
  final ScrollController scrollController;
  final Widget emptyPlaceholder;

  const _MessageList({
    required this.scrollController,
    required this.emptyPlaceholder,
  });

  @override
  Widget build(BuildContext context) {
    return Consumer<ChatProvider>(
      builder: (_, provider, _) {
        final items = provider.items;

        if (items.isEmpty &&
            provider.connectionState == DshConnectionState.connecting) {
          return const Center(child: DshLoadingIndicator());
        }

        if (items.isEmpty) {
          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: emptyPlaceholder,
            ),
          );
        }

        final entries = _groupChatItems(items);
        final hasHeader = provider.hasMoreHistory;
        final totalCount = entries.length + (hasHeader ? 1 : 0);

        return ListView.builder(
          controller: scrollController,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          addAutomaticKeepAlives: false,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          itemCount: totalCount,
          itemBuilder: (_, index) {
            if (hasHeader && index == 0) {
              return RepaintBoundary(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Center(
                    child: OutlinedButton.icon(
                      onPressed: provider.isLoadingHistory
                          ? null
                          : provider.loadOlderHistory,
                      icon: provider.isLoadingHistory
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.history_rounded, size: 16),
                      label: Text(
                        provider.isLoadingHistory ? '正在同步历史…' : '加载更早的桌面端历史消息',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ),
              );
            }

            final entry = entries[hasHeader ? index - 1 : index];
            return RepaintBoundary(
              child: switch (entry) {
                _ToolGroupEntry(:final tools) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: ToolGroupCard(
                      key: ValueKey('group_${tools.first.key}'),
                      tools: tools,
                    ),
                  ),
                _SingleEntry(:final item) => _ChatItemTile(item: item),
              },
            );
          },
        );
      },
    );
  }
}

class _ChatItemTile extends StatelessWidget {
  final ChatItem item;

  const _ChatItemTile({required this.item});

  @override
  Widget build(BuildContext context) {
    return switch (item) {
      UserChatItem user => _UserBubble(item: user),
      AssistantChatItem assistant => _AssistantBubble(item: assistant),
      ToolChatItem tool => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: ToolGroupCard(key: ValueKey(tool.key), tools: [tool]),
        ),
      NoticeChatItem notice => _NoticeBanner(item: notice),
    };
  }
}

class _UserBubble extends StatelessWidget {
  final UserChatItem item;

  const _UserBubble({required this.item});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.80,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: DshColors.accentSoft,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: DshColors.accent.withValues(alpha: 0.22),
            ),
          ),
          child: SelectableText(
            item.text,
            style: const TextStyle(
              color: DshColors.textPrimary,
              fontSize: 14,
              height: 1.5,
            ),
          ),
        ),
      ),
    );
  }
}

class _AssistantBubble extends StatelessWidget {
  final AssistantChatItem item;

  const _AssistantBubble({required this.item});

  @override
  Widget build(BuildContext context) {
    if (item.text.isEmpty && item.reasoning.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const DshBrandMark(size: 16, color: DshColors.textPrimary),
              const SizedBox(width: 6),
              const Text(
                'DeepSeek Harness',
                style: TextStyle(
                  color: DshColors.textSecondary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (item.model != null && item.model!.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  item.model!,
                  style: const TextStyle(
                    color: DshColors.textTertiary,
                    fontSize: 10.5,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
              if (item.streaming) ...[
                const SizedBox(width: 6),
                const Text(
                  '正在生成…',
                  style: TextStyle(color: DshColors.accent, fontSize: 10.5),
                ),
              ] else if (item.interrupted) ...[
                const SizedBox(width: 6),
                const Text(
                  '已中断',
                  style: TextStyle(color: DshColors.toolWarning, fontSize: 10.5),
                ),
              ],
              const Spacer(),
              if (item.text.isNotEmpty)
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () async {
                    DshHaptics.light();
                    await Clipboard.setData(ClipboardData(text: item.text));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('已复制回复内容'),
                          duration: Duration(seconds: 1),
                        ),
                      );
                    }
                  },
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Icon(
                      Icons.copy_rounded,
                      size: 14,
                      color: DshColors.textTertiary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (item.reasoning.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _ReasoningBox(
                reasoning: item.reasoning,
                isThinking: item.streaming && item.text.isEmpty,
              ),
            ),
          if (item.text.isNotEmpty)
            MarkdownBody(
              data: item.text,
              selectable: true,
              styleSheet: MarkdownStyleSheet.fromTheme(
                Theme.of(context),
              ).copyWith(
                p: const TextStyle(
                  color: DshColors.textPrimary,
                  fontSize: 14.5,
                  height: 1.6,
                ),
                h1: const TextStyle(
                  color: DshColors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
                h2: const TextStyle(
                  color: DshColors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
                h3: const TextStyle(
                  color: DshColors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
                code: const TextStyle(
                  color: DshColors.textPrimary,
                  backgroundColor: DshColors.bgElevated,
                  fontFamily: 'monospace',
                  fontSize: 12.5,
                ),
                codeblockPadding: const EdgeInsets.all(12),
                codeblockDecoration: BoxDecoration(
                  color: DshColors.bgElevated,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: DshColors.border),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ReasoningBox extends StatefulWidget {
  final String reasoning;
  final bool isThinking;

  const _ReasoningBox({
    required this.reasoning,
    this.isThinking = false,
  });

  @override
  State<_ReasoningBox> createState() => _ReasoningBoxState();
}

class _ReasoningBoxState extends State<_ReasoningBox> {
  bool? _userPinnedExpanded;

  bool get _isExpanded => _userPinnedExpanded ?? widget.isThinking;

  @override
  Widget build(BuildContext context) {
    final expanded = _isExpanded;
    return Container(
      decoration: BoxDecoration(
        color: widget.isThinking ? DshColors.bgSidebar : Colors.transparent,
        borderRadius: widget.isThinking ? BorderRadius.circular(10) : null,
        border: const Border(
          left: BorderSide(color: DshColors.border, width: 2),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        10,
        widget.isThinking ? 6 : 0,
        widget.isThinking ? 10 : 0,
        widget.isThinking ? 6 : 0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () {
              DshHaptics.selection();
              setState(() => _userPinnedExpanded = !expanded);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.isThinking)
                    const Padding(
                      padding: EdgeInsets.only(right: 6),
                      child: SizedBox(
                        width: 11,
                        height: 11,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.6,
                          color: DshColors.deepOrange,
                        ),
                      ),
                    )
                  else ...[
                    const Icon(
                      Icons.psychology_outlined,
                      size: 14,
                      color: DshColors.textTertiary,
                    ),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    widget.isThinking ? '正在深度思考…' : '思考过程',
                    style: TextStyle(
                      color: widget.isThinking
                          ? DshColors.deepOrange
                          : DshColors.textSecondary,
                      fontSize: 12,
                      fontWeight:
                          widget.isThinking ? FontWeight.w500 : FontWeight.normal,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                    size: 16,
                    color: DshColors.textTertiary,
                  ),
                ],
              ),
            ),
          ),
          if (expanded)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 4),
              child: SelectableText(
                widget.reasoning,
                style: const TextStyle(
                  color: DshColors.textSecondary,
                  fontSize: 12.5,
                  height: 1.45,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NoticeBanner extends StatelessWidget {
  final NoticeChatItem item;

  const _NoticeBanner({required this.item});

  @override
  Widget build(BuildContext context) {
    final isError = item.kind == 'error' || item.kind == 'blocked';
    final color = isError ? DshColors.toolError : DshColors.toolWarning;
    final text = item.text.isNotEmpty
        ? item.text
        : (item.failure?.message ?? item.kind);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(
        text,
        style: TextStyle(color: color, fontSize: 12),
      ),
    );
  }
}

class _SteerButton extends StatelessWidget {
  final bool canSend;
  final TextEditingController controller;
  final VoidCallback onTap;

  const _SteerButton({
    required this.canSend,
    required this.controller,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (_, value, _) {
        final active = canSend && value.text.trim().isNotEmpty;
        return Tooltip(
          message: '立即插话',
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: active ? onTap : null,
            child: Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 9),
              decoration: BoxDecoration(
                color: active ? DshColors.deepOrangeSoft : DshColors.bgElevated,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: active ? DshColors.deepOrangeBorder : DshColors.border,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.bolt_rounded,
                    size: 14,
                    color: active
                        ? DshColors.deepOrange
                        : DshColors.textTertiary,
                  ),
                  const SizedBox(width: 2),
                  Text(
                    '插话',
                    style: TextStyle(
                      color: active
                          ? DshColors.deepOrange
                          : DshColors.textTertiary,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SendButton extends StatelessWidget {
  final bool canSend;
  final VoidCallback onSend;
  final TextEditingController controller;
  final bool isQueueMode;

  const _SendButton({
    required this.canSend,
    required this.onSend,
    required this.controller,
    this.isQueueMode = false,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (_, value, _) {
        final hasText = value.text.trim().isNotEmpty;
        final active = canSend && hasText;

        return GestureDetector(
          onTap: active ? onSend : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: active ? DshColors.accent : DshColors.accentDisabled,
              shape: BoxShape.circle,
            ),
            child: Icon(
              isQueueMode
                  ? Icons.playlist_add_rounded
                  : Icons.arrow_upward_rounded,
              color: Colors.white,
              size: 18,
            ),
          ),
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
    final color = switch (state) {
      DshConnectionState.connected => DshColors.toolSuccess,
      DshConnectionState.connecting ||
      DshConnectionState.reconnecting =>
        DshColors.toolRunning,
      DshConnectionState.unauthorized => DshColors.toolError,
      _ => DshColors.textTertiary,
    };

    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}
