import Foundation
import UIKit
#if canImport(MLXLLM)
import MLX
import MLXLLM
import MLXLMCommon
#endif

/// 手机里的大模型（通义千问 Qwen3，苹果 MLX 在 GPU 上跑，完全离线）
struct LocalModelSpec: Identifiable, Equatable {
    let id: String
    let name: String
    let repo: String
    let files: [(String, Int64)]
    let note: String
    var totalBytes: Int64 { files.reduce(0) { $0 + $1.1 } }
    static func == (a: LocalModelSpec, b: LocalModelSpec) -> Bool { a.id == b.id }

    static let common: [(String, Int64)] = [
        ("config.json", 937), ("tokenizer_config.json", 9706), ("tokenizer.json", 11_422_654),
        ("special_tokens_map.json", 613), ("added_tokens.json", 707), ("vocab.json", 2_776_833), ("merges.txt", 1_671_853)
    ]

    static let all: [LocalModelSpec] = [
        LocalModelSpec(id: "qwen3-4b", name: "Qwen3 4B", repo: "mlx-community/Qwen3-4B-4bit",
                       files: common + [("model.safetensors.index.json", 63_924), ("model.safetensors", 2_263_022_529)],
                       note: "更聪明，记账、读截图、聊天都更准"),
        LocalModelSpec(id: "qwen3-1.7b", name: "Qwen3 1.7B", repo: "mlx-community/Qwen3-1.7B-4bit",
                       files: common + [("model.safetensors.index.json", 49_731), ("model.safetensors", 968_080_210)],
                       note: "更快更省电，内存小的手机也能跑")
    ]
    static func get(_ id: String) -> LocalModelSpec { all.first { $0.id == id } ?? all[0] }
    /// 8 GB 内存的手机（iPhone 15 Pro 及以后）推荐 4B，其它推荐 1.7B
    static var recommendedID: String { ProcessInfo.processInfo.physicalMemory >= 7_000_000_000 ? "qwen3-4b" : "qwen3-1.7b" }
    static var ramText: String { String(format: "%.0f GB", Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824) }
}

final class LocalLLM: NSObject, ObservableObject {
    static let shared = LocalLLM()

    enum Phase: Equatable {
        case notDownloaded
        case downloading
        case paused
        case ready          // 下载好了
        case failed(String)
    }

    @Published var phase: Phase = .notDownloaded
    @Published var progress: Double = 0
    @Published var speed: Double = 0          // 字节/秒
    @Published var fileName = ""
    @Published var loaded = false
    @Published var loading = false
    @Published var selectedID: String = UserDefaults.standard.string(forKey: "localModel") ?? LocalModelSpec.recommendedID {
        didSet {
            guard selectedID != oldValue else { return }
            UserDefaults.standard.set(selectedID, forKey: "localModel")
            unload()
            resumeData = nil
            phase = .notDownloaded
            refresh()
        }
    }
    @Published var enabled: Bool = UserDefaults.standard.object(forKey: "localEnabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: "localEnabled") }
    }

    var spec: LocalModelSpec { LocalModelSpec.get(selectedID) }

