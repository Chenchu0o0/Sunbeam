import 'dart:async';
import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../data/draft_history_store.dart';
import '../../data/voice_input_service.dart';
import '../../theme/sunbeam_colors.dart';
import '../../utils/haptics.dart';

/// Sharkode 风格底部输入区：
/// - 清爽单行 iOS 输入栏（无底部复选框与灰字行）
/// - 内嵌 `↵` 自动回车切换按钮
/// - 长按纯黑/纯白高对比语音键，上方弹出毛玻璃实时草稿气泡，先审后发
class VoiceComposerBar extends StatefulWidget {
  final String targetHint;
  final void Function(String text, bool submitEnter) onSend;

  const VoiceComposerBar({
    super.key,
    required this.targetHint,
    required this.onSend,
  });

  @override
  State<VoiceComposerBar> createState() => _VoiceComposerBarState();
}

class _VoiceComposerBarState extends State<VoiceComposerBar> {
  final _controller = TextEditingController();
  bool _submitEnter = true;
  bool _lockedVoice = false;
  bool _cancelingVoice = false;
  String _baseTextBeforeVoice = '';
  double _dragStartY = 0;
  double _dragStartX = 0;

  @override
  void initState() {
    super.initState();
    final savedDraft = DraftHistoryStore.instance.activeDraft;
    if (savedDraft.isNotEmpty) {
      _controller.text = savedDraft;
    }
    _controller.addListener(() {
      unawaited(DraftHistoryStore.instance.setActiveDraft(_controller.text));
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _beginVoice() async {
    SunbeamHaptics.medium();
    _baseTextBeforeVoice = _controller.text.trim();
    _cancelingVoice = false;
    final voice = context.read<VoiceInputService>();
    final ok = await voice.startListening(
      onResult: (recognized, isFinal) {
        if (!mounted || _cancelingVoice) return;
        final merged = _baseTextBeforeVoice.isEmpty
            ? recognized
            : '$_baseTextBeforeVoice $recognized';
        _controller.text = merged;
        _controller.selection =
            TextSelection.collapsed(offset: _controller.text.length);
        if (isFinal && recognized.trim().isNotEmpty) {
          unawaited(
            context
                .read<DraftHistoryStore>()
                .record(recognized.trim(), DraftEntryKind.voice),
          );
        }
      },
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(voice.lastError ?? '语音识别不可用')),
      );
    }
  }

  Future<void> _finishVoice() async {
    final voice = context.read<VoiceInputService>();
    if (_cancelingVoice) {
      await voice.cancelListening();
      if (!mounted) return;
      _controller.text = _baseTextBeforeVoice;
      _cancelingVoice = false;
      _lockedVoice = false;
      return;
    }
    await voice.stopListening();
    _lockedVoice = false;
    if (!mounted) return;
    final text = _controller.text.trim();
    if (text.isNotEmpty) {
      await context.read<DraftHistoryStore>().record(text, DraftEntryKind.voice);
    }
  }

  Future<void> _sendCurrent() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    SunbeamHaptics.light();
    final store = context.read<DraftHistoryStore>();
    await store.record(text, DraftEntryKind.sent);
    widget.onSend(text, _submitEnter);
    _controller.clear();
    await store.setActiveDraft('');
  }

