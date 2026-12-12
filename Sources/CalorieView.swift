import SwiftUI
import SwiftData
import Charts
import PhotosUI

// MARK: - 热量统计的小工具

enum CalorieStats {
    static func intake(_ logs: [FoodLog]) -> Int { logs.filter { !$0.isExercise }.reduce(0) { $0 + $1.kcal } }
    static func burned(_ logs: [FoodLog]) -> Int { logs.filter { $0.isExercise }.reduce(0) { $0 + $1.kcal } }
    static func onDay(_ logs: [FoodLog], _ day: Date) -> [FoodLog] {
        let s = day.startOfDay
        let e = s.addingTimeInterval(86400)
        return logs.filter { $0.date >= s && $0.date < e }
    }

    @MainActor static var hasAnyFood: Bool {
        var d = FetchDescriptor<FoodLog>()
        d.fetchLimit = 1
        return ((try? SharedStore.container.mainContext.fetch(d)) ?? []).isEmpty == false
    }

    /// 给 AI 看的一行热量摘要
    @MainActor static func contextLine() -> String {
        guard CalorieProfile.enabled else { return "" }
        let since = Date().startOfDay.addingTimeInterval(-6 * 86400)
        let d = FetchDescriptor<FoodLog>(predicate: #Predicate { $0.date >= since })
        let logs = (try? SharedStore.container.mainContext.fetch(d)) ?? []
        let today = onDay(logs, Date())
        let days = Set(logs.filter { !$0.isExercise }.map { $0.date.startOfDay }).count
        let avg = days > 0 ? intake(logs) / days : 0
        let foods = today.filter { !$0.isExercise }.map { "\($0.name)\($0.kcal)" }.joined(separator: "、")
        return "热量：每日目标 \(CalorieProfile.target) 千卡（\(CalorieProfile.goalLabel)），今天已吃 \(intake(today))、运动消耗 \(burned(today))；今天吃了：\(foods.isEmpty ? "还没记" : foods)；近 7 天记了 \(days) 天，平均每天 \(avg) 千卡；体重 \(String(format: "%.1f", CalorieProfile.weightKg)) 公斤"
    }
}

// MARK: - 热量打卡主页

struct CalorieView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPushed
    @Query(sort: \FoodLog.date) private var logs: [FoodLog]
    @Query(sort: \WeightLog.day) private var weights: [WeightLog]
    @Query private var habits: [Habit]
    @Query private var habitLogs: [HabitLog]

    @State private var day = Date().startOfDay
    @State private var showVoice = Launch.args.contains("-foodVoice")
    @State private var showScan = false
    @State private var scanMode: FoodScanSheet.Mode = .photo
    @State private var libraryMeal: Meal? = Launch.args.contains("-foodLib") ? .lunch : nil
    @State private var showGoal = Launch.args.contains("-foodGoal")
    @State private var editing: FoodLog? = nil
    @State private var showWeight = false
    @State private var toast: String? = nil
    @State private var profileTick = 0

    private var dayLogs: [FoodLog] { CalorieStats.onDay(logs, day) }
    private var intake: Int { CalorieStats.intake(dayLogs) }
    private var burned: Int { CalorieStats.burned(dayLogs) }
    private var target: Int { _ = profileTick; return CalorieProfile.target }
    private var isToday: Bool { Calendar.current.isDateInToday(day) }