    /// 模拟器没有 MLX 需要的 GPU，只有真机能跑
    static var deviceSupported: Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        #if canImport(MLXLLM)
        return true
        #else
        return false
        #endif
        #endif
    }

    var isReady: Bool { phase == .ready && enabled && Self.deviceSupported }

    // 下载源：魔搭（国内直连）→ HF 镜像 → Hugging Face
    private let mirrors = [
        "https://modelscope.cn/models/%@/resolve/master/%@",
        "https://hf-mirror.com/%@/resolve/main/%@",
        "https://huggingface.co/%@/resolve/main/%@"
    ]

    private lazy var bgSession: URLSession = {
        let c = URLSessionConfiguration.background(withIdentifier: "com.yjj.qingzhang.model")
        c.isDiscretionary = false
        c.sessionSendsLaunchEvents = true
        c.allowsCellularAccess = UserDefaults.standard.bool(forKey: "modelCellular")
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()
    private var bigTask: URLSessionDownloadTask?
    private var resumeData: Data?
    private var mirrorIndex = 0
    private var lastBytes: Int64 = 0
    private var lastTick = Date()
    var backgroundCompletion: (() -> Void)?

    private override init() {
        super.init()
        refresh()
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            self?.unload()
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.unload()
        }
        // 重新连上后台下载（App 被关掉期间下载完的也能收到）
        if UserDefaults.standard.bool(forKey: "modelDownloading") {
            _ = bgSession
            bgSession.getAllTasks { tasks in
                DispatchQueue.main.async {
                    if let t = tasks.first(where: { $0.state == .running }) as? URLSessionDownloadTask {
                        self.bigTask = t
                        self.phase = .downloading
                    } else if self.phase != .ready {
                        self.phase = .paused
                    }
                }
            }
        }
    }

    // MARK: 文件

    func folder(_ s: LocalModelSpec) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var url = base.appendingPathComponent("Models/" + s.id, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? url.setResourceValues(v)
        return url
    }

    func isComplete(_ s: LocalModelSpec) -> Bool {
        let dir = folder(s)
        return s.files.allSatisfy { f in
            let attrs = try? FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent(f.0).path)
            return ((attrs?[.size] as? NSNumber)?.int64Value ?? -1) == f.1
        }
    }

    func downloadedBytes(_ s: LocalModelSpec) -> Int64 {
        let dir = folder(s)
        return s.files.reduce(0) { sum, f in
            let attrs = try? FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent(f.0).path)
            return sum + ((attrs?[.size] as? NSNumber)?.int64Value ?? 0)
        }
    }

    func refresh() {
        if isComplete(spec) { phase = .ready; progress = 1; return }
        if phase == .ready { phase = .notDownloaded }
        progress = Double(downloadedBytes(spec)) / Double(spec.totalBytes)
        if phase == .notDownloaded && progress > 0.02 { phase = .paused }
    }

    static var freeSpace: Int64 {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return v?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    // MARK: 下载

    func download() {
        let s = spec
        if isComplete(s) { phase = .ready; return }
        if Self.freeSpace < s.totalBytes + 300_000_000 {
            phase = .failed("手机空间不够，需要大约 \(Self.gb(s.totalBytes + 300_000_000))")
            return
        }
        phase = .downloading
        UserDefaults.standard.set(true, forKey: "modelDownloading")
        UIApplication.shared.isIdleTimerDisabled = true
        Task {
            // 小文件直接下
            let dir = folder(s)
            for (name, size) in s.files where name != "model.safetensors" {
                let dest = dir.appendingPathComponent(name)
                if let a = try? FileManager.default.attributesOfItem(atPath: dest.path), (a[.size] as? NSNumber)?.int64Value == size { continue }
                await MainActor.run { self.fileName = name }
                var ok = false
                for m in mirrors.indices {
                    guard let url = URL(string: String(format: mirrors[m], s.repo, name)) else { continue }
                    if let (data, resp) = try? await URLSession.shared.data(from: url),
                       (resp as? HTTPURLResponse)?.statusCode == 200, Int64(data.count) == size {
                        try? data.write(to: dest, options: .atomic)
                        ok = true
                        mirrorIndex = m
                        break
                    }
                }
                if !ok {
                    await MainActor.run { self.fail("下载 \(name) 失败，检查一下网络") }
                    return
                }
            }
            await MainActor.run { self.startBig() }
        }
    }

    private func startBig() {
        let s = spec
        fileName = "model.safetensors"
        lastBytes = 0
        lastTick = Date()
        if let r = resumeData {
            bigTask = bgSession.downloadTask(withResumeData: r)
            resumeData = nil
        } else {
            guard let url = URL(string: String(format: mirrors[mirrorIndex], s.repo, "model.safetensors")) else { return }
            bigTask = bgSession.downloadTask(with: url)
        }
        bigTask?.taskDescription = s.id
        bigTask?.resume()
    }

    func pause() {
        bigTask?.cancel(byProducingResumeData: { data in
            DispatchQueue.main.async {
                self.resumeData = data
                self.phase = .paused
                self.speed = 0
                UIApplication.shared.isIdleTimerDisabled = false
            }
        })
        bigTask = nil
    }

    func resume() {
        if resumeData != nil { phase = .downloading; UIApplication.shared.isIdleTimerDisabled = true; startBig() } else { download() }
    }

    func delete(_ s: LocalModelSpec? = nil) {
        let target = s ?? spec
        bigTask?.cancel()
        bigTask = nil
        resumeData = nil
        unload()
        try? FileManager.default.removeItem(at: folder(target))
        UserDefaults.standard.set(false, forKey: "modelDownloading")
        phase = .notDownloaded
        progress = 0
        speed = 0
    }

    private func fail(_ msg: String) {
        phase = .failed(msg)
        speed = 0
        UIApplication.shared.isIdleTimerDisabled = false
    }

    static func gb(_ b: Int64) -> String {
        let g = Double(b) / 1_000_000_000
        return g >= 1 ? String(format: "%.1f GB", g) : String(format: "%.0f MB", g * 1000)
    }

    // MARK: 推理

    #if canImport(MLXLLM)
    private var container: MLXLMCommon.ModelContainer?
    #endif

    func unload() {
        #if canImport(MLXLLM)
        container = nil
        #endif
        DispatchQueue.main.async { self.loaded = false }
    }

    #if canImport(MLXLLM)
    private func loadContainer() async throws -> MLXLMCommon.ModelContainer {
        if let c = container { return c }
        guard Self.deviceSupported else { throw AIError(message: "模拟器不能运行本地模型") }
        guard isComplete(spec) else { throw AIError(message: "本地模型还没下载") }
        await MainActor.run { self.loading = true }
        defer { Task { @MainActor in self.loading = false } }
        MLX.GPU.set(cacheLimit: 64 * 1024 * 1024)
        let config = ModelConfiguration(directory: folder(spec), extraEOSTokens: ["<|im_end|>"])
        let c = try await LLMModelFactory.shared.loadContainer(configuration: config)
        container = c
        await MainActor.run { self.loaded = true }
        return c
    }
    #endif

    /// 预热：打开速记页时先把模型读进内存
    func warmUp() {
        guard isReady else { return }
        #if canImport(MLXLLM)
        Task { _ = try? await loadContainer() }
        #endif
    }

    func stream(system: String, messages: [ChatMsg], maxTokens: Int = 700, temperature: Double = 0.3) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { cont in
            #if canImport(MLXLLM)
            let task = Task {
                do {
                    let c = try await self.loadContainer()
                    // 多轮对话拼成一条（本地模型上下文有限，只保留最近几轮）
                    var prompt = ""
                    let recent = messages.suffix(7)
                    if recent.count > 1 {
                        for m in recent.dropLast() {
                            prompt += (m.role == "user" ? "用户：" : "助手：") + m.content + "\n"
                        }
                        prompt += "用户："
                    }
                    prompt += (recent.last?.content ?? "") + " /no_think"
                    let params = GenerateParameters(maxTokens: maxTokens, maxKVSize: 4096, temperature: Float(temperature), topP: 0.9, repetitionPenalty: 1.05)
                    let session = ChatSession(c, instructions: system, generateParameters: params)
                    var filter = ThinkFilter()
                    for try await piece in session.streamResponse(to: prompt) {
                        if Task.isCancelled { break }
                        let out = filter.feed(piece)
                        if !out.isEmpty { cont.yield(out) }
                    }
                    cont.finish()
                } catch {
                    cont.finish(throwing: error)
                }
            }
            cont.onTermination = { _ in task.cancel() }
            #else
            cont.finish(throwing: AIError(message: "这个版本没有带本地模型"))
            #endif
        }
    }

    func complete(system: String, prompt: String, maxTokens: Int = 600, temperature: Double = 0.2) async throws -> String {
        var out = ""
        for try await p in stream(system: system, messages: [ChatMsg(role: "user", content: prompt)], maxTokens: maxTokens, temperature: temperature) {
            out += p
        }
        return CloudClient.stripThink(out)
    }
}