  Future<void> _openDraftHistory() async {
    SunbeamHaptics.selection();
    final p = context.sb;
    final store = context.read<DraftHistoryStore>();
    if (_controller.text.trim().isNotEmpty) {
      await store.record(_controller.text.trim(), DraftEntryKind.draft);
    }
    if (!mounted) return;
    String query = '';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final items = store.search(query);
          return ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: Container(
                color: p.glassFill,
                child: DraggableScrollableSheet(
                  expand: false,
                  initialChildSize: 0.58,
                  maxChildSize: 0.88,
                  builder: (ctx, scrollCtrl) => Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                    child: Column(
                      children: [
                        Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: p.textTertiary.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Text(
                              '指令记录',
                              style: TextStyle(
                                color: p.textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const Spacer(),
                            if (store.entries.isNotEmpty)
                              CupertinoButton(
                                padding: EdgeInsets.zero,
                                minimumSize: const Size(0, 28),
                                onPressed: () async {
                                  await store.clearAll();
                                  setModalState(() {});
                                },
                                child: const Text(
                                  '清空',
                                  style: TextStyle(
                                    color: SunbeamColors.dangerRed,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        CupertinoSearchTextField(
                          placeholder: '搜索历史草稿或语音转写',
                          onChanged: (v) => setModalState(() => query = v),
                        ),
                        const SizedBox(height: 12),
                        Expanded(
                          child: items.isEmpty
                              ? Center(
                                  child: Text(
                                    '暂无记录',
                                    style: TextStyle(
                                      color: p.textTertiary,
                                      fontSize: 13,
                                    ),
                                  ),
                                )
                              : Container(
                                  decoration: BoxDecoration(
                                    color: p.bgSurface,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: ListView.separated(
                                    controller: scrollCtrl,
                                    itemCount: items.length,
                                    separatorBuilder: (_, _) => Divider(
                                      color: p.borderLight,
                                      height: 0.5,
                                      indent: 14,
                                    ),
                                    itemBuilder: (_, i) {
                                      final entry = items[i];
                                      return ListTile(
                                        dense: true,
                                        title: Text(
                                          entry.text,
                                          maxLines: 3,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: p.textPrimary,
                                            fontSize: 14,
                                          ),
                                        ),
                                        subtitle: Text(
                                          entry.kind.label,
                                          style: TextStyle(
                                            color: p.textTertiary,
                                            fontSize: 11,
                                          ),
                                        ),
                                        trailing: CupertinoButton(
                                          padding: EdgeInsets.zero,
                                          minimumSize: const Size(30, 30),
                                          onPressed: () async {
                                            await store.deleteById(entry.id);
                                            setModalState(() {});
                                          },
                                          child: Icon(
                                            CupertinoIcons.trash,
                                            size: 16,
                                            color: p.textTertiary,
                                          ),
                                        ),
                                        onTap: () {
                                          _controller.text = entry.text;
                                          _controller.selection =
                                              TextSelection.collapsed(
                                            offset: entry.text.length,
                                          );
                                          Navigator.of(ctx).pop();
                                        },
                                      );
                                    },
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    final voice = context.watch<VoiceInputService>();
    final draftStore = context.watch<DraftHistoryStore>();
    final hasText = _controller.text.trim().isNotEmpty;

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          padding: EdgeInsets.fromLTRB(
            8,
            8,
            10,
            MediaQuery.of(context).padding.bottom + 8,
          ),
          decoration: BoxDecoration(
            color: p.glassFill,
            border: Border(top: BorderSide(color: p.borderLight, width: 0.5)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 语音实时浮层草稿气泡
              if (voice.isListening)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8, left: 4, right: 4),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: _cancelingVoice
                        ? SunbeamColors.dangerRed.withValues(alpha: 0.14)
                        : p.bgSurface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _cancelingVoice
                          ? SunbeamColors.dangerRed
                          : p.border,
                      width: 0.6,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _cancelingVoice
                            ? CupertinoIcons.xmark_circle_fill
                            : CupertinoIcons.waveform,
                        size: 18,
                        color: _cancelingVoice
                            ? SunbeamColors.dangerRed
                            : p.textPrimary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _cancelingVoice
                              ? '松开取消本次听写'
                              : voice.partialText.isNotEmpty
                                  ? voice.partialText
                                  : (_lockedVoice
                                      ? '正在听写，点右侧完成'
                                      : '正在听写… 上滑锁定 · 左滑取消'),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            color: _cancelingVoice
                                ? SunbeamColors.dangerRed
                                : p.textPrimary,
                          ),
                        ),
                      ),
                      if (_lockedVoice)
                        CupertinoButton(
                          padding: const EdgeInsets.only(left: 8),
                          minimumSize: const Size(0, 28),
                          onPressed: () => unawaited(_finishVoice()),
                          child: Text(
                            '完成',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

              // 清爽单行 iOS 输入栏
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  // 左侧时钟形状指令记录按钮
                  CupertinoButton(
                    padding: const EdgeInsets.all(6),
                    minimumSize: const Size(36, 36),
                    onPressed: _openDraftHistory,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Icon(
                          CupertinoIcons.clock,
                          size: 21,
                          color: p.textSecondary,
                        ),
                        if (draftStore.entries.isNotEmpty)
                          Positioned(
                            right: -2,
                            top: -2,
                            child: Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: p.textPrimary,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),

                  // 极简灰底圆角输入框（右内嵌 ↵ 回车开关）
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: p.bgSurface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: p.borderLight, width: 0.7),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _controller,
                              minLines: 1,
                              maxLines: 4,
                              style: TextStyle(
                                color: p.textPrimary,
                                fontSize: 14.5,
                              ),
                              decoration: InputDecoration(
                                filled: false,
                                hintText: widget.targetHint,
                                hintStyle: TextStyle(
                                  color: p.textTertiary,
                                  fontSize: 14,
                                ),
                                isDense: true,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                contentPadding: const EdgeInsets.fromLTRB(
                                  14,
                                  9,
                                  4,
                                  9,
                                ),
                              ),
                            ),
                          ),
                          // 内嵌自动回车切换 ↵
                          Tooltip(
                            message: _submitEnter ? '发送后自动回车' : '仅输入不回车',
                            child: GestureDetector(
                              onTap: () {
                                SunbeamHaptics.selection();
                                setState(() => _submitEnter = !_submitEnter);
                              },
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(4, 8, 10, 8),
                                child: Icon(
                                  CupertinoIcons.return_icon,
                                  size: 16,
                                  color: _submitEnter
                                      ? p.textPrimary
                                      : p.textTertiary.withValues(alpha: 0.5),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),

                  // 高对比黑白按住说话键
                  GestureDetector(
                    onLongPressStart: (details) {
                      _dragStartX = details.globalPosition.dx;
                      _dragStartY = details.globalPosition.dy;
                      unawaited(_beginVoice());
                    },
                    onLongPressMoveUpdate: (details) {
                      final dx = details.globalPosition.dx - _dragStartX;
                      final dy = details.globalPosition.dy - _dragStartY;
                      setState(() {
                        _cancelingVoice = dx < -55;
                        if (dy < -55 && !_cancelingVoice) {
                          _lockedVoice = true;
                        }
                      });
                    },
                    onLongPressEnd: (_) {
                      if (!_lockedVoice) {
                        unawaited(_finishVoice());
                      }
                    },
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: voice.isListening
                            ? SunbeamColors.dangerRed
                            : (hasText ? p.bgElevated : p.accent),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        CupertinoIcons.mic_fill,
                        size: 18,
                        color: voice.isListening
                            ? Colors.white
                            : (hasText ? p.textPrimary : p.accentForeground),
                      ),
                    ),
                  ),

                  // 有内容时显示纯黑/纯白圆形发送按钮
                  if (hasText) ...[
                    const SizedBox(width: 6),
                    GestureDetector(
                      onTap: () => unawaited(_sendCurrent()),
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: p.accent,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          CupertinoIcons.arrow_up,
                          size: 19,
                          color: p.accentForeground,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
