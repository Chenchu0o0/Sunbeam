import 'package:dsh_remote/dsh_remote.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../data/account_service.dart';
import '../../theme/dsh_colors.dart';
import '../../utils/haptics.dart';

class RemoteHostsTab extends StatefulWidget {
  const RemoteHostsTab({super.key});

  @override
  State<RemoteHostsTab> createState() => _RemoteHostsTabState();
}

class _RemoteHostsTabState extends State<RemoteHostsTab> {
  Future<List<RemoteHost>>? _hostsFuture;
  String? _connectingHostId;
  bool _showHiddenHosts = false;

  bool _showPasswordLogin = false;
  bool _showServerInput = false;
  bool _isLoggingIn = false;
  bool _obscurePassword = true;
  String? _loginError;
  final _serverController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _emailController.addListener(_onFieldChanged);
    _passwordController.addListener(_onFieldChanged);
    _refreshIfLoggedIn();
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _emailController.removeListener(_onFieldChanged);
    _passwordController.removeListener(_onFieldChanged);
    _serverController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _refreshIfLoggedIn() {
    final account = context.read<AccountService>();
    if (account.isLoggedIn) {
      setState(() {
        _hostsFuture = account.listHosts();
      });
    } else {
      setState(() {
        _hostsFuture = null;
      });
    }
  }

