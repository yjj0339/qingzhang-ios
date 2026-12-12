import SwiftUI
import SwiftData

struct HomeView: View {
    @Query(sort: \Entry.date, order: .reverse) private var entries: [Entry]
    @State private var editing: Entry?
    @AppStorage("budgetYuan") private var budgetYuan: Int = 5000
    @Environment(\.modelContext) private var ctx
    @State private var query = Launch.args.contains("-search") ? "奶茶" : ""
    @State private var filter = 0          // 0 全部 1 支出 2 收入
    @FocusState private var searching: Bool

    private var now: Date { Date() }
    private var monthEntries: [Entry] { entries.filter { $0.date.sameMonth(now) } }
    private var spent: Int { monthEntries.filter { !$0.isIncome }.reduce(0) { $0 + $1.cents } }
    private var earned: Int { monthEntries.filter { $0.isIncome }.reduce(0) { $0 + $1.cents } }

    struct DayGroup: Identifiable {
        let id: Date
        let items: [Entry]
    }
    private var isFiltering: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty || filter != 0 }
    private var shown: [Entry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return entries.filter { e in
            if filter == 1 && e.isIncome { return false }
            if filter == 2 && !e.isIncome { return false }
            guard !q.isEmpty else { return true }
            if e.note.localizedCaseInsensitiveContains(q) { return true }
            if Cats.get(e.category).name.contains(q) { return true }
            if Money.str(e.cents).hasPrefix(q) || Money.plain(e.cents) == q { return true }
            if q.contains("截图") && e.source == "screenshot" { return true }
            if q.contains("语音") && e.source == "voice" { return true }
            return false
        }
    }

    private var groups: [DayGroup] {
        let dict = Dictionary(grouping: shown) { $0.date.startOfDay }
        return dict.keys.sorted(by: >).map { key in
            DayGroup(id: key, items: (dict[key] ?? []).sorted { $0.date > $1.date })
        }
    }

    var body: some View {
        ZStack {
            FlowBackground()
            ScrollView {
                VStack(spacing: 16) {
                    header
                    if !isFiltering {
                        HeroCard(spent: spent, earned: earned, budgetCents: budgetYuan * 100)
                    }
                    if !entries.isEmpty { searchBar }
                    if isFiltering { resultSummary }
                    if entries.isEmpty {
                        EmptyCard()
                    } else {
                        LazyVStack(spacing: 14) {
                            ForEach(groups) { g in
                                DayCard(day: g.id, items: g.items,
                                        onTap: { editing = $0 },
                                        onDelete: { e in withAnimation { ctx.delete(e) } })
                            }
                        }
                    }
                    Color.clear.frame(height: 100)
                }
                .padding(.horizontal, 18)
                .padding(.top, 6)
            }
            .scrollIndicators(.hidden)
        }
        .sheet(item: $editing) { e in
            AddEntryView(editing: e)
        }
    }

    // MARK: 搜索 + 筛选

    private var searchBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.faint)
                TextField("搜备注、分类或金额，比如 奶茶、交通、35", text: $query)
                    .font(.system(size: 15))
                    .focused($searching)
                    .submitLabel(.search)
                if !query.isEmpty {
                    Button { query = ""; searching = false } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 16)).foregroundStyle(Theme.faint)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .glassCard(20)
            GlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach([(0, "全部"), (1, "支出"), (2, "收入")], id: \.0) { f in
                        Button { withAnimation(.snappy) { filter = f.0 } } label: {
                            Text(f.1)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(filter == f.0 ? Theme.accent : Theme.sub)
                                .padding(.horizontal, 14).padding(.vertical, 7)
                                .glassButton(16, tint: filter == f.0 ? Theme.accent : nil)
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
            }
        }
    }

    private var resultSummary: some View {
        let out = shown.filter { !$0.isIncome }.reduce(0) { $0 + $1.cents }
        let inc = shown.filter { $0.isIncome }.reduce(0) { $0 + $1.cents }
        return HStack {
            Text("找到 \(shown.count) 笔").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
            Spacer()
            if out > 0 { Text("支出 ¥\(Money.str(out))").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.sub) }
            if inc > 0 { Text("收入 ¥\(Money.str(inc))").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.income) }
        }
        .padding(.horizontal, 6)
    }

    private var header: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("晴账")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                HStack(alignment: .lastTextBaseline, spacing: 6) {
                    Text(Fmt.month.string(from: now))
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.ink)
                    Text(Fmt.year.string(from: now))
                        .font(.system(size: 17, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.sub)
                }
            }
            Spacer()
            Text(Fmt.monthDayWeek.string(from: now))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.sub)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .glassCard(16)
        }
        .padding(.top, 4)
    }
}

