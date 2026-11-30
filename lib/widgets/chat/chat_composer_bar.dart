import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../data/theme_controller.dart';
import '../../theme/dsh_colors.dart';
import '../../utils/haptics.dart';
import 'ambient_glow_backdrop.dart';

class SlashCommandOption {
  final String command;
  final String description;
  final bool executeImmediately;

  const SlashCommandOption({
    required this.command,
    required this.description,
    this.executeImmediately = false,
  });
}

const List<SlashCommandOption> builtInSlashCommands = [
  SlashCommandOption(
    command: '/compact',
    description: '压缩当前对话历史上下文，减少 Token 消耗',
    executeImmediately: true,
  ),
  SlashCommandOption(
    command: '/clear',
    description: '清空当前上下文并重新开始',
    executeImmediately: true,
  ),
  SlashCommandOption(
    command: '/status',
    description: '查看当前会话与桌面端运行状态',
    executeImmediately: true,
  ),
  SlashCommandOption(
    command: '/undo',
    description: '回退上一轮对话或工作区变更',
    executeImmediately: true,
  ),
];

class ChatComposerBar extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isConnected;
  final bool isRunning;
  final bool isSending;
  final ModelSelection? selectedModel;
  final String? permissionPreset;
  final String workspaceLabel;
  final List<QueuedPrompt> inbox;
  final List<SkillInfo> skills;
  final VoidCallback? onTapWorkspace;
  final VoidCallback onOpenModelPicker;
  final VoidCallback onOpenPermissionPicker;
  final VoidCallback onSendQueue;
  final VoidCallback onSendSteer;
  final void Function(String command)? onExecuteCommand;
  final void Function(String itemId)? onSteerQueued;
  final void Function(String itemId)? onRemoveQueued;
  final VoidCallback? onCancel;

  const ChatComposerBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.isConnected,
    required this.isRunning,
    required this.isSending,
    required this.selectedModel,
    required this.permissionPreset,
    required this.workspaceLabel,
    required this.inbox,
    this.skills = const [],
    required this.onTapWorkspace,
    required this.onOpenModelPicker,
    required this.onOpenPermissionPicker,
    required this.onSendQueue,
    required this.onSendSteer,
    this.onExecuteCommand,
    this.onSteerQueued,
    this.onRemoveQueued,
    required this.onCancel,
  });

  @override
  State<ChatComposerBar> createState() => _ChatComposerBarState();
}

class _ChatComposerBarState extends State<ChatComposerBar> {
  bool _hasFocus = false;
  bool _queueExpanded = false;

