import SwiftUI
import SwiftData

// MARK: - 和 AI 聊：懂你账本的私人助理（多轮、流式、可语音）

struct ChatLine: Codable, Identifiable, Equatable {
    var id = UUID()
    var role: String          // user / assistant
    var text: String
    var engine: String = ""
    var failed = false
}

struct AIChatView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Entry.date, order: .reverse) private var entries: [Entry]
    @Query private var todos: [TodoItem]
    @Query private var habits: [Habit]
    @Query private var logs: [HabitLog]
    @Query private var sessions: [FocusSession]
    @AppStorage("budgetYuan") private var budgetYuan: Int = 5000
    @StateObject private var voice = VoiceInput()
    @ObservedObject private var store = AIStore.shared
    @ObservedObject private var local = LocalLLM.shared
    @State private var lines: [ChatLine] = ChatStore.load()
    @State private var input = ""
    @State private var task: Task<Void, Never>? = nil
    @State private var showCenter = false
    @FocusState private var focused: Bool

    var initialQuestion: String? = nil

    private let suggestions: [(String, String)] = [
        ("chart.pie.fill", "这个月钱都花在哪了？"),
        ("calendar.badge.clock", "帮我定一个下个月的预算"),
        ("arrow.up.right", "最近哪方面花得比以前多？"),
        ("banknote.fill", "怎么才能每个月多存 1000？"),
        ("checklist", "总结一下我这周的待办和习惯"),
        ("cup.and.saucer.fill", "我在奶茶咖啡上一共花了多少？")
    ]

    private var streaming: Bool { task != nil }

    var body: some View {
        ZStack {
            FlowBackground()
                .onTapGesture { focused = false }
            VStack(spacing: 0) {
                topBar
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 14) {
                            if lines.isEmpty { welcome } else {
                                ForEach(lines) { l in
                                    bubble(l).id(l.id)
                                }
                            }
                            Color.clear.frame(height: 8).id("bottom")
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                    }
                    .scrollIndicators(.hidden)
                    .scrollDismissesKeyboard(.interactively)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.035), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom))
                    .onChange(of: lines) { _, _ in
                        withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
                    }
                    .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
                }
                inputBar
            }
        }
        .presentationDetents([.large])
        .presentationCornerRadius(34)
        .onAppear {
            if Launch.demo && Launch.args.contains("-aiChat") && lines.isEmpty { lines = ChatStore.demo }
            if let q = initialQuestion, !q.isEmpty { send(q) }
            local.warmUp()
        }
        .onDisappear { task?.cancel(); ChatStore.save(lines) }
        .onChange(of: voice.finalTick) { _, _ in
            let t = voice.finalText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { send(t) }
        }
        .sheet(isPresented: $showCenter) { AICenterView() }
    }

    // MARK: 顶部

    private var topBar: some View {
        HStack {
            Button("关闭") { dismiss() }
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Theme.sub)
            Spacer()
            Button { showCenter = true } label: {
                VStack(spacing: 2) {
                    Text("问问 AI").font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.ink)
                    HStack(spacing: 4) {
                        Circle().fill(AI.available ? Theme.income : Theme.faint).frame(width: 6, height: 6)
                        Text(AI.chatStatusText).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.sub).lineLimit(1)
                        Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.faint)
                    }
                }
            }
            .buttonStyle(.plain)
            Spacer()
            Button {
                task?.cancel(); task = nil
                withAnimation(.snappy) { lines = [] }
                ChatStore.save([])
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(lines.isEmpty ? Theme.faint : Theme.accent)
                    .frame(width: 44, height: 32)
            }
            .disabled(lines.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    // MARK: 欢迎页

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 50, height: 50)
                    .background(Circle().fill(Theme.accentGradient))
                    .shadow(color: Theme.accent.opacity(0.3), radius: 10, x: 0, y: 5)
                Text("你好，我是你的账本助理")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.ink)
                Text("我能看到你最近的账单、预算、待办和习惯，可以帮你算账、找原因、做计划。")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 20)

            if !AI.available {
                Button { showCenter = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "bolt.badge.clock.fill").font(.system(size: 18)).foregroundStyle(Theme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("开启大模型，回答更聪明").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                            Text("下载手机里的模型，或者添加一个云端模型").font(.system(size: 12)).foregroundStyle(Theme.sub)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(Theme.faint)
                    }
                    .padding(14)
                    .glassCard(20)
                }
                .buttonStyle(.plain)
            }

            VStack(spacing: 10) {
                ForEach(suggestions, id: \.1) { s in
                    Button { send(s.1) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: s.0)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(Theme.accent.opacity(0.12)))
                            Text(s.1).font(.system(size: 15)).foregroundStyle(Theme.ink)
                            Spacer()
                            Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.faint)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 11)
                        .glassCard(20)
                    }
                    .buttonStyle(KeyPress())
                }
            }
        }
    }

    // MARK: 气泡

    @ViewBuilder
    private func bubble(_ l: ChatLine) -> some View {
        if l.role == "user" {
            HStack {
                Spacer(minLength: 50)
                Text(l.text)
                    .font(.system(size: 16))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 15).padding(.vertical, 11)
                    .background(
                        UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: 20, bottomTrailingRadius: 6, topTrailingRadius: 20, style: .continuous)
                            .fill(Theme.accentGradient)
                    )
                    .shadow(color: Theme.accent.opacity(0.18), radius: 6, x: 0, y: 3)
                    .contextMenu { Button { UIPasteboard.general.string = l.text } label: { Label("复制", systemImage: "doc.on.doc") } }
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Theme.accentGradient))
                    Group {
                        if l.text.isEmpty {
                            TypingDots()
                        } else {
                            Text(md(l.text))
                                .font(.system(size: 16))
                                .foregroundStyle(l.failed ? Theme.warn : Theme.ink.opacity(0.9))
                                .lineSpacing(4)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .background(
                        UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 20, bottomTrailingRadius: 20, topTrailingRadius: 20, style: .continuous)
                            .fill(.ultraThinMaterial)
                    )
                    .background(
                        UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 20, bottomTrailingRadius: 20, topTrailingRadius: 20, style: .continuous)
                            .fill(Color.white.opacity(0.55))
                    )
                    .overlay(
                        UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 20, bottomTrailingRadius: 20, topTrailingRadius: 20, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.8), lineWidth: 1)
                    )
                    .contextMenu {
                        Button { UIPasteboard.general.string = l.text } label: { Label("复制", systemImage: "doc.on.doc") }
                        if l.id == lines.last?.id && !streaming {
                            Button { regenerate() } label: { Label("重新回答", systemImage: "arrow.clockwise") }
                        }
                    }
                    Spacer(minLength: 24)
                }
                if !l.engine.isEmpty {
                    Text(l.engine)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.faint)
                        .padding(.leading, 36)
                }
            }
            .transition(.opacity)
        }
    }

    private func md(_ s: String) -> AttributedString {
        // 支持 **加粗**、列表等简单格式，保留换行
        let cleaned = s.replacingOccurrences(of: "### ", with: "").replacingOccurrences(of: "## ", with: "").replacingOccurrences(of: "# ", with: "")
        if let a = try? AttributedString(markdown: cleaned, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) { return a }
        return AttributedString(cleaned)
    }

    // MARK: 输入

    private var inputBar: some View {
        VStack(spacing: 6) {
            if voice.isRecording {
                Text(voice.text.isEmpty ? "正在听…说完点停止" : voice.text)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(voice.text.isEmpty ? Theme.faint : Theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
            }
            HStack(alignment: .bottom, spacing: 10) {
                Button {
                    if voice.isRecording { voice.stop() } else { focused = false; voice.start() }
                } label: {
                    Image(systemName: voice.isRecording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(voice.isRecording ? .white : Theme.accent)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(voice.isRecording ? AnyShapeStyle(Theme.warn) : AnyShapeStyle(Color.white.opacity(0.7))))
                }
                .buttonStyle(.plain)
                TextField("问点什么…", text: $input, axis: .vertical)
                    .font(.system(size: 16))
                    .lineLimit(1...5)
                    .focused($focused)
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.white.opacity(0.75)))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
                    .submitLabel(.send)
                    .onSubmit { send(input) }
                Button {
                    if streaming { stop() } else { send(input) }
                } label: {
                    Image(systemName: streaming ? "stop.fill" : "arrow.up")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(streaming || !input.trimmingCharacters(in: .whitespaces).isEmpty ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Theme.faint.opacity(0.5))))
                }
                .buttonStyle(KeyPress())
                .disabled(!streaming && input.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 14)
        }
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(.ultraThinMaterial)
    }

    // MARK: 逻辑

    private var systemPrompt: String {
        let ctx = Insights.contextText(entries: entries, budgetYuan: budgetYuan, todos: todos, habits: habits, logs: logs, sessions: sessions)
        return """
        你是「晴账」App 里的私人理财和生活助理，说话温和、简洁、具体，用中文。
        规则：只根据下面的数据回答，数据里没有的不要编；涉及金额写成 ¥12.5 这样；能算的要算清楚；给建议时要具体可执行；回答一般不超过 200 字，可以用简短的列表。
        现在是 \(Fmt.make("yyyy年M月d日 EEEE HH:mm").string(from: Date()))。
        用户的数据：
        \(ctx)
        """
    }

    private func send(_ raw: String) {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !streaming else { return }
        input = ""
        focused = false
        withAnimation(.snappy) {
            lines.append(ChatLine(role: "user", text: q))
            lines.append(ChatLine(role: "assistant", text: ""))
        }
        run()
    }

    private func regenerate() {
        guard let last = lines.last, last.role == "assistant" else { return }
        lines[lines.count - 1] = ChatLine(role: "assistant", text: "")
        run()
    }

    private func run() {
        let history = lines.dropLast().suffix(12).filter { !$0.failed && !$0.text.isEmpty }.map { ChatMsg(role: $0.role, content: $0.text) }
        let idx = lines.count - 1
        let question = history.last?.content ?? ""
        guard !AI.chain(.chat).isEmpty else {
            let local = Insights.localAnswer(question, entries: entries)
            lines[idx].text = local + "\n\n（这是内置统计的回答。去「我的 → AI 引擎」开启大模型，能聊得更深。）"
            lines[idx].engine = "内置统计"
            ChatStore.save(lines)
            return
        }
        let sys = systemPrompt
        task = Task {
            do {
                for try await c in AI.stream(.chat, system: sys, messages: Array(history), maxTokens: 900, temperature: 0.5) {
                    await MainActor.run {
                        guard idx < lines.count else { return }
                        lines[idx].text += c.text
                        lines[idx].engine = c.engine
                    }
                }
            } catch {
                await MainActor.run {
                    guard idx < lines.count else { return }
                    if lines[idx].text.isEmpty {
                        lines[idx].text = "没连上：\(error.localizedDescription)"
                        lines[idx].failed = true
                    }
                }
            }
            await MainActor.run {
                if idx < lines.count && lines[idx].text.isEmpty {
                    lines[idx].text = "AI 没有回答，稍后再试试。"
                    lines[idx].failed = true
                }
                task = nil
                ChatStore.save(lines)
            }
        }
    }

    private func stop() {
        task?.cancel()
        task = nil
        if let last = lines.indices.last, lines[last].text.isEmpty { lines[last].text = "（已停止）"; lines[last].failed = true }
        ChatStore.save(lines)
    }
}

