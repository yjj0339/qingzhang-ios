import Foundation

struct ChatMsg: Codable, Equatable {
    var role: String       // system / user / assistant
    var content: String
}

struct AIError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// 云端大模型请求：OpenAI 兼容 + Claude 原生，支持流式输出、获取模型列表、测试连接
enum CloudClient {

    // MARK: 地址

    static func base(_ p: CloudProvider) -> String {
        var b = p.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while b.hasSuffix("/") { b.removeLast() }
        for tail in ["/chat/completions", "/v1/messages", "/messages", "/models"] where b.hasSuffix(tail) {
            b = String(b.dropLast(tail.count))
        }
        return b
    }

    static func chatURL(_ p: CloudProvider) -> URL? {
        switch p.proto {
        case .openai: return URL(string: base(p) + "/chat/completions")
        case .anthropic:
            let b = base(p)
            return URL(string: b.hasSuffix("/v1") ? b + "/messages" : b + "/v1/messages")
        }
    }

    static func modelsURL(_ p: CloudProvider) -> URL? {
        switch p.proto {
        case .openai: return URL(string: base(p) + "/models")
        case .anthropic:
            let b = base(p)
            return URL(string: b.hasSuffix("/v1") ? b + "/models" : b + "/v1/models")
        }
    }

    static func headers(_ p: CloudProvider, key: String) -> [String: String] {
        var h = ["Content-Type": "application/json"]
        switch p.auth {
        case .bearer: if !key.isEmpty { h["Authorization"] = "Bearer " + key }
        case .apiKey: h["api-key"] = key
        case .xApiKey: h["x-api-key"] = key
        case .none: break
        }
        if p.proto == .anthropic { h["anthropic-version"] = "2023-06-01" }
        for line in p.extraHeaders.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2, !parts[0].isEmpty { h[parts[0]] = parts[1] }
        }
        return h
    }

    static func body(_ p: CloudProvider, system: String, messages: [ChatMsg], maxTokens: Int?, temperature: Double?, stream: Bool) -> [String: Any] {
        var b: [String: Any] = ["model": p.model, "stream": stream]
        let t = temperature ?? p.temperature
        b["temperature"] = t
        switch p.proto {
        case .openai:
            var msgs: [[String: String]] = []
            if !system.isEmpty { msgs.append(["role": "system", "content": system]) }
            msgs += messages.map { ["role": $0.role, "content": $0.content] }
            b["messages"] = msgs
            b["max_tokens"] = maxTokens ?? p.maxTokens
        case .anthropic:
            if !system.isEmpty { b["system"] = system }
            b["messages"] = messages.filter { $0.role != "system" }.map { ["role": $0.role, "content": $0.content] }
            b["max_tokens"] = maxTokens ?? p.maxTokens
        }
        // 火山 Agent Plan：默认不开深度思考（快、省积分）；几个关不掉思考的模型用最低档。自己在额外参数里写了就听你的
        if p.proto == .openai, base(p).contains("/api/plan/") {
            let mustThink = ["minimax-m4", "glm-5.3", "glm-5.3-flash", "glm-5.4", "kimi-k3.1-pro", "kimi-k3"]
            b["reasoning_effort"] = mustThink.contains(p.model.lowercased()) ? "low" : "none"
        }
        if let d = p.extraBody.data(using: .utf8), !p.extraBody.isEmpty,
           let extra = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            for (k, v) in extra { b[k] = v }
        }
        return b
    }

    static func request(_ p: CloudProvider, system: String, messages: [ChatMsg], maxTokens: Int?, temperature: Double?, stream: Bool, timeout: Double) throws -> URLRequest {
        guard let url = chatURL(p) else { throw AIError(message: "接口地址不对") }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = "POST"
        let key = p.key
        for (k, v) in headers(p, key: key) { req.setValue(v, forHTTPHeaderField: k) }
        req.httpBody = try JSONSerialization.data(withJSONObject: body(p, system: system, messages: messages, maxTokens: maxTokens, temperature: temperature, stream: stream))
        return req
    }

    // MARK: 一次性回复

    static func complete(_ p: CloudProvider, system: String, messages: [ChatMsg], maxTokens: Int? = nil, temperature: Double? = nil, timeout: Double = 30) async throws -> String {
        let req = try request(p, system: system, messages: messages, maxTokens: maxTokens, temperature: temperature, stream: false, timeout: timeout)
        let (data, resp) = try await session.data(for: req)
        try check(resp, data)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw AIError(message: "返回内容看不懂") }
        let text: String?
        switch p.proto {
        case .openai:
            let msg = ((obj["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])
            text = msg?["content"] as? String
            if (text ?? "").isEmpty, let r = msg?["reasoning_content"] as? String, !r.isEmpty {
                throw AIError(message: "模型一直在思考，没来得及回答。换个不思考的模型，或把「最多回答字数」调大")
            }
        case .anthropic:
            text = (obj["content"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined()
        }
        guard let t = text else { throw AIError(message: "返回内容是空的") }
        return stripThink(t)
    }

    // MARK: 流式输出（一个字一个字出来）

    static func stream(_ p: CloudProvider, system: String, messages: [ChatMsg], maxTokens: Int? = nil, temperature: Double? = nil, timeout: Double = 60) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { cont in
            let task = Task {
                do {
                    let req = try request(p, system: system, messages: messages, maxTokens: maxTokens, temperature: temperature, stream: true, timeout: timeout)
                    let (bytes, resp) = try await session.bytes(for: req)
                    if let h = resp as? HTTPURLResponse, h.statusCode >= 400 {
                        var data = Data()
                        for try await b in bytes { data.append(b); if data.count > 4000 { break } }
                        try check(resp, data)
                    }
                    var filter = ThinkFilter()
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if payload == "[DONE]" { break }
                        guard let d = payload.data(using: .utf8),
                              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
                        var piece: String? = nil
                        switch p.proto {
                        case .openai:
                            let delta = (obj["choices"] as? [[String: Any]])?.first?["delta"] as? [String: Any]
                            piece = delta?["content"] as? String
                        case .anthropic:
                            if (obj["type"] as? String) == "content_block_delta" {
                                piece = (obj["delta"] as? [String: Any])?["text"] as? String
                            }
                            if (obj["type"] as? String) == "error" {
                                let m = (obj["error"] as? [String: Any])?["message"] as? String ?? "出错了"
                                throw AIError(message: m)
                            }
                        }
                        if let s = piece, !s.isEmpty {
                            let out = filter.feed(s)
                            if !out.isEmpty { cont.yield(out) }
                        }
                        if Task.isCancelled { break }
                    }
                    cont.finish()
                } catch {
                    cont.finish(throwing: error)
                }
            }
            cont.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: 模型列表 / 测试

    static func listModels(_ p: CloudProvider, key: String? = nil) async throws -> [String] {
        // 火山 Agent Plan 没有模型列表接口：直接给内置的全部模型
        if base(p).contains("/api/plan/"), let pre = Presets.get("volcplan") { return pre.models }
        guard let url = modelsURL(p) else { throw AIError(message: "接口地址不对") }
        var req = URLRequest(url: url, timeoutInterval: 15)
        for (k, v) in headers(p, key: key ?? p.key) where k != "Content-Type" { req.setValue(v, forHTTPHeaderField: k) }
        let (data, resp) = try await session.data(for: req)
        try check(resp, data)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        let list = (obj["data"] as? [[String: Any]]) ?? (obj["models"] as? [[String: Any]]) ?? []
        let ids = list.compactMap { ($0["id"] as? String) ?? ($0["name"] as? String) }
            .map { $0.hasPrefix("models/") ? String($0.dropFirst(7)) : $0 }
        return Array(Set(ids)).sorted()
    }

    /// 测试：真的问一句，返回耗时
    static func test(_ p: CloudProvider) async -> (ok: Bool, ms: Int, message: String) {
        let t0 = Date()
        do {
            let r = try await complete(p, system: "你是测试助手。", messages: [ChatMsg(role: "user", content: "请只回答：连接成功")],
                                       maxTokens: 64, temperature: 0, timeout: 25)
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return (true, ms, r.isEmpty ? "连接成功" : String(r.prefix(30)))
        } catch {
            return (false, 0, error.localizedDescription)
        }
    }

    // MARK: 工具

    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 60
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    static func check(_ resp: URLResponse, _ data: Data) throws {
        guard let h = resp as? HTTPURLResponse else { return }
        if (200..<300).contains(h.statusCode) { return }
        var detail = ""
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let e = obj["error"] as? [String: Any] { detail = (e["message"] as? String) ?? "" }
            else if let m = obj["message"] as? String { detail = m }
            else if let e = obj["error"] as? String { detail = e }
        }
        let head: String
        switch h.statusCode {
        case 401, 403: head = "密钥不对或没有权限"
        case 402: head = "账户余额不足"
        case 404: head = "地址或模型名不对"
        case 429: head = "请求太频繁或额度用完了"
        case 400: head = "请求参数不被接受"
        case 500...599: head = "对方服务器出错了"
        default: head = "出错了（\(h.statusCode)）"
        }
        throw AIError(message: detail.isEmpty ? head : head + "：" + String(detail.prefix(80)))
    }

    static func stripThink(_ s: String) -> String {
        var t = s
        if let r = t.range(of: "<think>"), let e = t.range(of: "</think>", range: r.upperBound..<t.endIndex) {
            t.removeSubrange(r.lowerBound..<e.upperBound)
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// 把推理模型输出里的 <think>…</think> 过滤掉（流式）
struct ThinkFilter {
    private var buffer = ""
    private var inThink = false
    private var started = false

    mutating func feed(_ s: String) -> String {
        buffer += s
        var out = ""
        while true {
            if inThink {
                if let r = buffer.range(of: "</think>") {
                    buffer = String(buffer[r.upperBound...])
                    inThink = false
                    continue
                }
                // 只保留尾巴，防止标签被切开
                if buffer.count > 10 { buffer = String(buffer.suffix(10)) }
                return out
            }
            if let r = buffer.range(of: "<think>") {
                out += buffer[..<r.lowerBound]
                buffer = String(buffer[r.upperBound...])
                inThink = true
                continue
            }
            // 末尾可能是半个 "<think" 标签，先留着
            if let lt = buffer.lastIndex(of: "<"), "<think>".hasPrefix(String(buffer[lt...])) {
                out += buffer[..<lt]
                buffer = String(buffer[lt...])
            } else {
                out += buffer
                buffer = ""
            }
            if !started {
                let trimmed = out.drop { $0 == "\n" || $0 == " " }
                out = String(trimmed)
                if !out.isEmpty { started = true }
            }
            return out
        }
    }
}