    var body: some View {
            ScrollView {
                VStack(spacing: 14) {
                    if !Theme.native { header }
                    daySwitcher
                    ringCard
                    actions
                    ForEach(Meal.allCases) { m in mealCard(m) }
                    HStack(alignment: .top, spacing: 14) {
                        waterCard
                        weightCard
                    }
                    Color.clear.frame(height: 100)
                }
                .padding(.horizontal, 18)
            }
            .scrollIndicators(.hidden)
            .background { FlowBackground() }
            .overlay(alignment: .top) {
            if let t = toast {
                Text(t)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 18).padding(.vertical, 11)
                    .glassCard(22)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .nativeNav("热量")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                NavigationLink(value: "calstats") { Label("统计", systemImage: "chart.bar.xaxis") }
                Button { showGoal = true } label: { Label("目标", systemImage: "slider.horizontal.3") }
            }
        }
        .onAppear { CalorieProfile.enabled = true }
        .sheet(isPresented: $showVoice) {
            FoodVoiceSheet(day: day) { n in flash("记下 \(n) 项") }
        }
        .sheet(isPresented: $showScan) {
            FoodScanSheet(mode: scanMode, day: day) { n in flash("记下 \(n) 项") }
        }
        .sheet(item: $libraryMeal) { m in
            FoodLibrarySheet(meal: m, day: day) { n in flash("已加到\(m.label)") }
        }
        .sheet(isPresented: $showGoal, onDismiss: { profileTick += 1 }) { CalorieGoalSheet() }
        .sheet(item: $editing) { f in FoodLogEditor(log: f) }
        .sheet(isPresented: $showWeight, onDismiss: { profileTick += 1 }) { WeightSheet() }
    }

    private func flash(_ s: String) {
        withAnimation(.snappy) { toast = s }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { withAnimation { toast = nil } }
    }

    // MARK: 顶部

    private var header: some View {
        HStack(spacing: 10) {
            if isPushed { Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 38, height: 38)
                    .glassButton(19)
            }
            .buttonStyle(.plain) }
            Text("热量")
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.ink)
            Spacer()
            GlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    NavigationLink(value: "calstats") {
                        Image(systemName: "chart.bar.xaxis")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 38, height: 38)
                            .glassButton(19)
                    }
                    .buttonStyle(.plain)
                    Button { showGoal = true } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 38, height: 38)
                            .glassButton(19)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, 4)
    }

    private var daySwitcher: some View {
        HStack {
            Button { shift(-1) } label: { Image(systemName: "chevron.left").frame(width: 34, height: 30) }
            Spacer()
            Text(isToday ? "今天 · " + Fmt.make("M月d日").string(from: day) : Fmt.dayTitle(day))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.ink)
            Spacer()
            Button { shift(1) } label: { Image(systemName: "chevron.right").frame(width: 34, height: 30) }
                .disabled(isToday)
                .opacity(isToday ? 0.3 : 1)
        }
        .font(.system(size: 13, weight: .bold))
        .foregroundStyle(Theme.accent)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .glassCard(18)
        .sensoryFeedback(.selection, trigger: day)
    }

    private func shift(_ n: Int) {
        withAnimation(.snappy) { day = Calendar.current.date(byAdding: .day, value: n, to: day)?.startOfDay ?? day }
    }

    // MARK: 圆环

    private var ringCard: some View {
        let left = target - intake + burned
        let ratio = target > 0 ? Double(intake - burned) / Double(target) : 0
        let mt = CalorieProfile.macroTargets
        let eaten = dayLogs.filter { !$0.isExercise }
        let p = eaten.reduce(0) { $0 + $1.protein }, f = eaten.reduce(0) { $0 + $1.fat }, c = eaten.reduce(0) { $0 + $1.carb }
        return VStack(spacing: 16) {
            HStack(spacing: 0) {
                sideStat("已吃", intake, "fork.knife", Theme.accent)
                ZStack {
                    Circle().stroke(Theme.ink.opacity(0.07), lineWidth: 14)
                    Circle()
                        .trim(from: 0, to: min(1, max(0, ratio)))
                        .stroke(ratio > 1 ? AnyShapeStyle(Theme.warn) : AnyShapeStyle(AngularGradient(colors: [Theme.accent2, Theme.accent, Color(red: 0.55, green: 0.45, blue: 0.98)], center: .center, startAngle: .degrees(0), endAngle: .degrees(360 * max(0.05, min(1, ratio))))),
                                style: StrokeStyle(lineWidth: 14, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.snappy(duration: 0.6), value: ratio)
                    VStack(spacing: 2) {
                        Text(left >= 0 ? "还能吃" : "超出")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.sub)
                        Text("\(abs(left))")
                            .font(Theme.money(34, .bold))
                            .foregroundStyle(left >= 0 ? Theme.ink : Theme.warn)
                            .contentTransition(.numericText())
                            .monospacedDigit()
                        Text("目标 \(target) 千卡")
                            .font(.system(size: 11)).foregroundStyle(Theme.faint)
                    }
                }
                .frame(width: 150, height: 150)
                sideStat("运动", burned, "flame.fill", Meal.exercise.color)
            }
            HStack(spacing: 14) {
                macroBar("蛋白质", p, mt.protein, Color(red: 0.30, green: 0.68, blue: 0.98))
                macroBar("脂肪", f, mt.fat, Color(red: 1.0, green: 0.66, blue: 0.30))
                macroBar("碳水", c, mt.carb, Color(red: 0.55, green: 0.45, blue: 0.98))
            }
        }
        .padding(18)
        .glassCard(30)
    }

    private func sideStat(_ title: String, _ v: Int, _ icon: String, _ color: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(color)
            Text("\(v)").font(Theme.money(20)).foregroundStyle(Theme.ink).monospacedDigit().contentTransition(.numericText())
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.sub)
        }
        .frame(maxWidth: .infinity)
    }

    private func macroBar(_ name: String, _ v: Double, _ goal: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 2) {
                Text(name).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.sub)
                Spacer(minLength: 0)
                Text("\(Int(v))/\(Int(goal))g").font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.faint).monospacedDigit()
            }
            ProgressCapsule(ratio: goal > 0 ? v / goal : 0, color: goal > 0 && v > goal * 1.1 ? Theme.warn : color, height: 6)
        }
    }

    // MARK: 四个入口

    private var actions: some View {
        GlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                actionButton("说一句", "mic.fill", Theme.accent) { showVoice = true }
                actionButton("拍一拍", "camera.viewfinder", Color(red: 1.0, green: 0.55, blue: 0.35)) { scanMode = .photo; showScan = true }
                actionButton("扫条码", "barcode.viewfinder", Color(red: 0.16, green: 0.72, blue: 0.55)) { scanMode = .barcode; showScan = true }
                actionButton("搜食物", "magnifyingglass", Color(red: 0.55, green: 0.45, blue: 0.98)) { libraryMeal = Meal.guess(Date()) }
            }
        }
    }

    private func actionButton(_ title: String, _ icon: String, _ color: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(color)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.ink)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 70)
            .glassButton(22)
        }
        .buttonStyle(.plain)
    }

    // MARK: 每一餐

    @ViewBuilder
    private func mealCard(_ m: Meal) -> some View {
        let items = dayLogs.filter { $0.meal == m.rawValue }.sorted { $0.date < $1.date }
        if m != .exercise || !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: m.symbol)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(m.color)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(m.color.opacity(0.15)))
                    Text(m.label).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                    if !items.isEmpty {
                        Text((m == .exercise ? "-" : "") + "\(items.reduce(0) { $0 + $1.kcal }) 千卡")
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.sub)
                    }
                    Spacer()
                    if m != .exercise {
                        Button { libraryMeal = m } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(m.color)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(m.color.opacity(0.13)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                if items.isEmpty {
                    Text(emptyHint(m)).font(.system(size: 12)).foregroundStyle(Theme.faint).padding(.leading, 34)
                } else {
                    ForEach(items) { f in
                        Button { editing = f } label: { FoodLogRow(log: f) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                ForEach(Meal.allCases.filter { $0 != m }) { other in
                                    Button { f.meal = other.rawValue; try? ctx.save() } label: { Label("移到\(other.label)", systemImage: other.symbol) }
                                }
                                Button { copyToToday(f) } label: { Label("今天再吃一次", systemImage: "plus.square.on.square") }
                                Button(role: .destructive) { withAnimation { ctx.delete(f); try? ctx.save() } } label: { Label("删除", systemImage: "trash") }
                            }
                    }
                }
            }
            .padding(14)
            .glassCard(24)
        }
    }

    private func emptyHint(_ m: Meal) -> String {
        switch m {
        case .breakfast: return "试试说「早餐两个包子一杯豆浆」"
        case .lunch: return "拍一下饭菜，或说「午饭一碗牛肉面」"
        case .dinner: return "说「晚饭半碗米饭一份番茄炒蛋」"
        case .snack: return "零食饮料也算哦"
        case .exercise: return ""
        }
    }

    private func copyToToday(_ f: FoodLog) {
        let now = Date()
        ctx.insert(FoodLog(name: f.name, kcal: f.kcal, grams: f.grams, protein: f.protein, fat: f.fat, carb: f.carb,
                           meal: f.meal, date: now, source: "copy"))
        try? ctx.save()
        withAnimation { day = now.startOfDay }
        flash("已加到今天")
    }

    // MARK: 喝水 + 体重

    private var waterHabit: Habit? { habits.first { $0.name == "喝水" } }
    private var cups: Int {
        guard let h = waterHabit else { return 0 }
        return habitLogs.first { $0.habitID == h.id && $0.day == day }?.count ?? 0
    }

    private var waterCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "drop.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.accent2)
                Text("喝水").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
            }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(cups)").font(Theme.money(26)).foregroundStyle(Theme.ink).contentTransition(.numericText())
                Text("/8 杯").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.sub)
            }
            HStack(spacing: 3) {
                ForEach(0..<8, id: \.self) { i in
                    Capsule().fill(i < cups ? Theme.accent2 : Theme.ink.opacity(0.08)).frame(height: 6)
                }
            }
            HStack(spacing: 8) {
                Button { water(-1) } label: {
                    Image(systemName: "minus").frame(maxWidth: .infinity).frame(height: 30)
                        .background(Capsule().fill(Theme.ink.opacity(0.06)))
                }
                .disabled(cups == 0)
                Button { water(1) } label: {
                    Image(systemName: "plus").frame(maxWidth: .infinity).frame(height: 30)
                        .background(Capsule().fill(Theme.accent2.opacity(0.18)))
                }
            }
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Theme.accent)
            .buttonStyle(.plain)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .glassCard(24)
    }

    private func water(_ d: Int) {
        if d > 0 {
            var it = ParsedItem(kind: .habit, title: "喝水", source: "tap")
            it.date = isToday ? Date() : day.addingTimeInterval(12 * 3600)
            Saver.save([it], ctx: ctx)
        } else if let h = waterHabit, let l = habitLogs.first(where: { $0.habitID == h.id && $0.day == day }) {
            if l.count > 1 { l.count -= 1 } else { ctx.delete(l) }
            try? ctx.save()
        }
    }

    private var weightCard: some View {
        let recent = Array(weights.suffix(30))
        let latest = weights.last?.kg ?? CalorieProfile.weightKg
        let weekAgo = weights.last { $0.day <= Date().startOfDay.addingTimeInterval(-6 * 86400) }?.kg
        return Button { showWeight = true } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "scalemass.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.income)
                    Text("体重").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    Spacer()
                    Image(systemName: "plus.circle.fill").font(.system(size: 16)).foregroundStyle(Theme.income.opacity(0.8))
                }
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(String(format: "%.1f", latest)).font(Theme.money(26)).foregroundStyle(Theme.ink)
                    Text("kg").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.sub)
                    if let w = weekAgo {
                        let d = latest - w
                        Text(String(format: "%@%.1f", d > 0 ? "+" : "", d))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(d > 0 ? Theme.warn : Theme.income)
                            .padding(.leading, 4)
                    }
                }
                if recent.count >= 2 {
                    Chart(recent) { w in
                        LineMark(x: .value("日", w.day), y: .value("kg", w.kg))
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(Theme.income)
                    }
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
                    .chartYScale(domain: (recent.map(\.kg).min() ?? 0) - 0.5 ... (recent.map(\.kg).max() ?? 1) + 0.5)
                    .frame(height: 34)
                } else {
                    Text(String(format: "BMI %.1f · 点一下记体重", CalorieProfile.bmi))
                        .font(.system(size: 11)).foregroundStyle(Theme.faint)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
            .glassCard(24)
        }
        .buttonStyle(.plain)
    }
}

