import SwiftUI
import SwiftData

/// 报告页顶部：这个月的生活全景（钱 + 习惯 + 专注 + 待办）
struct LifeReportCard: View {
    let month: Date
    @Query(sort: \Entry.date, order: .reverse) private var entries: [Entry]
    @Query private var todos: [TodoItem]
    @Query private var logs: [HabitLog]
    @Query private var habits: [Habit]
    @Query private var sessions: [FocusSession]

    var body: some View {
        let mEntries = entries.filter { $0.date.sameMonth(month) }
        let focusMin = sessions.filter { $0.start.sameMonth(month) }.reduce(0) { $0 + $1.minutes }
        let checkins = logs.filter { $0.day.sameMonth(month) }.count
        let doneTodos = todos.filter { $0.done && ($0.doneAt ?? .distantPast).sameMonth(month) }.count
        let days = Set(mEntries.map { $0.date.startOfDay }).count
        let shots = mEntries.filter { $0.source == "screenshot" || $0.source == "shortcut" }.count
        let voice = mEntries.filter { $0.source == "voice" }.count
        let cols = Array(repeating: GridItem(.flexible(), spacing: 10), count: 2)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("生活全景", systemImage: "square.grid.2x2.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Text(Fmt.yearMonth.string(from: month))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.sub)
            }
            LazyVGrid(columns: cols, spacing: 10) {
                metric("timer", Color(red: 0.63, green: 0.47, blue: 1.0), "专注", focusMin >= 60 ? String(format: "%.1f 小时", Double(focusMin) / 60) : "\(focusMin) 分钟")
                metric("flame.fill", Color(red: 1.0, green: 0.47, blue: 0.63), "习惯打卡", "\(checkins) 次 · \(habits.count) 个习惯")
                metric("checkmark.circle.fill", Color(red: 1.0, green: 0.58, blue: 0.33), "完成待办", "\(doneTodos) 件")
                metric("calendar", Theme.accent, "记账天数", "\(days) 天 · \(mEntries.count) 笔")
            }
            if shots + voice > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles").foregroundStyle(Theme.accent)
                    Text("其中 \(voice) 笔是语音记的，\(shots) 笔来自截图识别")
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.sub)
            }
        }
        .padding(20)
        .glassCard(28)
    }

    private func metric(_ icon: String, _ color: Color, _ title: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(color.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.faint)
                Text(value)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.5)))
    }
}

/// 问问 AI：“这个月奶茶花了多少？”“我哪天花得最多？”
struct AskCard: View {
    @Query(sort: \Entry.date, order: .reverse) private var entries: [Entry]
    @Query private var todos: [TodoItem]
    @Query private var logs: [HabitLog]
    @Query private var habits: [Habit]
    @Query private var sessions: [FocusSession]
    @AppStorage("budgetYuan") private var budgetYuan: Int = 5000
    @StateObject private var voice = VoiceInput()
    @State private var q = ""
    @State private var answer: String? = nil
    @State private var loading = false
    @State private var showChat = false
    @FocusState private var focused: Bool

    private let samples = ["这个月奶茶花了多少", "上个月交通花了多少", "今天花了多少", "给我一个省钱建议"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("问问晴账", systemImage: "bubble.left.and.text.bubble.right.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Button { showChat = true } label: {
                    HStack(spacing: 3) {
                        Text(answer == nil ? "和 AI 聊" : "接着聊")
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                TextField("比如：这个月奶茶花了多少", text: $q)
                    .font(.system(size: 15))
                    .focused($focused)
                    .submitLabel(.search)
                    .onSubmit { ask(q) }
                Button {
                    if voice.isRecording { voice.stop() } else { voice.start() }
                } label: {
                    Image(systemName: voice.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(voice.isRecording ? Theme.warn : Theme.accent)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.6)))
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(samples, id: \.self) { s in
                        Button { q = s; ask(s) } label: {
                            Text(s)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.accent)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Capsule().fill(Theme.accent.opacity(0.1)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.86), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
            if loading {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("思考中…").font(.system(size: 13)).foregroundStyle(Theme.sub) }
            } else if let a = answer {
                Text(a)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.ink.opacity(0.88))
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .padding(20)
        .glassCard(28)
        .sheet(isPresented: $showChat) { AIChatView() }
        .onChange(of: voice.isRecording) { _, rec in
            if !rec && !voice.text.isEmpty { q = voice.text; ask(voice.text) }
        }
    }

    private func ask(_ question: String) {
        let text = question.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        focused = false
        let local = Insights.localAnswer(text, entries: entries)
        guard AI.available else {
            withAnimation { answer = local }
            return
        }
        loading = true
        let context = Insights.contextText(entries: entries, budgetYuan: budgetYuan, todos: todos, habits: habits, logs: logs, sessions: sessions)
        Task {
            let r = await AI.ask(system: "你是用户的私人理财和生活助理，根据下面的数据简洁地回答问题（中文，100 字以内，金额带 ¥）。数据里没有的不要编。\n" + context + "\n本地精确统计：" + local,
                                 prompt: text)
            await MainActor.run {
                loading = false
                withAnimation { answer = r ?? local }
            }
        }
    }
}
