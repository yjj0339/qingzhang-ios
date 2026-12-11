import Foundation
import Security
#if canImport(FoundationModels)
import FoundationModels
#endif

/// AI：优先用 iPhone 本机的苹果大模型（不联网、免费）；也可以在「我的」里填一个云端模型（比如智谱 GLM 免费版）
enum AI {
    static let defaultEndpoint = "https://open.bigmodel.cn/api/paas/v4/chat/completions"
    static let defaultModel = "glm-4-flash"

    static var endpoint: String { UserDefaults.standard.string(forKey: "aiEndpoint").flatMap { $0.isEmpty ? nil : $0 } ?? defaultEndpoint }
    static var model: String { UserDefaults.standard.string(forKey: "aiModel").flatMap { $0.isEmpty ? nil : $0 } ?? defaultModel }
    static var key: String { Keychain.get("aiKey") ?? "" }

    static var onDeviceAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) { return OnDeviceLM.available }
        #endif
        return false
    }
    static var cloudAvailable: Bool { !key.isEmpty }
    static var available: Bool { onDeviceAvailable || cloudAvailable }
    static var statusText: String {
        if onDeviceAvailable { return "本机 Apple 智能" }
        if cloudAvailable { return "云端 · \(model)" }
        return "内置智能解析"
    }

    /// 通用问答
    static func ask(system: String, prompt: String, timeout: Double = 20) async -> String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), OnDeviceLM.available {
            if let r = await OnDeviceLM.ask(system: system, prompt: prompt) { return r }
        }
        #endif
        if cloudAvailable { return await cloud(system: system, prompt: prompt, timeout: timeout) }
        return nil
    }

    static func cloud(system: String, prompt: String, timeout: Double) async -> String? {
        guard let url = URL(string: endpoint) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let body: [String: Any] = [
            "model": model,
            "temperature": 0.2,
            "messages": [["role": "system", "content": system], ["role": "user", "content": prompt]]
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let res = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: res.0) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let msg = choices.first?["message"] as? [String: Any],
              let content = msg["content"] as? String else { return nil }
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: 一句话 → 结构化记录（AI 精修）

    struct RawItem: Decodable {
        let kind: String
        let amount: Double?
        let category: String?
        let title: String?
        let date: String?
        let count: Int?
        let minutes: Int?
    }

    static func parse(_ text: String) async -> [ParsedItem]? {
        guard available else { return nil }
        let f = Fmt.make("yyyy-MM-dd HH:mm EEEE")
        let exp = Cats.expense.map { "\($0.id)=\($0.name)" }.joined(separator: ",")
        let inc = Cats.incomeList.map { "\($0.id)=\($0.name)" }.joined(separator: ",")
        let system = """
        你是记账和生活助理。把用户说的话拆成多条记录，只输出 JSON 数组，不要任何解释。
        每条格式：{"kind":"expense|income|todo|habit|focus|countdown","amount":数字或null,"category":"分类id","title":"简短标题","date":"yyyy-MM-dd HH:mm","count":次数,"minutes":分钟}
        支出分类id：\(exp)
        收入分类id：\(inc)
        habit 的 title 用习惯名（喝水/跑步/阅读…），focus 填 minutes，todo 的 date 是要做的时间，countdown 的 date 是那一天。
        现在是 \(f.string(from: Date()))。
        """
        guard let out = await ask(system: system, prompt: text, timeout: 12),
              let s = out.firstIndex(of: "["), let e = out.lastIndex(of: "]"), s < e,
              let data = String(out[s...e]).data(using: .utf8),
              let raws = try? JSONDecoder().decode([RawItem].self, from: data) else { return nil }
        let df = Fmt.make("yyyy-MM-dd HH:mm")
        let items: [ParsedItem] = raws.compactMap { r in
            guard let kind = ItemKind(rawValue: r.kind) else { return nil }
            var it = ParsedItem(kind: kind)
            it.cents = Int(((r.amount ?? 0) * 100).rounded())
            it.title = r.title ?? ""
            if let d = r.date, let dd = df.date(from: d) { it.date = dd; it.hasTime = !d.hasSuffix("00:00") }
            it.count = max(1, r.count ?? 1)
            it.minutes = r.minutes ?? 0
            let cat = r.category ?? ""
            if kind == .expense { it.category = Cats.expense.contains { $0.id == cat } ? cat : SmartParser.category(for: it.title, income: false) }
            if kind == .income { it.category = Cats.incomeList.contains { $0.id == cat } ? cat : SmartParser.category(for: it.title, income: true) }
            if (kind == .expense || kind == .income) && it.cents <= 0 { return nil }
            return it
        }
        return items.isEmpty ? nil : items
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
enum OnDeviceLM {
    static var available: Bool {
        switch SystemLanguageModel.default.availability {
        case .available: return true
        default: return false
        }
    }
    static func ask(system: String, prompt: String) async -> String? {
        let session = LanguageModelSession()
        let full = system + "\n\n用户：" + prompt
        do {
            let r = try await session.respond(to: full)
            return r.content
        } catch {
            return nil
        }
    }
}
#endif

enum Keychain {
    static func set(_ key: String, _ value: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
        if value.isEmpty { return }
        var add = q
        add[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }
    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
}