struct FoodLogRow: View {
    let log: FoodLog
    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(log.name).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(detail).font(.system(size: 11)).foregroundStyle(Theme.faint).lineLimit(1)
            }
            Spacer()
            Text((log.isExercise ? "-" : "") + "\(log.kcal)")
                .font(Theme.money(17))
                .foregroundStyle(log.isExercise ? Meal.exercise.color : Theme.ink)
                .monospacedDigit()
            Text("千卡").font(.system(size: 10)).foregroundStyle(Theme.faint)
        }
        .padding(.leading, 34)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
    private var detail: String {
        var s: [String] = []
        if log.grams > 0 { s.append("\(Int(log.grams.rounded()))克") }
        if log.protein + log.fat + log.carb > 0 && !log.isExercise {
            s.append(String(format: "蛋白%.0f 脂%.0f 碳水%.0f", log.protein, log.fat, log.carb))
        }
        s.append(Fmt.make("HH:mm").string(from: log.date))
        switch log.source {
        case "photo": s.append("拍照")
        case "barcode": s.append("条码")
        case "label": s.append("成分表")
        case "voice": s.append("语音")
        default: break
        }
        return s.joined(separator: " · ")
    }
}

// MARK: - 识别结果（说的 / 拍的），保存前可以改

struct FoodDraftRow: View {
    @Binding var item: ParsedItem
    let onDelete: () -> Void
    @State private var editing = false

    var body: some View {
        let isEx = item.meal == Meal.exercise.rawValue
        let meal = Meal(rawValue: item.meal) ?? .snack
        HStack(spacing: 10) {
            Image(systemName: isEx ? "figure.run" : "fork.knife")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(meal.color)
                .frame(width: 36, height: 36)
                .background(Circle().fill(meal.color.opacity(0.15)))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    if item.needsCheck {
                        Text("估").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.warn)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(Theme.warn.opacity(0.13)))
                    }
                }
                Text(meal.label + (item.grams > 0 && !isEx ? " · \(Int(item.grams.rounded()))克" : ""))
                    .font(.system(size: 11)).foregroundStyle(Theme.faint)
            }
            Spacer(minLength: 4)
            if !isEx && item.grams > 0 {
                HStack(spacing: 0) {
                    Button { scale(0.75) } label: { Image(systemName: "minus").frame(width: 26, height: 26) }
                    Button { scale(1.25) } label: { Image(systemName: "plus").frame(width: 26, height: 26) }
                }
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.accent)
                .background(Capsule().fill(Theme.accent.opacity(0.1)))
                .buttonStyle(.plain)
            }
            VStack(alignment: .trailing, spacing: 0) {
                Text(item.kcal > 0 ? (isEx ? "-" : "") + "\(item.kcal)" : "?")
                    .font(Theme.money(18))
                    .foregroundStyle(item.kcal > 0 ? Theme.ink : Theme.warn)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("千卡").font(.system(size: 9)).foregroundStyle(Theme.faint)
            }
            Button(action: onDelete) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.faint)
                    .frame(width: 24, height: 24).background(Circle().fill(Theme.ink.opacity(0.05)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .glassCard(20)
        .contentShape(Rectangle())
        .onTapGesture { editing = true }
        .sheet(isPresented: $editing) { FoodDraftEditor(item: $item) }
    }

    private func scale(_ k: Double) {
        let g = max(5, (item.grams * k / 5).rounded() * 5)
        let r = g / max(1, item.grams)
        withAnimation(.snappy) {
            item.grams = g
            item.kcal = Int((Double(item.kcal) * r).rounded())
            item.protein *= r; item.fat *= r; item.carb *= r
        }
    }
}

