import 'dart:async';
import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../data/draft_history_store.dart';
import '../../data/voice_input_service.dart';
import '../../theme/sunbeam_colors.dart';
import '../../utils/haptics.dart';

/// 供顶栏时钟图标调用：打开 Sharkode 风格「指令记录」暖纸 Sheet。
Future<void> showDraftHistorySheet(
  BuildContext context, {
  required ValueChanged<String> onPick,
}) async {
  FocusManager.instance.primaryFocus?.unfocus();
  SunbeamHaptics.selection();
  final p = context.sb;
  final store = context.read<DraftHistoryStore>();
  String query = '';

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final items = store.search(query);
        return Container(
          decoration: BoxDecoration(
            color: p.bgBase,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.56,
            maxChildSize: 0.92,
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
                          fontSize: 17,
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
                    placeholder: '搜索已发送或已清除草稿',
                    onChanged: (v) => setModalState(() => query = v),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: items.isEmpty
                        ? Center(
                            child: Text(
                              '暂无指令记录',
                              style: TextStyle(
                                color: p.textTertiary,
                                fontSize: 13.5,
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
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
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
                                      fontSize: 14.5,
                                    ),
                                  ),
                                  subtitle: Text(
                                    entry.kind.label,
                                    style: TextStyle(
                                      color: p.textTertiary,
                                      fontSize: 11.5,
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
                                    FocusManager.instance.primaryFocus
                                        ?.unfocus();
                                    onPick(entry.text);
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
        );
      },
    ),
  );
}

/// 1:1 复刻 Sharkode 底部对讲机（`RadioControl`）+ 尖尾草稿气泡（`TranscriptBalloon`）+ 贴键盘 `PhoneInputBar`
class VoiceComposerBar extends StatefulWidget {
  final String targetHint;
  final bool phoneInputActive;
  final VoidCallback onClosePhoneInput;
  final void Function(String text, bool submitEnter) onSend;

  const VoiceComposerBar({
    super.key,
    required this.targetHint,
    required this.phoneInputActive,
    required this.onClosePhoneInput,
    required this.onSend,
  });

  @override
  State<VoiceComposerBar> createState() => VoiceComposerBarState();
}

class VoiceComposerBarState extends State<VoiceComposerBar> {
  final _phoneInputCtrl = TextEditingController();
  final _phoneFocusNode = FocusNode();

  String _draft = '';
  bool _submitEnter = true;
  bool _cancelingVoice = false;
  String _draftBeforeVoice = '';
  DateTime? _pressDownAt;
  double _pressStartY = 0;

  @override
  void initState() {
    super.initState();
    _draft = DraftHistoryStore.instance.activeDraft;
  }

  @override
  void didUpdateWidget(covariant VoiceComposerBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.phoneInputActive && widget.phoneInputActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _phoneFocusNode.requestFocus();
      });
    } else if (oldWidget.phoneInputActive && !widget.phoneInputActive) {
      _phoneFocusNode.unfocus();
    }
  }

  @override
  void dispose() {
    _phoneInputCtrl.dispose();
    _phoneFocusNode.dispose();
    super.dispose();
  }

  void setDraftFromHistory(String text) {
    setState(() => _draft = text);
    unawaited(DraftHistoryStore.instance.setActiveDraft(text));
  }

  Future<void> _updateDraft(String text) async {
    setState(() => _draft = text);
    await DraftHistoryStore.instance.setActiveDraft(text);
  }

  Future<void> _clearDraft() async {
    SunbeamHaptics.selection();
    final old = _draft.trim();
    if (old.isNotEmpty) {
      await context.read<DraftHistoryStore>().record(old, DraftEntryKind.draft);
    }
    if (!mounted) return;
    await _updateDraft('');
  }

  Future<void> _sendDraft() async {
    final text = _draft.trim();
    if (text.isEmpty) return;
    SunbeamHaptics.medium();
    final store = context.read<DraftHistoryStore>();
    await store.record(text, DraftEntryKind.sent);
    widget.onSend(text, _submitEnter);
    await _updateDraft('');
  }

  Future<void> _sendPhoneBarText() async {
    final text = _phoneInputCtrl.text.trim();
    if (text.isEmpty) return;
    SunbeamHaptics.light();
    await context.read<DraftHistoryStore>().record(text, DraftEntryKind.sent);
    widget.onSend(text, _submitEnter);
    _phoneInputCtrl.clear();
  }

  Future<void> _openDraftEditor() async {
    FocusManager.instance.primaryFocus?.unfocus();
    SunbeamHaptics.selection();
    final p = context.sb;
    final editCtrl = TextEditingController(text: _draft);
    var localEnter = _submitEnter;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
          return Container(
            height: MediaQuery.of(ctx).size.height * 0.72,
            padding: EdgeInsets.only(bottom: bottomInset),
            decoration: BoxDecoration(
              color: p.bgBase,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(22)),
            ),
            child: Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: p.textTertiary.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                  child: Row(
                    children: [
                      // 左上角：切换「输入并回车 / 仅输入」
                      CupertinoButton(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        onPressed: () {
                          SunbeamHaptics.selection();
                          setModalState(() => localEnter = !localEnter);
                          setState(() => _submitEnter = localEnter);
                        },
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              localEnter
                                  ? CupertinoIcons.return_icon
                                  : CupertinoIcons.text_cursor,
                              size: 16,
                              color: p.textPrimary,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              localEnter ? '输入并回车' : '仅输入',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: p.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      CupertinoButton(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        onPressed: () {
                          FocusManager.instance.primaryFocus?.unfocus();
                          Navigator.of(ctx).pop();
                        },
                        child: Text(
                          '完成',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 0.5, color: p.borderLight),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: TextField(
                      controller: editCtrl,
                      autofocus: true,
                      maxLines: null,
                      expands: true,
                      onTapOutside: (_) =>
                          FocusManager.instance.primaryFocus?.unfocus(),
                      style: TextStyle(
                        fontSize: 18,
                        height: 1.45,
                        color: p.textPrimary,
                      ),
                      decoration: InputDecoration(
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        hintText: widget.targetHint,
                        hintStyle: TextStyle(
                          fontSize: 18,
                          color: p.textTertiary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );

    final updated = editCtrl.text;
    editCtrl.dispose();
    if (!mounted) return;
    await _updateDraft(updated);
  }

  Future<void> _onTalkPressStart(double globalY) async {
    FocusManager.instance.primaryFocus?.unfocus();
    _pressDownAt = DateTime.now();
    _pressStartY = globalY;
    _cancelingVoice = false;
    _draftBeforeVoice = _draft.trim();
    SunbeamHaptics.medium();

    final voice = context.read<VoiceInputService>();
    final ok = await voice.startListening(
      onResult: (recognized, isFinal) {
        if (!mounted || _cancelingVoice) return;
        final merged = _draftBeforeVoice.isEmpty
            ? recognized
            : '$_draftBeforeVoice $recognized';
        setState(() => _draft = merged);
        unawaited(DraftHistoryStore.instance.setActiveDraft(merged));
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

  void _onTalkPressMove(double globalY) {
    final dy = globalY - _pressStartY;
    final nextCancel = dy < -44;
    if (nextCancel != _cancelingVoice) {
      SunbeamHaptics.selection();
      setState(() => _cancelingVoice = nextCancel);
    }
  }

  Future<void> _onTalkPressEnd() async {
    final heldMs = _pressDownAt == null
        ? 999
        : DateTime.now().difference(_pressDownAt!).inMilliseconds;
    _pressDownAt = null;
    final voice = context.read<VoiceInputService>();

    // Sharkode 逻辑：短按 (<280ms) 且当前无草稿，直接打开草稿编辑 Sheet 打字！
    if (heldMs < 280 && _draftBeforeVoice.isEmpty && !_cancelingVoice) {
      await voice.cancelListening();
      if (!mounted) return;
      await _updateDraft('');
      await _openDraftEditor();
      return;
    }

    if (_cancelingVoice) {
      await voice.cancelListening();
      if (!mounted) return;
      _cancelingVoice = false;
      await _updateDraft(_draftBeforeVoice);
      return;
    }

    await voice.stopListening();
    if (!mounted) return;
    final text = _draft.trim();
    if (text.isNotEmpty) {
      await context.read<DraftHistoryStore>().record(text, DraftEntryKind.voice);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    final voice = context.watch<VoiceInputService>();
    final bottomPad = MediaQuery.of(context).padding.bottom;

    // 形态 C：贴键盘 `PhoneInputBar`（自带左侧收起键盘按钮）
    if (widget.phoneInputActive) {
      return Container(
        height: 54 + (MediaQuery.of(context).viewInsets.bottom > 0 ? 0 : bottomPad),
        padding: EdgeInsets.fromLTRB(
          6,
          7,
          10,
          MediaQuery.of(context).viewInsets.bottom > 0 ? 7 : bottomPad + 7,
        ),
        decoration: BoxDecoration(
          color: p.bgBase,
          border: Border(top: BorderSide(color: p.borderLight, width: 0.5)),
        ),
        child: Row(
          children: [
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 40),
              onPressed: () {
                SunbeamHaptics.selection();
                FocusManager.instance.primaryFocus?.unfocus();
                widget.onClosePhoneInput();
              },
              child: Icon(
                CupertinoIcons.keyboard_chevron_compact_down,
                size: 22,
                color: p.textPrimary,
              ),
            ),
            Expanded(
              child: SizedBox(
                height: 40,
                child: CupertinoTextField(
                  controller: _phoneInputCtrl,
                  focusNode: _phoneFocusNode,
                  placeholder: widget.targetHint,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => unawaited(_sendPhoneBarText()),
                  onTapOutside: (_) =>
                      FocusManager.instance.primaryFocus?.unfocus(),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: p.bgSurface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: p.pillStroke, width: 0.75),
                  ),
                  style: TextStyle(color: p.textPrimary, fontSize: 15),
                  placeholderStyle:
                      TextStyle(color: p.textTertiary, fontSize: 14),
                ),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () => unawaited(_sendPhoneBarText()),
              child: Container(
                width: 34,
                height: 34,
                decoration: const BoxDecoration(
                  color: SunbeamColors.lacquer,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  CupertinoIcons.arrow_up,
                  size: 17,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      );
    }

    // 形态 A：Sharkode 标志性漆黑「按住说话」对讲胶囊 + 尖尾悬浮草稿气泡
    final hasDraft = _draft.trim().isNotEmpty;
    final capsuleBg =
        _cancelingVoice ? SunbeamColors.cancelRed : SunbeamColors.lacquer;

    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.bottomCenter,
      children: [
        // 按住说话时的底部三色呼吸光晕（RecordingHalo）
        if (voice.isListening)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 180,
            child: IgnorePointer(
              child: Container(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, 1.15),
                    radius: 1.05,
                    colors: _cancelingVoice
                        ? [
                            SunbeamColors.cancelRed.withValues(alpha: 0.42),
                            Colors.transparent,
                          ]
                        : [
                            const Color(0xFF38BDF8).withValues(alpha: 0.28),
                            const Color(0xFF818CF8).withValues(alpha: 0.16),
                            Colors.transparent,
                          ],
                  ),
                ),
              ),
            ),
          ),

        Padding(
          padding: EdgeInsets.fromLTRB(20, 6, 20, bottomPad + 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 悬浮尖尾草稿气泡 TranscriptBalloon
              if (hasDraft)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _TranscriptBalloon(
                    text: _draft,
                    onTap: () => unawaited(_openDraftEditor()),
                    onClear: () => unawaited(_clearDraft()),
                  ),
                ),

              // 漆黑对讲胶囊（有草稿时裂变为 [按住说话 | 编辑] + [发送]）
              SizedBox(
                height: 64,
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 64,
                        decoration: BoxDecoration(
                          color: capsuleBg,
                          borderRadius: BorderRadius.circular(32),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.26),
                            width: 1.1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.16),
                              blurRadius: 14,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onLongPressStart: (d) => unawaited(
                                  _onTalkPressStart(d.globalPosition.dy),
                                ),
                                onLongPressMoveUpdate: (d) =>
                                    _onTalkPressMove(d.globalPosition.dy),
                                onLongPressEnd: (_) =>
                                    unawaited(_onTalkPressEnd()),
                                onTap: () => unawaited(_openDraftEditor()),
                                child: Center(
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _WaveBars(active: voice.isListening),
                                      const SizedBox(width: 10),
                                      Text(
                                        _cancelingVoice
                                            ? '松开取消'
                                            : voice.isListening
                                                ? '正在听写…'
                                                : '按住说话',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 18.5,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: -0.2,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      _WaveBars(
                                        active: voice.isListening,
                                        mirrored: true,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            if (hasDraft) ...[
                              Container(
                                width: 1,
                                height: 24,
                                color: Colors.white.withValues(alpha: 0.22),
                              ),
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => unawaited(_openDraftEditor()),
                                child: const SizedBox(
                                  width: 58,
                                  height: 64,
                                  child: Icon(
                                    CupertinoIcons.pencil,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (hasDraft) ...[
                      const SizedBox(width: 14),
                      GestureDetector(
                        onTap: () => unawaited(_sendDraft()),
                        child: Container(
                          width: 82,
                          height: 64,
                          decoration: BoxDecoration(
                            color: SunbeamColors.lacquer,
                            borderRadius: BorderRadius.circular(32),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.26),
                              width: 1.1,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.16),
                                blurRadius: 14,
                                offset: const Offset(0, 5),
                              ),
                            ],
                          ),
                          child: const Icon(
                            CupertinoIcons.arrow_up,
                            color: Colors.white,
                            size: 24,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WaveBars extends StatelessWidget {
  final bool active;
  final bool mirrored;

  const _WaveBars({required this.active, this.mirrored = false});

  @override
  Widget build(BuildContext context) {
    final heights = active
        ? const [8.0, 15.0, 22.0, 12.0]
        : const [6.0, 11.0, 15.0, 9.0];
    final ordered = mirrored ? heights.reversed.toList() : heights;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < ordered.length; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            margin: const EdgeInsets.symmetric(horizontal: 1.5),
            width: 2.2,
            height: ordered[i],
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: active ? 0.95 : 0.45),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
      ],
    );
  }
}

/// 复刻 Sharkode `TranscriptBalloon`：带底边 7pt 尖尾的毛玻璃草稿气泡
class _TranscriptBalloon extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  final VoidCallback onClear;

  const _TranscriptBalloon({
    required this.text,
    required this.onTap,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: onTap,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(21),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
              child: Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 155),
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                decoration: BoxDecoration(
                  color: p.glassFill,
                  borderRadius: BorderRadius.circular(21),
                  border: Border.all(
                    color: p.textPrimary.withValues(alpha: 0.22),
                    width: 0.7,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 7,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        child: Text(
                          text,
                          style: TextStyle(
                            fontSize: 16,
                            height: 1.4,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                    ),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(36, 36),
                      onPressed: onClear,
                      child: Container(
                        width: 23,
                        height: 23,
                        decoration: BoxDecoration(
                          color: p.pillFill,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          CupertinoIcons.xmark,
                          size: 12,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        // 气泡底边 45% 处的 7pt 小尖尾
        Align(
          alignment: const Alignment(-0.1, 0),
          child: CustomPaint(
            size: const Size(14, 7),
            painter: _BalloonTailPainter(
              fillColor: p.glassFill,
              strokeColor: p.textPrimary.withValues(alpha: 0.22),
            ),
          ),
        ),
      ],
    );
  }
}

class _BalloonTailPainter extends CustomPainter {
  final Color fillColor;
  final Color strokeColor;

  const _BalloonTailPainter({
    required this.fillColor,
    required this.strokeColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width * 0.5, size.height)
      ..lineTo(size.width, 0)
      ..close();
    canvas.drawPath(path, Paint()..color = fillColor);
    canvas.drawLine(
      Offset.zero,
      Offset(size.width * 0.5, size.height),
      Paint()
        ..color = strokeColor
        ..strokeWidth = 0.7,
    );
    canvas.drawLine(
      Offset(size.width * 0.5, size.height),
      Offset(size.width, 0),
      Paint()
        ..color = strokeColor
        ..strokeWidth = 0.7,
    );
  }

  @override
  bool shouldRepaint(covariant _BalloonTailPainter oldDelegate) =>
      oldDelegate.fillColor != fillColor ||
      oldDelegate.strokeColor != strokeColor;
}
