import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// 封装 iOS 系统原生语音识别（SFSpeechRecognizer），供 Hold-to-Speak 实时转可编辑草稿。
class VoiceInputService extends ChangeNotifier {
  static final VoiceInputService instance = VoiceInputService._();

  final SpeechToText _speech = SpeechToText();
  bool _initialized = false;
  bool _isListening = false;
  bool _available = false;
  String _localeId = 'zh_CN';
  String _partialText = '';
  String? _lastError;

  VoiceInputService._();

  bool get isListening => _isListening;
  bool get isAvailable => _available;
  String get localeId => _localeId;
  String get partialText => _partialText;
  String? get lastError => _lastError;

  void setLocale(String localeId) {
    _localeId = localeId;
    notifyListeners();
  }

  Future<bool> ensureInitialized() async {
    if (_initialized) return _available;
    try {
      _available = await _speech.initialize(
        onStatus: (status) {
          if (status == 'done' || status == 'notListening') {
            if (_isListening) {
              _isListening = false;
              notifyListeners();
            }
          }
        },
        onError: (err) {
          _lastError = err.errorMsg;
          _isListening = false;
          notifyListeners();
        },
      );
    } catch (e) {
      _available = false;
      _lastError = '$e';
    }
    _initialized = true;
    notifyListeners();
    return _available;
  }

  Future<bool> startListening({
    required void Function(String recognizedText, bool isFinal) onResult,
  }) async {
    _lastError = null;
    final ok = await ensureInitialized();
    if (!ok) {
      _lastError ??= '系统语音识别不可用，请在设置中检查麦克风与语音识别权限';
      notifyListeners();
      return false;
    }
    _partialText = '';
    _isListening = true;
    notifyListeners();

    await _speech.listen(
      listenOptions: SpeechListenOptions(
        localeId: _localeId,
        partialResults: true,
        cancelOnError: false,
        onDevice: false, // 优先高质量系统听写，离线时 iOS 自动降级设备端
      ),
      onResult: (result) {
        _partialText = result.recognizedWords;
        onResult(_partialText, result.finalResult);
        if (result.finalResult) {
          _isListening = false;
        }
        notifyListeners();
      },
    );
    return true;
  }

  Future<void> stopListening() async {
    if (!_isListening) return;
    await _speech.stop();
    _isListening = false;
    notifyListeners();
  }

  Future<void> cancelListening() async {
    await _speech.cancel();
    _isListening = false;
    _partialText = '';
    notifyListeners();
  }
}