struct FoodDraftEditor: View {
    @Binding var item: ParsedItem
    @Environment(\.dismiss) private var dismiss
    @State private var gramsText = ""
    @State private var kcalText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("名称", text: $item.title)
                    HStack {
                        Text("份量")
                        TextField("克", text: $gramsText).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        Text("克").foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("热量")
                        TextField("千卡", text: $kcalText).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                        Text("千卡").foregroundStyle(.secondary)
                    }
                }
                Section("哪一顿") {
                    Picker("", selection: $item.meal) {
                        ForEach(Meal.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                }
                if let f = FoodDB.find(item.title) {
                    Section("食物库") {
                        Text("\(f.name) 每100克 \(Int(f.kcal)) 千卡")
                        Button("按食物库重新算") {
                            let g = Double(gramsText) ?? f.defaultUnit.grams
                            kcalText = "\(f.kcal(grams: g))"
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(FlowBackground())
            .navigationTitle("改一下")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { ConfirmButton { save() } }
            }
            .onAppear {
                gramsText = item.grams > 0 ? String(Int(item.grams.rounded())) : ""
                kcalText = item.kcal > 0 ? String(item.kcal) : ""
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        let newG = Double(gramsText) ?? item.grams
        var newK = Int(kcalText) ?? item.kcal
        if newG != item.grams && Int(kcalText) == item.kcal && item.grams > 0 {
            let r = newG / item.grams
            newK = Int((Double(item.kcal) * r).rounded())
            item.protein *= r; item.fat *= r; item.carb *= r
        }
        item.grams = newG
        item.kcal = max(0, newK)
        if item.kcal > 0 { item.needsCheck = false }
        dismiss()
    }
}

// MARK: - 说一句话记热量

struct FoodVoiceSheet: View {
    let day: Date
    let onSaved: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    @StateObject private var voice = VoiceInput()
    @State private var items: [ParsedItem] = []
    @State private var typed = ""
    @State private var thinking = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                FlowBackground()
                ScrollView {
                    VStack(spacing: 12) {
                        Text(voice.isRecording ? (voice.text.isEmpty ? "正在听…" : voice.text) : "说出你吃了什么、做了什么运动")
                            .font(.system(size: voice.isRecording ? 20 : 16, weight: .semibold))
                            .foregroundStyle(voice.isRecording ? Theme.ink : Theme.sub)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, minHeight: 60)
                            .padding(.top, 6)
                        Button { toggle() } label: {
                            Image(systemName: voice.isRecording ? "stop.fill" : "mic.fill")
                                .font(.system(size: 30, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 84, height: 84)
                                .background(Circle().fill(voice.isRecording ? AnyShapeStyle(Theme.warn) : AnyShapeStyle(Theme.accentGradient)))
                                .shadow(color: Theme.accent.opacity(0.3), radius: 14, y: 6)
                                .scaleEffect(voice.isRecording ? 1 + CGFloat(voice.level) * 0.15 : 1)
                        }
                        .buttonStyle(KeyPress())
                        if let e = voice.errorText { Text(e).font(.system(size: 12)).foregroundStyle(Theme.warn) }
                        HStack(spacing: 8) {
                            TextField("也可以打字：午饭一碗牛肉面，跑步30分钟", text: $typed)
                                .font(.system(size: 15))
                                .focused($focused)
                                .submitLabel(.done)
                                .onSubmit { handle(typed); typed = "" }
                            if !typed.isEmpty {
                                Button { handle(typed); typed = "" } label: {
                                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 24)).foregroundStyle(Theme.accent)
                                }
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .glassCard(20)
                        if items.isEmpty {
                            examples
                        } else {
                            ForEach($items) { $it in
                                FoodDraftRow(item: $it) { withAnimation { items.removeAll { $0.id == it.id } } }
                            }
                            if thinking {
                                HStack(spacing: 6) { ProgressView().controlSize(.small); Text("AI 正在估算没见过的食物…") }
                                    .font(.system(size: 12)).foregroundStyle(Theme.sub)
                            }
                            totalBar
                        }
                    }
                    .padding(16)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("说一句")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton(title: "关闭") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmButton(title: "记下") { save() }.disabled(items.isEmpty)
                }
            }
        }
        .onChange(of: voice.finalTick) { _, _ in handle(voice.finalText) }
        .onAppear {
            if Launch.args.contains("-foodVoice") { handle("早餐两个包子一杯豆浆，午饭一碗牛肉面加个卤蛋，下午一杯奶茶，跑步30分钟") }
        }
    }

    private var examples: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("这样说就行").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.sub)
            ForEach(["早餐两个包子一杯豆浆", "午饭一碗米饭一份宫保鸡丁", "下午喝了一大杯奶茶", "晚饭吃了二两饺子", "跑步5公里，跳绳20分钟", "吃了一个汉堡 520 大卡"], id: \.self) { e in
                Button { handle(e) } label: {
                    HStack {
                        Image(systemName: "quote.opening").font(.system(size: 10)).foregroundStyle(Theme.faint)
                        Text(e).font(.system(size: 14)).foregroundStyle(Theme.ink)
                        Spacer()
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .glassButton(16)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var totalBar: some View {
        let eat = items.filter { $0.meal != Meal.exercise.rawValue }.reduce(0) { $0 + $1.kcal }
        let ex = items.filter { $0.meal == Meal.exercise.rawValue }.reduce(0) { $0 + $1.kcal }
        return HStack {
            Text("共摄入 \(eat) 千卡" + (ex > 0 ? "，运动消耗 \(ex)" : ""))
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
            Spacer()
            Button { save() } label: {
                Text("全部记下").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    .background(Capsule().fill(Theme.accentGradient))
            }
            .buttonStyle(KeyPress())
        }
        .padding(14)
        .glassCard(22)
    }

    private func toggle() {
        if voice.isRecording { voice.stop() } else { focused = false; voice.start() }
    }

    private func handle(_ raw: String) {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        var parsed = FoodParser.parse(t, base: Calendar.current.isDateInToday(day) ? Date() : day.addingTimeInterval(12 * 3600))
        for i in parsed.indices { parsed[i].source = "voice" }
        withAnimation(.snappy) { items += parsed }
        // 食物库里没有的，交给大模型估一下
        let unknown = parsed.filter { $0.needsCheck }
        guard !unknown.isEmpty, !AI.chain(.parse).isEmpty else { return }
        thinking = true
        let ids = Set(unknown.map { $0.id })
        let ask = unknown.map { $0.title }.joined(separator: "，")
        let meals = unknown.map { $0.meal }
        let dates = unknown.map { $0.date }
        Task {
            let r = await AI.parseFood(ask)
            await MainActor.run {
                thinking = false
                guard let r, !r.isEmpty else { return }
                withAnimation(.snappy) {
                    let at = items.firstIndex { ids.contains($0.id) } ?? items.count
                    items.removeAll { ids.contains($0.id) }
                    let fixed = r.enumerated().map { (i, x) -> ParsedItem in
                        var y = x
                        if y.meal.isEmpty { y.meal = meals[min(i, meals.count - 1)] }
                        y.date = dates[min(i, dates.count - 1)]
                        y.needsCheck = false
                        return y
                    }
                    items.insert(contentsOf: fixed, at: min(at, items.count))
                }
            }
        }
    }

    private func save() {
        let keep = items.filter { $0.kcal > 0 || $0.meal != Meal.exercise.rawValue }
        Saver.save(keep, ctx: ctx)
        onSaved(keep.count)
        dismiss()
    }
}

// MARK: - 拍一拍 / 扫条码

struct FoodScanSheet: View {
    enum Mode { case photo, barcode }
    let mode: Mode
    let day: Date
    let onSaved: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    @State private var meal: Meal = Meal.guess(Date())
    @State private var image: UIImage? = nil
    @State private var items: [ParsedItem] = []
    @State private var working = false
    @State private var how = ""
    @State private var tip = ""
    @State private var showCamera = false
    @State private var showBarcode = false
    @State private var pick: PhotosPickerItem? = nil
    @State private var started = false

    var body: some View {
        NavigationStack {
            ZStack {
                FlowBackground()
                ScrollView {
                    VStack(spacing: 12) {
                        Picker("哪一顿", selection: $meal) {
                            ForEach(Meal.eating) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: meal) { _, m in for i in items.indices where items[i].meal != Meal.exercise.rawValue { items[i].meal = m.rawValue } }

                        if let img = image {
                            Image(uiImage: img)
                                .resizable().scaledToFill()
                                .frame(maxWidth: .infinity).frame(height: 200)
                                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                                .overlay {
                                    if working {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.black.opacity(0.25))
                                            VStack(spacing: 8) {
                                                ProgressView().tint(.white)
                                                Text("正在认食物…").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                                            }
                                        }
                                    }
                                }
                        }
                        sources
                        if !how.isEmpty || !tip.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                if !how.isEmpty { Label("识别方式：" + how, systemImage: "checkmark.seal.fill").foregroundStyle(Theme.income) }
                                if !tip.isEmpty { Text(tip).foregroundStyle(Theme.sub) }
                            }
                            .font(.system(size: 12))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                        }
                        ForEach($items) { $it in
                            FoodDraftRow(item: $it) { withAnimation { items.removeAll { $0.id == it.id } } }
                        }
                        if !items.isEmpty {
                            Button { save() } label: {
                                Text("记下 \(items.reduce(0) { $0 + $1.kcal }) 千卡")
                                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity).frame(height: 50)
                                    .background(Capsule().fill(Theme.accentGradient))
                            }
                            .buttonStyle(KeyPress())
                        }
                        privacy
                    }
                    .padding(16)
                }
            }
            .navigationTitle(mode == .barcode ? "扫条码" : "拍一拍")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton(title: "关闭") { dismiss() } } }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { img in run(img) }.ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showBarcode) { barcodeCover }
        .onChange(of: pick) { _, p in
            guard let p else { return }
            Task {
                if let d = try? await p.loadTransferable(type: Data.self), let img = UIImage(data: d) { await MainActor.run { run(img) } }
                await MainActor.run { pick = nil }
            }
        }
        .onAppear {
            guard !started else { return }
            started = true
            if !Calendar.current.isDateInToday(day) { meal = .lunch }
            if Launch.demo { return }
            if mode == .barcode && BarcodeScanner.available { showBarcode = true }
            else if mode == .photo && CameraPicker.available { showCamera = true }
        }
    }

    private var sources: some View {
        GlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                if CameraPicker.available {
                    src("拍照", "camera.fill") { showCamera = true }
                }
                PhotosPicker(selection: $pick, matching: .images) {
                    srcLabel("相册", "photo.on.rectangle")
                }
                .buttonStyle(.plain)
                if BarcodeScanner.available {
                    src("扫条码", "barcode.viewfinder") { showBarcode = true }
                }
            }
        }
    }

    private func src(_ t: String, _ icon: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { srcLabel(t, icon) }.buttonStyle(.plain)
    }
    private func srcLabel(_ t: String, _ icon: String) -> some View {
        VStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.accent)
            Text(t).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink)
        }
        .frame(maxWidth: .infinity).frame(height: 64)
        .glassButton(20)
    }

    private var privacy: some View {
        Text("条形码只发送数字去公开商品库查询；饭菜照片只在你开了「能看图的云端模型」时才会发出去，否则只在手机上识别。")
            .font(.system(size: 11)).foregroundStyle(Theme.faint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
    }

    private var barcodeCover: some View {
        ZStack(alignment: .top) {
            BarcodeScanner { code in
                showBarcode = false
                lookup(code)
            }
            .ignoresSafeArea()
            HStack {
                Text("对准包装上的条形码").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                Spacer()
                Button { showBarcode = false } label: {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 40, height: 40).glassButton(20)
                }
            }
            .padding(.horizontal, 20).padding(.top, 12)
        }
    }

    private func when() -> Date {
        if Calendar.current.isDateInToday(day) { return Date() }
        let h = [Meal.breakfast: 8, .lunch: 12, .dinner: 18, .snack: 15][meal] ?? 12
        return Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: day) ?? day
    }

    private func run(_ img: UIImage) {
        image = img
        working = true
        how = ""; tip = ""
        Task {
            let r = await FoodScan.analyze(img, meal: meal)
            await MainActor.run {
                working = false
                how = r.how; tip = r.tip
                let d = when()
                withAnimation(.snappy) { items += r.items.map { var x = $0; x.date = d; return x } }
            }
        }
    }

    private func lookup(_ code: String) {
        working = true
        how = ""; tip = "正在查条形码 \(code)…"
        Task {
            let r = await FoodScan.lookupBarcode(code)
            await MainActor.run {
                working = false
                if var it = r {
                    it.meal = meal.rawValue
                    it.date = when()
                    how = "条形码 \(code)"
                    tip = "按一份 \(Int(it.grams)) 克算的，吃了多少点 − / + 调整"
                    withAnimation(.snappy) { items.append(it) }
                } else {
                    tip = "公开商品库里没找到这个条码。拍一下包装背面的「营养成分表」，一样能算准。"
                }
            }
        }
    }

    private func save() {
        Saver.save(items, ctx: ctx)
        onSaved(items.count)
        dismiss()
    }
}

