import SwiftUI
import SwiftData
import Charts
import UserNotifications

// 通用：模块页的外壳（流动背景 + 标题 + 返回）
struct ModulePage<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ZStack {
            FlowBackground()
            ScrollView {
                VStack(spacing: 14) {
                    HStack {
                        Button { dismiss() } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                                .frame(width: 38, height: 38)
                                .glassButton(19)
                        }
                        .buttonStyle(.plain)
                        Text(title)
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.ink)
                        Spacer()
                    }
                    .padding(.top, 4)
                    content()
                    Color.clear.frame(height: 100)
                }
                .padding(.horizontal, 18)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

// MARK: 待办

struct TodoView: View {
    @Query(sort: \TodoItem.createdAt, order: .reverse) private var todos: [TodoItem]
    @Environment(\.modelContext) private var ctx
    @State private var newText = ""
    @FocusState private var focused: Bool

    private var open: [TodoItem] { todos.filter { !$0.done }.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) } }
    private var done: [TodoItem] { todos.filter { $0.done }.sorted { ($0.doneAt ?? .distantPast) > ($1.doneAt ?? .distantPast) } }

    var body: some View {
        ModulePage(title: "待办") {
            HStack(spacing: 10) {
                Image(systemName: "plus.circle.fill").foregroundStyle(Theme.accent).font(.system(size: 20))
                TextField("加一件事，可以带时间：明天下午3点交报告", text: $newText)
                    .font(.system(size: 15))
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(add)
            }
            .padding(16)
            .glassCard(22)

            section("进行中 · \(open.count)", open, empty: "全部做完了，真棒")
            if !done.isEmpty { section("已完成 · \(done.count)", Array(done.prefix(30)), empty: "") }
        }
    }

    private func section(_ title: String, _ list: [TodoItem], empty: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.sub)
                .padding(.bottom, 4)
            if list.isEmpty {
                Text(empty).font(.system(size: 14)).foregroundStyle(Theme.faint).padding(.vertical, 8)
            }
            ForEach(list) { t in
                TodoRow(todo: t)
                    .contextMenu {
                        Button(role: .destructive) { ctx.delete(t) } label: { Label("删除", systemImage: "trash") }
                    }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(24)
    }

    private func add() {
        let t = newText.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        let d = SmartParser.parseDate(SmartParser.normalizeNumbers(t))
        var item = ParsedItem(kind: .todo, title: t, date: d.date, hasTime: d.hasTime)
        if let p = SmartParser.parse(t).first, p.kind == .todo, !p.title.isEmpty { item.title = p.title }
        Saver.save([item], ctx: ctx)
        Reminders.schedule(title: item.title, at: item.hasTime ? item.date : nil)
        newText = ""
    }
}

enum Reminders {
    static func schedule(title: String, at date: Date?, id: String = UUID().uuidString) {
        guard let date, date > Date() else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { ok, _ in
            guard ok else { return }
            let c = UNMutableNotificationContent()
            c.title = "晴账提醒"
            c.body = title
            c.sound = .default
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            let req = UNNotificationRequest(identifier: id, content: c,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
            center.add(req)
        }
    }
}

// MARK: 习惯

struct HabitView: View {
    @Query(sort: \Habit.order) private var habits: [Habit]
    @Query private var logs: [HabitLog]
    @Environment(\.modelContext) private var ctx
    @State private var newName = ""

    private let symbols = ["drop.fill", "figure.run", "book.fill", "moon.fill", "sunrise.fill", "leaf.fill", "dumbbell.fill",
                           "pills.fill", "figure.walk", "character.book.closed.fill", "heart.fill", "music.note"]

