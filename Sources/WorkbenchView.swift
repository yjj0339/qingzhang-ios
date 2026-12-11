import SwiftUI
import SwiftData

/// 工作台首页：今天的一切一眼看完
struct WorkbenchView: View {
    @Binding var tab: Int
    let onCapture: ([ParsedItem]) -> Void
    @EnvironmentObject private var watcher: ScreenshotWatcher
    @Environment(\.modelContext) private var ctx

    @Query(sort: \Entry.date, order: .reverse) private var entries: [Entry]
    @Query(sort: \TodoItem.createdAt, order: .reverse) private var todos: [TodoItem]
    @Query(sort: \Habit.order) private var habits: [Habit]
    @Query private var logs: [HabitLog]
    @Query(sort: \FocusSession.start, order: .reverse) private var sessions: [FocusSession]
    @Query(sort: \Countdown.date) private var countdowns: [Countdown]
    @AppStorage("budgetYuan") private var budgetYuan: Int = 5000

    @State private var aiText: String? = nil
    @State private var aiLoading = false
    @State private var showChat = Launch.args.contains("-aiChat")
    @ObservedObject private var aiStore = AIStore.shared
    @ObservedObject private var localLLM = LocalLLM.shared

    private var today: Date { Date().startOfDay }
    private var todaySpent: Int {
        entries.filter { !$0.isIncome && Calendar.current.isDateInToday($0.date) }.reduce(0) { $0 + $1.cents }
    }
    private var monthSpent: Int {
        entries.filter { !$0.isIncome && $0.date.sameMonth(Date()) }.reduce(0) { $0 + $1.cents }
    }
    private var openTodos: [TodoItem] {
        todos.filter { !$0.done }.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
    }
    private var todayFocus: Int {
        sessions.filter { Calendar.current.isDateInToday($0.start) }.reduce(0) { $0 + $1.minutes }
    }
    private var nextCountdown: Countdown? { countdowns.first { $0.daysLeft >= 0 } }

