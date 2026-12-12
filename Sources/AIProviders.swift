import Foundation
import Security
import SwiftUI

// MARK: - 云端大模型：厂商预设 + 你自己加的

enum AIProtocol: String, Codable, CaseIterable {
    case openai      // OpenAI 兼容（绝大多数厂商）
    case anthropic   // Claude 原生格式
    var label: String { self == .openai ? "OpenAI 兼容" : "Claude 格式" }
}

enum AuthStyle: String, Codable, CaseIterable {
    case bearer      // Authorization: Bearer xxx
    case apiKey      // api-key: xxx（Azure 等）
    case xApiKey     // x-api-key: xxx（Claude）
    case none        // 本地 Ollama / LM Studio 不需要
    var label: String {
        switch self {
        case .bearer: return "Bearer 令牌"
        case .apiKey: return "api-key 请求头"
        case .xApiKey: return "x-api-key 请求头"
        case .none: return "不需要密钥"
        }
    }
}

struct ProviderPreset: Identifiable {
    let id: String
    let name: String
    let baseURL: String
    var proto: AIProtocol = .openai
    var auth: AuthStyle = .bearer
    let models: [String]
    var keyURL: String = ""
    var tag: String = ""
    var note: String = ""
    var extraBody: String = ""      // 额外请求参数（JSON）
    var region: String = "国内"
    var color: Color = Theme.accent
    var vision: String = ""         // 能看图的模型（拍食物用）；"=" 表示和聊天模型相同
    var initial: String { String(name.prefix(1)) }
}

