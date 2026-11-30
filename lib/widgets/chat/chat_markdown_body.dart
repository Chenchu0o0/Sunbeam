import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import '../../theme/dsh_colors.dart';
import '../../utils/haptics.dart';

class ChatMarkdownBody extends StatelessWidget {
  final String data;

  const ChatMarkdownBody({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final segments = _splitMarkdownFences(data);
    if (segments.length == 1 && segments.first is _TextSegment) {
      return _buildMarkdown(context, data);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < segments.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          switch (segments[i]) {
            _TextSegment(:final text) => _buildMarkdown(context, text),
            _CodeSegment(:final language, :final code) => _CodeBlockCard(
                language: language,
                code: code,
              ),
          },
        ],
      ],
    );
  }

  Widget _buildMarkdown(BuildContext context, String text) {
    final p = context.dsh;
    return MarkdownBody(
      data: text,
      selectable: true,
      styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
        p: TextStyle(
          color: p.textPrimary,
          fontSize: 14.5,
          height: 1.6,
        ),
        h1: TextStyle(
          color: p.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.bold,
        ),
        h2: TextStyle(
          color: p.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.bold,
        ),
        h3: TextStyle(
          color: p.textPrimary,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
        code: TextStyle(
          color: p.textPrimary,
          backgroundColor: p.bgElevated,
          fontFamily: 'monospace',
          fontSize: 12.5,
        ),
        blockquote: TextStyle(
          color: p.textSecondary,
          fontSize: 14,
        ),
        blockquoteDecoration: BoxDecoration(
          color: p.bgSidebar,
          borderRadius: BorderRadius.circular(8),
          border: Border(
            left: BorderSide(color: p.accent, width: 3),
          ),
        ),
        codeblockPadding: const EdgeInsets.all(12),
        codeblockDecoration: BoxDecoration(
          color: p.bgElevated,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: p.border),
        ),
      ),
    );
  }
}

class _CodeBlockCard extends StatefulWidget {
  final String language;
  final String code;

  const _CodeBlockCard({
    required this.language,
    required this.code,
  });

  @override
  State<_CodeBlockCard> createState() => _CodeBlockCardState();
}

class _CodeBlockCardState extends State<_CodeBlockCard> {
  bool _copied = false;
  Timer? _resetTimer;

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  Future<void> _copyCode() async {
    DshHaptics.light();
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    _resetTimer?.cancel();
    setState(() => _copied = true);
    _resetTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.dsh;
    final lang = widget.language.isEmpty ? 'code' : widget.language;

    return Container(
      decoration: BoxDecoration(
        color: p.bgSidebar,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
            decoration: BoxDecoration(
              color: p.bgElevated,
              border: Border(bottom: BorderSide(color: p.borderLight)),
            ),
            child: Row(
              children: [
                Text(
                  lang,
                  style: TextStyle(
                    color: p.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    fontFamily: 'monospace',
                  ),
                ),
                const Spacer(),
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: _copyCode,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _copied ? Icons.check_rounded : Icons.copy_rounded,
                          size: 13,
                          color: _copied
                              ? DshColors.toolSuccess
                              : p.textSecondary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _copied ? '已复制' : '复制',
                          style: TextStyle(
                            color: _copied
                                ? DshColors.toolSuccess
                                : p.textSecondary,
                            fontSize: 11,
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
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(12),
            child: SelectableText(
              widget.code,
              style: TextStyle(
                color: p.textPrimary,
                fontFamily: 'monospace',
                fontSize: 12.5,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

sealed class _MarkdownSegment {
  const _MarkdownSegment();
}

final class _TextSegment extends _MarkdownSegment {
  final String text;
  const _TextSegment(this.text);
}

final class _CodeSegment extends _MarkdownSegment {
  final String language;
  final String code;
  const _CodeSegment({required this.language, required this.code});
}

/// 线性扫描 ``` 代码围栏（兼容流式尚未闭合的尾部代码块），零回溯耗时
List<_MarkdownSegment> _splitMarkdownFences(String source) {
  final lines = source.split('\n');
  final segments = <_MarkdownSegment>[];
  final textBuf = <String>[];
  final codeBuf = <String>[];
  var inFence = false;
  var currentLang = '';

  void flushText() {
    if (textBuf.isEmpty) return;
    final joined = textBuf.join('\n').trim();
    textBuf.clear();
    if (joined.isNotEmpty) {
      segments.add(_TextSegment(joined));
    }
  }

  void flushCode() {
    segments.add(
      _CodeSegment(
        language: currentLang,
        code: codeBuf.join('\n'),
      ),
    );
    codeBuf.clear();
    currentLang = '';
  }

  for (final line in lines) {
    final trimmedLeft = line.trimLeft();
    if (trimmedLeft.startsWith('```')) {
      final afterFence = trimmedLeft.substring(3).trim();
      if (!inFence) {
        flushText();
        inFence = true;
        currentLang = afterFence.split(RegExp(r'\s+')).first;
      } else {
        inFence = false;
        flushCode();
      }
      continue;
    }
    if (inFence) {
      codeBuf.add(line);
    } else {
      textBuf.add(line);
    }
  }

  if (inFence) {
    flushCode();
  } else {
    flushText();
  }

  if (segments.isEmpty) {
    segments.add(_TextSegment(source));
  }
  return segments;
}