    var body: some View {
        NavigationStack {
            ZStack {
                FlowBackground()
                ScrollView {
                    VStack(spacing: 14) {
                        header
                        if !watcher.found.isEmpty { foundBanner }
                        insightCard
                        HStack(spacing: 14) {
                            moneyTile
                            focusTile
                        }
                        habitTile
                        todoTile
                        HStack(spacing: 14) {
                            countdownTile
                            shortcutTile
                        }
                        if !watcher.authorized { autoScanCard }
                        Color.clear.frame(height: 100)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 6)
                }
                .scrollIndicators(.hidden)
            }
            .navigationDestination(for: String.self) { route in
                switch route {
                case "todo": TodoView()
                case "habit": HabitView()
                case "focus": FocusView()
                default: CountdownView()
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showChat) { AIChatView() }
        }
    }

    // MARK: 头部

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        switch h {
        case 5..<9: return "早上好"
        case 9..<12: return "上午好"
        case 12..<14: return "中午好"
        case 14..<18: return "下午好"
        case 18..<23: return "晚上好"
        default: return "夜深了"
        }
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Fmt.make("M月d日 EEEE").string(from: Date()))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.sub)
                Text(greeting)
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.ink)
            }
            Spacer()
            Button { showChat = true } label: {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                    Text(AI.available ? "问 AI" : AI.statusText)
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .glassCard(16)
            }
            .buttonStyle(KeyPress())
        }
        .padding(.top, 4)
    }

    private var foundBanner: some View {
        let money = watcher.found.filter { $0.kind == .expense || $0.kind == .income }
        let total = money.reduce(0) { $0 + $1.cents }
        return Button {
            onCapture(watcher.found)
            watcher.found = []
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "photo.badge.checkmark")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Theme.accentGradient))
                VStack(alignment: .leading, spacing: 3) {
                    Text("发现 \(money.count) 张新的支付截图")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    Text("共 ¥\(Money.str(total))，点一下确认入账")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Theme.faint)
            }
            .padding(16)
            .glassCard(24)
        }
        .buttonStyle(.plain)
    }

    // MARK: AI 洞察

    private var localInsights: [String] {
        Insights.make(entries: entries, budgetYuan: budgetYuan, todos: todos, habits: habits, logs: logs, sessions: sessions)
    }

    private var insightCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("今日洞察", systemImage: "sparkles")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                if AI.available {
                    Button {
                        askAI()
                    } label: {
                        HStack(spacing: 4) {
                            if aiLoading { ProgressView().controlSize(.mini) }
                            Text(aiText == nil ? "AI 深度分析" : "重新分析")
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(Theme.accent.opacity(0.1)))
                    }
                    .buttonStyle(.plain)
                    .disabled(aiLoading)
                }
            }
            if let t = aiText {
                Text(t)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.ink.opacity(0.85))
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(localInsights.prefix(3).enumerated()), id: \.offset) { _, s in
                        HStack(alignment: .top, spacing: 8) {
                            Circle().fill(Theme.accent.opacity(0.6)).frame(width: 5, height: 5).padding(.top, 7)
                            Text(s)
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.ink.opacity(0.85))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            Button { showChat = true } label: {
                HStack(spacing: 8) {
                    Image(systemName: "bubble.left.and.text.bubble.right.fill")
                        .font(.system(size: 12, weight: .semibold))
                    Text("和 AI 聊聊你的账本、预算和计划")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
                }
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.accent.opacity(0.08)))
            }
            .buttonStyle(KeyPress())
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(26)
    }

    private func askAI() {
        aiLoading = true
        let ctxText = Insights.contextText(entries: entries, budgetYuan: budgetYuan, todos: todos, habits: habits, logs: logs, sessions: sessions)
        Task {
            let r = await AI.ask(system: "你是贴心又专业的生活和理财助理。根据数据给出 3 条具体、可执行、温和的建议，每条一行，用“·”开头，总共不超过 120 字。", prompt: ctxText)
            await MainActor.run {
                aiLoading = false
                withAnimation { aiText = r ?? "AI 暂时没有回应，稍后再试。" }
            }
        }
    }

    // MARK: 小卡片

    private func tileHeader(_ icon: String, _ title: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 24, height: 24)
                .background(Circle().fill(color.opacity(0.14)))
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.sub)
            Spacer()
        }
    }

    private var moneyTile: some View {
        Button { tab = 1 } label: {
            VStack(alignment: .leading, spacing: 10) {
                tileHeader("yensign", "今日支出", Theme.accent)
                MoneyText(cents: todaySpent, size: 28)
                let ratio = budgetYuan > 0 ? Double(monthSpent) / Double(budgetYuan * 100) : 0
                VStack(alignment: .leading, spacing: 5) {
                    ProgressCapsule(ratio: ratio, color: ratio > 1 ? Theme.warn : Theme.accent, height: 6)
                    Text(budgetYuan > 0 ? String(format: "本月预算已用 %.0f%%", ratio * 100) : "本月 ¥\(Money.str(monthSpent))")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.faint)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 138, alignment: .topLeading)
            .glassCard(24)
        }
        .buttonStyle(.plain)
    }

    private var focusTile: some View {
        NavigationLink(value: "focus") {
            VStack(alignment: .leading, spacing: 10) {
                tileHeader("timer", "今日专注", Color(red: 0.63, green: 0.47, blue: 1.0))
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(todayFocus)")
                        .font(Theme.money(28))
                        .foregroundStyle(Theme.ink)
                    Text("分钟")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.sub)
                }
                HStack(spacing: 4) {
                    Image(systemName: "play.fill").font(.system(size: 10))
                    Text("开始专注")
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(red: 0.63, green: 0.47, blue: 1.0))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Capsule().fill(Color(red: 0.63, green: 0.47, blue: 1.0).opacity(0.12)))
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 138, alignment: .topLeading)
            .glassCard(24)
        }
        .buttonStyle(.plain)
    }

    private var habitTile: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(value: "habit") {
                HStack {
                    tileHeader("flame.fill", "今日打卡", Color(red: 1.0, green: 0.47, blue: 0.63))
                    let doneN = habits.filter { h in logs.contains { $0.habitID == h.id && $0.day == today } }.count
                    Text("\(doneN)/\(habits.count)")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.sub)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.faint)
                }
            }
            .buttonStyle(.plain)
            if habits.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("点一下加入常用习惯，或者直接说「喝了一杯水」")
                        .font(.system(size: 12)).foregroundStyle(Theme.faint)
                    HStack(spacing: 8) {
                        ForEach([("喝水", "drop.fill"), ("运动", "figure.run"), ("阅读", "book.fill"), ("早睡", "moon.fill")], id: \.0) { h in
                            Button {
                                ctx.insert(Habit(name: h.0, symbol: h.1, colorIndex: habits.count, order: habits.count))
                                try? ctx.save()
                            } label: {
                                Label(h.0, systemImage: h.1)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Color(red: 1.0, green: 0.47, blue: 0.63))
                                    .padding(.horizontal, 10).padding(.vertical, 7)
                                    .background(Capsule().fill(Color(red: 1.0, green: 0.47, blue: 0.63).opacity(0.12)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } else {
                HStack(spacing: 0) {
                    ForEach(habits.prefix(5)) { h in
                        HabitBubble(habit: h, done: logs.first { $0.habitID == h.id && $0.day == today }?.count ?? 0) {
                            Saver.save([ParsedItem(kind: .habit, title: h.name, source: "tap")], ctx: ctx)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(16)
        .glassCard(24)
    }

    private var todoTile: some View {
        VStack(alignment: .leading, spacing: 10) {
            NavigationLink(value: "todo") {
                HStack {
                    tileHeader("checklist", "待办", Color(red: 1.0, green: 0.58, blue: 0.33))
                    Text("\(openTodos.count) 件")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.sub)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.faint)
                }
            }
            .buttonStyle(.plain)
            if openTodos.isEmpty {
                Text("没有待办，轻松一下 ☁️")
                    .font(.system(size: 13)).foregroundStyle(Theme.faint)
            } else {
                ForEach(openTodos.prefix(3)) { t in
                    TodoRow(todo: t)
                }
            }
        }
        .padding(16)
        .glassCard(24)
    }

    private var countdownTile: some View {
        NavigationLink(value: "countdown") {
            VStack(alignment: .leading, spacing: 10) {
                tileHeader("hourglass", "倒数日", Color(red: 0.27, green: 0.75, blue: 0.90))
                if let c = nextCountdown {
                    Text(c.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(c.daysLeft == 0 ? "就是今天" : "\(c.daysLeft)")
                            .font(Theme.money(c.daysLeft == 0 ? 20 : 28))
                            .foregroundStyle(Color(red: 0.2, green: 0.6, blue: 0.85))
                        if c.daysLeft > 0 { Text("天").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.sub) }
                    }
                } else {
                    Text("记下重要的日子").font(.system(size: 13)).foregroundStyle(Theme.faint)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
            .glassCard(24)
        }
        .buttonStyle(.plain)
    }

    private var shortcutTile: some View {
        Button { onCapture([]) } label: {
            VStack(alignment: .leading, spacing: 10) {
                tileHeader("mic.fill", "一句话搞定", Theme.accent)
                Text("记账、待办、打卡、专注，说出来就行")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.ink.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
            .glassCard(24)
        }
        .buttonStyle(.plain)
    }

    private var autoScanCard: some View {
        Button { watcher.enable() } label: {
            HStack(spacing: 14) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.income)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Theme.income.opacity(0.14)))
                VStack(alignment: .leading, spacing: 3) {
                    Text("开启「截图自动记账」")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    Text("付完款截个图，打开晴账就自动识别")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                }
                Spacer()
                Text("开启")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Capsule().fill(Theme.income))
            }
            .padding(16)
            .glassCard(24)
        }
        .buttonStyle(.plain)
    }
}

