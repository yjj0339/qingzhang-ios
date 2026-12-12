import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// 一个能干活的大模型
enum AIEngineRef: Equatable {
    case local
    case apple
    case cloud(CloudProvider)

    var label: String {
        switch self {
        case .local: return "本地 " + LocalLLM.shared.spec.name
        case .apple: return "Apple 智能"
        case .cloud(let p): return p.shortLabel
        }
    }
    var isCloud: Bool { if case .cloud = self { return true } else { return false } }
}

/// AI 调度：按你的设置在 本地模型 / Apple 智能 / 云端各家 之间自动选择，一个不行自动换下一个
enum AI {

    static var onDeviceAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) { return OnDeviceLM.available }
        #endif
        return false
    }

    static func chain(_ task: AITask) -> [AIEngineRef] {
        let store = AIStore.shared
        let local: [AIEngineRef] = (LocalLLM.shared.isReady ? [.local] : []) + (store.useAppleAI && onDeviceAvailable ? [.apple] : [])
        let cloud: [AIEngineRef] = store.usableCloud.map { .cloud($0) }
        switch store.strategy {
        case .smart: return task == .parse ? local + cloud : cloud + local
        case .localFirst: return local + cloud
        case .cloudFirst: return cloud + local
        case .localOnly: return local
        case .cloudOnly: return cloud
        case .rulesOnly: return []
        }
    }

    static var available: Bool { !chain(.chat).isEmpty }
    static var cloudAvailable: Bool { !AIStore.shared.usableCloud.isEmpty }

    static var statusText: String {
        if let first = chain(.parse).first { return first.label }
        return "内置智能解析"
    }
    static var chatStatusText: String {
        if let first = chain(.chat).first { return first.label }
        return "还没有可用的大模型"
    }

    // MARK: 调用

    /// 一次性回答，返回 (内容, 用的哪个模型)
    /// 手机里有没有能用的模型（下载好的 Qwen 或 Apple 智能），按你的「先用谁」设置
    static var localAvailable: Bool { chain(.parse).contains { !$0.isCloud } }

    static func complete(_ task: AITask, system: String, prompt: String, maxTokens: Int = 700, temperature: Double = 0.3, allowLocal: Bool = true, localOnly: Bool = false) async -> (String, String)? {
        for e in chain(task) where (allowLocal || e != .local) && (!localOnly || !e.isCloud) {
            do {
                let r: String
                switch e {
                case .local: r = try await LocalLLM.shared.complete(system: system, prompt: prompt, maxTokens: maxTokens, temperature: temperature)
                case .apple:
                    #if canImport(FoundationModels)
                    if #available(iOS 26.0, *), let x = await OnDeviceLM.ask(system: system, prompt: prompt) { r = x } else { continue }
                    #else
                    continue
                    #endif
                case .cloud(let p):
                    let t0 = Date()
                    r = try await CloudClient.complete(p, system: system, messages: [ChatMsg(role: "user", content: prompt)],
                                                       maxTokens: maxTokens, temperature: temperature, timeout: task == .parse ? 15 : 40)
                    noteOK(p, t0)
                }
                if !r.isEmpty { return (r, e.label) }
            } catch {
                if case .cloud(let p) = e { noteFail(p, error) }
                continue
            }
        }
        return nil
    }

    struct StreamChunk { var text: String; var engine: String }

    /// 流式回答：第一个模型失败（还没吐字）就自动换下一个
    static func stream(_ task: AITask, system: String, messages: [ChatMsg], maxTokens: Int = 900, temperature: Double = 0.5) -> AsyncThrowingStream<StreamChunk, Error> {
        AsyncThrowingStream { cont in
            let job = Task {
                var lastError: Error = AIError(message: "还没有可用的大模型，去「我的 → AI 引擎」里下载本地模型或添加云端模型")
                for e in chain(task) {
                    var gotAny = false
                    do {
                        let s: AsyncThrowingStream<String, Error>
                        switch e {
                        case .local:
                            s = LocalLLM.shared.stream(system: system, messages: messages, maxTokens: maxTokens, temperature: temperature)
                        case .apple:
                            #if canImport(FoundationModels)
                            if #available(iOS 26.0, *) {
                                s = OnDeviceLM.stream(system: system, messages: messages)
                            } else { continue }
                            #else
                            continue
                            #endif
                        case .cloud(let p):
                            s = CloudClient.stream(p, system: system, messages: messages, maxTokens: maxTokens, temperature: temperature)
                        }
                        let t0 = Date()
                        for try await piece in s {
                            if Task.isCancelled { break }
                            gotAny = true
                            cont.yield(StreamChunk(text: piece, engine: e.label))
                        }
                        if case .cloud(let p) = e { noteOK(p, t0) }
                        if gotAny { cont.finish(); return }
                    } catch {
                        lastError = error
                        if case .cloud(let p) = e { noteFail(p, error) }
                        if gotAny { cont.finish(throwing: error); return }
                    }
                }
                cont.finish(throwing: lastError)
            }
            cont.onTermination = { _ in job.cancel() }
        }
    }

    /// 旧接口：问一句（自动带上回答约束、清掉 Markdown 符号）
    static func ask(system: String, prompt: String, timeout: Double = 20) async -> String? {
        guard let r = await complete(.chat, system: system + "\n" + styleRules, prompt: prompt,
                                     maxTokens: AIStore.shared.replyLength.maxTokens)?.0 else { return nil }
        return AIStore.shared.plainReply ? tidy(r) : r
    }

    // MARK: 回答约束（「我的 → AI 引擎 → 回答风格」里设置）

    static var styleRules: String {
        let s = AIStore.shared
        var r = """
        【回答要求，必须遵守】
        \(s.replyLength.rule)
        - 直接回答，不寒暄，不复述问题，不写开场白，不写“总结”“希望对你有帮助”之类的话。
        - 只根据提供的数据说话；数据里没有的数字、预算分配、计划一律不编。数据是空的就一句话说明，提醒先记几笔。
        - 金额写成 ¥12.5 这样，能算的要算准。
        """
        if s.plainReply {
            r += "\n- 只用纯文字：不要用 #、*、**、---、表格和 emoji。需要分点时每行一条，用“·”开头。"
        }
        let rule = s.replyRule.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rule.isEmpty { r += "\n- 用户的额外要求（优先遵守）：\(rule)" }
        return r
    }

    /// 把模型偶尔还会带出来的 Markdown 符号清掉，变成干净的纯文字
    static func tidy(_ raw: String) -> String {
        var out: [String] = []
        for var line in raw.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.range(of: "^([-*_=]\\s*){3,}$", options: .regularExpression) != nil { continue }   // --- *** 分割线
            if t.hasPrefix("|") { line = t.replacingOccurrences(of: "|", with: " ").trimmingCharacters(in: .whitespaces) }  // 表格
            if line.range(of: "^\\s*[-:| ]+$", options: .regularExpression) != nil { continue }
            line = line.replacingOccurrences(of: "^\\s*#{1,6}\\s*", with: "", options: .regularExpression)
            line = line.replacingOccurrences(of: "^\\s*[-*+]\\s+", with: "· ", options: .regularExpression)
            line = line.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "__", with: "")
            line = line.replacingOccurrences(of: "`", with: "")
            // 标题里的装饰 emoji（🎯 📊 🧠 …）
            line = String(String.UnicodeScalarView(line.unicodeScalars.filter { u in
                if u.value == 0xFE0F || u.value == 0x200D { return false }
                if u.value >= 0x1F000 { return false }
                if u.value >= 0x2600 && u.value < 0x2800 && u.properties.isEmoji { return false }
                return true
            }))
            line = line.trimmingCharacters(in: .whitespaces)
            if line.hasSuffix("：") || line.hasSuffix(":"), line.count <= 8 { continue }   // “今日建议：”这种空标题
            if line.isEmpty { if out.last?.isEmpty == false { out.append("") }; continue }
            out.append(line)
        }
        while out.last?.isEmpty == true { out.removeLast() }
        return out.joined(separator: "\n")
    }

    /// 卡片里只放得下几行：超出的截掉
    static func clip(_ s: String, lines: Int, chars: Int) -> String {
        let ls = s.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.prefix(lines)
        var r = ls.joined(separator: "\n")
        if r.count > chars { r = String(r.prefix(chars)) + "…" }
        return r
    }

    private static func noteOK(_ p: CloudProvider, _ t0: Date) {
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        DispatchQueue.main.async { AIStore.shared.update(p.id) { $0.lastOK = Date(); $0.lastLatencyMs = ms; $0.lastError = nil } }
    }
    private static func noteFail(_ p: CloudProvider, _ e: Error) {
        DispatchQueue.main.async { AIStore.shared.update(p.id) { $0.lastError = e.localizedDescription } }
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
        let kcal: Double?
        let grams: Double?
        let meal: String?
    }

    static var parseSystem: String {
        let f = Fmt.make("yyyy-MM-dd HH:mm EEEE")
        let exp = Cats.expense.map { "\($0.id)=\($0.name)" }.joined(separator: ",")
        let inc = Cats.incomeList.map { "\($0.id)=\($0.name)" }.joined(separator: ",")
        return """
        你是记账和生活助理。把用户说的话拆成多条记录，只输出一个 JSON 数组，不要任何解释，不要代码块标记。
        每条：{"kind":"expense|income|todo|habit|focus|countdown|food","amount":数字或null,"category":"分类id","title":"简短标题(2-8字)","date":"yyyy-MM-dd HH:mm","count":次数,"minutes":分钟,"kcal":千卡,"grams":克,"meal":"breakfast|lunch|dinner|snack|exercise"}
        支出分类id：\(exp)
        收入分类id：\(inc)
        规则：
        - 一句话里有几笔钱就拆几条；“AA”“我付了320他转我160”这种要分别记一笔支出和一笔收入。
        - 金额是人民币元，“三十五”=35，“八块五”=8.5，“一万二”=12000。
        - habit 的 title 用习惯名（喝水/跑步/阅读/早睡…），count 是次数；focus 填 minutes；todo 的 date 是要做的时间；countdown 的 date 是那一天。
        - 没说日期就是今天；“昨天”“上周五”要换算成具体日期。
        - 说“吃了/喝了什么”但没说钱 → 每样食物一条 food，title 写食物名，按常见份量估 grams 和 kcal，meal 写哪一顿；没说钱的吃喝不要记成 expense 或 todo。
        - “午饭35”“奶茶18块”这种带钱的是 expense\(CalorieProfile.enabled ? "；如果同时说了“吃了/喝了”，再额外加一条 food" : "")。\(CalorieProfile.enabled ? "\n- 跑步、游泳等运动带时长或距离时，除了 habit，再加一条 food：meal 为 exercise，title 写“跑步 30分钟”，kcal 是消耗（体重约 \(Int(CalorieProfile.weightKg)) 公斤）。" : "")
        现在是 \(f.string(from: Date()))。
        例：输入“午饭三十五，明天下午三点开会” → [{"kind":"expense","amount":35,"category":"food","title":"午饭","date":"\(Fmt.make("yyyy-MM-dd").string(from: Date())) 12:00","count":1,"minutes":0},{"kind":"todo","amount":null,"category":"other","title":"开会","date":"\(Fmt.make("yyyy-MM-dd").string(from: Date().addingTimeInterval(86400))) 15:00","count":1,"minutes":0}]
        """
    }

    /// allowLocal = false：在后台（快捷指令、Siri）时不加载手机里的大模型，免得内存不够被系统关掉
    static func parse(_ text: String, allowLocal: Bool = true) async -> [ParsedItem]? {
        guard !chain(.parse).isEmpty else { return nil }
        guard let out = await complete(.parse, system: parseSystem, prompt: text, maxTokens: 600, temperature: 0.1, allowLocal: allowLocal) else { return nil }
        return decodeItems(out.0)
    }

    static func decodeItems(_ out: String) -> [ParsedItem]? {
        guard let s = out.firstIndex(of: "["), let e = out.lastIndex(of: "]"), s < e,
              let data = String(out[s...e]).data(using: .utf8),
              let raws = try? JSONDecoder().decode([RawItem].self, from: data) else { return nil }
        let df = Fmt.make("yyyy-MM-dd HH:mm")
        let df2 = Fmt.make("yyyy-MM-dd")
        let items: [ParsedItem] = raws.compactMap { r in
            guard let kind = ItemKind(rawValue: r.kind) else { return nil }
            var it = ParsedItem(kind: kind)
            it.cents = Int(((r.amount ?? 0) * 100).rounded())
            it.title = r.title ?? ""
            if let d = r.date {
                if let dd = df.date(from: d) { it.date = dd; it.hasTime = !d.hasSuffix("00:00") && !d.hasSuffix("12:00") }
                else if let dd = df2.date(from: d) { it.date = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: dd) ?? dd }
            }
            it.count = max(1, r.count ?? 1)
            it.minutes = r.minutes ?? 0
            let cat = r.category ?? ""
            if kind == .expense { it.category = Cats.expense.contains { $0.id == cat } ? cat : SmartParser.category(for: it.title, income: false) }
            if kind == .income { it.category = Cats.incomeList.contains { $0.id == cat } ? cat : SmartParser.category(for: it.title, income: true) }
            if (kind == .expense || kind == .income) && it.cents <= 0 { return nil }
            if kind == .focus && it.minutes <= 0 { return nil }
            if kind == .food {
                it.title = it.title.isEmpty ? "食物" : it.title
                it.grams = max(0, r.grams ?? 0)
                it.kcal = Int((r.kcal ?? 0).rounded())
                it.meal = Meal(rawValue: r.meal ?? "")?.rawValue ?? Meal.guess(it.date).rawValue
                it.hasTime = true
                if it.meal != Meal.exercise.rawValue, let f = FoodDB.find(it.title) {
                    if it.grams <= 0 { it.grams = f.defaultUnit.grams }
                    it.kcal = f.kcal(grams: it.grams)
                    let m = f.macros(grams: it.grams)
                    it.protein = m.0; it.fat = m.1; it.carb = m.2
                }
                if it.kcal <= 0 && it.meal != Meal.exercise.rawValue { it.needsCheck = true }
            }
            return it
        }
        return items.isEmpty ? nil : items
    }

    // MARK: 截图兜底：规则认不出时，把识别出的文字交给大模型

    /// localOnly = true：只用手机里的模型（截图内容不出手机）
    static func parseOCR(_ raw: String, shotDate: Date, localOnly: Bool = false) async -> [ParsedItem]? {
        guard AIStore.shared.aiForScreenshots, raw.count > 6 else { return nil }
        guard localOnly ? localAvailable : !chain(.parse).isEmpty else { return nil }
        let exp = Cats.expense.map { "\($0.id)=\($0.name)" }.joined(separator: ",")
        let inc = Cats.incomeList.map { "\($0.id)=\($0.name)" }.joined(separator: ",")
        let system = """
        下面是手机截图里用文字识别读出来的内容（可能有错字、顺序可能乱）。找出里面真实发生的每一笔付款或收款，只输出 JSON 数组，不要解释。
        每条：{"kind":"expense|income","amount":数字,"category":"分类id","title":"商家或用途","date":"yyyy-MM-dd HH:mm"}
        支出分类id：\(exp)
        收入分类id：\(inc)
        注意：
        1. 一张订单只算一笔。电商订单页（京东、淘宝、拼多多、美团等）只取“实付款 / 实付 / 合计”后面的钱。
        2. 到手价、券后价、原价、划线价、共减、优惠、红包、运费险、余额、单价都不是这笔账的金额。
        3. 订单编号、手机号、快递员、地址、门牌号里的数字都不是金额。
        4. title 写买的东西的简称（比如“毛线帽”“柠檬水”），没有商品就写商家名，不超过 8 个字。
        5. 金额必须是截图文字里原样出现过的数字，不要自己算、不要编。
        没写时间就用 \(Fmt.make("yyyy-MM-dd HH:mm").string(from: shotDate))。如果根本不是账单就输出 []。
        """
        guard let out = await complete(.parse, system: system, prompt: String(raw.prefix(2500)), maxTokens: 600, temperature: 0.1, localOnly: localOnly),
              var items = decodeItems(out.0) else { return nil }
        items = items.filter { ($0.kind == .expense || $0.kind == .income) && appears($0.cents, in: raw) }
        for i in items.indices {
            items[i].source = "screenshot"
            items[i].merchant = items[i].title
            items[i].hasTime = true
            items[i].fingerprint = "\(items[i].cents)|\(Int(items[i].date.timeIntervalSince1970 / 60))"
        }
        return items.isEmpty ? nil : items
    }

    /// 金额在截图文字里真的出现过（26.15 / 26.1 / 26），防止模型编数字
    static func appears(_ cents: Int, in raw: String) -> Bool {
        guard cents > 0 else { return false }
        let t = raw.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: " ", with: "")
        let y = cents / 100, f = cents % 100
        var forms = [String(format: "%d.%02d", y, f)]
        if f % 10 == 0 { forms.append(String(format: "%d.%d", y, f / 10)) }
        if f == 0 { forms.append("\(y)") }
        return forms.contains { form in
            t.range(of: "(?<![\\d.])" + NSRegularExpression.escapedPattern(for: form) + "(?![\\d])", options: .regularExpression) != nil
        }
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
        let session = LanguageModelSession(instructions: system)
        do {
            let r = try await session.respond(to: prompt)
            return r.content
        } catch {
            return nil
        }
    }
    static func stream(system: String, messages: [ChatMsg]) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { cont in
            let task = Task {
                var prompt = ""
                for m in messages.suffix(7).dropLast() { prompt += (m.role == "user" ? "用户：" : "助手：") + m.content + "\n" }
                prompt += messages.last?.content ?? ""
                let session = LanguageModelSession(instructions: system)
                do {
                    var sent = ""
                    for try await snap in session.streamResponse(to: prompt) {
                        let full = snap.content
                        if full.hasPrefix(sent) {
                            let piece = String(full.dropFirst(sent.count))
                            if !piece.isEmpty { cont.yield(piece) }
                        } else if !full.isEmpty {
                            cont.yield(full)
                        }
                        sent = full
                    }
                    cont.finish()
                } catch {
                    cont.finish(throwing: error)
                }
            }
            cont.onTermination = { _ in task.cancel() }
        }
    }
}
#endif
