import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../data/draft_history_store.dart';
import '../../data/voice_input_service.dart';
import '../../theme/sunbeam_colors.dart';
import '../../utils/haptics.dart';

/// Sharkode 风格底部输入区：Hold-to-Speak 系统原生语音转可编辑草稿 + 防丢草稿历史箱 + 双路投递。
class VoiceComposerBar extends StatefulWidget {
  final String targetHint;
  final bool showSubmitEnterToggle;
  final void Function(String text, bool submitEnter) onSend;

  const VoiceComposerBar({
    super.key,
    required this.targetHint,
    required this.showSubmitEnterToggle,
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
      backgroundColor: p.bgSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final items = store.search(query);
          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.6,
            maxChildSize: 0.9,
            builder: (ctx, scrollCtrl) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: p.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Text(
                        '草稿与语音历史',
                        style: TextStyle(
                          color: p.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      if (store.entries.isNotEmpty)
                        TextButton(
                          onPressed: () async {
                            await store.clearAll();
                            setModalState(() {});
                          },
                          child: const Text('清空'),
                        ),
                    ],
                  ),
                  TextField(
                    decoration: const InputDecoration(
                      hintText: '搜索历史草稿或语音转写…',
                      prefixIcon: Icon(Icons.search_rounded),
                      isDense: true,
                    ),
                    onChanged: (v) => setModalState(() => query = v),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: items.isEmpty
                        ? Center(
                            child: Text(
                              '暂无记录',
                              style: TextStyle(color: p.textTertiary),
                            ),
                          )
                        : ListView.separated(
                            controller: scrollCtrl,
                            itemCount: items.length,
                            separatorBuilder: (_, _) =>
                                Divider(color: p.borderLight, height: 1),
                            itemBuilder: (_, i) {
                              final entry = items[i];
                              return ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  entry.text,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: p.textPrimary),
                                ),
                                subtitle: Text(
                                  entry.kind.label,
                                  style: TextStyle(
                                    color: entry.kind == DraftEntryKind.voice
                                        ? p.accent
                                        : p.textTertiary,
                                    fontSize: 11,
                                  ),
                                ),
                                trailing: IconButton(
                                  icon: const Icon(Icons.delete_outline, size: 18),
                                  onPressed: () async {
                                    await store.deleteById(entry.id);
                                    setModalState(() {});
                                  },
                                ),
                                onTap: () {
                                  _controller.text = entry.text;
                                  _controller.selection = TextSelection.collapsed(
                                    offset: entry.text.length,
                                  );
                                  Navigator.of(ctx).pop();
                                },
                              );
                            },
                          ),
                  ),
                ],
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

    return Container(
      padding: EdgeInsets.fromLTRB(
        10,
        8,
        10,
        MediaQuery.of(context).padding.bottom + 8,
      ),
      decoration: BoxDecoration(
        color: p.bgSurface,
        border: Border(top: BorderSide(color: p.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (voice.isListening)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Icon(
                    _cancelingVoice ? Icons.close_rounded : Icons.mic_rounded,
                    size: 16,
                    color: _cancelingVoice ? SunbeamColors.danger : p.accent,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _cancelingVoice
                          ? '松开取消本次语音'
                          : _lockedVoice
                              ? '语音锁定转写中，点击停止后可编辑再发送'
                              : '正在听写… 上滑锁定，左滑取消',
                      style: TextStyle(
                        fontSize: 12,
                        color:
                            _cancelingVoice ? SunbeamColors.danger : p.accent,
                      ),
                    ),
                  ),
                  if (_lockedVoice)
                    TextButton(
                      onPressed: () => unawaited(_finishVoice()),
                      child: const Text('完成'),
                    ),
                ],
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // 草稿历史箱按钮
              IconButton(
                tooltip: '草稿与语音历史',
                onPressed: _openDraftHistory,
                icon: Badge(
                  isLabelVisible: draftStore.entries.isNotEmpty,
                  label: Text('${draftStore.entries.length}'),
                  child: Icon(Icons.history_rounded, color: p.textSecondary),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _controller,
                  minLines: 1,
                  maxLines: 4,
                  style: TextStyle(color: p.textPrimary, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: widget.targetHint,
                    hintStyle: TextStyle(color: p.textTertiary, fontSize: 13),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              // 长按语音键（Hold-to-Speak）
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
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: voice.isListening ? p.accent : p.bgElevated,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: voice.isListening ? p.accent : p.border,
                    ),
                  ),
                  child: Icon(
                    Icons.mic_rounded,
                    color: voice.isListening ? Colors.black : p.textPrimary,
                    size: 20,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              // 发送按钮
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: p.accent,
                  foregroundColor: Colors.black,
                  minimumSize: const Size(44, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _controller.text.trim().isEmpty
                    ? null
                    : () => unawaited(_sendCurrent()),
                child: const Icon(Icons.send_rounded, size: 18),
              ),
            ],
          ),
          if (widget.showSubmitEnterToggle)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () => setState(() => _submitEnter = !_submitEnter),
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _submitEnter
                                ? Icons.check_box_rounded
                                : Icons.check_box_outline_blank_rounded,
                            size: 15,
                            color: _submitEnter ? p.accent : p.textTertiary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '发送后自动回车',
                            style: TextStyle(
                              fontSize: 11,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '长按麦克风转草稿 · 先审后发',
                    style: TextStyle(fontSize: 11, color: p.textTertiary),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
