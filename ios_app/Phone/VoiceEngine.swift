import AVFoundation
import Foundation
import Speech

/// 原生 iOS SFSpeechRecognizer 语音引擎，实时输出文本与 0..1 归一化声波音量驱动 RadioControl 动画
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

    func start(onText: @escaping (String) -> Void) {
        lastError = nil
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            Task { @MainActor in
                guard let self else { return }
                guard status == .authorized else {
                    self.lastError = "请在系统设置中允许 Sunbeam 使用语音识别"
                    return
                }
                AVAudioApplication.requestRecordPermission { granted in
                    Task { @MainActor in
                        guard granted else {
                            self.lastError = "请在系统设置中允许 Sunbeam 使用麦克风"
                            return
                        }
                        self.beginSession(onText: onText)
                    }
                }
            }
        }
    }

    private func beginSession(onText: @escaping (String) -> Void) {
        stopInternal(cancel: true)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let rec = SFSpeechRecognizer(locale: Locale(identifier: localeId)) ?? SFSpeechRecognizer()
            recognizer = rec
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            request = req

            let input = audioEngine.inputNode
            let format = input.outputFormat(forBus: 0)
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                req.append(buffer)
                guard let ch = buffer.floatChannelData?[0] else { return }
                let count = Int(buffer.frameLength)
                var sum: Float = 0
                for i in 0..<count { sum += ch[i] * ch[i] }
                let rms = sqrt(sum / Float(max(1, count)))
                let norm = min(1.0, max(0.0, Double(rms * 14.0)))
                Task { @MainActor in
                    self?.audioLevel = norm
                }
            }

            audioEngine.prepare()
            try audioEngine.start()
            isListening = true
            partialText = ""

            task = rec?.recognitionTask(with: req) { [weak self] result, err in
                Task { @MainActor in
                    guard let self else { return }
                    if let result {
                        let text = result.bestTranscription.formattedString
                        self.partialText = text
                        onText(text)
                    }
                    if err != nil {
                        self.stopInternal(cancel: false)
                    }
                }
            }
        } catch {
            lastError = error.localizedDescription
            stopInternal(cancel: true)
        }
    }

    func stop() { stopInternal(cancel: false) }
    func cancel() { stopInternal(cancel: true) }

    private func stopInternal(cancel: Bool) {
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.inputNode.removeTap(onBus: 0)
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
