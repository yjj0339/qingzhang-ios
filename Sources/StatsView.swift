import SwiftUI
import SwiftData
import Charts

struct StatsView: View {
    @Query(sort: \Entry.date, order: .reverse) private var entries: [Entry]
    @State private var month: Date = Date().startOfMonth
    @State private var income = false
    @AppStorage("budgetYuan") private var budgetYuan: Int = 5000

    struct Slice: Identifiable {
        let id: String
        let cat: Category
        let cents: Int
        let count: Int
    }
    struct DayVal: Identifiable {
        let id: Date
        let cents: Int
    }

    private var list: [Entry] { entries.filter { $0.date.sameMonth(month) && $0.isIncome == income } }
    private var total: Int { list.reduce(0) { $0 + $1.cents } }
    private var lastTotal: Int {
        let prev = month.addingMonths(-1)
        return entries.filter { $0.date.sameMonth(prev) && $0.isIncome == income }.reduce(0) { $0 + $1.cents }
    }
    private var slices: [Slice] {
        Dictionary(grouping: list, by: { $0.category })
            .map { Slice(id: $0.key, cat: Cats.get($0.key), cents: $0.value.reduce(0) { $0 + $1.cents }, count: $0.value.count) }
            .sorted { $0.cents > $1.cents }
    }
    private var daily: [DayVal] {
        let cal = Calendar.current
        let range = cal.range(of: .day, in: .month, for: month) ?? (1..<31)
        var sums: [Date: Int] = [:]
        for e in list { sums[e.date.startOfDay, default: 0] += e.cents }
        return range.compactMap { d -> DayVal? in
            guard let date = cal.date(byAdding: .day, value: d - 1, to: month) else { return nil }
            return DayVal(id: date, cents: sums[date] ?? 0)
        }
    }
    private var isCurrentMonth: Bool { month.sameMonth(Date()) }
    private var tint: Color { income ? Theme.income : Theme.accent }