    var body: some View {
        ModulePage(title: "习惯打卡") {
            ForEach(habits) { h in
                HabitCard(habit: h, logs: logs.filter { $0.habitID == h.id }) {
                    Saver.save([ParsedItem(kind: .habit, title: h.name, source: "tap")], ctx: ctx)
                }
                .contextMenu {
                    Button(role: .destructive) {
                        for l in logs where l.habitID == h.id { ctx.delete(l) }
                        ctx.delete(h)
                    } label: { Label("删除这个习惯", systemImage: "trash") }
                }
            }
            HStack(spacing: 10) {
                Image(systemName: "plus.circle.fill").foregroundStyle(Theme.accent).font(.system(size: 20))
                TextField("新习惯，比如：背单词", text: $newName)
                    .font(.system(size: 15))
                    .submitLabel(.done)
                    .onSubmit {
                        let n = newName.trimmingCharacters(in: .whitespaces)
                        guard !n.isEmpty else { return }
                        let sym = SmartParser.habitWords.first { n.contains($0.0) }?.1 ?? symbols[habits.count % symbols.count]
                        ctx.insert(Habit(name: n, symbol: sym, colorIndex: habits.count, order: habits.count))
                        newName = ""
                    }
            }
            .padding(16)
            .glassCard(22)
            Text("长按习惯卡片可以删除 · 也可以对麦克风说“跑步打卡”")
                .font(.system(size: 12)).foregroundStyle(Theme.faint)
        }
    }
}

struct HabitCard: View {
    let habit: Habit
    let logs: [HabitLog]
    let onTap: () -> Void

    private var days: Set<Date> { Set(logs.map { $0.day }) }
    private var streak: Int {
        var n = 0
        var d = Date().startOfDay
        if !days.contains(d) { d = Calendar.current.date(byAdding: .day, value: -1, to: d) ?? d }
        while days.contains(d) {
            n += 1
            d = Calendar.current.date(byAdding: .day, value: -1, to: d) ?? d
        }
        return n
    }
    private var todayCount: Int { logs.first { $0.day == Date().startOfDay }?.count ?? 0 }

    var body: some View {
        let c = Palette.color(habit.colorIndex)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: habit.symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(c.gradient))
                VStack(alignment: .leading, spacing: 3) {
                    Text(habit.name)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    Text(streak > 0 ? "连续 \(streak) 天 🔥" : "今天开始吧")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.sub)
                }
                Spacer()
                Button(action: onTap) {
                    Text(todayCount > 0 ? "已打卡 ×\(todayCount)" : "打卡")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(todayCount > 0 ? c : .white)
                        .padding(.horizontal, 16).padding(.vertical, 9)
                        .background(Capsule().fill(todayCount > 0 ? AnyShapeStyle(c.opacity(0.14)) : AnyShapeStyle(c.gradient)))
                }
                .buttonStyle(KeyPress())
                .sensoryFeedback(.success, trigger: todayCount)
            }
            // 最近 4 周
            let cal = Calendar.current
            let start = cal.date(byAdding: .day, value: -27, to: Date().startOfDay) ?? Date()
            HStack(spacing: 4) {
                ForEach(0..<28, id: \.self) { i in
                    let d = cal.date(byAdding: .day, value: i, to: start) ?? start
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(days.contains(d) ? AnyShapeStyle(c) : AnyShapeStyle(Theme.ink.opacity(0.06)))
                        .frame(height: 16)
                }
            }
            HStack {
                Text("4 周前").font(.system(size: 10)).foregroundStyle(Theme.faint)
                Spacer()
                Text("近 28 天打卡 \(days.filter { $0 >= start }.count) 天").font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.faint)
                Spacer()
                Text("今天").font(.system(size: 10)).foregroundStyle(Theme.faint)
            }
        }
        .padding(18)
        .glassCard(24)
    }
}

// MARK: 专注

struct FocusView: View {
    @Query(sort: \FocusSession.start, order: .reverse) private var sessions: [FocusSession]
    @Environment(\.modelContext) private var ctx
    @AppStorage("focusEnd") private var focusEnd: Double = 0
    @AppStorage("focusTotal") private var focusTotal: Int = 25
    @AppStorage("focusLabel") private var focusLabel: String = "专注"
    @State private var minutes = 25
    @State private var label = "专注"
    @State private var finishedTick = 0