// MARK: - 食物库：搜索、常吃、自定义

struct FoodLibrarySheet: View {
    let meal: Meal
    let day: Date
    let onAdded: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    @Query(sort: \FoodLog.date, order: .reverse) private var logs: [FoodLog]
    @State private var q = ""
    @State private var picked: Food? = nil
    @State private var showCustom = false
    @State private var mealSel: Meal

    init(meal: Meal, day: Date, onAdded: @escaping (Int) -> Void) {
        self.meal = meal; self.day = day; self.onAdded = onAdded
        _mealSel = State(initialValue: meal)
    }

    /// 最近常吃的（按次数）
    private var frequent: [Food] {
        let recent = logs.prefix(300).filter { !$0.isExercise }
        let counts = Dictionary(grouping: recent, by: { $0.name }).mapValues { $0.count }.sorted { $0.value > $1.value }
        return counts.prefix(12).compactMap { (name, _) in
            if let f = FoodDB.find(name) { return f }
            guard let l = recent.first(where: { $0.name == name }), l.grams > 0 else { return nil }
            let k = Double(l.kcal) * 100 / l.grams
            return Food(name: name, units: [FoodUnit(name: "份", grams: l.grams)], kcal: k,
                        protein: l.protein * 100 / l.grams, fat: l.fat * 100 / l.grams, carb: l.carb * 100 / l.grams, custom: true)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if q.isEmpty && !frequent.isEmpty {
                    Section("最近常吃") { ForEach(frequent) { row($0) } }
                }
                Section(q.isEmpty ? "全部食物" : "搜索结果") {
                    let list = FoodDB.search(q)
                    ForEach(list.prefix(q.isEmpty ? 400 : 100)) { row($0) }
                    if list.isEmpty {
                        Button { showCustom = true } label: { Label("没找到，自己加一个「\(q)」", systemImage: "plus.circle.fill") }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(FlowBackground())
            .safeAreaInset(edge: .bottom) {
                Picker("加到", selection: $mealSel) {
                    ForEach(Meal.eating) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(8)
                .glassCard(20)
                .padding(.horizontal, 16).padding(.bottom, 6)
            }
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜食物，比如 米饭、拿铁")
            .navigationTitle("加到\(mealSel.label)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton(title: "关闭") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { showCustom = true } label: { Label("自定义", systemImage: "square.and.pencil") }
                }
            }
            .sheet(item: $picked) { f in
                PortionSheet(food: f) { grams in add(f, grams) }
            }
            .sheet(isPresented: $showCustom) {
                CustomFoodSheet(prefill: q) { f, grams in
                    FoodDB.addCustom(f)
                    add(f, grams)
                }
            }
        }
    }

    private func row(_ f: Food) -> some View {
        Button { picked = f } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(f.name).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink)
                        if f.custom { Image(systemName: "person.fill").font(.system(size: 9)).foregroundStyle(Theme.faint) }
                    }
                    Text("1\(f.defaultUnit.name)约\(Int(f.defaultUnit.grams))克 · \(f.kcal(grams: f.defaultUnit.grams)) 千卡")
                        .font(.system(size: 11)).foregroundStyle(Theme.faint)
                }
                Spacer()
                Text("\(Int(f.kcal))").font(Theme.money(15)).foregroundStyle(Theme.sub)
                Text("千卡/100克").font(.system(size: 9)).foregroundStyle(Theme.faint)
            }
        }
        .listRowBackground(Color.white.opacity(0.55))
    }

    private func add(_ f: Food, _ grams: Double) {
        let now = Date()
        var d = now
        if !Calendar.current.isDateInToday(day) || Meal.guess(now) != mealSel {
            let h = [Meal.breakfast: 8, .lunch: 12, .dinner: 18, .snack: 15][mealSel] ?? 12
            d = Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: day) ?? day
        }
        let m = f.macros(grams: grams)
        ctx.insert(FoodLog(name: f.name, kcal: f.kcal(grams: grams), grams: grams, protein: m.0, fat: m.1, carb: m.2,
                           meal: mealSel.rawValue, date: d, source: "manual"))
        try? ctx.save()
        onAdded(1)
        dismiss()
    }
}

