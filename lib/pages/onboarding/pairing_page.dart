import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import '../../data/host_manager.dart';
import '../../data/host_profile.dart';
import '../../data/tls_client.dart';
import '../../theme/sunbeam_colors.dart';
import '../../utils/haptics.dart';
import '../../widgets/common/sunbeam_brand_logo.dart';

class PairingPage extends StatefulWidget {
  const PairingPage({super.key});

  @override
  State<PairingPage> createState() => _PairingPageState();
}

class _PairingPageState extends State<PairingPage> {
  bool _showScanner = false;
  bool _isBusy = false;
  String? _error;
  bool _scanLocked = false;

  final _scannerController = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  final _addressController = TextEditingController();
  final _portController = TextEditingController(text: '9420');

  @override
  void dispose() {
    _addressController.dispose();
    _portController.dispose();
    unawaited(_scannerController.dispose());
    super.dispose();
  }

  Future<void> _handleScan(String raw) async {
    if (_isBusy || _scanLocked) return;
    final payload = PairingPayload.tryParse(raw);
    if (payload == null) {
      setState(() => _error = '未能识别有效的 Sunbeam 配对二维码');
      return;
    }
    _scanLocked = true;
    setState(() {
      _isBusy = true;
      _error = null;
    });
    SunbeamHaptics.light();
    try {
      await context.read<HostManager>().pairFromPayload(payload);
      if (!mounted) return;
      SunbeamHaptics.medium();
      context.go('/');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '扫码配对失败：$e';
        _scanLocked = false;
      });
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// 非扫码配对（mDNS 点击 / 手动输入）必须先弹窗核对自签 TLS 证书指纹 + 6 位 PIN
  Future<void> _startManualOrMdnsPairing(String address, int port) async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _error = null;
    });
    try {
      final probe = await probeHostForPairing(address, port);
      if (!mounted) return;
      setState(() => _isBusy = false);
      final pin = await _showFingerprintPinDialog(probe);
      if (pin == null || pin.trim().length != 6 || !mounted) return;

      setState(() => _isBusy = true);
      final manager = context.read<HostManager>();
      final profile = await manager.claimPairing(
        address: address,
        port: port,
        pin: pin.trim(),
        expectedFingerprint: probe.fingerprint,
      );
      await manager.connectHost(profile);
      if (!mounted) return;
      SunbeamHaptics.medium();
      context.go('/');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '配对失败：$e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<String?> _showFingerprintPinDialog(HostProbeInfo probe) async {
    final pinCtrl = TextEditingController();
    final p = context.sb;
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.bgSurface,
        title: Text('核对证书指纹并输入 PIN', style: TextStyle(color: p.textPrimary)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '主机：${probe.hostName} (${probe.hostId})',
              style: TextStyle(color: p.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 8),
            Text(
              '请确认与 Windows 桌面伴侣终端显示的 SHA-256 指纹一致：',
              style: TextStyle(color: p.textSecondary, fontSize: 12),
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
                probe.fingerprint,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  color: p.accent,
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: pinCtrl,
              keyboardType: TextInputType.number,
              maxLength: 6,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: '6 位一次性配对 PIN',
                counterText: '',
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
            onPressed: () => Navigator.of(ctx).pop(pinCtrl.text),
            child: const Text('信任并配对'),
          ),
        ],
      ),
    );
    pinCtrl.dispose();
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.sb;
    final manager = context.watch<HostManager>();

    return Scaffold(
      appBar: AppBar(
        title: const SunbeamBrandHeader(),
        actions: [
          IconButton(
            tooltip: '刷新局域网扫描',
            onPressed: () => manager.startMdnsDiscovery(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: SunbeamColors.danger.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: SunbeamColors.danger.withValues(alpha: 0.4)),
              ),
              child: Text(
                _error!,
                style: const TextStyle(color: SunbeamColors.danger, fontSize: 13),
              ),
            ),

          // 扫码配对卡片
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.qr_code_scanner_rounded, color: p.accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '扫码配对电脑',
                          style: TextStyle(
                            color: p.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      FilledButton.tonal(
                        onPressed: () {
                          setState(() {
                            _showScanner = !_showScanner;
                            _scanLocked = false;
                            _error = null;
                          });
                        },
                        child: Text(_showScanner ? '关闭相机' : '打开扫码'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '扫描 Windows 上 sunbeam-host.exe 显示的二维码，自动校验指纹并完成直连绑定。',
                    style: TextStyle(color: p.textSecondary, fontSize: 12),
                  ),
                  if (_showScanner) ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        height: 240,
                        child: MobileScanner(
                          controller: _scannerController,
                          onDetect: (capture) {
                            final raw = capture.barcodes.firstOrNull?.rawValue;
                            if (raw != null) unawaited(_handleScan(raw));
                          },
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 14),

          // mDNS 附近局域网发现
          Text(
            '附近局域网主机（mDNS）',
            style: TextStyle(
              color: p.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          if (manager.discoveredHosts.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  '暂未发现同一 Wi-Fi 下的 Sunbeam 桌面伴侣，请确认电脑已启动 sunbeam-host.exe。',
                  style: TextStyle(color: p.textTertiary, fontSize: 13),
                ),
              ),
            )
          else
            ...manager.discoveredHosts.map(
              (h) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Icon(Icons.desktop_windows_rounded, color: p.accent),
                  title: Text(h.name, style: TextStyle(color: p.textPrimary)),
                  subtitle: Text(
                    '${h.address}:${h.port} · v${h.version}',
                    style: TextStyle(color: p.textSecondary, fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _isBusy
                      ? null
                      : () => _startManualOrMdnsPairing(h.address, h.port),
                ),
              ),
            ),

          const SizedBox(height: 14),

          // 手动输入 IP / Tailscale
          Text(
            '手动输入局域网 IP 或 Tailscale 地址',
            style: TextStyle(
              color: p.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: _addressController,
                          decoration: const InputDecoration(
                            labelText: 'IP / 域名',
                            hintText: '192.168.1.10 或 100.x.y.z',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 1,
                        child: TextField(
                          controller: _portController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: '端口'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _isBusy
                          ? null
                          : () {
                              final addr = _addressController.text.trim();
                              final port =
                                  int.tryParse(_portController.text.trim()) ??
                                      9420;
                              if (addr.isEmpty) {
                                setState(() => _error = '请输入主机 IP 地址');
                                return;
                              }
                              unawaited(_startManualOrMdnsPairing(addr, port));
                            },
                      child: _isBusy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('核对指纹并配对'),
                    ),
                  ),
                ],
              ),
            ),
          ),

          if (manager.hosts.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(
              '已保存主机',
              style: TextStyle(
                color: p.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            ...manager.hosts.map(
              (h) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Icon(Icons.link_rounded, color: SunbeamColors.emerald),
                  title: Text(h.displayName,
                      style: TextStyle(color: p.textPrimary)),
                  subtitle: Text(
                    [
                      if (h.lanIps.isNotEmpty) 'LAN: ${h.lanIps.first}',
                      if (h.tailscaleIp != null) 'TS: ${h.tailscaleIp}',
                    ].join(' · '),
                    style: TextStyle(color: p.textSecondary, fontSize: 12),
                  ),
                  trailing: FilledButton.tonal(
                    onPressed: () {
                      unawaited(manager.connectHost(h));
                      context.go('/');
                    },
                    child: const Text('连接'),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