    private var running: Bool { focusEnd > Date().timeIntervalSince1970 }

    struct DayMin: Identifiable { let id: Date; let minutes: Int }
    private var week: [DayMin] {
        let cal = Calendar.current
        return (0..<7).reversed().map { back in
            let d = cal.date(byAdding: .day, value: -back, to: Date().startOfDay) ?? Date()
            let m = sessions.filter { cal.isDate($0.start, inSameDayAs: d) }.reduce(0) { $0 + $1.minutes }
            return DayMin(id: d, minutes: m)
        }
    }

    var body: some View {
        ModulePage(title: "专注") {
            TimelineView(.periodic(from: .now, by: 1)) { tl in
                let now = tl.date.timeIntervalSince1970
                let remain = max(0, focusEnd - now)
                let total = Double(max(1, focusTotal) * 60)
                let isRunning = remain > 0
                let progress = isRunning ? 1 - remain / total : 0
                VStack(spacing: 22) {
                    ZStack {
                        Circle().stroke(Theme.ink.opacity(0.06), lineWidth: 16)
                        Circle()
                            .trim(from: 0, to: progress)
                            .stroke(AngularGradient(colors: [Color(red: 0.63, green: 0.47, blue: 1.0), Theme.accent, Theme.accent2, Color(red: 0.63, green: 0.47, blue: 1.0)], center: .center),
                                    style: StrokeStyle(lineWidth: 16, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.linear(duration: 1), value: progress)
                        VStack(spacing: 6) {
                            Text(isRunning ? timeString(remain) : "\(minutes):00")
                                .font(.system(size: 52, weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.ink)
                                .monospacedDigit()
                                .contentTransition(.numericText())
                            Text(isRunning ? focusLabel : "选好时长，开始专注")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Theme.sub)
                        }
                    }
                    .frame(width: 250, height: 250)
                    .padding(.top, 10)

                    if !isRunning {
                        HStack(spacing: 10) {
                            ForEach([15, 25, 45, 60, 90], id: \.self) { m in
                                Button { minutes = m } label: {
                                    Text("\(m)")
                                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                                        .foregroundStyle(minutes == m ? .white : Theme.ink)
                                        .frame(width: 52, height: 40)
                                        .background {
                                            if minutes == m { Capsule().fill(Theme.accentGradient) } else { Capsule().fill(Color.white.opacity(0.6)) }
                                        }
                                }
                                .buttonStyle(KeyPress())
                            }
                        }
                        HStack(spacing: 8) {
                            ForEach(["专注", "学习", "工作", "阅读"], id: \.self) { l in
                                Button { label = l } label: {
                                    Text(l)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(label == l ? Theme.accent : Theme.sub)
                                        .padding(.horizontal, 12).padding(.vertical, 6)
                                        .background(Capsule().fill(label == l ? Theme.accent.opacity(0.12) : Color.clear))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Button {
                        if isRunning { stop(now: now) } else { start() }
                    } label: {
                        Text(isRunning ? "提前结束" : "开始专注")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(isRunning ? Theme.warn : .white)
                            .frame(width: 200, height: 52)
                            .background {
                                if isRunning { Capsule().fill(Theme.warn.opacity(0.12)) } else { Capsule().fill(Theme.accentGradient) }
                            }
                    }
                    .buttonStyle(KeyPress())
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
                .glassCard(30)
                .onChange(of: isRunning) { was, nowRunning in
                    if was && !nowRunning && focusEnd > 0 && now >= focusEnd { finish(full: true) }
                }
            }
            .sensoryFeedback(.success, trigger: finishedTick)

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("最近 7 天").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                    Spacer()
                    Text("共 \(week.reduce(0) { $0 + $1.minutes }) 分钟")
                        .font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(Theme.sub)
                }
                Chart(week) { d in
                    BarMark(x: .value("日", d.id, unit: .day), y: .value("分钟", d.minutes))
                        .cornerRadius(5)
                        .foregroundStyle(LinearGradient(colors: [Color(red: 0.63, green: 0.47, blue: 1.0), Theme.accent.opacity(0.6)], startPoint: .top, endPoint: .bottom))
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day)) { _ in
                        AxisValueLabel(format: .dateTime.weekday(.narrow)).foregroundStyle(Theme.faint)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                        AxisGridLine().foregroundStyle(Theme.ink.opacity(0.06))
                        AxisValueLabel().foregroundStyle(Theme.faint)
                    }
                }
                .frame(height: 150)
            }
            .padding(18)
            .glassCard(24)
        }
        .onAppear {
            // 回到页面时，如果已经到点但还没记录，补记
            if focusEnd > 0 && Date().timeIntervalSince1970 >= focusEnd { finish(full: true) }
        }
    }

    private func timeString(_ s: Double) -> String {
        let t = Int(s.rounded(.up))
        return String(format: "%02d:%02d", t / 60, t % 60)
    }

    private func start() {
        focusTotal = minutes
        focusLabel = label
        focusEnd = Date().timeIntervalSince1970 + Double(minutes * 60)
        Reminders.schedule(title: "\(label) \(minutes) 分钟完成啦，休息一下吧", at: Date(timeIntervalSince1970: focusEnd), id: "focus-timer")
    }

    private func stop(now: Double) {
        let elapsed = Int((Double(focusTotal * 60) - (focusEnd - now)) / 60)
        focusEnd = 0
        if elapsed >= 1 {
            ctx.insert(FocusSession(start: Date().addingTimeInterval(Double(-elapsed * 60)), minutes: elapsed, label: focusLabel))
            try? ctx.save()
        }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["focus-timer"])
    }

    private func finish(full: Bool) {
        guard focusEnd > 0 else { return }
        let startAt = Date(timeIntervalSince1970: focusEnd - Double(focusTotal * 60))
        ctx.insert(FocusSession(start: startAt, minutes: focusTotal, label: focusLabel))
        try? ctx.save()
        focusEnd = 0
        finishedTick += 1
    }
}

// MARK: 倒数日

struct CountdownView: View {
    @Query(sort: \Countdown.date) private var items: [Countdown]
    @Environment(\.modelContext) private var ctx
    @State private var title = ""
    @State private var date = Date().addingTimeInterval(86400 * 30)