struct HeroCard: View {
    let spent: Int
    let earned: Int
    let budgetCents: Int

    private var remain: Int { budgetCents - spent }
    private var ratio: Double { budgetCents > 0 ? Double(spent) / Double(budgetCents) : 0 }
    private var daysLeft: Int {
        let cal = Calendar.current
        let now = Date()
        let range = cal.range(of: .day, in: .month, for: now) ?? (1..<31)
        return max(1, range.count - cal.component(.day, from: now) + 1)
    }
    private var barColor: Color {
        ratio >= 1 ? Theme.warn : (ratio > 0.8 ? Color(red: 0.98, green: 0.66, blue: 0.30) : Theme.accent)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("本月支出")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.sub)
                MoneyText(cents: spent, size: 44)
            }
            HStack(spacing: 0) {
                stat("收入", earned, Theme.income)
                Rectangle().fill(Theme.line).frame(width: 1, height: 30)
                stat("结余", earned - spent, Theme.ink)
                    .padding(.leading, 18)
            }
            if budgetCents > 0 {
                VStack(alignment: .leading, spacing: 8) {
                    ProgressCapsule(ratio: ratio, color: barColor)
                    HStack {
                        if remain >= 0 {
                            Text("预算剩余 ¥\(Money.str(remain))")
                        } else {
                            Text("已超出预算 ¥\(Money.str(-remain))").foregroundStyle(Theme.warn)
                        }
                        Spacer()
                        if remain > 0 {
                            Text("日均可用 ¥\(Money.str(remain / daysLeft))")
                        } else {
                            Text("预算 ¥\(Money.str(budgetCents))")
                        }
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.sub)
                    .monospacedDigit()
                }
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(30)
    }

    private func stat(_ title: String, _ cents: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.sub)
            Text((cents < 0 ? "-¥" : "¥") + Money.str(abs(cents)))
                .font(Theme.money(19))
                .foregroundStyle(color)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DayCard: View {
    let day: Date
    let items: [Entry]
    let onTap: (Entry) -> Void
    let onDelete: (Entry) -> Void

    private var out: Int { items.filter { !$0.isIncome }.reduce(0) { $0 + $1.cents } }
    private var inc: Int { items.filter { $0.isIncome }.reduce(0) { $0 + $1.cents } }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(Fmt.dayTitle(day))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink.opacity(0.8))
                Spacer()
                HStack(spacing: 10) {
                    if inc > 0 { Text("收 \(Money.str(inc))").foregroundStyle(Theme.income) }
                    if out > 0 { Text("支 \(Money.str(out))") }
                }
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.sub)
                .monospacedDigit()
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 6)

            ForEach(Array(items.enumerated()), id: \.element.id) { idx, e in
                if idx > 0 {
                    Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 70)
                }
                EntryRow(e: e)
                    .padding(.horizontal, 18)
                    .contentShape(Rectangle())
                    .onTapGesture { onTap(e) }
                    .contextMenu {
                        Button { onTap(e) } label: { Label("编辑", systemImage: "pencil") }
                        Button(role: .destructive) { onDelete(e) } label: { Label("删除", systemImage: "trash") }
                    }
            }
            Color.clear.frame(height: 6)
        }
        .glassCard(24)
    }
}

struct EntryRow: View {
    let e: Entry
    var body: some View {
        let c = Cats.get(e.category)
        HStack(spacing: 12) {
            CatIcon(cat: c, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(e.note.isEmpty ? c.name : e.note)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text(e.note.isEmpty ? Fmt.time.string(from: e.date) : "\(c.name) · \(Fmt.time.string(from: e.date))")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(Theme.faint)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text((e.isIncome ? "+" : "-") + Money.str(e.cents))
                .font(Theme.money(17))
                .monospacedDigit()
                .foregroundStyle(e.isIncome ? Theme.income : Theme.ink)
        }
        .padding(.vertical, 11)
    }
}

struct EmptyCard: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Theme.accent)
            Text("开始记第一笔")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.ink)
            Text("点右下角麦克风，说一句话就记好")
                .font(.system(size: 14))
                .foregroundStyle(Theme.sub)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .glassCard(26)
    }
}

struct AddButton: View {
    let action: () -> Void
    var icon: String = "plus"
    @State private var tap = 0
    var body: some View {
        Button {
            tap += 1
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 64, height: 64)
                .background(Circle().fill(Theme.accentGradient))
                .overlay(Circle().stroke(Color.white.opacity(0.55), lineWidth: 1))
                .shadow(color: Theme.accent.opacity(0.38), radius: 16, x: 0, y: 8)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .medium), trigger: tap)
        .accessibilityLabel("AI 速记")
    }
}