struct HabitBubble: View {
    let habit: Habit
    let done: Int
    let onTap: () -> Void
    @State private var bump = 0

    var body: some View {
        let c = Palette.color(habit.colorIndex)
        Button {
            bump += 1
            onTap()
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(done > 0 ? AnyShapeStyle(c.gradient) : AnyShapeStyle(c.opacity(0.12)))
                    Image(systemName: habit.symbol)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(done > 0 ? Color.white : c)
                    if done > 1 {
                        Text("×\(done)")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(c)
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(Capsule().fill(Color.white))
                            .offset(x: 18, y: -18)
                    }
                }
                .frame(width: 48, height: 48)
                .scaleEffect(bump % 2 == 1 ? 1.0 : 1.0)
                .animation(.spring(response: 0.3, dampingFraction: 0.5), value: bump)
                Text(habit.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(done > 0 ? Theme.ink : Theme.sub)
                    .lineLimit(1)
            }
        }
        .buttonStyle(KeyPress())
        .sensoryFeedback(.success, trigger: bump)
    }
}

struct TodoRow: View {
    @Bindable var todo: TodoItem
    var body: some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(.snappy) {
                    todo.done.toggle()
                    todo.doneAt = todo.done ? Date() : nil
                }
            } label: {
                Image(systemName: todo.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(todo.done ? Theme.income : Theme.faint)
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.success, trigger: todo.done)
            VStack(alignment: .leading, spacing: 2) {
                Text(todo.title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(todo.done ? Theme.faint : Theme.ink)
                    .strikethrough(todo.done, color: Theme.faint)
                    .lineLimit(2)
                if let d = todo.due {
                    let overdue = !todo.done && d < Date()
                    Text(dueText(d))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(overdue ? Theme.warn : Theme.sub)
                }
            }
            Spacer()
        }
        .padding(.vertical, 4)
    }

    private func dueText(_ d: Date) -> String { Fmt.due(d) }
}