    var body: some View {
        ModulePage(title: "倒数日") {
            ForEach(items) { c in
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(c.title)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        Text(Fmt.make("yyyy年M月d日 EEEE").string(from: c.date))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(c.daysLeft == 0 ? "今天" : "\(abs(c.daysLeft))")
                            .font(Theme.money(34))
                            .foregroundStyle(c.daysLeft >= 0 ? Color(red: 0.2, green: 0.6, blue: 0.85) : Theme.faint)
                        Text(c.daysLeft > 0 ? "天后" : (c.daysLeft == 0 ? "" : "天前"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.sub)
                    }
                }
                .padding(18)
                .glassCard(24)
                .contextMenu {
                    Button(role: .destructive) { ctx.delete(c) } label: { Label("删除", systemImage: "trash") }
                }
            }
            VStack(spacing: 12) {
                TextField("名称，比如：旅行出发 / 考试 / 纪念日", text: $title)
                    .font(.system(size: 15))
                DatePicker("日期", selection: $date, displayedComponents: .date)
                    .environment(\.locale, Locale(identifier: "zh_CN"))
                    .font(.system(size: 15))
                Button {
                    let t = title.trimmingCharacters(in: .whitespaces)
                    guard !t.isEmpty else { return }
                    ctx.insert(Countdown(title: t, date: date.startOfDay))
                    title = ""
                } label: {
                    Text("添加")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.accentGradient))
                }
                .buttonStyle(KeyPress())
            }
            .padding(16)
            .glassCard(22)
        }
    }
}

