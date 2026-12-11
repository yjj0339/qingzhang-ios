import Foundation
import Speech
import AVFoundation

/// 语音转文字。
/// iOS 26 起用苹果新的本机语音模型（SpeechAnalyzer，离线、准确率高）；不支持时用系统听写引擎。
/// 说完以后等最后一段结果回来，才把整句交出去（finalTick 变化），不会丢尾巴。
final class VoiceInput: ObservableObject {
    @Published var text: String = ""
    @Published var isRecording = false
    @Published var level: Float = 0
    @Published var errorText: String? = nil
    @Published var preparing = false          // 第一次下载离线语音模型
    @Published var finalTick = 0              // 每说完一句 +1
    @Published var finalText = ""
    @Published var engineName = ""

    /// 给识别器的“热词”：你的习惯名、记住的商家、常用分类
    var vocabulary: [String] = []

    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var modern: AnyObject?
    private var finishing = false

    static let baseVocabulary = ["奶茶", "咖啡", "瑞幸", "星巴克", "拿铁", "打车", "滴滴", "地铁", "外卖", "美团", "饿了么", "淘宝", "京东",
                                 "拼多多", "早餐", "午饭", "晚饭", "夜宵", "工资", "红包", "报销", "房租", "话费", "打卡", "喝水", "跑步",
                                 "提醒我", "待办", "专注", "倒数日", "块钱", "块五", "毛"]

    /// 打开速记页时先把模型准备好（第一次会下载，之后秒开）
    func warmUp() {
        if #available(iOS 26.0, *) {
            Task { _ = await ModernSpeech.prepare() }
        }
    }

    func requestAuth(_ done: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            AVAudioApplication.requestRecordPermission { granted in
                DispatchQueue.main.async { done(status == .authorized && granted) }
            }
        }
    }

    func start() {
        guard !isRecording, !finishing else { return }
        errorText = nil
        requestAuth { [weak self] ok in
            guard let self else { return }
            if !ok {
                self.errorText = "需要在 设置 → 晴账 里打开「麦克风」和「语音识别」"
                return
            }
            self.text = ""
            if #available(iOS 26.0, *) {
                self.startModern()
            } else {
                self.startLegacy()
            }
        }
    }

    func stop() {
        guard isRecording else { return }
        isRecording = false
        level = 0
        finishing = true
        stopAudio()
        if #available(iOS 26.0, *), let m = modern as? ModernSpeech {
            Task {
                let t = await m.finish()
                await MainActor.run {
                    self.modern = nil
                    self.deliver(t.isEmpty ? self.text : t)
                }
            }
            return
        }
        request?.endAudio()
        // 最多等 1.5 秒拿最终结果
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.finishing else { return }
            self.deliver(self.text)
        }
    }

    private func deliver(_ t: String) {
        guard finishing else { return }
        finishing = false
        task?.cancel()
        task = nil
        request = nil
        text = t
        finalText = t
        finalTick += 1
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: 录音

    private func startAudio(_ onBuffer: @escaping (AVAudioPCMBuffer) -> Void) -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            errorText = "麦克风被占用"
            return false
        }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            onBuffer(buffer)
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
            return false
        }
        return true
    }

    private func stopAudio() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
    }

    // MARK: 新引擎（iOS 26+）

    @available(iOS 26.0, *)
    private func startModern() {
        let m = ModernSpeech()
        modern = m
        preparing = true
        m.onText = { [weak self] t in DispatchQueue.main.async { if self?.isRecording == true || self?.finishing == true { self?.text = t } } }
        let vocab = Array(Set(Self.baseVocabulary + vocabulary)).prefix(100).map { $0 }
        Task {
            let ok = await m.start(vocabulary: vocab)
            await MainActor.run {
                self.preparing = false
                if !ok {
                    // 新引擎不支持中文 / 模型没下好 → 用系统听写
                    self.modern = nil
                    self.startLegacy()
                    return
                }
                self.engineName = "本机高精度识别"
                if self.startAudio({ [weak m] b in m?.feed(b) }) {
                    self.isRecording = true
                } else {
                    m.cancel()
                    self.modern = nil
                }
            }
        }
    }

    // MARK: 旧引擎

    private func startLegacy() {
        guard let recognizer, recognizer.isAvailable else {
            errorText = "语音识别暂时不可用，可以先用键盘打字"
            return
        }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        req.taskHint = .dictation
        // 联网时用服务器识别更准；没网自动用本机
        req.requiresOnDeviceRecognition = false
        req.contextualStrings = Array(Set(Self.baseVocabulary + vocabulary)).prefix(100).map { $0 }
        request = req
        engineName = "系统听写"
        guard startAudio({ [weak self] b in self?.request?.append(b) }) else { return }
        isRecording = true
        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            guard let self else { return }
            if let r = result {
                let t = r.bestTranscription.formattedString
                DispatchQueue.main.async {
                    self.text = t
                    if r.isFinal { self.deliver(t) }
                }
            }
            if error != nil {
                DispatchQueue.main.async {
                    if self.isRecording {
                        // 识别中途出错（比如没网）：停掉，把已有的文字交出去
                        self.isRecording = false
                        self.level = 0
                        self.stopAudio()
                        self.finishing = true
                    }
                    self.deliver(self.text)
                }
            }
        }
    }
}

