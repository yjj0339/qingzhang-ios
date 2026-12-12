import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct MineView: View {
    @Query(sort: \Entry.date, order: .reverse) private var entries: [Entry]
    @Environment(\.modelContext) private var ctx
    @AppStorage("budgetYuan") private var budgetYuan: Int = 5000
    @AppStorage("faceLock") private var faceLock = false
    @State private var budgetText = ""
    @State private var confirmClear = false
    @State private var backupURL: URL? = nil
    @State private var importing = false
    @State private var showRecover = Launch.args.contains("-recover")
    @State private var restoreMsg: String? = nil
    @FocusState private var budgetFocused: Bool

    private var days: Int { Set(entries.map { $0.date.startOfDay }).count }
    private var totalOut: Int { entries.filter { !$0.isIncome }.reduce(0) { $0 + $1.cents } }
    private var totalIn: Int { entries.filter { $0.isIncome }.reduce(0) { $0 + $1.cents } }

    var body: some View {
        ZStack {
            FlowBackground()
                .onTapGesture { budgetFocused = false }
            ScrollView {
                VStack(spacing: 16) {
                    profileCard
                    calendarCard
                    AISettingsSection()
                    section {
                        budgetRow
                        divider
                        toggleRow
                    }
                    section {
                        if let u = backupURL {
                            ShareLink(item: u, preview: SharePreview(u.lastPathComponent)) {
                                row(icon: "externaldrive.fill.badge.checkmark", color: Color(red: 0.13, green: 0.65, blue: 0.55),
                                    title: "备份全部数据", detail: "存到“文件”、微信或电脑，换手机也能恢复")
                            }
                            .buttonStyle(.plain)
                            divider
                        }
                        Button { showRecover = true } label: {
                            row(icon: "lifepreserver.fill", color: Theme.warn, title: "找回数据",
                                detail: StoreGuard.lastProblem != nil ? "账本出过问题，点这里搬回来" : "从自动备份、升级前的保护里搬回记录")
                        }
                        .buttonStyle(.plain)
                        divider
                        Button { importing = true } label: {
                            row(icon: "arrow.counterclockwise.circle.fill", color: Theme.accent, title: "从备份恢复",
                                detail: "选一个晴账备份文件，已有的不会重复")
                        }
                        .buttonStyle(.plain)
                        divider
                        row(icon: "clock.arrow.circlepath", color: Color(red: 0.63, green: 0.47, blue: 1.0), title: "每天自动备份",
                            detail: autoBackupText, showChevron: false)
                    }
                    section {
                        ShareLink(item: csvURL(), preview: SharePreview("晴账导出.csv")) {
                            row(icon: "square.and.arrow.up", color: Theme.accent, title: "导出账单", detail: "CSV 表格，可用 Excel / WPS 打开")
                        }
                        .buttonStyle(.plain)
                        divider
                        Button { confirmClear = true } label: {
                            row(icon: "trash", color: Theme.warn, title: "清空全部账单", detail: nil, showChevron: false)
                        }
                        .buttonStyle(.plain)
                    }
                    Text("晴账 3.4 · 所有数据只存在这台 iPhone 上，不联网也能用")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.faint)
                        .padding(.top, 6)
                    Color.clear.frame(height: 100)
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            budgetText = budgetYuan > 0 ? "\(budgetYuan)" : ""
            backupURL = Backup.exportFile(ctx)
        }
        .onChange(of: entries.count) { _, _ in backupURL = Backup.exportFile(ctx) }
        .sheet(isPresented: $showRecover) { RecoverView() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url), let f = Backup.decode(data) {
                let n = Backup.restore(f, into: ctx)
                restoreMsg = n > 0 ? "恢复好了，新增 \(n) 条记录" : "备份里的记录手机上都有了，没有新增"
            } else {
                restoreMsg = "这个文件不是晴账备份"
            }
        }
        .alert(restoreMsg ?? "", isPresented: Binding(get: { restoreMsg != nil }, set: { if !$0 { restoreMsg = nil } })) {
            Button("好", role: .cancel) {}
        }
        .confirmationDialog("确定清空全部 \(entries.count) 笔账单吗？清空后无法恢复。",
                            isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清空", role: .destructive) {
                try? ctx.delete(model: Entry.self)
                try? ctx.save()
            }
            Button("取消", role: .cancel) {}
        }
    }

    private struct CalDay: Identifiable {
        let id: Int
        let day: Int?
        let cents: Int
        let isToday: Bool
    }

    private static let cnCal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "zh_CN")
        c.firstWeekday = 2
        return c
    }()

    private var calDays: [CalDay] {
        let cal = Self.cnCal
        let start = Date().startOfMonth
        let count = cal.range(of: .day, in: .month, for: start)?.count ?? 30
        let lead = (cal.component(.weekday, from: start) - cal.firstWeekday + 7) % 7
        let today = cal.component(.day, from: Date())
        var sums: [Int: Int] = [:]
        for e in entries where !e.isIncome && e.date.sameMonth(start) {
            sums[cal.component(.day, from: e.date), default: 0] += e.cents
        }
        var out: [CalDay] = []
        for i in 0..<lead { out.append(CalDay(id: -1 - i, day: nil, cents: 0, isToday: false)) }
        for d in 1...count { out.append(CalDay(id: d, day: d, cents: sums[d] ?? 0, isToday: d == today)) }
        return out
    }

    private var calendarCard: some View {
        let days = calDays
        let maxC = max(1, days.map { $0.cents }.max() ?? 1)
        let recorded = days.filter { $0.cents > 0 }.count
        let cols = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(Fmt.month.string(from: Date()) + "记账日历")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Text("记了 \(recorded) 天")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.sub)
            }
            LazyVGrid(columns: cols, spacing: 6) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { w in
                    Text(w)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.faint)
                        .frame(height: 18)
                }
                ForEach(days) { d in
                    let r = Double(d.cents) / Double(maxC)
                    ZStack {
                        if let n = d.day {
                            Circle()
                                .fill(d.cents > 0 ? Theme.accent.opacity(0.14 + 0.66 * r) : Color.white.opacity(0.5))
                            if d.isToday {
                                Circle().stroke(Theme.accent, lineWidth: 1.5)
                            }
                            Text("\(n)")
                                .font(.system(size: 12, weight: d.isToday ? .bold : .medium, design: .rounded))
                                .foregroundStyle(r > 0.5 ? Color.white : Theme.ink.opacity(0.75))
                        }
                    }
                    .frame(height: 34)
                }
            }
            HStack(spacing: 6) {
                Text("少")
                ForEach([0.15, 0.4, 0.65, 0.9], id: \.self) { v in
                    Circle().fill(Theme.accent.opacity(0.14 + 0.66 * v)).frame(width: 10, height: 10)
                }
                Text("多")
                Spacer()
                Text("颜色越深，当天花得越多")
            }
            .font(.system(size: 11))
            .foregroundStyle(Theme.faint)
        }
        .padding(20)
        .glassCard(28)
    }

    private var profileCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Theme.accentGradient)
                    Text("¥")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
                .frame(width: 58, height: 58)
                .shadow(color: Theme.accent.opacity(0.3), radius: 10, x: 0, y: 6)
                VStack(alignment: .leading, spacing: 4) {
                    Text("我的账本")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Theme.ink)
                    Text("已坚持记账 \(days) 天")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.sub)
                }
                Spacer()
            }
            HStack(spacing: 0) {
                stat("总笔数", "\(entries.count)")
                stat("总支出", "¥" + Money.str(totalOut))
                stat("总收入", "¥" + Money.str(totalIn))
            }
        }
        .padding(22)
        .glassCard(30)
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.faint)
            Text(value)
                .font(Theme.money(16))
                .foregroundStyle(Theme.ink)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func section<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(spacing: 0) { content() }
            .padding(.vertical, 4)
            .glassCard(24)
    }

    private var divider: some View {
        Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 64)
    }

    private var budgetRow: some View {
        HStack(spacing: 14) {
            iconBox("target", Theme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("每月预算")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.ink)
                Text("首页会显示剩余和日均可用")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.faint)
            }
            Spacer()
            HStack(spacing: 2) {
                Text("¥").foregroundStyle(Theme.sub)
                TextField("不设", text: $budgetText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .focused($budgetFocused)
                    .frame(minWidth: 36)
                    .fixedSize()
                    .onChange(of: budgetText) { _, v in
                        let digits = v.filter { $0.isNumber }
                        if digits != v { budgetText = digits }
                        budgetYuan = min(99_999_999, Int(digits) ?? 0)
                    }
            }
            .font(Theme.money(17))
            .foregroundStyle(Theme.ink)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var toggleRow: some View {
        HStack(spacing: 14) {
            iconBox("faceid", Theme.income)
            VStack(alignment: .leading, spacing: 2) {
                Text("面容 ID 锁")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.ink)
                Text("打开 App 时需要解锁")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.faint)
            }
            Spacer()
            Toggle("", isOn: $faceLock)
                .labelsHidden()
                .tint(Theme.accent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func row(icon: String, color: Color, title: String, detail: String?, showChevron: Bool = true) -> some View {
        HStack(spacing: 14) {
            iconBox(icon, color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(color == Theme.warn ? Theme.warn : Theme.ink)
                if let d = detail {
                    Text(d)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.faint)
                }
            }
            Spacer()
            if showChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.faint)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    private func iconBox(_ name: String, _ color: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 34, height: 34)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(color.opacity(0.14)))
    }

    private var autoBackupText: String {
        let where_ = "在“文件 › 我的 iPhone › 晴账”里"
        if let d = Backup.lastAutoBackup { return where_ + " · 上次 " + Fmt.make("M月d日 HH:mm").string(from: d) }
        return where_ + " · 记了第一笔后开始"
    }

    private func csvURL() -> URL {
        var s = "日期,类型,分类,金额,备注\n"
        for e in entries {
            let kind = e.isIncome ? "收入" : "支出"
            let name = Cats.get(e.category).name
            let note = e.note.replacingOccurrences(of: ",", with: "，").replacingOccurrences(of: "\n", with: " ")
            s += "\(Fmt.csv.string(from: e.date)),\(kind),\(name),\(Money.plain(e.cents)),\(note)\n"
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("晴账导出.csv")
        try? Data(("\u{FEFF}" + s).utf8).write(to: url)
        return url
    }
}