// MARK: 洞察（不用 AI 也能给出的本地分析）

enum Insights {
    static func make(entries: [Entry], budgetYuan: Int, todos: [TodoItem], habits: [Habit], logs: [HabitLog], sessions: [FocusSession]) -> [String] {
        var out: [String] = []
        let cal = Calendar.current
        let now = Date()
        let month = entries.filter { !$0.isIncome && $0.date.sameMonth(now) }
        let spent = month.reduce(0) { $0 + $1.cents }
        let dayN = cal.component(.day, from: now)
        let daysInMonth = cal.range(of: .day, in: .month, for: now)?.count ?? 30
        if budgetYuan > 0 && spent > 0 {
            let budget = budgetYuan * 100
            // 房租这类一次性大额不按天外推，只外推日常开销
            let bigCut = max(80_000, budget / 5)
            let big = month.filter { $0.category == "home" || $0.cents >= bigCut }.reduce(0) { $0 + $1.cents }
            let daily = spent - big
            let pace = Double(big) + Double(daily) / Double(dayN) * Double(daysInMonth)
            if pace > Double(budget) * 1.05 {
                let over = Int(pace) - budget
                let perDay = max(0, budget - spent) / max(1, daysInMonth - dayN + 1)
                if spent >= budget { out.append("本月已经超预算 ¥\(Money.str(spent - budget))，接下来能省则省。") } else {
                out.append("照现在的节奏，本月大约花 ¥\(Money.str(Int(pace)))，会超预算 ¥\(Money.str(over))。之后每天控制在 ¥\(Money.str(perDay)) 以内就能守住。") }
            } else {
                let left = max(0, budget - spent)
                out.append("本月预算还剩 ¥\(Money.str(left))，每天 ¥\(Money.str(left / max(1, daysInMonth - dayN + 1))) 以内都很稳。")
            }
        }
        let byCat = Dictionary(grouping: month, by: { $0.category }).mapValues { $0.reduce(0) { $0 + $1.cents } }
        if let top = byCat.max(by: { $0.value < $1.value }), spent > 0 {
            let pct = Int(Double(top.value) / Double(spent) * 100)
            out.append("这个月花得最多的是「\(Cats.get(top.key).name)」，占 \(pct)%，共 ¥\(Money.str(top.value))。")
        }
        if let drink = byCat["drink"], drink > 0 {
            let n = month.filter { $0.category == "drink" }.count
            out.append("本月奶茶咖啡 \(n) 杯，¥\(Money.str(drink))。")
        }
        let today = now.startOfDay
        let doneToday = habits.filter { h in logs.contains { $0.habitID == h.id && $0.day == today } }.count
        if !habits.isEmpty {
            out.append(doneToday == habits.count ? "今天的习惯全部打卡完成，太棒了！" : "今天还有 \(habits.count - doneToday) 个习惯没打卡。")
        }
        let overdue = todos.filter { !$0.done && ($0.due ?? .distantFuture) < now }.count
        if overdue > 0 { out.append("有 \(overdue) 件待办已经过期，记得处理。") }
        let weekFocus = sessions.filter { $0.start > now.addingTimeInterval(-7 * 86400) }.reduce(0) { $0 + $1.minutes }
        if weekFocus > 0 { out.append("最近 7 天专注了 \(weekFocus / 60) 小时 \(weekFocus % 60) 分钟。") }
        if out.isEmpty { out.append("点右下角麦克风，说一句“午饭35”，晴账就开始帮你打理生活。") }
        return out
    }