enum Presets {
    static let all: [ProviderPreset] = [
        ProviderPreset(id: "deepseek", name: "DeepSeek", baseURL: "https://api.deepseek.com/v1",
                       models: ["deepseek-chat", "deepseek-reasoner"], keyURL: "https://platform.deepseek.com/api_keys",
                       tag: "便宜好用", color: Color(red: 0.30, green: 0.42, blue: 0.98)),
        ProviderPreset(id: "zhipu", name: "智谱 GLM", baseURL: "https://open.bigmodel.cn/api/paas/v4",
                       models: ["glm-4-flash", "glm-4-flash-250414", "glm-4-air", "glm-4-plus", "glm-4.5-air", "glm-4.5"],
                       keyURL: "https://open.bigmodel.cn/usercenter/apikeys", tag: "有免费模型",
                       color: Color(red: 0.20, green: 0.45, blue: 0.95), vision: "glm-4v-flash"),
        ProviderPreset(id: "qwen", name: "通义千问", baseURL: "https://dashscope.aliyuncs.com/compatible-mode/v1",
                       models: ["qwen-plus", "qwen-turbo", "qwen-max", "qwen-long", "qwen3-235b-a22b"],
                       keyURL: "https://bailian.console.aliyun.com/?apiKey=1", tag: "新用户送额度",
                       extraBody: "{\"enable_thinking\": false}", color: Color(red: 0.42, green: 0.32, blue: 0.95), vision: "qwen-vl-max"),
        ProviderPreset(id: "doubao", name: "豆包", baseURL: "https://ark.cn-beijing.volces.com/api/v3",
                       models: ["doubao-seed-1-6-250615", "doubao-seed-1-6-flash-250615", "doubao-1-5-pro-32k-250115", "doubao-1-5-lite-32k-250115"],
                       keyURL: "https://console.volcengine.com/ark/region:ark+cn-beijing/apiKey", tag: "新用户送额度",
                       note: "模型名也可以填方舟控制台里 ep- 开头的接入点 ID", color: Color(red: 0.16, green: 0.55, blue: 0.98), vision: "doubao-1-5-vision-pro-32k-250115"),
        // 火山方舟 Agent Plan（包月套餐，按积分扣）：地址是 /api/plan/v3，没有模型列表接口，所以这里列全
        ProviderPreset(id: "volcplan", name: "火山 Agent Plan", baseURL: "https://ark.cn-beijing.volces.com/api/plan/v3",
                       models: ["deepseek-v4-flash", "doubao-seed-2.0-mini", "doubao-seed-2.1-lite", "deepseek-v4.1-flash", "glm-5.3-flash",
                                "deepseek-v4.1-flash-economy", "minimax-m4", "doubao-seed-2.1-pro", "doubao-seed-evolving",
                                "kimi-k3.1-pro", "glm-5.4", "glm-5.3", "kimi-k2.8-preview", "deepseek-v4-pro"],
                       keyURL: "https://console.volcengine.com/ark/region:ark+cn-beijing/apiKey", tag: "包月套餐",
                       note: "套餐专用地址 /api/plan/v3。默认自动关掉深度思考（关不掉的模型用最低档），回答快、省积分。deepseek-v4-flash 0.5 倍、doubao-seed-2.0-mini 0.25 倍最省",
                       color: Color(red: 0.16, green: 0.55, blue: 0.98), vision: "doubao-seed-2.0-mini"),
        ProviderPreset(id: "kimi", name: "Kimi", baseURL: "https://api.moonshot.cn/v1",
                       models: ["moonshot-v1-8k", "moonshot-v1-32k", "kimi-latest", "kimi-k2-0711-preview"],
                       keyURL: "https://platform.moonshot.cn/console/api-keys", color: Color(red: 0.12, green: 0.12, blue: 0.18), vision: "moonshot-v1-8k-vision-preview"),
        ProviderPreset(id: "siliconflow", name: "硅基流动", baseURL: "https://api.siliconflow.cn/v1",
                       models: ["Qwen/Qwen2.5-7B-Instruct", "THUDM/glm-4-9b-chat", "Qwen/Qwen3-8B", "deepseek-ai/DeepSeek-V3", "deepseek-ai/DeepSeek-R1"],
                       keyURL: "https://cloud.siliconflow.cn/account/ak", tag: "多个免费模型",
                       color: Color(red: 0.49, green: 0.30, blue: 0.95), vision: "Qwen/Qwen2.5-VL-72B-Instruct"),
        ProviderPreset(id: "qianfan", name: "文心一言", baseURL: "https://qianfan.baidubce.com/v2",
                       models: ["ernie-4.5-turbo-32k", "ernie-speed-128k", "ernie-lite-8k", "ernie-4.0-turbo-8k"],
                       keyURL: "https://console.bce.baidu.com/iam/#/iam/apikey/list", tag: "有免费模型",
                       color: Color(red: 0.14, green: 0.38, blue: 0.95)),
        ProviderPreset(id: "hunyuan", name: "腾讯混元", baseURL: "https://api.hunyuan.cloud.tencent.com/v1",
                       models: ["hunyuan-lite", "hunyuan-turbo", "hunyuan-standard", "hunyuan-large"],
                       keyURL: "https://console.cloud.tencent.com/hunyuan/api-key", tag: "lite 免费",
                       color: Color(red: 0.10, green: 0.55, blue: 0.95), vision: "hunyuan-vision"),
        ProviderPreset(id: "minimax", name: "MiniMax", baseURL: "https://api.minimaxi.com/v1",
                       models: ["MiniMax-M1", "MiniMax-Text-01"], keyURL: "https://platform.minimaxi.com/user-center/basic-information/interface-key",
                       color: Color(red: 0.93, green: 0.27, blue: 0.40)),
        ProviderPreset(id: "stepfun", name: "阶跃星辰", baseURL: "https://api.stepfun.com/v1",
                       models: ["step-1-8k", "step-1-flash", "step-2-16k"], keyURL: "https://platform.stepfun.com/interface-key",
                       color: Color(red: 0.20, green: 0.70, blue: 0.62), vision: "step-1v-8k"),
        ProviderPreset(id: "spark", name: "讯飞星火", baseURL: "https://spark-api-open.xf-yun.com/v1",
                       models: ["lite", "generalv3.5", "4.0Ultra", "max-32k"], keyURL: "https://console.xfyun.cn/services/cbm",
                       tag: "lite 免费", note: "密钥填控制台里的 APIPassword", color: Color(red: 0.12, green: 0.48, blue: 0.96)),
        ProviderPreset(id: "yi", name: "零一万物", baseURL: "https://api.lingyiwanwu.com/v1",
                       models: ["yi-lightning", "yi-large"], keyURL: "https://platform.lingyiwanwu.com/apikeys",
                       color: Color(red: 0.15, green: 0.62, blue: 0.40)),
        ProviderPreset(id: "baichuan", name: "百川", baseURL: "https://api.baichuan-ai.com/v1",
                       models: ["Baichuan4-Turbo", "Baichuan4-Air", "Baichuan3-Turbo"], keyURL: "https://platform.baichuan-ai.com/console/apikey",
                       color: Color(red: 0.95, green: 0.55, blue: 0.20)),
        ProviderPreset(id: "openai", name: "OpenAI", baseURL: "https://api.openai.com/v1",
                       models: ["gpt-4o-mini", "gpt-4o", "gpt-4.1-mini", "gpt-4.1"], keyURL: "https://platform.openai.com/api-keys",
                       region: "海外", color: Color(red: 0.06, green: 0.64, blue: 0.50), vision: "="),
        ProviderPreset(id: "anthropic", name: "Claude", baseURL: "https://api.anthropic.com", proto: .anthropic, auth: .xApiKey,
                       models: ["claude-haiku-5-5", "claude-sonnet-5-5", "claude-opus-5-5"], keyURL: "https://console.anthropic.com/settings/keys",
                       region: "海外", color: Color(red: 0.85, green: 0.47, blue: 0.34), vision: "="),
        ProviderPreset(id: "gemini", name: "Google Gemini", baseURL: "https://generativelanguage.googleapis.com/v1beta/openai",
                       models: ["gemini-2.5-flash", "gemini-2.5-pro", "gemini-2.0-flash"], keyURL: "https://aistudio.google.com/apikey",
                       tag: "有免费额度", region: "海外", color: Color(red: 0.26, green: 0.52, blue: 0.96), vision: "="),
        ProviderPreset(id: "xai", name: "xAI Grok", baseURL: "https://api.x.ai/v1",
                       models: ["grok-3-mini", "grok-3", "grok-4"], keyURL: "https://console.x.ai", region: "海外",
                       color: Color(red: 0.10, green: 0.10, blue: 0.12)),
        ProviderPreset(id: "mistral", name: "Mistral", baseURL: "https://api.mistral.ai/v1",
                       models: ["mistral-small-latest", "mistral-large-latest"], keyURL: "https://console.mistral.ai/api-keys",
                       region: "海外", color: Color(red: 0.98, green: 0.50, blue: 0.10), vision: "pixtral-large-latest"),
        ProviderPreset(id: "groq", name: "Groq", baseURL: "https://api.groq.com/openai/v1",
                       models: ["llama-3.3-70b-versatile", "llama-3.1-8b-instant"], keyURL: "https://console.groq.com/keys",
                       tag: "有免费额度", region: "海外", color: Color(red: 0.95, green: 0.35, blue: 0.25), vision: "meta-llama/llama-4-scout-17b-16e-instruct"),
        ProviderPreset(id: "openrouter", name: "OpenRouter", baseURL: "https://openrouter.ai/api/v1",
                       models: ["openai/gpt-4o-mini", "anthropic/claude-sonnet-5-5", "google/gemini-2.5-flash", "deepseek/deepseek-chat"],
                       keyURL: "https://openrouter.ai/keys", tag: "一个密钥用几百个模型", region: "海外",
                       color: Color(red: 0.40, green: 0.40, blue: 0.50), vision: "="),
        ProviderPreset(id: "ollama", name: "Ollama", baseURL: "http://192.168.1.100:11434/v1", auth: .none,
                       models: ["qwen3:8b", "qwen2.5:7b", "llama3.1:8b"], tag: "完全免费",
                       note: "把地址里的 IP 换成你电脑的局域网 IP，电脑上要设置 OLLAMA_HOST=0.0.0.0", region: "本地网络",
                       color: Color(red: 0.25, green: 0.25, blue: 0.28)),
        ProviderPreset(id: "lmstudio", name: "LM Studio", baseURL: "http://192.168.1.100:1234/v1", auth: .none,
                       models: ["qwen3-8b"], tag: "完全免费", note: "在 LM Studio 里打开局域网服务，IP 换成电脑的", region: "本地网络",
                       color: Color(red: 0.35, green: 0.30, blue: 0.85)),
        ProviderPreset(id: "custom", name: "自定义 OpenAI 兼容", baseURL: "https://", models: [],
                       note: "任何兼容 OpenAI 接口的服务：中转站、公司内网模型、Azure 等", region: "自定义",
                       color: Theme.sub),
        ProviderPreset(id: "custom-claude", name: "自定义 Claude 格式", baseURL: "https://", proto: .anthropic, auth: .xApiKey, models: [],
                       note: "兼容 Claude 消息接口的服务", region: "自定义", color: Theme.sub)
    ]

