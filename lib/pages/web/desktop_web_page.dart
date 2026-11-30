import 'dart:async';
import 'package:dsh_remote/dsh_remote.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../data/account_service.dart';
import '../../theme/dsh_colors.dart';
import '../../utils/haptics.dart';

class DesktopWebPage extends StatefulWidget {
  const DesktopWebPage({super.key});

  @override
  State<DesktopWebPage> createState() => _DesktopWebPageState();
}

class _DesktopWebPageState extends State<DesktopWebPage> {
  RemoteDshWeb? _web;
  WebViewController? _controller;
  Uri? _root;
  Timer? _readyTimeout;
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
    _readyTimeout?.cancel();
    _readyTimeout = null;
    final web = _web;
    if (web != null) {
      unawaited(web.close().catchError((_) => false));
    }
    super.dispose();
  }

  bool _isAllowedUrl(String rawUrl) {
    if (rawUrl == 'about:blank') return true;
    final uri = Uri.tryParse(rawUrl);
    final root = _root;
    if (uri == null || root == null) return false;
    return uri.origin == root.origin;
  }

  bool _isLandingUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    final root = _root;
    if (uri == null || root == null) return false;
    if (uri.origin != root.origin) return false;
    return uri.path != '/__remote/session-bootstrap' &&
        uri.path != '/__remote/session';
  }

  String _friendlyError(String code) {
    return switch (code) {
      'FEATURE_NOT_SUPPORTED' =>
        '当前桌面端不支持远程网页模式，请确认 ds-harness-remote 为 0.6.6+ 且已启动 dsh web 服务。',
      'CONNECTION_NOT_FOUND' => '远程连接已断开，请返回检查主机连接状态后重试。',
      'UNTRUSTED_WEB_URL' => '隧道域名未在可信列表中，无法加载网页。',
      'GRANT_EXPIRED' => '一次性访问凭据已过期，请点击重试重新获取。',
      _ => '无法访问桌面端网页版 ($code)，请确认电脑端 DSH Web 服务正在运行。',
    };
  }

  Future<void> _openTunnel() async {
    _readyTimeout?.cancel();
    setState(() {
      _loading = true;
      _ready = false;
      _error = null;
    });

    final previous = _web;
    if (previous != null) {
      _web = null;
      unawaited(previous.close().catchError((_) => false));
    }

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
        _error = _friendlyError('FEATURE_NOT_SUPPORTED');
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
            if (_isLandingUrl(url)) {
              _readyTimeout?.cancel();
              setState(() {
                _ready = true;
                _loading = false;
              });
            }
          },
          onWebResourceError: (err) {
            if (!mounted || err.isForMainFrame == false) return;
            _readyTimeout?.cancel();
            setState(() {
              _loading = false;
              _error = '加载桌面端网页失败: ${err.description}';
            });
          },
          onHttpError: (err) {
            final status = err.response?.statusCode ?? 0;
            if (!mounted || status < 400) return;
            _readyTimeout?.cancel();
            setState(() {
              _loading = false;
              _error = '桌面端网页返回 HTTP $status，请确认电脑端 DSH Web 服务正常。';
            });
          },
        ),
      );

      grant = await web.open();
      if (!mounted) return;
      _root = grant.url;
      _controller = controller;

      _readyTimeout = Timer(const Duration(seconds: 25), () {
        if (!mounted || _ready) return;
        setState(() {
          _loading = false;
          _error = '连接桌面端网页超时，请检查手机网络与电脑端 DSH Web 状态后重试。';
        });
      });

      final html = grant.takeExchangePage();
      await controller.loadHtmlString(
        html,
        baseUrl: grant.exchangeBase.toString(),
      );
      if (mounted) {
        setState(() => _loading = false);
      }
    } on RemoteDshWebException catch (e) {
      _readyTimeout?.cancel();
      if (mounted) {
        setState(() {
          _loading = false;
          _error = _friendlyError(e.code);
        });
      }
    } on RemoteRpcException catch (e) {
      _readyTimeout?.cancel();
      if (mounted) {
        setState(() {
          _loading = false;
          _error = _friendlyError(e.code);
        });
      }
    } catch (e) {
      _readyTimeout?.cancel();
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
            onPressed: () {
              DshHaptics.light();
              unawaited(_openTunnel());
            },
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
                      onPressed: () {
                        DshHaptics.light();
                        unawaited(_openTunnel());
                      },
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
