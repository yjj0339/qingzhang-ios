import Foundation
import Speech
import AVFoundation

/// 按住说话：中文语音实时转文字（能在本机识别就在本机识别）
final class VoiceInput: ObservableObject {
    @Published var text: String = ""
    @Published var isRecording = false
    @Published var level: Float = 0          // 音量，用来画波形
    @Published var errorText: String? = nil

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    func requestAuth(_ done: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            AVAudioApplication.requestRecordPermission { granted in
                DispatchQueue.main.async { done(status == .authorized && granted) }
            }
        }
    }

    func start() {
        guard !isRecording else { return }
        errorText = nil
        requestAuth { [weak self] ok in
            guard let self else { return }
            if !ok {
                self.errorText = "需要在 设置 → 晴账 里打开「麦克风」和「语音识别」"
                return
            }
            self.begin()
        }
    }

    private func begin() {
        guard let recognizer, recognizer.isAvailable else {
            errorText = "语音识别暂时不可用"
            return
        }
        text = ""
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            errorText = "麦克风被占用"
            return
        }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        req.contextualStrings = ["奶茶", "打车", "外卖", "午饭", "晚饭", "工资", "红包", "打卡", "喝水", "提醒我", "待办", "专注", "倒数日"]
        request = req

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.request?.append(buffer)
            guard let ch = buffer.floatChannelData?[0] else { return }
            let n = Int(buffer.frameLength)
            var sum: Float = 0
            for i in 0..<n { sum += ch[i] * ch[i] }
            let rms = sqrt(sum / Float(max(n, 1)))
            DispatchQueue.main.async { self?.level = min(1, rms * 12) }
        }
        engine.prepare()
        do { try engine.start() } catch {
            errorText = "无法开始录音"
            return
        }
        isRecording = true
        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            guard let self else { return }
            if let r = result {
                DispatchQueue.main.async { self.text = r.bestTranscription.formattedString }
            }
            if error != nil || (result?.isFinal ?? false) {
                DispatchQueue.main.async { self.cleanup() }
            }
        }
    }

    func stop() {
        guard isRecording else { return }
        request?.endAudio()
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        isRecording = false
        level = 0
        // 等最后一段结果回来再清理
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.cleanup() }
    }

    private func cleanup() {
        if engine.isRunning {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        task?.cancel()
        task = nil
        request = nil
        isRecording = false
        level = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
