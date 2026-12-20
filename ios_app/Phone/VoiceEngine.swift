import AVFoundation
import Foundation
import Speech

/// 原生 iOS SFSpeechRecognizer 语音引擎（加固：sessionToken 防异步乱启 + format:nil 防 0Hz NSException 崩溃）
@MainActor
final class VoiceEngine: ObservableObject {
    @Published var isListening = false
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

    func start(onText: @escaping (String) -> Void) {
        lastError = nil
        let token = UUID()
        sessionToken = token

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
        cleanupAudio(cancel: true)

        let rec = SFSpeechRecognizer(locale: Locale(identifier: localeId)) ?? SFSpeechRecognizer()
        guard let rec, rec.isAvailable else {
            lastError = "系统语音识别暂不可用"
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            recognizer = rec
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            request = req

            let input = audioEngine.inputNode
            // 传入 format: nil，交由 AVAudioEngine 自动匹配当前硬件采样率，避免 0Hz 抛 NSException 闪退
            input.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
                req.append(buffer)
                guard let ch = buffer.floatChannelData?[0] else { return }
                let count = Int(buffer.frameLength)
                guard count > 0 else { return }
                var sum: Float = 0
                for i in 0..<count { sum += ch[i] * ch[i] }
                let rms = sqrt(sum / Float(count))
                let norm = min(1.0, max(0.0, Double(rms * 14.0)))
                Task { @MainActor in
                    guard let self, self.isListening else { return }
                    self.audioLevel = norm
                }
            }
            tapInstalled = true

            audioEngine.prepare()
            try audioEngine.start()
            isListening = true
            partialText = ""

            task = rec.recognitionTask(with: req) { [weak self] result, err in
                Task { @MainActor in
                    guard let self, self.sessionToken == token else { return }
                    if let result {
                        let text = result.bestTranscription.formattedString
                        self.partialText = text
                        onText(text)
                    }
                    if err != nil {
                        self.cleanupAudio(cancel: false)
                    }
                }
            }
        } catch {
            lastError = error.localizedDescription
            cleanupAudio(cancel: true)
        }
    }

    func stop() {
        sessionToken = UUID()
        cleanupAudio(cancel: false)
    }

    func cancel() {
        sessionToken = UUID()
        cleanupAudio(cancel: true)
    }

    private func cleanupAudio(cancel: Bool) {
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
        audioLevel = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
