import 'dart:async';
import 'package:dsh_remote/dsh_remote.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import '../../data/account_service.dart';
import '../../theme/dsh_colors.dart';

enum _PairingStep { scan, confirmHost, showCode }

class QrPairingPage extends StatefulWidget {
  const QrPairingPage({super.key});

  @override
  State<QrPairingPage> createState() => _QrPairingPageState();
}

class _QrPairingPageState extends State<QrPairingPage> {
  final MobileScannerController _scannerController = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  final TextEditingController _manualController = TextEditingController();

  _PairingStep _step = _PairingStep.scan;
  bool _isBusy = false;
  bool _scanLocked = false;
  String? _error;

  PairingOffer? _offer;
  RemotePairing? _activePairing;
  StreamSubscription<PairingState>? _stateSub;
  PairingState? _pairingState;

  @override
  void dispose() {
    _stateSub?.cancel();
    _manualController.dispose();
    unawaited(_scannerController.dispose());
    super.dispose();
  }

  Future<void> _handleRawCode(String rawText) async {
    if (_isBusy || _step != _PairingStep.scan) return;
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) return;

    setState(() {
      _isBusy = true;
      _scanLocked = true;
      _error = null;
    });

    try {
      final accountService = context.read<AccountService>();
      final scan = accountService.parseScan(trimmed);
      final offer = await accountService.resolvePairing(scan);
      unawaited(_scannerController.stop());

      if (!mounted) return;
      setState(() {
        _offer = offer;
        _step = _PairingStep.confirmHost;
        _isBusy = false;
      });
    } on PairingException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '配对码无效 (${e.code}): ${e.message}';
        _isBusy = false;
        _scanLocked = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '解析配对信息失败: $e';
        _isBusy = false;
        _scanLocked = false;
      });
    }
  }

  Future<void> _confirmAndClaim() async {
    final offer = _offer;
    if (offer == null || _isBusy) return;

    setState(() {
      _isBusy = true;
      _error = null;
    });

    try {
      final accountService = context.read<AccountService>();
      final pairing = await accountService.claimPairing(offer);

      if (!mounted) return;
      _stateSub?.cancel();
      _stateSub = pairing.states.listen((state) {
        if (mounted) {
          setState(() => _pairingState = state);
        }
      });

      setState(() {
        _activePairing = pairing;
        _pairingState = pairing.state;
        _step = _PairingStep.showCode;
        _isBusy = false;
      });

      final paired = await pairing.result;
      await accountService.refreshUser();
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已配对主机：${paired.host.name}')),
      );
      context.go('/hosts');
    } on PairingException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '配对未完成 (${e.code}): ${e.message}';
        _isBusy = false;
        _activePairing = null;
        _step = _PairingStep.scan;
        _scanLocked = false;
      });
      unawaited(_scannerController.start());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '配对失败: $e';
        _isBusy = false;
        _activePairing = null;
        _step = _PairingStep.scan;
        _scanLocked = false;
      });
      unawaited(_scannerController.start());
    }
  }

  Future<void> _cancelPairing() async {
    final pairing = _activePairing;
    _activePairing = null;
    await pairing?.cancel();
    await _stateSub?.cancel();
    _stateSub = null;
    if (!mounted) return;
    setState(() {
      _offer = null;
      _pairingState = null;
      _step = _PairingStep.scan;
      _scanLocked = false;
      _error = null;
    });
    unawaited(_scannerController.start());
  }

  void _onBarcodeDetect(BarcodeCapture capture) {
    if (_scanLocked || _step != _PairingStep.scan) return;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue;
      if (value != null && value.trim().isNotEmpty) {
        unawaited(_handleRawCode(value));
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('配对桌面端'),
        backgroundColor: DshColors.bgSurface,
      ),
      body: Container(
        color: DshColors.bgBase,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_step == _PairingStep.scan) _buildScanStep(),
                if (_step == _PairingStep.confirmHost) _buildConfirmStep(),
                if (_step == _PairingStep.showCode) _buildShowCodeStep(),
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: DshColors.toolError.withValues(alpha: 0.1),
                      border: Border.all(
                        color: DshColors.toolError.withValues(alpha: 0.4),
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        color: DshColors.toolError,
                        fontSize: 13,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildScanStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '步骤 1：扫描桌面端二维码',
          style: TextStyle(
            color: DshColors.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          '请在 Windows 桌面端的 DSH Remote 插件中生成配对二维码，然后用手机扫描。',
          style: TextStyle(color: DshColors.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 16),
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: AspectRatio(
            aspectRatio: 1,
            child: Stack(
              fit: StackFit.expand,
              children: [
                MobileScanner(
                  controller: _scannerController,
                  onDetect: _onBarcodeDetect,
                  errorBuilder: (context, error) => Container(
                    color: DshColors.bgSurface,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.videocam_off_outlined,
                          color: DshColors.textTertiary,
                          size: 40,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          error.errorCode ==
                                  MobileScannerErrorCode.permissionDenied
                              ? '未获得相机权限，请在系统设置中允许访问相机，或在下方粘贴配对链接。'
                              : '相机不可用，请在下方直接粘贴配对链接。',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: DshColors.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_isBusy)
                  Container(
                    color: Colors.black54,
                    alignment: Alignment.center,
                    child: const CircularProgressIndicator(),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        const Text(
          '或手动粘贴配对链接 / JSON',
          style: TextStyle(color: DshColors.textSecondary, fontSize: 12),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _manualController,
                enabled: !_isBusy,
                decoration: const InputDecoration(
                  hintText: 'https://.../pair#v1....',
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
              ),
            ),
            const SizedBox(width: 10),
            FilledButton(
              onPressed: _isBusy
                  ? null
                  : () => _handleRawCode(_manualController.text),
              child: const Text('解析'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildConfirmStep() {
    final offer = _offer!;
    final fingerprint = formatPairingFingerprint(offer.host.fingerprint);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: DshColors.bgSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: DshColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '步骤 2：核对桌面端信息',
            style: TextStyle(
              color: DshColors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 16),
          _InfoRow(label: '主机名称', value: offer.host.name),
          _InfoRow(label: '系统平台', value: offer.host.platform),
          _InfoRow(label: '服务器', value: offer.origin.toString()),
          const SizedBox(height: 12),
          const Text(
            '设备指纹（请与电脑端核对一致）',
            style: TextStyle(color: DshColors.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: DshColors.bgElevated,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: DshColors.border),
            ),
            child: SelectableText(
              fingerprint,
              style: const TextStyle(
                color: DshColors.textPrimary,
                fontSize: 12,
                fontFamily: 'monospace',
                height: 1.5,
              ),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _isBusy ? null : _confirmAndClaim,
            child: _isBusy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text('确认电脑并生成验证码'),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: _isBusy ? null : _cancelPairing,
            child: const Text('重新扫码'),
          ),
        ],
      ),
    );
  }

  Widget _buildShowCodeStep() {
    final pairing = _activePairing!;
    final stateText = switch (_pairingState) {
      PairingState.claimed => '等待电脑端输入验证码…',
      PairingState.approved => '电脑端已确认，正在完成绑定…',
      PairingState.completed => '配对完成！',
      _ => '正在等待确认…',
    };

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: DshColors.bgSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: DshColors.border),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.verified_user_outlined,
            color: DshColors.accent,
            size: 48,
          ),
          const SizedBox(height: 16),
          const Text(
            '步骤 3：在桌面端输入此验证码',
            style: TextStyle(
              color: DshColors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            decoration: BoxDecoration(
              color: DshColors.bgElevated,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: DshColors.accent.withValues(alpha: 0.4)),
            ),
            child: Text(
              pairing.verificationCode,
              style: const TextStyle(
                color: DshColors.accent,
                fontSize: 32,
                fontWeight: FontWeight.bold,
                fontFamily: 'monospace',
                letterSpacing: 4,
              ),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 10),
              Text(
                stateText,
                style: const TextStyle(
                  color: DshColors.textSecondary,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          OutlinedButton(
            onPressed: _cancelPairing,
            child: const Text('取消配对'),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: const TextStyle(
                color: DshColors.textSecondary,
                fontSize: 13,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                color: DshColors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