    static func contextText(entries: [Entry], budgetYuan: Int, todos: [TodoItem], habits: [Habit], logs: [HabitLog], sessions: [FocusSession]) -> String {
        let now = Date()
        let month = entries.filter { $0.date.sameMonth(now) }
        let out = month.filter { !$0.isIncome }
        let byCat = Dictionary(grouping: out, by: { $0.category }).mapValues { $0.reduce(0) { $0 + $1.cents } }
            .sorted { $0.value > $1.value }
            .map { "\(Cats.get($0.key).name) ¥\(Money.str($0.value))" }
            .joined(separator: "，")
        let last = entries.filter { !$0.isIncome && $0.date.sameMonth(now.addingMonths(-1)) }.reduce(0) { $0 + $1.cents }
        let inc = month.filter { $0.isIncome }.reduce(0) { $0 + $1.cents }
        let today = now.startOfDay
        let habitText = habits.map { h in
            let n = logs.filter { $0.habitID == h.id && $0.day > now.addingTimeInterval(-7 * 86400) }.count
            return "\(h.name)近7天\(n)天"
        }.joined(separator: "，")
        let doneToday = habits.filter { h in logs.contains { $0.habitID == h.id && $0.day == today } }.map { $0.name }.joined(separator: "、")
        let openT = todos.filter { !$0.done }.prefix(8).map { $0.title }.joined(separator: "；")
        let focus = sessions.filter { $0.start > now.addingTimeInterval(-7 * 86400) }.reduce(0) { $0 + $1.minutes }
        return """
        今天：\(Fmt.make("yyyy年M月d日 EEEE").string(from: now))
        本月支出 ¥\(Money.str(out.reduce(0) { $0 + $1.cents }))（上月 ¥\(Money.str(last))），收入 ¥\(Money.str(inc))，月预算 ¥\(budgetYuan)
        分类：\(byCat)
        习惯：\(habitText)；今天已打卡：\(doneToday.isEmpty ? "无" : doneToday)
        未完成待办：\(openT.isEmpty ? "无" : openT)
        近7天专注：\(focus) 分钟
        \(Thread.isMainThread ? MainActor.assumeIsolated { CalorieStats.contextLine() } : "")
        """
    }

    /// 没有 AI 时也能回答的简单问题：“这个月奶茶花了多少”
    static func localAnswer(_ q: String, entries: [Entry]) -> String {
        let cal = Calendar.current
        let now = Date()
        var range: (Date) -> Bool = { $0.sameMonth(now) }
        var rangeName = "本月"
        if q.contains("上个月") || q.contains("上月") { range = { $0.sameMonth(now.addingMonths(-1)) }; rangeName = "上个月" }
        if q.contains("今天") { range = { cal.isDateInToday($0) }; rangeName = "今天" }
        if q.contains("昨天") { range = { cal.isDateInYesterday($0) }; rangeName = "昨天" }
        if q.contains("这周") || q.contains("本周") { range = { cal.isDate($0, equalTo: now, toGranularity: .weekOfYear) }; rangeName = "本周" }
        if q.contains("今年") { range = { cal.isDate($0, equalTo: now, toGranularity: .year) }; rangeName = "今年" }
        let income = q.contains("收入") || q.contains("赚")
        let list = entries.filter { range($0.date) && $0.isIncome == income }
        var cat: String? = nil
        for (id, words) in (income ? SmartParser.incomeMap : SmartParser.keywordMap) where words.contains(where: { q.contains($0) }) || q.contains(Cats.get(id).name) {
            cat = id
            break
        }
        let hit = cat.map { c in list.filter { $0.category == c } } ?? list
        let sum = hit.reduce(0) { $0 + $1.cents }
        let what = cat.map { Cats.get($0).name } ?? (income ? "收入" : "支出")
        if hit.isEmpty { return "\(rangeName)还没有「\(what)」的记录。" }
        let biggest = hit.max { $0.cents < $1.cents }
        var s = "\(rangeName)「\(what)」共 ¥\(Money.str(sum))，\(hit.count) 笔"
        if let b = biggest { s += "，最大一笔 ¥\(Money.str(b.cents))（\(b.note.isEmpty ? Cats.get(b.category).name : b.note)）" }
        return s + "。"
    }
}