    static func get(_ id: String) -> ProviderPreset? { all.first { $0.id == id } }
}

struct CloudProvider: Codable, Identifiable, Equatable {
    var id = UUID()
    var presetID: String
    var name: String
    var baseURL: String
    var proto: AIProtocol = .openai
    var auth: AuthStyle = .bearer
    var model: String
    var enabled: Bool = true
    var temperature: Double = 0.3
    var maxTokens: Int = 1024
    var extraBody: String = ""
    var extraHeaders: String = ""       // 每行一个 “名字: 值”
    var lastOK: Date? = nil
    var lastLatencyMs: Int? = nil
    var lastError: String? = nil
    var cachedModels: [String] = []
    var visionModel: String? = nil      // nil = 用预设的；"" = 不用识图

    var key: String { Keychain.get("provider." + id.uuidString) ?? "" }
    var hasKey: Bool { auth == .none || !key.isEmpty }
    var usable: Bool { enabled && hasKey && !model.isEmpty && URL(string: baseURL) != nil }
    var preset: ProviderPreset? { Presets.get(presetID) }
    var color: Color { preset?.color ?? Theme.accent }
    /// 拍食物时用哪个模型看图
    var visionModelName: String {
        let v = visionModel ?? (preset?.vision ?? "")
        return v == "=" ? model : v
    }
    var canSee: Bool { usable && !visionModelName.isEmpty }
    var shortLabel: String { "\(name.components(separatedBy: "（").first ?? name) · \(model)" }

