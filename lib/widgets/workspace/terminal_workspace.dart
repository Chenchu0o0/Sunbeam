import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:xterm/xterm.dart';
import '../../data/sunbeam_host_client.dart';
import '../../theme/sunbeam_colors.dart';
import '../../utils/haptics.dart';

class TerminalWorkspace extends StatefulWidget {
  final SunbeamHostClient client;
  final void Function(int? sessionId)? onActiveSessionChanged;

  const TerminalWorkspace({
    super.key,
    required this.client,
    this.onActiveSessionChanged,
  });

  @override
  State<TerminalWorkspace> createState() => _TerminalWorkspaceState();
}

class _TerminalWorkspaceState extends State<TerminalWorkspace> {
  final Map<int, Terminal> _terminals = {};
  StreamSubscription<({int sessionId, Uint8List bytes})>? _ptySub;
  int? _activeSessionId;
  bool _ctrlArmed = false;
  double _fontSize = 12.5;

  @override
  void initState() {
    super.initState();
    _bindClient();
  }

  @override
  void didUpdateWidget(covariant TerminalWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.client != widget.client) {
      unawaited(_ptySub?.cancel());
      _terminals.clear();
      _activeSessionId = null;
      _bindClient();
    }
  }

  void _bindClient() {
    _ptySub = widget.client.ptyOutput.listen((event) {
      final term = _ensureTerminal(event.sessionId);
      term.write(utf8.decode(event.bytes, allowMalformed: true));
    });
    if (widget.client.ptySessions.isNotEmpty) {
      _selectSession(widget.client.ptySessions.first.id);
    }
  }

  Terminal _ensureTerminal(int sessionId) {
    return _terminals.putIfAbsent(sessionId, () {
      final term = Terminal(maxLines: 3000);
      term.onOutput = (data) {
        widget.client.sendPtyInput(sessionId, data);
      };
      term.onResize = (w, h, pw, ph) {
        widget.client.resizePty(sessionId, w, h);
      };
      return term;
    });
  }

  void _selectSession(int sessionId) {
    _activeSessionId = sessionId;
    _ensureTerminal(sessionId);
    widget.client.subscribePty(sessionId);
    widget.onActiveSessionChanged?.call(sessionId);
    if (mounted) setState(() {});
  }

  void _sendSpecial(String seq) {
    final id = _activeSessionId;
    if (id == null) return;
    SunbeamHaptics.selection();
    if (_ctrlArmed && seq.length == 1) {
      final code = seq.toUpperCase().codeUnitAt(0) - 64;
      if (code >= 1 && code <= 26) {
        widget.client.sendPtyInput(id, String.fromCharCode(code));
      }
      setState(() => _ctrlArmed = false);
      return;
    }
    widget.client.sendPtyInput(id, seq);
  }

  @override
  void dispose() {
    unawaited(_ptySub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    final sessions = widget.client.ptySessions;

    if (_activeSessionId == null && sessions.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _activeSessionId == null && sessions.isNotEmpty) {
          _selectSession(sessions.first.id);
        }
      });
    }

    return Column(
      children: [
        // 极简黑白终端标签栏
        Container(
          height: 42,
          decoration: BoxDecoration(
            color: p.bgSurface,
            border: Border(bottom: BorderSide(color: p.borderLight, width: 0.5)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              Expanded(
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: sessions.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (_, i) {
                    final s = sessions[i];
                    final selected = s.id == _activeSessionId;
                    return Center(
                      child: GestureDetector(
                        onTap: () => _selectSession(s.id),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: selected ? p.accent : p.bgBase,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                s.title,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: selected
                                      ? p.accentForeground
                                      : p.textSecondary,
                                ),
                              ),
                              const SizedBox(width: 6),
                              GestureDetector(
                                onTap: () {
                                  widget.client.closePty(s.id);
                                  _terminals.remove(s.id);
                                  if (_activeSessionId == s.id) {
                                    _activeSessionId = null;
                                    widget.onActiveSessionChanged?.call(null);
                                  }
                                  setState(() {});
                                },
                                child: Icon(
                                  CupertinoIcons.xmark,
                                  size: 11,
                                  color: selected
                                      ? p.accentForeground.withValues(alpha: 0.7)
                                      : p.textTertiary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: const Size(28, 28),
                onPressed: () =>
                    setState(() => _fontSize = (_fontSize - 1).clamp(9, 20)),
                child: Text(
                  'A-',
                  style: TextStyle(fontSize: 12, color: p.textSecondary),
                ),
              ),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: const Size(28, 28),
                onPressed: () =>
                    setState(() => _fontSize = (_fontSize + 1).clamp(9, 20)),
                child: Text(
                  'A+',
                  style: TextStyle(fontSize: 12, color: p.textSecondary),
                ),
              ),
              CupertinoButton(
                padding: const EdgeInsets.only(left: 4),
                minimumSize: const Size(30, 30),
                onPressed: () {
                  SunbeamHaptics.light();
                  widget.client.createPty(shell: 'powershell.exe');
                },
                child: Icon(
                  CupertinoIcons.plus,
                  size: 19,
                  color: p.textPrimary,
                ),
              ),
            ],
          ),
        ),

        // 终端视图主体
        Expanded(
          child: Container(
            color: Colors.black,
            child: _activeSessionId == null || sessions.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          CupertinoIcons.chevron_left_slash_chevron_right,
                          size: 38,
                          color: Colors.white.withValues(alpha: 0.4),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          '尚无打开的远端终端',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.black,
                          ),
                          onPressed: () =>
                              widget.client.createPty(shell: 'powershell.exe'),
                          icon: const Icon(CupertinoIcons.plus, size: 17),
                          label: const Text('新建终端'),
                        ),
                      ],
                    ),
                  )
                : TerminalView(
                    _ensureTerminal(_activeSessionId!),
                    textStyle: TerminalStyle(fontSize: _fontSize),
                    autofocus: false,
                  ),
          ),
        ),

        // 苹果键帽风格单手辅助键栏
        Container(
          height: 44,
          decoration: BoxDecoration(
            color: p.bgBase,
            border: Border(top: BorderSide(color: p.borderLight, width: 0.5)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _PtyKeycap('Esc', () => _sendSpecial('\x1b')),
              _PtyKeycap('Tab', () => _sendSpecial('\t')),
              _PtyKeycap(
                'Ctrl',
                () => setState(() => _ctrlArmed = !_ctrlArmed),
                active: _ctrlArmed,
              ),
              _PtyKeycap('Ctrl+C', () => _sendSpecial('\x03')),
              _PtyKeycap('↑', () => _sendSpecial('\x1b[A')),
              _PtyKeycap('↓', () => _sendSpecial('\x1b[B')),
              _PtyKeycap('←', () => _sendSpecial('\x1b[D')),
              _PtyKeycap('→', () => _sendSpecial('\x1b[C')),
              _PtyKeycap('Clear', () => _sendSpecial('clear\r')),
            ],
          ),
        ),
      ],
    );
  }
}

class _PtyKeycap extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final bool active;

  const _PtyKeycap(this.label, this.onTap, {this.active = false});

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? p.accent : p.bgSurface,
            borderRadius: BorderRadius.circular(8),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: p.isDark ? 0.35 : 0.12),
                offset: const Offset(0, 1),
                blurRadius: 0,
              ),
            ],
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active ? p.accentForeground : p.textPrimary,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
