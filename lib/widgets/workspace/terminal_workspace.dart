import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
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
        // 终端多标签栏
        Container(
          height: 42,
          color: p.bgSurface,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              Expanded(
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: sessions.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                  itemBuilder: (_, i) {
                    final s = sessions[i];
                    final selected = s.id == _activeSessionId;
                    return Center(
                      child: InputChip(
                        label: Text(s.title, style: const TextStyle(fontSize: 12)),
                        selected: selected,
                        selectedColor: p.accentSoft,
                        side: BorderSide(color: selected ? p.accent : p.border),
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => _selectSession(s.id),
                        onDeleted: () {
                          widget.client.closePty(s.id);
                          _terminals.remove(s.id);
                          if (_activeSessionId == s.id) {
                            _activeSessionId = null;
                            widget.onActiveSessionChanged?.call(null);
                          }
                          setState(() {});
                        },
                      ),
                    );
                  },
                ),
              ),
              IconButton(
                tooltip: '缩小字体',
                icon: const Icon(Icons.text_decrease_rounded, size: 18),
                onPressed: () =>
                    setState(() => _fontSize = (_fontSize - 1).clamp(9, 20)),
              ),
              IconButton(
                tooltip: '放大字体',
                icon: const Icon(Icons.text_increase_rounded, size: 18),
                onPressed: () =>
                    setState(() => _fontSize = (_fontSize + 1).clamp(9, 20)),
              ),
              IconButton(
                tooltip: '新建终端标签',
                icon: Icon(Icons.add_rounded, color: p.accent),
                onPressed: () {
                  SunbeamHaptics.light();
                  widget.client.createPty(shell: 'powershell.exe');
                },
              ),
            ],
          ),
        ),

        // 终端视图主体
        Expanded(
          child: _activeSessionId == null || sessions.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.terminal_rounded,
                          size: 44, color: p.textTertiary),
                      const SizedBox(height: 10),
                      Text(
                        '尚无打开的远端终端',
                        style: TextStyle(color: p.textSecondary),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: () =>
                            widget.client.createPty(shell: 'powershell.exe'),
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('新建 PowerShell 终端'),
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

        // 单手终端辅助键栏
        Container(
          height: 40,
          color: p.bgElevated,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _PtyKey('Esc', () => _sendSpecial('\x1b')),
              _PtyKey('Tab', () => _sendSpecial('\t')),
              _PtyKey(
                'Ctrl',
                () => setState(() => _ctrlArmed = !_ctrlArmed),
                active: _ctrlArmed,
              ),
              _PtyKey('Ctrl+C', () => _sendSpecial('\x03')),
              _PtyKey('↑', () => _sendSpecial('\x1b[A')),
              _PtyKey('↓', () => _sendSpecial('\x1b[B')),
              _PtyKey('←', () => _sendSpecial('\x1b[D')),
              _PtyKey('→', () => _sendSpecial('\x1b[C')),
              _PtyKey('Clear', () => _sendSpecial('clear\r')),
            ],
          ),
        ),
      ],
    );
  }
}

class _PtyKey extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final bool active;

  const _PtyKey(this.label, this.onTap, {this.active = false});

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
      child: Material(
        color: active ? p.accent : p.bgSurface,
        borderRadius: BorderRadius.circular(7),
        child: InkWell(
          borderRadius: BorderRadius.circular(7),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: active ? p.accent : p.border),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: active ? Colors.black : p.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