    var body: some View {
        ZStack {
            FlowBackground()
            ScrollView {
                VStack(spacing: 16) {
                    header
                    LifeReportCard(month: month)
                    AskCard()
                    summaryCard
                    if total > 0 {
                        donutCard
                        trendCard
                        rankCard
                    } else {
                        emptyCard
                    }
                    Color.clear.frame(height: 100)
                }
                .padding(.horizontal, 18)
                .padding(.top, 6)
                .animation(.snappy(duration: 0.3), value: month)
                .animation(.snappy(duration: 0.3), value: income)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var header: some View {
        HStack {
            Button { month = month.addingMonths(-1) } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .glassCard(18)
            }
            Text(Fmt.yearMonth.string(from: month))
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.ink)
                .frame(minWidth: 120)
                .contentTransition(.numericText())
            Button { month = month.addingMonths(1) } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .glassCard(18)
            }
            .disabled(isCurrentMonth)
            .opacity(isCurrentMonth ? 0.35 : 1)
            Spacer()
            SegToggle(income: $income)
        }
        .foregroundStyle(Theme.ink)
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: month)
        .padding(.top, 4)
    }

    private var summaryCard: some View {
        let days = isCurrentMonth ? Calendar.current.component(.day, from: Date())
                                  : (Calendar.current.range(of: .day, in: .month, for: month)?.count ?? 30)
        let avg = days > 0 ? total / days : 0
        let delta: Double? = lastTotal > 0 ? Double(total - lastTotal) / Double(lastTotal) : nil
        return VStack(alignment: .leading, spacing: 14) {
            Text(income ? "本月收入" : "本月支出")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.sub)
            MoneyText(cents: total, size: 38, color: income ? Theme.income : Theme.ink)
            HStack(spacing: 10) {
                chip("共 \(list.count) 笔")
                chip("日均 ¥\(Money.str(avg))")
                if let d = delta {
                    let up = d >= 0
                    chip((up ? "比上月 ↑" : "比上月 ↓") + String(format: "%.0f%%", abs(d) * 100),
                         color: (up != income) ? Theme.warn : Theme.income)
                }
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(30)
    }

    private func chip(_ text: String, color: Color = Theme.sub) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(color)
            .monospacedDigit()
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.white.opacity(0.6)))
    }

    private var donutCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("分类占比")
            ZStack {
                Chart(slices) { s in
                    SectorMark(angle: .value("金额", s.cents),
                               innerRadius: .ratio(0.66),
                               angularInset: 2)
                        .cornerRadius(6)
                        .foregroundStyle(s.cat.color.gradient)
                }
                .chartLegend(.hidden)
                .frame(height: 220)
                VStack(spacing: 4) {
                    if let top = slices.first {
                        Image(systemName: top.cat.symbol)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(top.cat.color)
                        Text(top.cat.name)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.sub)
                        Text(String(format: "%.0f%%", Double(top.cents) / Double(max(1, total)) * 100))
                            .font(Theme.money(26))
                            .foregroundStyle(Theme.ink)
                    }
                }
            }
            // 图例
            let cols = Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3)
            LazyVGrid(columns: cols, alignment: .leading, spacing: 8) {
                ForEach(slices.prefix(6)) { s in
                    HStack(spacing: 6) {
                        Circle().fill(s.cat.color).frame(width: 8, height: 8)
                        Text(s.cat.name)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.sub)
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding(20)
        .glassCard(28)
    }

    private var cumulative: [DayVal] {
        let upto = isCurrentMonth ? Calendar.current.component(.day, from: Date()) : daily.count
        var run = 0
        return daily.prefix(upto).map { d -> DayVal in
            run += d.cents
            return DayVal(id: d.id, cents: run)
        }
    }

    private var monthEnd: Date {
        let n = Calendar.current.range(of: .day, in: .month, for: month)?.count ?? 30
        return Calendar.current.date(byAdding: .day, value: n - 1, to: month) ?? month
    }

    private var trendCard: some View {
        let showBudget = !income && budgetYuan > 0
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                title("累计走势")
                Spacer()
                if showBudget {
                    let used = Double(total) / Double(budgetYuan * 100)
                    Text(String(format: "已用预算 %.0f%%", used * 100))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(used > 1 ? Theme.warn : Theme.sub)
                        .monospacedDigit()
                }
            }
            Chart {
                ForEach(cumulative) { d in
                    AreaMark(x: .value("日期", d.id, unit: .day),
                             y: .value("累计", Double(d.cents) / 100.0))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(LinearGradient(colors: [tint.opacity(0.32), tint.opacity(0.02)],
                                                        startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("日期", d.id, unit: .day),
                             y: .value("累计", Double(d.cents) / 100.0))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(tint)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
                if let last = cumulative.last {
                    PointMark(x: .value("日期", last.id, unit: .day),
                              y: .value("累计", Double(last.cents) / 100.0))
                        .symbolSize(70)
                        .foregroundStyle(tint)
                }
                if showBudget {
                    RuleMark(y: .value("预算", Double(budgetYuan)))
                        .foregroundStyle(Theme.warn.opacity(0.55))
                        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
                        .annotation(position: .top, alignment: .leading) {
                            Text("预算 ¥\(budgetYuan)")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Theme.warn.opacity(0.8))
                        }
                }
            }
            .chartXScale(domain: month...monthEnd)
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                    AxisValueLabel(format: .dateTime.day())
                        .foregroundStyle(Theme.faint)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine().foregroundStyle(Theme.ink.opacity(0.06))
                    AxisValueLabel().foregroundStyle(Theme.faint)
                }
            }
            .frame(height: 180)
        }
        .padding(20)
        .glassCard(28)
    }

    private var rankCard: some View {
        let top = slices.first?.cents ?? 1
        return VStack(alignment: .leading, spacing: 4) {
            title(income ? "收入来源" : "支出排行")
                .padding(.bottom, 8)
            ForEach(slices) { s in
                HStack(spacing: 12) {
                    CatIcon(cat: s.cat, size: 38)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(s.cat.name)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Theme.ink)
                            Text(String(format: "%.1f%%", Double(s.cents) / Double(max(1, total)) * 100))
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(Theme.faint)
                            Spacer()
                            Text("¥" + Money.str(s.cents))
                                .font(Theme.money(15))
                                .foregroundStyle(Theme.ink)
                        }
                        .monospacedDigit()
                        ProgressCapsule(ratio: Double(s.cents) / Double(max(1, top)), color: s.cat.color.opacity(0.85), height: 6)
                    }
                }
                .padding(.vertical, 7)
            }
        }
        .padding(20)
        .glassCard(28)
    }

    private var emptyCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "chart.pie")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Theme.faint)
            Text(income ? "这个月还没有收入记录" : "这个月还没有支出记录")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.sub)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 50)
        .glassCard(28)
    }

    private func title(_ t: String) -> some View {
        Text(t)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Theme.ink)
    }
}