/// 选份量：几碗 / 几个 / 多少克
struct PortionSheet: View {
    let food: Food
    let onAdd: (Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var unit: FoodUnit
    @State private var qty: Double = 1
    @State private var gramsMode = false
    @State private var gramsText = ""

    init(food: Food, onAdd: @escaping (Double) -> Void) {
        self.food = food; self.onAdd = onAdd
        _unit = State(initialValue: food.defaultUnit)
    }

    private var grams: Double { gramsMode ? (Double(gramsText) ?? 0) : qty * unit.grams }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                VStack(spacing: 4) {
                    Text("\(food.kcal(grams: grams))")
                        .font(Theme.money(46, .bold)).foregroundStyle(Theme.ink)
                        .contentTransition(.numericText()).monospacedDigit()
                    Text("千卡 · \(Int(grams.rounded()))克").font(.system(size: 13)).foregroundStyle(Theme.sub)
                    let m = food.macros(grams: grams)
                    Text(String(format: "蛋白质 %.1fg · 脂肪 %.1fg · 碳水 %.1fg", m.0, m.1, m.2))
                        .font(.system(size: 12)).foregroundStyle(Theme.faint)
                }
                .padding(.top, 8)
                Picker("", selection: $gramsMode) {
                    Text("按份").tag(false)
                    Text("按克").tag(true)
                }
                .pickerStyle(.segmented)
                if gramsMode {
                    TextField("克数", text: $gramsText)
                        .keyboardType(.decimalPad)
                        .font(Theme.money(24))
                        .multilineTextAlignment(.center)
                        .padding(12)
                        .glassCard(18)
                } else {
                    if food.units.count > 1 {
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                ForEach(food.units, id: \.self) { u in
                                    Button { unit = u } label: {
                                        Text("\(u.name) \(Int(u.grams))克")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(unit == u ? .white : Theme.ink)
                                            .padding(.horizontal, 12).padding(.vertical, 8)
                                            .background(Capsule().fill(unit == u ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.7))))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                    }
                    HStack(spacing: 10) {
                        ForEach([0.5, 1, 1.5, 2, 3], id: \.self) { v in
                            Button { withAnimation(.snappy) { qty = v } } label: {
                                Text(v == 0.5 ? "半\(unit.name)" : (v == 1.5 ? "1.5" : "\(Int(v))") + (v == 0.5 ? "" : unit.name))
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(qty == v ? .white : Theme.ink)
                                    .frame(maxWidth: .infinity).frame(height: 40)
                                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(qty == v ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.7))))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Stepper("数量 \(qty.formatted())\(unit.name)", value: $qty, in: 0.5...20, step: 0.5)
                        .font(.system(size: 14))
                }
                Spacer()
                Button {
                    guard grams > 0 else { return }
                    onAdd(grams)
                    dismiss()
                } label: {
                    Text("加上").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(Capsule().fill(Theme.accentGradient))
                }
                .buttonStyle(KeyPress())
            }
            .padding(20)
            .background(FlowBackground())
            .navigationTitle(food.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .onAppear { gramsText = String(Int(unit.grams)) }
        }
        .presentationDetents([.medium, .large])
    }
}

/// 自己加一个食物（包装上看到的数字填进来）
struct CustomFoodSheet: View {
    let prefill: String
    let onSave: (Food, Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var grams = "100"
    @State private var kcal = ""
    @State private var perPortion = true
    @State private var p = ""
    @State private var f = ""
    @State private var c = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("名称，比如 公司楼下的鸡肉卷", text: $name)
                    Picker("热量按", selection: $perPortion) {
                        Text("这一份").tag(true)
                        Text("每100克").tag(false)
                    }
                    .pickerStyle(.segmented)
                    HStack { Text("这一份"); TextField("克", text: $grams).keyboardType(.decimalPad).multilineTextAlignment(.trailing); Text("克").foregroundStyle(.secondary) }
                    HStack { Text("热量"); TextField("千卡", text: $kcal).keyboardType(.numberPad).multilineTextAlignment(.trailing); Text("千卡").foregroundStyle(.secondary) }
                }
                Section("营养素（可不填，单位：克）") {
                    HStack { Text("蛋白质"); TextField("0", text: $p).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                    HStack { Text("脂肪"); TextField("0", text: $f).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                    HStack { Text("碳水"); TextField("0", text: $c).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                }
                Section { Text("保存后会出现在「最近常吃」和搜索里，下次直接点。").font(.footnote).foregroundStyle(.secondary) }
            }
            .scrollContentBackground(.hidden)
            .background(FlowBackground())
            .navigationTitle("自定义食物")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { ConfirmButton(title: "保存并加上") { save() }.disabled(!ok) }
            }
            .onAppear { name = prefill }
        }
    }

    private var ok: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && (Double(kcal) ?? 0) > 0 && (Double(grams) ?? 0) > 0 }

    private func save() {
        let g = Double(grams) ?? 100
        let k = Double(kcal) ?? 0
        let base = perPortion ? g : 100
        let scale = 100 / base
        let food = Food(name: name.trimmingCharacters(in: .whitespaces), units: [FoodUnit(name: "份", grams: g)],
                        kcal: k * scale, protein: (Double(p) ?? 0) * scale, fat: (Double(f) ?? 0) * scale, carb: (Double(c) ?? 0) * scale, custom: true)
        onSave(food, g)
        dismiss()
    }
}

// MARK: - 改一条已经记下的

struct FoodLogEditor: View {
    @Bindable var log: FoodLog
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    @State private var gramsText = ""
    @State private var kcalText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("名称", text: $log.name)
                    if !log.isExercise {
                        HStack { Text("份量"); TextField("克", text: $gramsText).keyboardType(.decimalPad).multilineTextAlignment(.trailing); Text("克").foregroundStyle(.secondary) }
                    }
                    HStack { Text(log.isExercise ? "消耗" : "热量"); TextField("千卡", text: $kcalText).keyboardType(.numberPad).multilineTextAlignment(.trailing); Text("千卡").foregroundStyle(.secondary) }
                    DatePicker("时间", selection: $log.date)
                }
                Section("哪一顿") {
                    Picker("", selection: $log.meal) { ForEach(Meal.allCases) { Text($0.label).tag($0.rawValue) } }
                        .pickerStyle(.segmented)
                }
                if !log.isExercise {
                    Section("营养素") {
                        Text(String(format: "蛋白质 %.1f 克 · 脂肪 %.1f 克 · 碳水 %.1f 克", log.protein, log.fat, log.carb))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button(role: .destructive) { ctx.delete(log); try? ctx.save(); dismiss() } label: { Label("删除这一条", systemImage: "trash") }
                }
            }
            .scrollContentBackground(.hidden)
            .background(FlowBackground())
            .navigationTitle("改一下")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { ConfirmButton { save() } }
            }
            .onAppear {
                gramsText = log.grams > 0 ? String(Int(log.grams.rounded())) : ""
                kcalText = String(log.kcal)
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        let g = Double(gramsText) ?? log.grams
        if g != log.grams && log.grams > 0 && Int(kcalText) == log.kcal {
            let r = g / log.grams
            log.kcal = Int((Double(log.kcal) * r).rounded())
            log.protein *= r; log.fat *= r; log.carb *= r
        } else if let k = Int(kcalText) {
            log.kcal = max(0, k)
        }
        log.grams = g
        try? ctx.save()
        dismiss()
    }
}

// MARK: - 记体重

