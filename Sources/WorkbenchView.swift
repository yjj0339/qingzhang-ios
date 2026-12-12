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
    @Query(sort: \FoodLog.date, order: .reverse) private var foods: [FoodLog]
    @State private var path: [String] = Launch.route
    // 热量目标改了，工作台跟着刷新
    @AppStorage("kc.manual") private var kcManual = 0
    @AppStorage("kc.goal") private var kcGoal = -1
    @AppStorage("kc.weight") private var kcWeight = 58.0
    @AppStorage("budgetYuan") private var budgetYuan: Int = 5000

    @State private var aiText: String? = nil
    @State private var aiLoading = false
    @State private var showChat = Launch.args.contains("-aiChat")
    @State private var showMine = Theme.native && Launch.tab == 3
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
        NavigationStack(path: $path) {
                ScrollView {
                    VStack(spacing: 14) {
                        if !Theme.native { header }
                        if !watcher.found.isEmpty { foundBanner }
                        insightCard
                        HStack(spacing: 14) {
                            moneyTile
                            focusTile
                        }
                        calorieTile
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
                .background { FlowBackground() }
            .navigationDestination(for: String.self) { route in
                switch route {
                case "todo": TodoView()
                case "habit": HabitView()
                case "focus": FocusView()
                case "calorie": CalorieView()
                case "calstats": CalorieStatsView()
                default: CountdownView()
                }
            }
            .nativeNav(greeting, subtitle: Fmt.make("M月d日 EEEE").string(from: Date()))
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showChat = true } label: {
                        Label(AI.available ? "问 AI" : AI.statusText, systemImage: "sparkles")
                    }
                    Button { showMine = true } label: {
                        Label("我的", systemImage: "person.crop.circle")
                    }
                }
            }
            .sheet(isPresented: $showChat) { AIChatView() }
            .sheet(isPresented: $showMine) {
                NavigationStack {
                    MineView()
                        .navigationTitle("我的")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { CloseButton(title: "关闭") { showMine = false } }
                        }
                }
            }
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
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .glassButton(18, tint: Theme.accent)
            }
            .buttonStyle(.plain)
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
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .glassButton(14, tint: Theme.accent)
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
        // 什么数据都没有时，不浪费一次 AI：直接给本地提示
        if entries.isEmpty && todos.isEmpty && logs.isEmpty && sessions.isEmpty && !CalorieStats.hasAnyFood {
            withAnimation { aiText = "· 还没有数据，先说一句「午饭35」记第一笔吧\n· 记几天后，这里会帮你找出花钱和作息的规律" }
            return
        }
        aiLoading = true
        let ctxText = Insights.contextText(entries: entries, budgetYuan: budgetYuan, todos: todos, habits: habits, logs: logs, sessions: sessions)
        let system = """
        你是生活和理财助理。根据用户数据写今天最值得注意的 3 条提醒。
        硬性要求：
        - 正好 3 行，每行以“·”开头，每行不超过 26 个字。
        - 只说数据里看得出来的事，带上具体数字；某项是 0 或没有数据就别提它。
        - 不编预算分配、不编计划，不要标题、开场白、总结。
        - 纯文字，不要 #、*、---、emoji。
        \(AIStore.shared.replyRule.isEmpty ? "" : "- 用户的额外要求：" + AIStore.shared.replyRule)
        """
        Task {
            let r = await AI.complete(.chat, system: system, prompt: ctxText, maxTokens: 180, temperature: 0.3)?.0
            await MainActor.run {
                aiLoading = false
                if let r {
                    let lines = AI.tidy(r).components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                        .map { $0.hasPrefix("·") ? $0 : "· " + $0 }
                    withAnimation { aiText = AI.clip(lines.joined(separator: "\n"), lines: 3, chars: 120) }
                } else {
                    withAnimation { aiText = "AI 暂时没有回应，稍后再试。" }
                }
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

    private var calorieTile: some View {
        let today = CalorieStats.onDay(Array(foods.prefix(400)), Date())
        let eat = CalorieStats.intake(today), burn = CalorieStats.burned(today)
        _ = (kcManual, kcGoal, kcWeight)
        let target = CalorieProfile.target
        let left = target - eat + burn
        let ratio = target > 0 ? Double(eat - burn) / Double(target) : 0
        let tint = Color(red: 1.0, green: 0.55, blue: 0.35)
        return NavigationLink(value: "calorie") {
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(Theme.ink.opacity(0.07), lineWidth: 7)
                    Circle().trim(from: 0, to: min(1, max(0, ratio)))
                        .stroke(ratio > 1 ? AnyShapeStyle(Theme.warn) : AnyShapeStyle(AngularGradient(colors: [Color(red: 1.0, green: 0.72, blue: 0.35), tint], center: .center, startAngle: .degrees(0), endAngle: .degrees(360 * max(0.05, min(1, ratio))))),
                                style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "fork.knife").font(.system(size: 15, weight: .bold)).foregroundStyle(tint)
                }
                .frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("热量").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.sub)
                        if burn > 0 { Text("运动 -\(burn)").font(.system(size: 11, weight: .medium)).foregroundStyle(Meal.exercise.color) }
                    }
                    if eat == 0 && burn == 0 {
                        Text("说一句或拍一下，记今天吃了什么")
                            .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink.opacity(0.8))
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(left >= 0 ? "还能吃" : "超出").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.sub)
                            Text("\(abs(left))").font(Theme.money(24)).foregroundStyle(left >= 0 ? Theme.ink : Theme.warn)
                            Text("千卡 · 已吃 \(eat)").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.sub)
                        }
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.faint)
            }
            .padding(16)
            .glassCard(24)
        }
        .buttonStyle(.plain)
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
