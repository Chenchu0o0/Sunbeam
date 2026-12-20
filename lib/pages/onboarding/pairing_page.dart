import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import '../../data/host_manager.dart';
import '../../data/host_profile.dart';
import '../../data/tls_client.dart';
import '../../theme/sunbeam_colors.dart';
import '../../utils/haptics.dart';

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
    final result = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('核对指纹并输入 PIN'),
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${probe.hostName} (${probe.hostId})',
                style: TextStyle(fontSize: 12.5, color: p.textSecondary),
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: p.bgBase,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  probe.fingerprint,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10,
                    color: p.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              CupertinoTextField(
                controller: pinCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                autofocus: true,
                textAlign: TextAlign.center,
                placeholder: '6 位配对 PIN',
                padding: const EdgeInsets.symmetric(vertical: 10),
              ),
            ],
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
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

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: Scaffold(
      backgroundColor: p.bgBase,
      appBar: AppBar(
        backgroundColor: p.bgBase,
        title: const Text('配对电脑'),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => context.pop(),
          child: Icon(CupertinoIcons.chevron_back, color: p.textPrimary),
        ),
        actions: [
          CupertinoButton(
            padding: const EdgeInsets.only(right: 12),
            onPressed: manager.startMdnsDiscovery,
            child: Icon(CupertinoIcons.refresh, size: 19, color: p.textPrimary),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 36),
        children: [
          if (_error != null)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: SunbeamColors.dangerRed.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _error!,
                style: const TextStyle(
                  color: SunbeamColors.dangerRed,
                  fontSize: 13,
                ),
              ),
            ),

          CupertinoListSection.insetGrouped(
            backgroundColor: p.bgBase,
            header: Text(
              '扫码绑定',
              style: TextStyle(fontSize: 12.5, color: p.textSecondary),
            ),
            children: [
              Container(
                color: p.bgSurface,
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          CupertinoIcons.qrcode_viewfinder,
                          size: 22,
                          color: p.textPrimary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '扫描电脑端二维码',
                            style: TextStyle(
                              color: p.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 34),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                          ),
                          onPressed: () {
                            setState(() {
                              _showScanner = !_showScanner;
                              _scanLocked = false;
                              _error = null;
                            });
                          },
                          child: Text(_showScanner ? '关闭' : '扫码'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '扫描 Windows 上 sunbeam-host.exe 显示的二维码，自动校验指纹完成直连。',
                      style: TextStyle(color: p.textTertiary, fontSize: 12),
                    ),
                    if (_showScanner) ...[
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: SizedBox(
                          height: 240,
                          child: Stack(
                            children: [
                              MobileScanner(
                                controller: _scannerController,
                                onDetect: (capture) {
                                  final raw =
                                      capture.barcodes.firstOrNull?.rawValue;
                                  if (raw != null) unawaited(_handleScan(raw));
                                },
                              ),
                              Center(
                                child: Container(
                                  width: 168,
                                  height: 168,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: Colors.white,
                                      width: 2,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),

          CupertinoListSection.insetGrouped(
            backgroundColor: p.bgBase,
            header: Text(
              '附近局域网（MDNS）',
              style: TextStyle(fontSize: 12.5, color: p.textSecondary),
            ),
            children: manager.discoveredHosts.isEmpty
                ? [
                    CupertinoListTile(
                      backgroundColor: p.bgSurface,
                      title: Text(
                        '暂未发现同一 Wi-Fi 下的电脑',
                        style: TextStyle(color: p.textTertiary, fontSize: 14),
                      ),
                    ),
                  ]
                : manager.discoveredHosts
                    .map(
                      (h) => CupertinoListTile(
                        backgroundColor: p.bgSurface,
                        leading: Icon(
                          CupertinoIcons.desktopcomputer,
                          color: p.textPrimary,
                          size: 20,
                        ),
                        title: Text(
                          h.name,
                          style: TextStyle(color: p.textPrimary, fontSize: 15),
                        ),
                        subtitle: Text(
                          '${h.address}:${h.port} · v${h.version}',
                          style: TextStyle(
                            color: p.textTertiary,
                            fontSize: 12,
                          ),
                        ),
                        trailing: const CupertinoListTileChevron(),
                        onTap: _isBusy
                            ? null
                            : () =>
                                _startManualOrMdnsPairing(h.address, h.port),
                      ),
                    )
                    .toList(growable: false),
          ),

          CupertinoListSection.insetGrouped(
            backgroundColor: p.bgBase,
            header: Text(
              '手动输入 IP / TAILSCALE',
              style: TextStyle(fontSize: 12.5, color: p.textSecondary),
            ),
            children: [
              Container(
                color: p.bgSurface,
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: CupertinoTextField(
                            controller: _addressController,
                            placeholder: '192.168.1.10 或 100.x.y.z',
                            onTapOutside: (_) =>
                                FocusManager.instance.primaryFocus?.unfocus(),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: p.bgBase,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            style: TextStyle(
                              color: p.textPrimary,
                              fontSize: 14,
                            ),
                            placeholderStyle: TextStyle(
                              color: p.textTertiary,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 1,
                          child: CupertinoTextField(
                            controller: _portController,
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            placeholder: '9420',
                            onTapOutside: (_) =>
                                FocusManager.instance.primaryFocus?.unfocus(),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: p.bgBase,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            style: TextStyle(
                              color: p.textPrimary,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 44,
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
                                unawaited(
                                  _startManualOrMdnsPairing(addr, port),
                                );
                              },
                        child: _isBusy
                            ? CupertinoActivityIndicator(
                                color: p.accentForeground,
                              )
                            : const Text('核对指纹并配对'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      ),
    );
  }
}
