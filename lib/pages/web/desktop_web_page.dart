import 'dart:async';
import 'package:dsh_remote/dsh_remote.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../data/account_service.dart';
import '../../theme/dsh_colors.dart';

class DesktopWebPage extends StatefulWidget {
  const DesktopWebPage({super.key});

  @override
  State<DesktopWebPage> createState() => _DesktopWebPageState();
}

class _DesktopWebPageState extends State<DesktopWebPage> {
  RemoteDshWeb? _web;
  WebViewController? _controller;
  Uri? _root;
  bool _loading = true;
  bool _ready = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_openTunnel());
    });
  }

  @override
  void dispose() {
    final web = _web;
    if (web != null) {
      unawaited(web.close().catchError((_) => false));
    }
    super.dispose();
  }

  bool _isAllowedUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return false;
    final root = _root;
    if (root == null) return false;
    return uri.origin == root.origin;
  }

  Future<void> _openTunnel() async {
    setState(() {
      _loading = true;
      _ready = false;
      _error = null;
    });

    final session = context.read<AccountService>().activeRemoteSession;
    if (session == null) {
      setState(() {
        _loading = false;
        _error = '尚未连接到远程主机，请先在设置中连接 Windows 桌面端。';
      });
      return;
    }

    final web = RemoteDshWeb(session);
    _web = web;
    if (!web.supported) {
      setState(() {
        _loading = false;
        _error = '当前桌面端暂不支持网页隧道（需要 ds-harness-remote 0.6.6+ 并已开启 DSH Web）。';
      });
      return;
    }

    RemoteDshWebGrant? grant;
    try {
      final controller = WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setBackgroundColor(DshColors.bgBase);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (req) => _isAllowedUrl(req.url)
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
          onPageFinished: (url) {
            if (!mounted) return;
            final uri = Uri.tryParse(url);
            if (uri != null && _isAllowedUrl(url) && uri.path == '/') {
              setState(() {
                _ready = true;
                _loading = false;
              });
            }
          },
          onWebResourceError: (err) {
            if (!mounted || err.isForMainFrame == false) return;
            setState(() {
              _loading = false;
              _error = '加载桌面端网页失败: ${err.description}';
            });
          },
        ),
      );

      grant = await web.open();
      if (!mounted) return;
      _root = grant.url;
      _controller = controller;

      final html = grant.takeExchangePage();
      await controller.loadHtmlString(
        html,
        baseUrl: grant.exchangeBase.toString(),
      );
      if (mounted) {
        setState(() => _loading = false);
      }
    } on RemoteDshWebException catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '打开网页版失败 (${e.code})，请确认桌面端 DSH Web 正在运行。';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '打开网页版失败: $e';
        });
      }
    } finally {
      grant?.discard();
    }
  }

  @override
  Widget build(BuildContext context) {
    final hostName = context.watch<AccountService>().connectedHost?.name;

    return Scaffold(
      backgroundColor: DshColors.bgBase,
      appBar: AppBar(
        backgroundColor: DshColors.bgBase,
        title: Text(hostName != null ? '$hostName · 桌面端网页版' : '桌面端网页版'),
        actions: [
          IconButton(
            onPressed: _openTunnel,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: '重新打开',
          ),
        ],
      ),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.language_rounded,
                      size: 48,
                      color: DshColors.textTertiary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: DshColors.textSecondary,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _openTunnel,
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            )
          : Stack(
              children: [
                if (_controller != null)
                  WebViewWidget(controller: _controller!),
                if (_loading || !_ready)
                  const ColoredBox(
                    color: DshColors.bgBase,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 12),
                          Text(
                            '正在建立桌面端 Web 加密隧道…',
                            style: TextStyle(
                              color: DshColors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