struct WeightSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    @State private var text = String(format: "%.1f", CalorieProfile.weightKg)
    @State private var day = Date()

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    TextField("体重", text: $text)
                        .keyboardType(.decimalPad)
                        .font(Theme.money(52, .bold))
                        .multilineTextAlignment(.center)
                        .fixedSize()
                    Text("公斤").font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.sub)
                }
                .padding(.top, 20)
                DatePicker("日期", selection: $day, in: ...Date(), displayedComponents: .date)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .glassCard(18)
                Spacer()
                Button { save() } label: {
                    Text("记下").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(Capsule().fill(Theme.accentGradient))
                }
                .buttonStyle(KeyPress())
                .disabled((Double(text) ?? 0) < 20)
            }
            .padding(20)
            .background(FlowBackground())
            .navigationTitle("记体重")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        guard let kg = Double(text), kg >= 20, kg < 400 else { return }
        let d = day.startOfDay
        let existing = (try? ctx.fetch(FetchDescriptor<WeightLog>(predicate: #Predicate { $0.day == d }))) ?? []
        if let w = existing.first { w.kg = kg } else { ctx.insert(WeightLog(day: d, kg: kg)) }
        if Calendar.current.isDateInToday(day) || d >= ((try? ctx.fetch(FetchDescriptor<WeightLog>(sortBy: [SortDescriptor(\.day, order: .reverse)])))?.first?.day ?? .distantPast) {
            CalorieProfile.weightKg = kg
        }
        try? ctx.save()
        dismiss()
    }
}

// MARK: - 目标设置

struct CalorieGoalSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var male = CalorieProfile.male
    @State private var age = CalorieProfile.age
    @State private var height = CalorieProfile.heightCm
    @State private var weight = CalorieProfile.weightKg
    @State private var targetW = CalorieProfile.targetKg
    @State private var activity = CalorieProfile.activity
    @State private var goal = CalorieProfile.goal
    @State private var manual = CalorieProfile.manualTarget > 0
    @State private var manualText = CalorieProfile.manualTarget > 0 ? String(CalorieProfile.manualTarget) : ""

    private var bmr: Double { 10 * weight + 6.25 * height - 5 * Double(age) + (male ? 5 : -161) }
    private var auto: Int {
        let t = bmr * activity + (goal < 0 ? -450 : (goal > 0 ? 300 : 0))
        return max(male ? 1500 : 1200, Int((t / 10).rounded()) * 10)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 4) {
                        Text("\(manual ? (Int(manualText) ?? auto) : auto)")
                            .font(Theme.money(44, .bold)).foregroundStyle(Theme.ink)
                            .contentTransition(.numericText())
                        Text("每天建议吃的千卡").font(.system(size: 12)).foregroundStyle(.secondary)
                        Text(String(format: "基础代谢 %.0f · 日常消耗 %.0f · BMI %.1f", bmr, bmr * activity, weight / pow(height / 100, 2)))
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                Section("目标") {
                    Picker("", selection: $goal) {
                        Text("减脂").tag(-1)
                        Text("保持").tag(0)
                        Text("增肌").tag(1)
                    }
                    .pickerStyle(.segmented)
                    if goal != 0 {
                        Stepper(String(format: "目标体重 %.1f 公斤", targetW > 0 ? targetW : weight), value: Binding(get: { targetW > 0 ? targetW : weight }, set: { targetW = $0 }), in: 30...200, step: 0.5)
                    }
                }
                Section("身体数据") {
                    Picker("性别", selection: $male) {
                        Text("女").tag(false)
                        Text("男").tag(true)
                    }
                    .pickerStyle(.segmented)
                    Stepper("年龄 \(age) 岁", value: $age, in: 10...90)
                    Stepper(String(format: "身高 %.0f 厘米", height), value: $height, in: 120...220, step: 1)
                    Stepper(String(format: "体重 %.1f 公斤", weight), value: $weight, in: 30...200, step: 0.5)
                }
                Section("平时活动量") {
                    Picker("", selection: $activity) {
                        Text("久坐，基本不运动").tag(1.2)
                        Text("每周运动 1-3 次").tag(1.375)
                        Text("每周运动 3-5 次").tag(1.55)
                        Text("几乎每天高强度").tag(1.725)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                Section {
                    Toggle("自己指定每日目标", isOn: $manual)
                    if manual {
                        HStack { Text("每天"); TextField("千卡", text: $manualText).keyboardType(.numberPad).multilineTextAlignment(.trailing); Text("千卡").foregroundStyle(.secondary) }
                    }
                } footer: {
                    Text("按 Mifflin-St Jeor 公式计算。减脂每天少吃约 450 千卡，大约每周瘦 0.4 公斤，不会太饿。")
                }
            }
            .scrollContentBackground(.hidden)
            .background(FlowBackground())
            .navigationTitle("热量目标")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { ConfirmButton(title: "保存") { save() } }
            }
        }
    }

    private func save() {
        CalorieProfile.male = male
        CalorieProfile.age = age
        CalorieProfile.heightCm = height
        CalorieProfile.weightKg = weight
        CalorieProfile.targetKg = targetW
        CalorieProfile.activity = activity
        CalorieProfile.goal = goal
        CalorieProfile.manualTarget = manual ? (Int(manualText) ?? 0) : 0
        CalorieProfile.enabled = true
        dismiss()
    }
}

// MARK: - 统计

struct CalorieStatsView: View {
    @Query(sort: \FoodLog.date) private var logs: [FoodLog]
    @Query(sort: \WeightLog.day) private var weights: [WeightLog]
    @State private var range = 7

    private struct DayStat: Identifiable {
        var id: Date { day }
        let day: Date
        let intake: Int
        let burned: Int
    }

    private var days: [DayStat] {
        let today = Date().startOfDay
        return (0..<range).reversed().map { back in
            let d = today.addingTimeInterval(Double(-back) * 86400)
            let l = CalorieStats.onDay(logs, d)
            return DayStat(day: d, intake: CalorieStats.intake(l), burned: CalorieStats.burned(l))
        }
    }
    private var inRange: [FoodLog] {
        let since = Date().startOfDay.addingTimeInterval(Double(-(range - 1)) * 86400)
        return logs.filter { $0.date >= since }
    }

    var body: some View {
        let ds = days
        let logged = ds.filter { $0.intake > 0 }
        let target = CalorieProfile.target
        let avg = logged.isEmpty ? 0 : logged.reduce(0) { $0 + $1.intake } / logged.count
        let avgBurn = logged.isEmpty ? 0 : ds.reduce(0) { $0 + $1.burned } / max(1, logged.count)
        let hit = logged.filter { $0.intake - $0.burned <= target }.count
        return ModulePage(title: "热量统计") {
            Picker("", selection: $range) {
                Text("7 天").tag(7)
                Text("30 天").tag(30)
                Text("90 天").tag(90)
            }
            .pickerStyle(.segmented)

            HStack(spacing: 12) {
                statTile("平均每天", "\(avg)", "千卡", Theme.accent)
                statTile("达标天数", "\(hit)/\(logged.count)", "天", Theme.income)
                statTile("连续记录", "\(streak)", "天", Color(red: 1.0, green: 0.55, blue: 0.35))
            }

            VStack(alignment: .leading, spacing: 10) {
                Label("每天摄入", systemImage: "chart.bar.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.sub)
                Chart {
                    ForEach(ds) { d in
                        BarMark(x: .value("日", d.day, unit: .day), y: .value("千卡", d.intake))
                            .foregroundStyle(d.intake - d.burned > target ? Theme.warn.gradient : Theme.accent.gradient)
                            .cornerRadius(4)
                    }
                    RuleMark(y: .value("目标", target))
                        .foregroundStyle(Theme.income)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .annotation(position: .top, alignment: .trailing) {
                            Text("目标 \(target)").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.income)
                        }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: range <= 7 ? 1 : (range <= 30 ? 5 : 15))) { _ in
                        AxisValueLabel(format: .dateTime.month(.defaultDigits).day(), centered: true)
                    }
                }
                .frame(height: 190)
                Text("平均运动消耗 \(avgBurn) 千卡/天 · " + estimateText(ds))
                    .font(.system(size: 12)).foregroundStyle(Theme.sub)
            }
            .padding(16)
            .glassCard(26)

