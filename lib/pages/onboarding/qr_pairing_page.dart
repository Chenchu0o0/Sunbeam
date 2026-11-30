import 'dart:async';
import 'package:dsh_remote/dsh_remote.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import '../../data/account_service.dart';
import '../../theme/dsh_colors.dart';
import '../../utils/haptics.dart';

enum _PairingStep { scan, confirmHost, showCode }

class QrPairingPage extends StatefulWidget {
  final String? initialManualCode;

  const QrPairingPage({super.key, this.initialManualCode});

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
  void initState() {
    super.initState();
    final initial = widget.initialManualCode?.trim();
    if (initial != null && initial.isNotEmpty) {
      _manualController.text = initial;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_handleRawCode(initial));
        }
      });
    }
  }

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
    DshHaptics.light();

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
      DshHaptics.medium();
      await accountService.refreshUser();
      final connected =
          await accountService.connectHostById(paired.host.deviceId);
      if (!mounted) return;

      if (connected) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已配对并连接桌面端：${paired.host.name}')),
        );
        context.go('/');
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('已配对「${paired.host.name}」，请点击主机完成连接'),
          ),
        );
        context.go('/settings?tab=0');
      }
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
    final stepIdx = switch (_step) {
      _PairingStep.scan => 0,
      _PairingStep.confirmHost => 1,
      _PairingStep.showCode => 2,
    };

    return Scaffold(
      backgroundColor: DshColors.bgSidebar,
      appBar: AppBar(
        backgroundColor: DshColors.bgSidebar,
        title: const Text('配对桌面端'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _StepIndicator(currentStep: stepIdx),
              const SizedBox(height: 18),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: switch (_step) {
                  _PairingStep.scan => _buildScanStep(),
                  _PairingStep.confirmHost => _buildConfirmStep(),
                  _PairingStep.showCode => _buildShowCodeStep(),
                },
              ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: DshColors.toolError.withValues(alpha: 0.08),
                    border: Border.all(
                      color: DshColors.toolError.withValues(alpha: 0.3),
                    ),
                    borderRadius: BorderRadius.circular(12),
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
    );
  }

  Widget _buildScanStep() {
    return Container(
      key: const ValueKey('step_scan'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: DshColors.bgBase,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: DshColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '扫描桌面端配对二维码',
            style: TextStyle(
              color: DshColors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '在电脑端 DeepSeek Harness 左下角点击 Remote 生成配对码，对准下方取景框扫描。',
            style: TextStyle(color: DshColors.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: AspectRatio(
              aspectRatio: 1,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MobileScanner(
                    controller: _scannerController,
                    onDetect: _onBarcodeDetect,
                    errorBuilder: (context, error) => Container(
                      color: DshColors.bgElevated,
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
                                ? '未获得相机权限，请在系统设置中开启相机，或在下方粘贴配对链接。'
                                : '相机暂不可用，请直接在下方粘贴配对链接。',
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
                  IgnorePointer(
                    child: CustomPaint(painter: _ScannerFramePainter()),
                  ),
                  if (_isBusy)
                    Container(
                      color: Colors.white.withValues(alpha: 0.72),
                      alignment: Alignment.center,
                      child: const CircularProgressIndicator(),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            '或粘贴配对链接 / JSON',
            style: TextStyle(
              color: DshColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _manualController,
                  enabled: !_isBusy,
                  style: const TextStyle(fontSize: 13),
                  decoration: const InputDecoration(
                    hintText: 'https://.../pair#v1....',
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _isBusy
                    ? null
                    : () => _handleRawCode(_manualController.text),
                child: const Text('解析'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildConfirmStep() {
    final offer = _offer!;
    final fingerprint = formatPairingFingerprint(offer.host.fingerprint);

    return Container(
      key: const ValueKey('step_confirm'),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: DshColors.bgBase,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: DshColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: DshColors.accentSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.desktop_windows_rounded,
                  color: DshColors.accent,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      offer.host.name,
                      style: const TextStyle(
                        color: DshColors.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${offer.host.platform} · ${offer.origin.host}',
                      style: const TextStyle(
                        color: DshColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Text(
            '安全指纹（请与电脑端核对一致）',
            style: TextStyle(
              color: DshColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: DshColors.bgElevated,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: DshColors.border),
            ),
            child: SelectableText(
              fingerprint,
              style: const TextStyle(
                color: DshColors.textPrimary,
                fontSize: 13,
                fontFamily: 'monospace',
                height: 1.6,
              ),
            ),
          ),
          const SizedBox(height: 22),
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
    final code = pairing.verificationCode;
    final formatted = code.length == 8
        ? '${code.substring(0, 4)}  ${code.substring(4)}'
        : code;

    final stateText = switch (_pairingState) {
      PairingState.claimed => '请在 Windows 桌面端输入以上 8 位验证码…',
      PairingState.approved => '桌面端已确认，正在建立安全连接…',
      PairingState.completed => '配对完成！',
      _ => '正在等待桌面端确认…',
    };

    return Container(
      key: const ValueKey('step_code'),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: DshColors.bgBase,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: DshColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: const BoxDecoration(
              color: DshColors.accentSoft,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.verified_user_outlined,
              color: DshColors.accent,
              size: 26,
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            '在桌面端输入此验证码',
            style: TextStyle(
              color: DshColors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 18),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            decoration: BoxDecoration(
              color: DshColors.accentSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: DshColors.accent.withValues(alpha: 0.35),
              ),
            ),
            child: Text(
              formatted,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: DshColors.accent,
                fontSize: 34,
                fontWeight: FontWeight.w700,
                fontFamily: 'monospace',
                letterSpacing: 3,
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  stateText,
                  style: const TextStyle(
                    color: DshColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          OutlinedButton(
            onPressed: _cancelPairing,
            child: const Text('取消配对'),
          ),
        ],
      ),
    );
  }
}

class _StepIndicator extends StatelessWidget {
  final int currentStep;

  const _StepIndicator({required this.currentStep});

  @override
  Widget build(BuildContext context) {
    const labels = ['扫描二维码', '核对电脑', '输入验证码'];
    return Row(
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          Expanded(
            child: Column(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  height: 4,
                  decoration: BoxDecoration(
                    color: i <= currentStep
                        ? DshColors.accent
                        : DshColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  labels[i],
                  style: TextStyle(
                    color: i <= currentStep
                        ? DshColors.accent
                        : DshColors.textTertiary,
                    fontSize: 11,
                    fontWeight:
                        i == currentStep ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
              ],
            ),
          ),
          if (i < labels.length - 1) const SizedBox(width: 8),
        ],
      ],
    );
  }
}

class _ScannerFramePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final overlay = Paint()..color = Colors.black.withValues(alpha: 0.28);
    final frameSize = size.width * 0.68;
    final left = (size.width - frameSize) / 2;
    final top = (size.height - frameSize) / 2;
    final rect = Rect.fromLTWH(left, top, frameSize, frameSize);

    final path = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(16)))
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(path, overlay);

    final cornerPaint = Paint()
      ..color = DshColors.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;

    const len = 24.0;
    // 左上
    canvas.drawLine(Offset(left, top + len), Offset(left, top + 6), cornerPaint);
    canvas.drawLine(Offset(left + 6, top), Offset(left + len, top), cornerPaint);
    // 右上
    canvas.drawLine(
        Offset(rect.right - len, top), Offset(rect.right - 6, top), cornerPaint);
    canvas.drawLine(
        Offset(rect.right, top + 6), Offset(rect.right, top + len), cornerPaint);
    // 左下
    canvas.drawLine(
        Offset(left, rect.bottom - len), Offset(left, rect.bottom - 6), cornerPaint);
    canvas.drawLine(
        Offset(left + 6, rect.bottom), Offset(left + len, rect.bottom), cornerPaint);
    // 右下
    canvas.drawLine(Offset(rect.right - len, rect.bottom),
        Offset(rect.right - 6, rect.bottom), cornerPaint);
    canvas.drawLine(Offset(rect.right, rect.bottom - len),
        Offset(rect.right, rect.bottom - 6), cornerPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