/// 苹果 iOS 26 的新语音模型：完全在手机上跑
@available(iOS 26.0, *)
final class ModernSpeech {
    private var analyzer: SpeechAnalyzer?
    private var inputCont: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private var format: AVAudioFormat?
    private var converter: AVAudioConverter?
    private var finalized = ""
    private var volatile = ""
    private let lock = NSLock()
    var onText: ((String) -> Void)?

    static func locale() async -> Locale? {
        await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "zh-CN"))
    }

    static func makeTranscriber(_ loc: Locale) -> SpeechTranscriber {
        SpeechTranscriber(locale: loc, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [])
    }

    @discardableResult
    static func prepare() async -> Bool {
        guard let loc = await locale() else { return false }
        let t = makeTranscriber(loc)
        do {
            if let req = try await AssetInventory.assetInstallationRequest(supporting: [t]) {
                try await req.downloadAndInstall()
            }
            return true
        } catch {
            return false
        }
    }

    func start(vocabulary: [String]) async -> Bool {
        guard let loc = await Self.locale() else { return false }
        let transcriber = Self.makeTranscriber(loc)
        do {
            if let req = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                try await req.downloadAndInstall()
            }
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            self.analyzer = analyzer
            format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
            if !vocabulary.isEmpty {
                let ctx = AnalysisContext()
                ctx.contextualStrings[.general] = vocabulary
                try? await analyzer.setContext(ctx)
            }
            let (stream, cont) = AsyncStream<AnalyzerInput>.makeStream()
            inputCont = cont
            resultsTask = Task { [weak self] in
                do {
                    for try await r in transcriber.results {
                        guard let self else { return }
                        let s = String(r.text.characters)
                        self.lock.lock()
                        if r.isFinal { self.finalized += s; self.volatile = "" } else { self.volatile = s }
                        let all = self.finalized + self.volatile
                        self.lock.unlock()
                        self.onText?(all)
                    }
                } catch {}
            }
            try await analyzer.start(inputSequence: stream)
            return true
        } catch {
            return false
        }
    }

    func feed(_ buffer: AVAudioPCMBuffer) {
        guard let cont = inputCont else { return }
        guard let format, buffer.format != format else { cont.yield(AnalyzerInput(buffer: buffer)); return }
        if converter == nil || converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: format)
        }
        guard let converter else { return }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let cap = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 128)
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: cap) else { return }
        var given = false
        var err: NSError?
        converter.convert(to: out, error: &err) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true
            status.pointee = .haveData
            return buffer
        }
        if err == nil && out.frameLength > 0 { cont.yield(AnalyzerInput(buffer: out)) }
    }

    func finish() async -> String {
        inputCont?.finish()
        inputCont = nil
        let a = analyzer, waiter = resultsTask
        // 等最后一段结果，最多 3 秒，绝不卡住
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let once = OnceFlag()
            Task {
                try? await a?.finalizeAndFinishThroughEndOfInput()
                _ = await waiter?.value
                once.run { c.resume() }
            }
            Task {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                once.run { c.resume() }
            }
        }
        lock.lock(); defer { lock.unlock() }
        return finalized + volatile
    }

    func cancel() {
        inputCont?.finish()
        inputCont = nil
        resultsTask?.cancel()
    }
}