            macroCard
            mealCard
            topFoods
            weightChart
        }
    }

    private var streak: Int {
        var n = 0
        var d = Date().startOfDay
        let set = Set(logs.map { $0.date.startOfDay })
        if !set.contains(d) { d = d.addingTimeInterval(-86400) }
        while set.contains(d) { n += 1; d = d.addingTimeInterval(-86400) }
        return n
    }

    private func estimateText(_ ds: [DayStat]) -> String {
        let logged = ds.filter { $0.intake > 0 }
        guard logged.count >= 3 else { return "多记几天，能估算体重变化" }
        let tdee = Double(CalorieProfile.tdee)
        let deficit = logged.reduce(0.0) { $0 + tdee - Double($1.intake - $1.burned) }
        let kg = deficit / 7700
        return kg >= 0 ? String(format: "按这样吃，约瘦了 %.1f 公斤脂肪", kg) : String(format: "按这样吃，约多了 %.1f 公斤", -kg)
    }

    private func statTile(_ t: String, _ v: String, _ u: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.sub)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(v).font(Theme.money(22)).foregroundStyle(c).lineLimit(1).minimumScaleFactor(0.6)
                Text(u).font(.system(size: 10)).foregroundStyle(Theme.faint)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(20)
    }

    private var macroCard: some View {
        let eat = inRange.filter { !$0.isExercise }
        let p = eat.reduce(0) { $0 + $1.protein } * 4, f = eat.reduce(0) { $0 + $1.fat } * 9, c = eat.reduce(0) { $0 + $1.carb } * 4
        let total = max(1, p + f + c)
        let parts: [(String, Double, Color)] = [("蛋白质", p, Color(red: 0.30, green: 0.68, blue: 0.98)),
                                               ("脂肪", f, Color(red: 1.0, green: 0.66, blue: 0.30)),
                                               ("碳水", c, Color(red: 0.55, green: 0.45, blue: 0.98))]
        return VStack(alignment: .leading, spacing: 10) {
            Label("营养结构", systemImage: "chart.pie.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.sub)
            HStack(spacing: 18) {
                Chart(parts, id: \.0) { x in
                    SectorMark(angle: .value("千卡", x.1), innerRadius: .ratio(0.62), angularInset: 1.5)
                        .foregroundStyle(x.2)
                        .cornerRadius(3)
                }
                .frame(width: 110, height: 110)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(parts, id: \.0) { x in
                        HStack(spacing: 6) {
                            Circle().fill(x.2).frame(width: 8, height: 8)
                            Text(x.0).font(.system(size: 13)).foregroundStyle(Theme.ink)
                            Spacer()
                            Text("\(Int((x.1 / total * 100).rounded()))%").font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(Theme.sub)
                        }
                    }
                    Text(macroAdvice(p / total, f / total, c / total)).font(.system(size: 11)).foregroundStyle(Theme.faint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .glassCard(26)
    }

    private func macroAdvice(_ p: Double, _ f: Double, _ c: Double) -> String {
        if p + f + c == 0 { return "记几顿饭后这里会显示" }
        if p < 0.15 { return "蛋白质偏少，可以多吃鸡蛋、鸡胸、豆腐" }
        if f > 0.35 { return "脂肪偏多，少点油炸和红烧" }
        if c > 0.6 { return "碳水偏多，主食可以换一半粗粮" }
        return "比例挺均衡，继续保持"
    }

    private var mealCard: some View {
        let eat = inRange.filter { !$0.isExercise }
        let total = max(1, eat.reduce(0) { $0 + $1.kcal })
        return VStack(alignment: .leading, spacing: 10) {
            Label("三餐分布", systemImage: "fork.knife").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.sub)
            ForEach(Meal.eating) { m in
                let k = eat.filter { $0.meal == m.rawValue }.reduce(0) { $0 + $1.kcal }
                HStack(spacing: 10) {
                    Text(m.label).font(.system(size: 13)).foregroundStyle(Theme.ink).frame(width: 34, alignment: .leading)
                    ProgressCapsule(ratio: Double(k) / Double(total), color: m.color, height: 8)
                    Text("\(Int((Double(k) / Double(total) * 100).rounded()))%").font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.sub).frame(width: 38, alignment: .trailing)
                }
            }
        }
        .padding(16)
        .glassCard(26)
    }

    private var topFoods: some View {
        let eat = inRange.filter { !$0.isExercise }
        let top = Dictionary(grouping: eat, by: { $0.name }).map { ($0.key, $0.value.reduce(0) { $0 + $1.kcal }, $0.value.count) }
            .sorted { $0.1 > $1.1 }.prefix(6)
        return VStack(alignment: .leading, spacing: 10) {
            Label("热量来源 TOP", systemImage: "list.number").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.sub)
            if top.isEmpty {
                Text("还没有记录").font(.system(size: 13)).foregroundStyle(Theme.faint)
            }
            ForEach(Array(top.enumerated()), id: \.offset) { i, x in
                HStack {
                    Text("\(i + 1)").font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(i < 3 ? Theme.accent : Theme.faint).frame(width: 18)
                    Text(x.0).font(.system(size: 14)).foregroundStyle(Theme.ink)
                    Text("\(x.2) 次").font(.system(size: 11)).foregroundStyle(Theme.faint)
                    Spacer()
                    Text("\(x.1) 千卡").font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(Theme.sub)
                }
            }
        }
        .padding(16)
        .glassCard(26)
    }

    private var weightChart: some View {
        let since = Date().startOfDay.addingTimeInterval(Double(-(max(range, 30) - 1)) * 86400)
        let ws = weights.filter { $0.day >= since }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("体重变化", systemImage: "scalemass.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.sub)
                Spacer()
                if let a = ws.first, let b = ws.last, ws.count >= 2 {
                    let d = b.kg - a.kg
                    Text(String(format: "%@%.1f 公斤", d > 0 ? "+" : "", d)).font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(d > 0 ? Theme.warn : Theme.income)
                }
            }
            if ws.count < 2 {
                Text("记两次以上体重，这里会画出变化曲线").font(.system(size: 13)).foregroundStyle(Theme.faint)
            } else {
                Chart {
                    ForEach(ws) { w in
                        LineMark(x: .value("日", w.day), y: .value("公斤", w.kg))
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(Theme.income)
                        PointMark(x: .value("日", w.day), y: .value("公斤", w.kg))
                            .foregroundStyle(Theme.income)
                            .symbolSize(18)
                    }
                    if CalorieProfile.targetKg > 0 {
                        RuleMark(y: .value("目标", CalorieProfile.targetKg))
                            .foregroundStyle(Theme.accent.opacity(0.6))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    }
                }
                .chartYScale(domain: ((ws.map(\.kg).min() ?? 0) - 1)...((ws.map(\.kg).max() ?? 1) + 1))
                .frame(height: 160)
            }
        }
        .padding(16)
        .glassCard(26)
    }
}