  @override
  void initState() {
    super.initState();
    _hasFocus = widget.focusNode.hasFocus;
    widget.focusNode.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(covariant ChatComposerBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_onFocusChanged);
      _hasFocus = widget.focusNode.hasFocus;
      widget.focusNode.addListener(_onFocusChanged);
    }
    if (widget.inbox.isEmpty && _queueExpanded) {
      _queueExpanded = false;
    }
  }

  void _onFocusChanged() {
    if (mounted) {
      setState(() => _hasFocus = widget.focusNode.hasFocus);
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocusChanged);
    super.dispose();
  }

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

  List<SlashCommandOption> _matchingSlashOptions(String rawText) {
    final trimmedLeft = rawText.trimLeft();
    if (!trimmedLeft.startsWith('/') || trimmedLeft.contains('\n')) {
      return const [];
    }
    final query = trimmedLeft.toLowerCase();
    final combined = <SlashCommandOption>[
      ...builtInSlashCommands,
      for (final skill in widget.skills)
        SlashCommandOption(
          command: '/${skill.name}',
          description: skill.description,
        ),
    ];
    return combined
        .where((opt) => opt.command.toLowerCase().contains(query))
        .take(6)
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.dsh;
    final themeCtrl = context.watch<ThemeController>();
    final canSend = widget.isConnected && !widget.isSending;
    final effort = widget.selectedModel?.reasoningEffort;
    final isDeepThinking =
        effort != null && effort.isNotEmpty && effort != 'off';
    final modelText = widget.selectedModel?.model ?? '选择模型';
    final glowActive = _hasFocus || widget.isRunning;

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
          if (widget.inbox.isNotEmpty) _buildQueuePanel(p),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: widget.controller,
            builder: (_, value, _) {
              final matches =
                  canSend ? _matchingSlashOptions(value.text) : const <SlashCommandOption>[];
              if (matches.isEmpty) return const SizedBox.shrink();
              return _buildSlashSuggestions(p, matches);
            },
          ),
          // 顶部工作区 & 模式行
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Row(
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: widget.onTapWorkspace,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.folder_outlined,
                          size: 15,
                          color: p.textPrimary,
                        ),
                        const SizedBox(width: 5),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 150),
                          child: Text(
                            widget.workspaceLabel,
                            style: TextStyle(
                              color: p.textPrimary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (widget.onTapWorkspace != null) ...[
                          const SizedBox(width: 2),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 15,
                            color: p.textSecondary,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.lightbulb_outline_rounded,
                      size: 14,
                      color: p.textSecondary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '创造模式',
                      style: TextStyle(
                        color: p.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // 悬浮流光输入胶囊
          GlowComposerFrame(
            enabled: themeCtrl.glowEnabled,
            active: glowActive,
            isDark: p.isDark,
            colors: themeCtrl.glowPreset.colors,
            idleBorderColor: p.border,
            backgroundColor: p.bgBase,
            borderRadius: 20,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 10, 10),
              child: Column(
                children: [
                  TextField(
                    controller: widget.controller,
                    focusNode: widget.focusNode,
                    enabled: canSend,
                    maxLines: 5,
                    minLines: 1,
                    contextMenuBuilder: (context, editableTextState) {
                      final buttonItems = editableTextState
                          .contextMenuButtonItems
                          .where(
                            (item) =>
                                item.type != ContextMenuButtonType.liveTextInput,
                          )
                          .toList(growable: false);
                      if (buttonItems.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      return AdaptiveTextSelectionToolbar.buttonItems(
                        anchors: editableTextState.contextMenuAnchors,
                        buttonItems: buttonItems,
                      );
                    },
                    style: TextStyle(
                      color: p.textPrimary,
                      fontSize: 14,
                    ),
                    decoration: InputDecoration(
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      hintText: widget.isRunning
                          ? '输入内容以排队，或点插话立即执行…'
                          : (canSend
                              ? '描述你想要构建的内容，/ 调用指令，@ 文件或对话'
                              : '请先在设置中连接桌面端主机…'),
                      hintStyle: TextStyle(
                        color: p.textTertiary,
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
                                child: Padding(
                                  padding: const EdgeInsets.all(5),
                                  child: Icon(
                                    Icons.add_rounded,
                                    size: 18,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 2),
                              InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () {
                                  DshHaptics.selection();
                                  widget.onOpenPermissionPicker();
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 5,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.verified_user_outlined,
                                        size: 14,
                                        color: p.textSecondary,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        _permissionLabel(widget.permissionPreset),
                                        style: TextStyle(
                                          color: p.textPrimary,
                                          fontSize: 12,
                                        ),
                                      ),
                                      Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        size: 14,
                                        color: p.textTertiary,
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
                                  widget.onOpenModelPicker();
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isDeepThinking
                                        ? p.deepOrangeSoft
                                        : p.bgElevated,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: isDeepThinking
                                          ? DshColors.deepOrangeBorder
                                          : p.border,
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
                                              : p.textTertiary,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        isDeepThinking
                                            ? '深度·$effort'
                                            : '深度模式',
                                        style: TextStyle(
                                          color: isDeepThinking
                                              ? DshColors.deepOrange
                                              : p.textSecondary,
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
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          DshHaptics.selection();
                          widget.onOpenModelPicker();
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
                                  style: TextStyle(
                                    color: p.textSecondary,
                                    fontSize: 11.5,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 14,
                                color: p.textTertiary,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (widget.isRunning) ...[
                        const SizedBox(width: 4),
                        _SteerButton(
                          canSend: canSend,
                          controller: widget.controller,
                          onTap: widget.onSendSteer,
                        ),
                        const SizedBox(width: 4),
                        IconButton.filled(
                          onPressed: () {
                            DshHaptics.medium();
                            widget.onCancel?.call();
                          },
                          style: IconButton.styleFrom(
                            backgroundColor:
                                DshColors.toolError.withValues(alpha: 0.14),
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
                        onSend: widget.onSendQueue,
                        controller: widget.controller,
                        isQueueMode: widget.isRunning,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQueuePanel(DshPalette p) {
    final visibleItems =
        _queueExpanded ? widget.inbox : [widget.inbox.first];

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: p.bgElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.schedule_send_rounded,
                size: 14,
                color: DshColors.toolRunning,
              ),
              const SizedBox(width: 6),
              Text(
                '排队中 (${widget.inbox.length})',
                style: TextStyle(
                  color: p.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              if (widget.inbox.length > 1)
                GestureDetector(
                  onTap: () {
                    DshHaptics.selection();
                    setState(() => _queueExpanded = !_queueExpanded);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      _queueExpanded ? '收起' : '展开全部',
                      style: TextStyle(color: p.accent, fontSize: 11.5),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 5),
          for (final item in visibleItems)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      item.text,
                      style: TextStyle(color: p.textPrimary, fontSize: 12),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (widget.onSteerQueued != null)
                    TextButton(
                      onPressed: () {
                        DshHaptics.light();
                        widget.onSteerQueued!(item.id);
                      },
                      style: TextButton.styleFrom(
                        foregroundColor: DshColors.deepOrange,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: const Size(0, 24),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('插队', style: TextStyle(fontSize: 11.5)),
                    ),
                  if (widget.onRemoveQueued != null)
                    TextButton(
                      onPressed: () {
                        DshHaptics.light();
                        widget.onRemoveQueued!(item.id);
                      },
                      style: TextButton.styleFrom(
                        foregroundColor: p.textSecondary,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: const Size(0, 24),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('取消', style: TextStyle(fontSize: 11.5)),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSlashSuggestions(
    DshPalette p,
    List<SlashCommandOption> options,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: p.bgBase,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: p.isDark ? 0.3 : 0.06),
            blurRadius: 12,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) Divider(height: 1, color: p.borderLight),
            InkWell(
              borderRadius: BorderRadius.vertical(
                top: i == 0 ? const Radius.circular(14) : Radius.zero,
                bottom: i == options.length - 1
                    ? const Radius.circular(14)
                    : Radius.zero,
              ),
              onTap: () {
                DshHaptics.selection();
                final opt = options[i];
                if (opt.executeImmediately && widget.onExecuteCommand != null) {
                  widget.controller.clear();
                  widget.onExecuteCommand!(opt.command);
                } else {
                  final nextText = '${opt.command} ';
                  widget.controller.value = TextEditingValue(
                    text: nextText,
                    selection: TextSelection.collapsed(offset: nextText.length),
                  );
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: p.accentSoft,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        options[i].command,
                        style: TextStyle(
                          color: p.accent,
                          fontSize: 12,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        options[i].description,
                        style: TextStyle(
                          color: p.textSecondary,
                          fontSize: 12,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (options[i].executeImmediately)
                      Text(
                        '执行',
                        style: TextStyle(
                          color: p.textTertiary,
                          fontSize: 11,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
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
    final p = context.dsh;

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
                color: active ? p.deepOrangeSoft : p.bgElevated,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: active ? DshColors.deepOrangeBorder : p.border,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.bolt_rounded,
                    size: 14,
                    color: active ? DshColors.deepOrange : p.textTertiary,
                  ),
                  const SizedBox(width: 2),
                  Text(
                    '插话',
                    style: TextStyle(
                      color: active ? DshColors.deepOrange : p.textTertiary,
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
    final p = context.dsh;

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
              color: active ? p.accent : p.accentDisabled,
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
