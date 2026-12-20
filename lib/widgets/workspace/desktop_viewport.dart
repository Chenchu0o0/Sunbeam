import 'package:flutter/material.dart';
import '../../data/sunbeam_host_client.dart';
import '../../data/sunbeam_protocol.dart';
import '../../theme/sunbeam_colors.dart';
import '../../utils/haptics.dart';

class DesktopViewport extends StatefulWidget {
  final SunbeamHostClient client;

  const DesktopViewport({super.key, required this.client});

  @override
  State<DesktopViewport> createState() => _DesktopViewportState();
}

class _DesktopViewportState extends State<DesktopViewport> {
  bool _touchpadMode = false;
  bool _showHotkeys = true;
  final _transformController = TransformationController();

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  void _sendShortcut(int vk, {List<String> modifiers = const []}) {
    SunbeamHaptics.selection();
    widget.client.sendKey(vk: vk, modifiers: modifiers);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    final client = widget.client;
    final frame = client.latestFrame;
    final cursor = client.cursorPos;

    return Column(
      children: [
        // 顶部窗口快速切换栏
        Container(
          height: 44,
          color: p.bgSurface,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              Expanded(
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: client.windows.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                  itemBuilder: (_, i) {
                    final win = client.windows[i];
                    final selected = win.id == client.activeTarget;
                    return Center(
                      child: ChoiceChip(
                        label: Text(
                          win.isDesktop ? '全桌面' : win.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                        selected: selected,
                        onSelected: (_) {
                          SunbeamHaptics.selection();
                          client.startCapture(win.id);
                        },
                        selectedColor: p.accentSoft,
                        side: BorderSide(
                          color: selected ? p.accent : p.border,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    );
                  },
                ),
              ),
              IconButton(
                tooltip: '刷新窗口列表',
                icon: const Icon(Icons.refresh_rounded, size: 19),
                onPressed: client.refreshWindows,
              ),
              IconButton(
                tooltip: _touchpadMode ? '切换为直接点击' : '切换为虚拟触摸板',
                icon: Icon(
                  _touchpadMode ? Icons.touch_app_rounded : Icons.mouse_rounded,
                  size: 19,
                  color: _touchpadMode ? p.accent : p.textSecondary,
                ),
                onPressed: () {
                  SunbeamHaptics.selection();
                  setState(() => _touchpadMode = !_touchpadMode);
                },
              ),
            ],
          ),
        ),

        // 实时视窗画布
        Expanded(
          child: Container(
            color: Colors.black,
            width: double.infinity,
            child: frame == null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(strokeWidth: 2),
                        const SizedBox(height: 12),
                        Text(
                          '正在等待桌面画面帧…',
                          style: TextStyle(color: p.textSecondary, fontSize: 13),
                        ),
                      ],
                    ),
                  )
                : InteractiveViewer(
                    transformationController: _transformController,
                    maxScale: 5.0,
                    minScale: 1.0,
                    child: Center(
                      child: LayoutBuilder(
                        builder: (ctx, constraints) {
                          return GestureDetector(
                            onDoubleTap: () {
                              _transformController.value = Matrix4.identity();
                            },
                            onTapUp: _touchpadMode
                                ? null
                                : (details) {
                                    final nx = (details.localPosition.dx /
                                            constraints.maxWidth)
                                        .clamp(0.0, 1.0);
                                    final ny = (details.localPosition.dy /
                                            constraints.maxHeight)
                                        .clamp(0.0, 1.0);
                                    SunbeamHaptics.light();
                                    client.sendMouse(
                                      kind: 'click',
                                      nx: nx,
                                      ny: ny,
                                      button: 'left',
                                    );
                                  },
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Image.memory(
                                  frame,
                                  gaplessPlayback: true,
                                  fit: BoxFit.contain,
                                ),
                                if (cursor != null && _touchpadMode)
                                  Positioned(
                                    left: (cursor.nx * constraints.maxWidth)
                                        .clamp(0, constraints.maxWidth - 10),
                                    top: (cursor.ny * constraints.maxHeight)
                                        .clamp(0, constraints.maxHeight - 10),
                                    child: IgnorePointer(
                                      child: Container(
                                        width: 10,
                                        height: 10,
                                        decoration: BoxDecoration(
                                          color: SunbeamColors.amber,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: Colors.black,
                                            width: 1.5,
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
                    ),
                  ),
          ),
        ),

        // 虚拟触摸板区（按需展开）
        if (_touchpadMode)
          _VirtualTouchpad(
            onMoveRel: (dx, dy) =>
                client.sendMouse(kind: 'move_rel', dx: dx, dy: dy),
            onClick: (btn) {
              SunbeamHaptics.light();
              client.sendMouse(kind: 'click', button: btn);
            },
            onScroll: (delta) =>
                client.sendMouse(kind: 'wheel', delta: delta),
          ),

        // 悬浮快捷键条
        if (_showHotkeys)
          Container(
            height: 40,
            color: p.bgElevated,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _HotkeyChip('Esc', () => _sendShortcut(0x1B)),
                _HotkeyChip('Tab', () => _sendShortcut(0x09)),
                _HotkeyChip('Enter', () => _sendShortcut(0x0D)),
                _HotkeyChip('⌫', () => _sendShortcut(0x08)),
                _HotkeyChip(
                  'Ctrl+C',
                  () => _sendShortcut(0x43, modifiers: const ['ctrl']),
                ),
                _HotkeyChip(
                  'Ctrl+V',
                  () => _sendShortcut(0x56, modifiers: const ['ctrl']),
                ),
                _HotkeyChip(
                  'Ctrl+Z',
                  () => _sendShortcut(0x5A, modifiers: const ['ctrl']),
                ),
                _HotkeyChip('↑', () => _sendShortcut(0x26)),
                _HotkeyChip('↓', () => _sendShortcut(0x28)),
                _HotkeyChip('←', () => _sendShortcut(0x25)),
                _HotkeyChip('→', () => _sendShortcut(0x27)),
                IconButton(
                  tooltip: '隐藏快捷键栏',
                  icon: const Icon(Icons.keyboard_hide_rounded, size: 16),
                  onPressed: () => setState(() => _showHotkeys = false),
                ),
              ],
            ),
          )
        else
          Container(
            alignment: Alignment.centerRight,
            color: p.bgElevated,
            padding: const EdgeInsets.only(right: 8),
            height: 24,
            child: InkWell(
              onTap: () => setState(() => _showHotkeys = true),
              child: Text(
                '显示快捷键',
                style: TextStyle(fontSize: 11, color: p.accent),
              ),
            ),
          ),
      ],
    );
  }
}

class _HotkeyChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _HotkeyChip(this.label, this.onTap);

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
      child: Material(
        color: p.bgSurface,
        borderRadius: BorderRadius.circular(7),
        child: InkWell(
          borderRadius: BorderRadius.circular(7),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: p.border),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: p.textPrimary,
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

class _VirtualTouchpad extends StatelessWidget {
  final void Function(double dx, double dy) onMoveRel;
  final void Function(String button) onClick;
  final void Function(int delta) onScroll;

  const _VirtualTouchpad({
    required this.onMoveRel,
    required this.onClick,
    required this.onScroll,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    return Container(
      height: 150,
      decoration: BoxDecoration(
        color: p.bgSurface,
        border: Border(top: BorderSide(color: p.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onClick('left'),
              onPanUpdate: (d) => onMoveRel(d.delta.dx * 1.8, d.delta.dy * 1.8),
              child: Center(
                child: Text(
                  '虚拟触摸板\n单指移光标 · 轻点左键',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.textTertiary, fontSize: 12),
                ),
              ),
            ),
          ),
          VerticalDivider(width: 1, color: p.border),
          SizedBox(
            width: 72,
            child: Column(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => onScroll(180),
                    child: Center(
                      child: Icon(Icons.keyboard_arrow_up_rounded,
                          color: p.textSecondary),
                    ),
                  ),
                ),
                Divider(height: 1, color: p.border),
                Expanded(
                  child: InkWell(
                    onTap: () => onClick('right'),
                    child: Center(
                      child: Text(
                        '右键',
                        style: TextStyle(fontSize: 12, color: p.textSecondary),
                      ),
                    ),
                  ),
                ),
                Divider(height: 1, color: p.border),
                Expanded(
                  child: InkWell(
                    onTap: () => onScroll(-180),
                    child: Center(
                      child: Icon(Icons.keyboard_arrow_down_rounded,
                          color: p.textSecondary),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