    static func from(_ p: ProviderPreset) -> CloudProvider {
        CloudProvider(presetID: p.id, name: p.name, baseURL: p.baseURL, proto: p.proto, auth: p.auth,
                      model: p.models.first ?? "", extraBody: p.extraBody)
    }
}

/// AI 用在哪
enum AITask { case parse, chat }

/// 先用谁
enum AIStrategy: String, CaseIterable, Identifiable {
    case smart, localFirst, cloudFirst, localOnly, cloudOnly, rulesOnly
    var id: String { rawValue }
    var label: String {
        switch self {
        case .smart: return "智能分配（推荐）"
        case .localFirst: return "本地优先"
        case .cloudFirst: return "云端优先"
        case .localOnly: return "只用本地，不联网"
        case .cloudOnly: return "只用云端"
        case .rulesOnly: return "不用大模型"
        }
    }
    var detail: String {
        switch self {
        case .smart: return "记账解析用本地模型（快、隐私），问答分析用云端（更聪明），哪个不行自动换下一个"
        case .localFirst: return "都先用手机里的模型，不行再用云端"
        case .cloudFirst: return "都先用云端，没网或出错再用本地"
        case .localOnly: return "账单内容永远不出手机"
        case .cloudOnly: return "只用你配置的云端模型"
        case .rulesOnly: return "只用内置规则，最快、最省电"
        }
    }
}

/// AI 回答的长短（全局约束，所有聊天和分析都遵守）
enum ReplyLength: String, CaseIterable, Identifiable {
    case brief, concise, detailed
    var id: String { rawValue }
    var label: String {
        switch self {
        case .brief: return "极简"
        case .concise: return "简洁"
        case .detailed: return "详细"
        }
    }
    var detail: String {
        switch self {
        case .brief: return "一两句话说完，像朋友发微信"
        case .concise: return "先给结论，最多三条要点"
        case .detailed: return "需要时展开讲，但不说空话"
        }
    }
    var rule: String {
        switch self {
        case .brief: return "- 回答控制在 1～2 句话、60 字以内，能一句说清就一句。"
        case .concise: return "- 回答控制在 4 行、120 字以内：先一句结论，再最多 3 条要点。"
        case .detailed: return "- 回答控制在 300 字以内，可以分点，但每点都要具体。"
        }
    }
    var maxTokens: Int {
        switch self {
        case .brief: return 200
        case .concise: return 420
        case .detailed: return 900
        }
    }
}

final class AIStore: ObservableObject {
    static let shared = AIStore()
    private let key = "cloudProviders.v1"