struct TypingDots: View {
    @State private var phase = 0
    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { i in
                Circle()
                    .fill(Theme.accent.opacity(phase == i ? 0.9 : 0.3))
                    .frame(width: 7, height: 7)
                    .scaleEffect(phase == i ? 1.15 : 0.9)
            }
        }
        .frame(height: 20)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 320_000_000)
                withAnimation(.easeInOut(duration: 0.25)) { phase = (phase + 1) % 3 }
            }
        }
    }
}

enum ChatStore {
    static let key = "aiChat.v1"
    static func load() -> [ChatLine] {
        guard let d = UserDefaults.standard.data(forKey: key), let l = try? JSONDecoder().decode([ChatLine].self, from: d) else { return [] }
        return l
    }
    static func save(_ lines: [ChatLine]) {
        let keep = Array(lines.filter { !($0.role == "assistant" && $0.text.isEmpty) }.suffix(60))
        if let d = try? JSONEncoder().encode(keep) { UserDefaults.standard.set(d, forKey: key) }
    }

    static let demo: [ChatLine] = [
        ChatLine(role: "user", text: "这个月钱都花在哪了？"),
        ChatLine(role: "assistant", text: "这个月到现在一共花了 **¥3,286**，预算 ¥5,000 还剩 ¥1,714，节奏正常。\n\n· **餐饮 ¥1,240**（38%）最多，其中外卖 23 次\n· **住房 ¥1,000**，是房租的一部分\n· **交通 ¥386**，打车占了 ¥290\n\n建议：把一周 2～3 次外卖换成自己做，一个月大约能省 ¥300。", engine: "本地 Qwen3 4B"),
        ChatLine(role: "user", text: "帮我定一个下个月的预算"),
        ChatLine(role: "assistant", text: "按你最近三个月的习惯，我建议下个月总预算 **¥4,600**：\n\n· 餐饮 ¥1,100（每天 ¥36 左右）\n· 住房 ¥2,000\n· 交通 ¥300（早高峰换地铁）\n· 购物娱乐 ¥700\n· 机动 ¥500\n\n要不要我把总预算改成 ¥4,600？", engine: "DeepSeek · deepseek-chat")
    ]
}

extension Demo {
    /// 模拟器截图用的示例云端配置（假的密钥，只在 -demo 模式）
    static func seedProviders() {
        let store = AIStore.shared
        guard store.providers.isEmpty else { return }
        var list: [CloudProvider] = []
        for (id, ms) in [("deepseek", 820), ("qwen", 1240), ("zhipu", 960)] {
            guard let pr = Presets.get(id) else { continue }
            var p = CloudProvider.from(pr)
            p.lastLatencyMs = ms
            p.lastOK = Date()
            Keychain.set("provider." + p.id.uuidString, "sk-demo")
            list.append(p)
        }
        if let o = Presets.get("ollama") {
            var p = CloudProvider.from(o)
            p.enabled = false
            list.append(p)
        }
        store.providers = list
    }
}