extension LocalLLM: URLSessionDownloadDelegate {
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let s = LocalModelSpec.get(downloadTask.taskDescription ?? selectedID)
        let small = s.files.filter { $0.0 != "model.safetensors" }.reduce(Int64(0)) { $0 + $1.1 }
        let total = s.totalBytes
        let now = Date()
        let dt = now.timeIntervalSince(lastTick)
        if dt >= 0.5 {
            let sp = Double(totalBytesWritten - lastBytes) / dt
            lastBytes = totalBytesWritten
            lastTick = now
            DispatchQueue.main.async {
                self.speed = self.speed == 0 ? sp : self.speed * 0.6 + sp * 0.4
                self.progress = Double(small + totalBytesWritten) / Double(total)
                if self.phase != .downloading { self.phase = .downloading }
            }
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let s = LocalModelSpec.get(downloadTask.taskDescription ?? selectedID)
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        let dest = folder(s).appendingPathComponent("model.safetensors")
        let size = ((try? FileManager.default.attributesOfItem(atPath: location.path))?[.size] as? NSNumber)?.int64Value ?? 0
        let expected = s.files.first { $0.0 == "model.safetensors" }?.1 ?? 0
        if status == 200 || status == 206, size == expected {
            try? FileManager.default.removeItem(at: dest)
            try? FileManager.default.moveItem(at: location, to: dest)
        }
        DispatchQueue.main.async {
            UserDefaults.standard.set(false, forKey: "modelDownloading")
            UIApplication.shared.isIdleTimerDisabled = false
            self.speed = 0
            if self.isComplete(s) {
                self.phase = .ready
                self.progress = 1
            } else if self.mirrorIndex + 1 < self.mirrors.count {
                // 换一个下载源再试
                self.mirrorIndex += 1
                self.phase = .downloading
                self.startBig()
            } else {
                self.fail("模型文件下载不完整，再试一次")
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error as NSError? else { return }
        if error.code == NSURLErrorCancelled { return }
        let data = error.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        DispatchQueue.main.async {
            self.resumeData = data
            if data == nil && self.mirrorIndex + 1 < self.mirrors.count {
                self.mirrorIndex += 1
                self.startBig()
            } else {
                self.phase = .paused
                self.speed = 0
                UIApplication.shared.isIdleTimerDisabled = false
            }
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async {
            self.backgroundCompletion?()
            self.backgroundCompletion = nil
        }
    }
}