    @Published var providers: [CloudProvider] = [] { didSet { save() } }
    @Published var strategy: AIStrategy = .smart { didSet { UserDefaults.standard.set(strategy.rawValue, forKey: "aiStrategy") } }
    @Published var useAppleAI: Bool = true { didSet { UserDefaults.standard.set(useAppleAI, forKey: "useAppleAI") } }
    @Published var aiForScreenshots: Bool = true { didSet { UserDefaults.standard.set(aiForScreenshots, forKey: "aiForScreenshots") } }
    @Published var replyLength: ReplyLength = .concise { didSet { UserDefaults.standard.set(replyLength.rawValue, forKey: "aiReplyLength") } }
    @Published var plainReply: Bool = true { didSet { UserDefaults.standard.set(plainReply, forKey: "aiPlainReply") } }
    @Published var replyRule: String = "" { didSet { UserDefaults.standard.set(replyRule, forKey: "aiReplyRule") } }
    @Published var aiForFood: Bool = true { didSet { UserDefaults.standard.set(aiForFood, forKey: "aiForFood") } }

    private init() {
        if let d = UserDefaults.standard.data(forKey: key), let list = try? JSONDecoder().decode([CloudProvider].self, from: d) {
            providers = list
        }
        strategy = AIStrategy(rawValue: UserDefaults.standard.string(forKey: "aiStrategy") ?? "") ?? .smart
        if UserDefaults.standard.object(forKey: "useAppleAI") != nil { useAppleAI = UserDefaults.standard.bool(forKey: "useAppleAI") }
        if UserDefaults.standard.object(forKey: "aiForScreenshots") != nil { aiForScreenshots = UserDefaults.standard.bool(forKey: "aiForScreenshots") }
        replyLength = ReplyLength(rawValue: UserDefaults.standard.string(forKey: "aiReplyLength") ?? "") ?? .concise
        if UserDefaults.standard.object(forKey: "aiPlainReply") != nil { plainReply = UserDefaults.standard.bool(forKey: "aiPlainReply") }
        replyRule = UserDefaults.standard.string(forKey: "aiReplyRule") ?? ""
        if UserDefaults.standard.object(forKey: "aiForFood") != nil { aiForFood = UserDefaults.standard.bool(forKey: "aiForFood") }
        migrateOldKey()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(providers) { UserDefaults.standard.set(d, forKey: key) }
    }

    /// 2.x 版本只有一个智谱密钥，搬过来
    private func migrateOldKey() {
        guard providers.isEmpty, let old = Keychain.get("aiKey"), !old.isEmpty, let z = Presets.get("zhipu") else { return }
        var p = CloudProvider.from(z)
        if let m = UserDefaults.standard.string(forKey: "aiModel"), !m.isEmpty { p.model = m }
        Keychain.set("provider." + p.id.uuidString, old)
        providers = [p]
        Keychain.set("aiKey", "")
    }

    func upsert(_ p: CloudProvider, key: String?) {
        if let k = key { Keychain.set("provider." + p.id.uuidString, k.trimmingCharacters(in: .whitespacesAndNewlines)) }
        if let i = providers.firstIndex(where: { $0.id == p.id }) { providers[i] = p } else { providers.append(p) }
    }

    func remove(_ p: CloudProvider) {
        Keychain.set("provider." + p.id.uuidString, "")
        providers.removeAll { $0.id == p.id }
    }

    func update(_ id: UUID, _ f: (inout CloudProvider) -> Void) {
        guard let i = providers.firstIndex(where: { $0.id == id }) else { return }
        var p = providers[i]
        f(&p)
        providers[i] = p
    }

    var usableCloud: [CloudProvider] { providers.filter { $0.usable } }
}

/// 密钥存系统钥匙串；个别签名方式下钥匙串不可用时，退回到 App 自己的沙盒里（只在这台手机上）
enum Keychain {
    private static let fallbackKey = "kc.fallback"
    private static var fallback: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: fallbackKey) as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: fallbackKey) }
    }

    static func set(_ key: String, _ value: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
        var fb = fallback
        fb[key] = nil
        if value.isEmpty { fallback = fb; return }
        var add = q
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        if SecItemAdd(add as CFDictionary, nil) != errSecSuccess { fb[key] = value }
        fallback = fb
    }
    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data { return String(data: d, encoding: .utf8) }
        return fallback[key]
    }
}
