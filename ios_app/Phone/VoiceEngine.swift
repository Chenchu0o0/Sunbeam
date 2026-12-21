import AVFoundation
import Foundation
import Speech

/// 原生 iOS SFSpeechRecognizer 语音引擎
/// 优化点：已授权同步直启 + 音频会话短暂保活 + spokenAudio 人声增益 + dB 平滑电平 + 松手尾字接管不吞字
@MainActor
final class VoiceEngine: ObservableObject {
    @Published var isListening = false
    @Published var isFinalizing = false
    @Published var partialText = ""
    @Published var audioLevel: Double = 0
    @Published var localeId: String = "zh_CN"
    @Published var lastError: String?

    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var sessionToken = UUID()
    private var tapInstalled = false
    private var audioSessionActive = false
    private var deactivateWorkItem: DispatchWorkItem?
    private var finalizeWorkItem: DispatchWorkItem?
    private var pendingFinishCallback: ((String) -> Void)?
    private var smoothedLevel: Double = 0

    func start(onText: @escaping (String) -> Void) {
        lastError = nil
        cancelFinalizeTimer()
        pendingFinishCallback = nil

        let token = UUID()
        sessionToken = token

        let speechStatus = SFSpeechRecognizer.authorizationStatus()
        let micPermission = AVAudioApplication.shared.recordPermission

        // 已授权时同步直启，彻底消除两层异步回调带来的按下阻尼感
        if speechStatus == .authorized && micPermission == .granted {
            beginSession(token: token, onText: onText)
            return
        }

        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            Task { @MainActor in
                guard let self, self.sessionToken == token else { return }
                guard status == .authorized else {
                    self.lastError = "请在系统设置中允许 Sunbeam 使用语音识别"
                    return
                }
                AVAudioApplication.requestRecordPermission { granted in
                    Task { @MainActor in
                        guard self.sessionToken == token else { return }
                        guard granted else {
                            self.lastError = "请在系统设置中允许 Sunbeam 使用麦克风"
                            return
                        }
                        self.beginSession(token: token, onText: onText)
                    }
                }
            }
        }
    }

    private func beginSession(token: UUID, onText: @escaping (String) -> Void) {
        guard sessionToken == token else { return }
        cleanupAudio(cancel: true, deactivateImmediately: false)
        deactivateWorkItem?.cancel()
        deactivateWorkItem = nil

        let rec = SFSpeechRecognizer(locale: Locale(identifier: localeId)) ?? SFSpeechRecognizer()
        guard let rec, rec.isAvailable else {
            lastError = "系统语音识别暂不可用"
            return
        }

        do {
            if !audioSessionActive {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(
                    .playAndRecord,
                    mode: .spokenAudio,
                    options: [.defaultToSpeaker, .duckOthers, .allowBluetooth]
                )
                try session.setActive(true, options: .notifyOthersOnDeactivation)
                audioSessionActive = true
            }

            recognizer = rec
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            req.taskHint = .dictation
            req.addsPunctuation = true
            request = req

            let input = audioEngine.inputNode
            // 传入 format: nil，自动匹配硬件采样率；512 帧带来更跟手的实时电平与更低端到端延迟
            input.installTap(onBus: 0, bufferSize: 512, format: nil) { [weak self] buffer, _ in
                req.append(buffer)
                guard let ch = buffer.floatChannelData?[0] else { return }
                let count = Int(buffer.frameLength)
                guard count > 0 else { return }
                var sum: Float = 0
                for i in 0..<count {
                    let s = ch[i]
                    sum += s * s
                }
                let rms = sqrt(sum / Float(count))
                // 对数分贝映射（-52 dB ~ -8 dB -> 0 ~ 1），轻声也能灵敏呈现
                let db = 20.0 * log10(max(Double(rms), 1e-5))
                let rawNorm = min(1.0, max(0.0, (db + 52.0) / 44.0))
                Task { @MainActor in
                    guard let self, self.isListening else { return }
                    let alpha = rawNorm > self.smoothedLevel ? 0.55 : 0.22
                    self.smoothedLevel = self.smoothedLevel + (rawNorm - self.smoothedLevel) * alpha
                    self.audioLevel = self.smoothedLevel
                }
            }
            tapInstalled = true

            audioEngine.prepare()
            try audioEngine.start()
            isListening = true
            isFinalizing = false
            partialText = ""
            smoothedLevel = 0

            task = rec.recognitionTask(with: req) { [weak self] result, err in
                Task { @MainActor in
                    guard let self, self.sessionToken == token else { return }
                    if let result {
                        let text = result.bestTranscription.formattedString
                        self.partialText = text
                        onText(text)
                        if result.isFinal && self.isFinalizing {
                            self.completeFinalization(token: token)
                            return
                        }
                    }
                    if err != nil {
                        if self.isFinalizing {
                            self.completeFinalization(token: token)
                        } else {
                            self.cleanupAudio(cancel: false, deactivateImmediately: false)
                            self.scheduleSessionDeactivation()
                        }
                    }
                }
            }
        } catch {
            lastError = error.localizedDescription
            cleanupAudio(cancel: true, deactivateImmediately: true)
        }
    }

    /// 松手结束录音：先停麦克风并 endAudio，保留最多 450ms 窗口接住系统吐出的最后尾字
    func stop(onFinish: ((String) -> Void)? = nil) {
        let token = sessionToken
        pendingFinishCallback = onFinish

        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        request?.endAudio()
        isListening = false
        audioLevel = 0
        smoothedLevel = 0

        guard task != nil else {
            let captured = partialText
            pendingFinishCallback = nil
            isFinalizing = false
            onFinish?(captured)
            scheduleSessionDeactivation()
            return
        }

        isFinalizing = true
        cancelFinalizeTimer()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.completeFinalization(token: token)
            }
        }
        finalizeWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
    }

    func cancel() {
        sessionToken = UUID()
        cancelFinalizeTimer()
        pendingFinishCallback = nil
        isFinalizing = false
        cleanupAudio(cancel: true, deactivateImmediately: false)
        scheduleSessionDeactivation()
    }

    private func completeFinalization(token: UUID) {
        guard sessionToken == token else { return }
        cancelFinalizeTimer()
        let captured = partialText
        let callback = pendingFinishCallback
        pendingFinishCallback = nil
        isFinalizing = false
        cleanupAudio(cancel: false, deactivateImmediately: false)
        scheduleSessionDeactivation()
        callback?(captured)
    }

    private func cancelFinalizeTimer() {
        finalizeWorkItem?.cancel()
        finalizeWorkItem = nil
    }

    private func cleanupAudio(cancel: Bool, deactivateImmediately: Bool) {
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        request?.endAudio()
        if cancel {
            task?.cancel()
            partialText = ""
        } else {
            task?.finish()
        }
        task = nil
        request = nil
        isListening = false
        isFinalizing = false
        audioLevel = 0
        smoothedLevel = 0

        if deactivateImmediately {
            deactivateWorkItem?.cancel()
            deactivateWorkItem = nil
            if audioSessionActive {
                audioSessionActive = false
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }

    /// 停止后保活音频会话 6 秒，连续说话零冷启动延迟
    private func scheduleSessionDeactivation() {
        deactivateWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, !self.isListening, !self.isFinalizing else { return }
                if self.audioSessionActive {
                    self.audioSessionActive = false
                    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                }
            }
        }
        deactivateWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6.0, execute: work)
    }
}