  Future<void> _submitPasswordLogin() async {
    if (_isLoggingIn) return;
    DshHaptics.light();
    setState(() {
      _isLoggingIn = true;
      _loginError = null;
    });
    try {
      await context.read<AccountService>().loginWithPassword(
            email: _emailController.text.trim(),
            password: _passwordController.text,
            serverUrl: _showServerInput ? _serverController.text.trim() : null,
          );
      if (!mounted) return;
      DshHaptics.medium();
      _passwordController.clear();
      _refreshIfLoggedIn();
    } on RemoteConnectException catch (e) {
      if (mounted) {
        setState(() => _loginError = '登录失败 (${e.code}): ${e.failure.message}');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loginError = '登录失败: $e');
      }
    } finally {
      if (mounted) setState(() => _isLoggingIn = false);
    }
  }

  Future<void> _openQrPairing({String? manualCode}) async {
    DshHaptics.selection();
    await context.push(
      '/qr-pairing',
      extra: manualCode == null ? null : {'manualCode': manualCode},
    );
    if (mounted) _refreshIfLoggedIn();
  }

  Future<void> _openManualPairDialog() async {
    DshHaptics.selection();
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final p = ctx.dsh;
        return AlertDialog(
          title: const Text('粘贴配对链接'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '输入或粘贴 Windows 桌面端 DSH Remote 提供的配对链接或配对码：',
                style: TextStyle(color: p.textSecondary, fontSize: 12.5),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                maxLines: 3,
                minLines: 2,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: 'https://... 或 dsh-pair://...',
                  suffixIcon: IconButton(
                    tooltip: '从剪贴板粘贴',
                    icon: const Icon(Icons.content_paste_rounded, size: 18),
                    onPressed: () async {
                      final data =
                          await Clipboard.getData(Clipboard.kTextPlain);
                      final text = data?.text?.trim();
                      if (text != null && text.isNotEmpty) {
                        DshHaptics.light();
                        controller.text = text;
                      }
                    },
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
              child: const Text('开始配对'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (!mounted || code == null || code.isEmpty) return;
    await _openQrPairing(manualCode: code);
  }

  Future<bool> _confirmNewHostDialog(RemoteHost host) async {
    if (!mounted) return false;
    final fingerprint = host.fingerprint ?? '未知指纹';
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final p = ctx.dsh;
        return AlertDialog(
          title: const Text('信任这台主机？'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '首次连接主机「${host.name}」，请核对桌面端显示的指纹：',
                style: TextStyle(
                  color: p.textSecondary,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.bgElevated,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: p.border),
                ),
                child: SelectableText(
                  fingerprint,
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 12,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('信任并连接'),
            ),
          ],
        );
      },
    );
    return confirmed ?? false;
  }

  Future<void> _connectHost(RemoteHost host) async {
    if (_connectingHostId != null) return;
    DshHaptics.light();
    final account = context.read<AccountService>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _connectingHostId = host.id);

    try {
      await account.connectHost(
        host,
        confirmNewHost: _confirmNewHostDialog,
      );
      if (!mounted) return;
      DshHaptics.medium();
      messenger.showSnackBar(
        SnackBar(content: Text('已连接到 ${account.displayNameForHost(host)}')),
      );
      context.go('/');
    } on RemoteConnectException catch (e) {
      if (!mounted) return;
      if (e.code == 'PEER_IDENTITY_MISMATCH') {
        await _handleKeyChanged(host);
      } else {
        messenger.showSnackBar(
          SnackBar(content: Text('连接失败 (${e.code}): ${e.failure.message}')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('连接失败: $e')));
    } finally {
      if (mounted) setState(() => _connectingHostId = null);
    }
  }

  Future<void> _handleKeyChanged(RemoteHost host) async {
    final reset = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('主机密钥已变更'),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            '主机「${host.name}」的身份公钥与之前记录不一致。如果确认桌面端已重置，请清除旧信任后再连接。',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('忘记旧密钥'),
          ),
        ],
      ),
    );
    if (reset == true && mounted) {
      await context.read<AccountService>().forgetHost(host.id);
      _refreshIfLoggedIn();
    }
  }

  Future<void> _editHostAlias(RemoteHost host) async {
    final account = context.read<AccountService>();
    final controller = TextEditingController(
      text: account.aliasForHost(host.id) ?? '',
    );
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final p = ctx.dsh;
        return AlertDialog(
          title: const Text('修改主机备注名'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '原主机名称：${host.name.isEmpty ? '未命名主机' : host.name}',
                style: TextStyle(color: p.textSecondary, fontSize: 12),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '备注名称',
                  hintText: '例如 家里电脑 / 办公室工作站（留空恢复原名）',
                ),
              ),
            ],
          ),
          actions: [
            if ((account.aliasForHost(host.id) ?? '').isNotEmpty)
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(''),
                child: const Text('恢复原名'),
              ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
              child: const Text('保存'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (result == null || !mounted) return;
    await account.setHostAlias(host.id, result);
    DshHaptics.light();
  }

  Future<void> _showHostDetails(RemoteHost host) async {
    final account = context.read<AccountService>();
    final displayName = account.displayNameForHost(host);
    final fingerprint = host.fingerprint ?? '未获取';
    final trustLabel = switch (host.trust) {
      RemoteHostTrust.pinned => '已信任（公钥已固定）',
      RemoteHostTrust.keyChanged => '密钥已变更',
      RemoteHostTrust.unpinned => '未固定',
      RemoteHostTrust.unknown => '未知',
    };

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final p = ctx.dsh;
        return AlertDialog(
          title: Text(displayName),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DetailRow(label: '原主机名', value: host.name.isEmpty ? '未命名' : host.name),
              _DetailRow(label: '主机 ID', value: host.id),
              _DetailRow(label: '系统平台', value: host.platform),
              _DetailRow(
                label: 'DSH 版本',
                value: (host.harnessVersion ?? '').isNotEmpty
                    ? host.harnessVersion!
                    : '未知',
              ),
              _DetailRow(label: '在线状态', value: host.online ? '在线' : '离线'),
              _DetailRow(label: '信任状态', value: trustLabel),
              const SizedBox(height: 10),
              Text(
                '身份公钥指纹',
                style: TextStyle(color: p.textSecondary, fontSize: 11.5),
              ),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.bgElevated,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: p.border),
                ),
                child: SelectableText(
                  fingerprint,
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 11.5,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ],
          ),
          actions: [
            if (host.fingerprint != null)
              TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: fingerprint));
                  DshHaptics.light();
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      const SnackBar(content: Text('已复制公钥指纹')),
                    );
                  }
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('复制指纹'),
              ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('关闭'),
            ),
          ],
        );
      },
    );
  }

  Future<bool> _confirmAndRemoveHost(RemoteHost host) async {
    final account = context.read<AccountService>();
    final displayName = account.displayNameForHost(host);
    DshHaptics.medium();

    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('移除这台主机？'),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            '将断开「$displayName」的连接、清除本地信任密钥，并从当前列表隐藏。你之后可随时在底部「已移除主机」恢复或重新扫码配对。',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('移除主机'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return false;

    await account.removeHostLocally(host.id);
    if (!mounted) return false;
    DshHaptics.light();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已移除主机「$displayName」')),
    );
    _refreshIfLoggedIn();
    return true;
  }

  Future<void> _openHostActions(RemoteHost host) async {
    DshHaptics.selection();
    final account = context.read<AccountService>();
    final isCurrent = account.connectedHost?.id == host.id;
    final isPreferred = account.preferredHostId == host.id;
    final displayName = account.displayNameForHost(host);

    final action = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(displayName),
        message: Text(
          '${host.platform} · ${host.online ? '在线' : '离线'}${(host.harnessVersion ?? '').isNotEmpty ? ' · DSH ${host.harnessVersion}' : ''}',
        ),
        actions: [
          if (isCurrent)
            CupertinoActionSheetAction(
              onPressed: () => Navigator.of(ctx).pop('disconnect'),
              child: const Text('断开当前连接'),
            )
          else if (host.online)
            CupertinoActionSheetAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(ctx).pop('connect'),
              child: const Text('连接这台主机'),
            ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.of(ctx).pop('rename'),
            child: const Text('修改备注名'),
          ),
          if (!isPreferred)
            CupertinoActionSheetAction(
              onPressed: () => Navigator.of(ctx).pop('prefer'),
              child: const Text('设为默认启动主机'),
            ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.of(ctx).pop('details'),
            child: const Text('查看详情与公钥指纹'),
          ),
          if (host.trust == RemoteHostTrust.pinned ||
              host.trust == RemoteHostTrust.keyChanged)
            CupertinoActionSheetAction(
              onPressed: () => Navigator.of(ctx).pop('forget'),
              child: const Text('重置信任密钥'),
            ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(ctx).pop('remove'),
            child: const Text('从列表移除主机'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('取消'),
        ),
      ),
    );

    if (!mounted || action == null) return;
    switch (action) {
      case 'connect':
        await _connectHost(host);
      case 'disconnect':
        await account.disconnectHost();
        if (mounted) {
          DshHaptics.light();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('已断开与「$displayName」的连接')),
          );
        }
      case 'rename':
        await _editHostAlias(host);
      case 'prefer':
        await account.setPreferredHost(host.id);
        if (mounted) {
          DshHaptics.light();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('已将「$displayName」设为默认启动主机')),
          );
        }
      case 'details':
        await _showHostDetails(host);
      case 'forget':
        await account.forgetHost(host.id);
        if (mounted) {
          DshHaptics.light();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('已清除「$displayName」的本地信任指纹')),
          );
          _refreshIfLoggedIn();
        }
      case 'remove':
        await _confirmAndRemoveHost(host);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.dsh;
    final account = context.watch<AccountService>();

    if (!account.isLoggedIn) {
      return _buildUnauthenticatedView(p);
    }

    return RefreshIndicator(
      onRefresh: () async {
        _refreshIfLoggedIn();
        await (_hostsFuture ?? Future<void>.value());
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: p.bgBase,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: p.accentSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.qr_code_scanner_rounded,
                        color: p.accent,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '新增桌面端主机',
                            style: TextStyle(
                              color: p.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '扫码绑定新电脑，或粘贴桌面端配对链接',
                            style: TextStyle(
                              color: p.textSecondary,
                              fontSize: 12,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _openManualPairDialog,
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          minimumSize: const Size(0, 36),
                        ),
                        icon: const Icon(Icons.link_rounded, size: 17),
                        label: const Text(
                          '粘贴链接',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => _openQrPairing(),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          minimumSize: const Size(0, 36),
                        ),
                        icon: const Icon(Icons.qr_code_scanner_rounded, size: 17),
                        label: const Text(
                          '扫码配对',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(
                  '已配对主机（左滑或点右侧可管理）',
                  style: TextStyle(
                    color: p.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                onPressed: () {
                  DshHaptics.light();
                  _refreshIfLoggedIn();
                },
                icon: Icon(
                  Icons.refresh_rounded,
                  size: 18,
                  color: p.textSecondary,
                ),
                tooltip: '刷新列表',
              ),
            ],
          ),
          const SizedBox(height: 6),
          FutureBuilder<List<RemoteHost>>(
            future: _hostsFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError) {
                return Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: p.bgBase,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: p.border),
                  ),
                  child: Column(
                    children: [
                      Text(
                        '加载失败: ${snapshot.error}',
                        style: const TextStyle(
                          color: DshColors.toolError,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: _refreshIfLoggedIn,
                        child: const Text('重试'),
                      ),
                    ],
                  ),
                );
              }

              final allHosts = snapshot.data ?? const <RemoteHost>[];
              final visibleHosts = allHosts
                  .where((h) => !account.isHostHidden(h.id))
                  .toList(growable: false);
              final hiddenHosts = allHosts
                  .where((h) => account.isHostHidden(h.id))
                  .toList(growable: false);

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (visibleHosts.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(28),
                      decoration: BoxDecoration(
                        color: p.bgBase,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: p.border),
                      ),
                      child: Text(
                        '当前没有显示中的已配对主机，可点击上方「扫码配对」或「粘贴链接」绑定电脑。',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: p.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    )
                  else
                    for (final host in visibleHosts) ...[
                      Dismissible(
                        key: ValueKey('host_${host.id}'),
                        direction: DismissDirection.endToStart,
                        confirmDismiss: (_) => _confirmAndRemoveHost(host),
                        background: Container(
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          decoration: BoxDecoration(
                            color: DshColors.toolError.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.delete_outline_rounded,
                                color: DshColors.toolError,
                                size: 20,
                              ),
                              SizedBox(width: 4),
                              Text(
                                '移除',
                                style: TextStyle(
                                  color: DshColors.toolError,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        child: _HostTile(
                          host: host,
                          displayName: account.displayNameForHost(host),
                          hasAlias:
                              (account.aliasForHost(host.id) ?? '').isNotEmpty,
                          isCurrent: account.connectedHost?.id == host.id,
                          isPreferred: account.preferredHostId == host.id,
                          isConnecting: _connectingHostId == host.id,
                          onTap: () {
                            if (account.connectedHost?.id == host.id ||
                                !host.online) {
                              _openHostActions(host);
                            } else {
                              _connectHost(host);
                            }
                          },
                          onMore: () => _openHostActions(host),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                  if (hiddenHosts.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        DshHaptics.selection();
                        setState(() => _showHiddenHosts = !_showHiddenHosts);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              _showHiddenHosts
                                  ? Icons.keyboard_arrow_down_rounded
                                  : Icons.keyboard_arrow_right_rounded,
                              size: 18,
                              color: p.textSecondary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '已移除主机 (${hiddenHosts.length})',
                              style: TextStyle(
                                color: p.textSecondary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_showHiddenHosts)
                      for (final host in hiddenHosts) ...[
                        Container(
                          margin: const EdgeInsets.only(top: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: p.bgBase,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: p.border),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      account.displayNameForHost(host),
                                      style: TextStyle(
                                        color: p.textPrimary,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${host.platform} · ${host.online ? '在线' : '离线'}',
                                      style: TextStyle(
                                        color: p.textTertiary,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              OutlinedButton(
                                onPressed: () async {
                                  DshHaptics.light();
                                  await account.restoreHiddenHost(host.id);
                                },
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  minimumSize: const Size(0, 30),
                                ),
                                child: const Text(
                                  '恢复',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildUnauthenticatedView(DshPalette p) {
    final canSubmit = !_isLoggingIn &&
        _emailController.text.trim().isNotEmpty &&
        _passwordController.text.isNotEmpty;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: p.bgBase,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(
                Icons.devices_rounded,
                size: 40,
                color: p.accent,
              ),
              const SizedBox(height: 12),
              Text(
                '连接你的 Windows 桌面端',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: p.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '扫描桌面端 DSH Remote 插件生成的配对二维码，或粘贴配对链接同步主机列表。',
                textAlign: TextAlign.center,
                style: TextStyle(color: p.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: () => _openQrPairing(),
                icon: const Icon(Icons.qr_code_scanner_rounded),
                label: const Text('扫描桌面端配对码'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _openManualPairDialog,
                icon: const Icon(Icons.link_rounded, size: 18),
                label: const Text('手动粘贴配对链接'),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: () =>
                    setState(() => _showPasswordLogin = !_showPasswordLogin),
                child: Text(
                  _showPasswordLogin ? '收起账号密码登录' : '使用账号密码登录',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
              if (_showPasswordLogin) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _emailController,
                  enabled: !_isLoggingIn,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: '账号 / 邮箱',
                    hintText: '输入 DSH Remote 账号',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _passwordController,
                  enabled: !_isLoggingIn,
                  obscureText: _obscurePassword,
                  decoration: InputDecoration(
                    labelText: '密码',
                    hintText: '输入账号密码',
                    suffixIcon: IconButton(
                      onPressed: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 18,
                      ),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () =>
                        setState(() => _showServerInput = !_showServerInput),
                    child: Text(
                      _showServerInput ? '隐藏自定义服务器' : '自托管服务器地址（可选）',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
                if (_showServerInput) ...[
                  TextField(
                    controller: _serverController,
                    enabled: !_isLoggingIn,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: '服务器地址',
                      hintText: 'https://your-remote-server.example',
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (_loginError != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _loginError!,
                    style: const TextStyle(
                      color: DshColors.toolError,
                      fontSize: 12,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: canSubmit ? _submitPasswordLogin : null,
                  child: _isLoggingIn
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('登录'),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _HostTile extends StatelessWidget {
  final RemoteHost host;
  final String displayName;
  final bool hasAlias;
  final bool isCurrent;
  final bool isPreferred;
  final bool isConnecting;
  final VoidCallback onTap;
  final VoidCallback onMore;

  const _HostTile({
    required this.host,
    required this.displayName,
    required this.hasAlias,
    required this.isCurrent,
    required this.isPreferred,
    required this.isConnecting,
    required this.onTap,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.dsh;
    final online = host.online;
    final lower = host.platform.toLowerCase();
    final IconData icon;
    if (lower.contains('win')) {
      icon = Icons.window_rounded;
    } else if (lower.contains('darwin') || lower.contains('mac')) {
      icon = Icons.laptop_mac_rounded;
    } else {
      icon = Icons.computer_rounded;
    }

    final (trustColor, trustLabel) = switch (host.trust) {
      RemoteHostTrust.pinned => (DshColors.toolSuccess, '已信任'),
      RemoteHostTrust.keyChanged => (DshColors.toolError, '密钥变更'),
      RemoteHostTrust.unpinned => (DshColors.toolWarning, '未固定'),
      RemoteHostTrust.unknown => (p.textSecondary, '未知'),
    };

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: isConnecting ? null : onTap,
      onLongPress: isConnecting ? null : onMore,
      child: AnimatedOpacity(
        opacity: online || isCurrent ? 1.0 : 0.65,
        duration: const Duration(milliseconds: 150),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 13, 8, 13),
          decoration: BoxDecoration(
            color: p.bgBase,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isCurrent ? p.accent : p.border,
              width: isCurrent ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: isCurrent ? p.accentSoft : p.bgElevated,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: p.accent, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            displayName,
                            style: TextStyle(
                              color: p.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (isPreferred) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: p.accentSoft,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              '默认',
                              style: TextStyle(
                                color: p.accent,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: trustColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            trustLabel,
                            style: TextStyle(
                              color: trustColor,
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: online
                                ? DshColors.toolSuccess
                                : p.textTertiary,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          isCurrent
                              ? '当前已连接'
                              : (online ? '在线' : '离线'),
                          style: TextStyle(
                            color: isCurrent ? p.accent : p.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        if (hasAlias && host.name.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              host.name,
                              style: TextStyle(
                                color: p.textTertiary,
                                fontSize: 11,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                        if ((host.harnessVersion ?? '').isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Text(
                            'DSH ${host.harnessVersion}',
                            style: TextStyle(
                              color: p.textTertiary,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (isConnecting)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                IconButton(
                  onPressed: onMore,
                  tooltip: '管理主机',
                  icon: Icon(
                    Icons.more_horiz_rounded,
                    color: p.textSecondary,
                    size: 20,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;

  const _DetailRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final p = context.dsh;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: TextStyle(
                color: p.textSecondary,
                fontSize: 12,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                color: p.textPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
