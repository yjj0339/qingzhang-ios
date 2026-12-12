import SwiftUI
import SwiftData
import LocalAuthentication

@main
struct QingZhangApp: App {
    @StateObject private var watcher = ScreenshotWatcher()
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        let ctx = SharedStore.container.mainContext
        if Launch.demo { Demo.seed(ctx) }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(watcher)
                .preferredColorScheme(.light)
        }
        .modelContainer(SharedStore.container)
    }
}

/// 后台下载本地模型完成时，系统会把 App 叫醒
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        LocalLLM.shared.backgroundCompletion = completionHandler
    }
}

struct RootView: View {
    @EnvironmentObject private var watcher: ScreenshotWatcher
    @State private var tab: Int = Launch.tab
    @State private var showAdd: Bool = Launch.showAdd
    @State private var showCapture: Bool = Launch.args.contains("-capture")
    @State private var capturePrefill: [ParsedItem] = []
    @AppStorage("faceLock") private var faceLock = false
    @State private var locked = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack(alignment: .bottom) {
            if #available(iOS 26.0, *) {
                NativeTabs(tab: $tab) { prefill in
                    capturePrefill = prefill
                    showCapture = true
                }
            } else {
                legacyTabs
            }

            if locked {
                LockView { unlock() }
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .sheet(isPresented: $showAdd) {
            AddEntryView(editing: nil)
        }
        .sheet(isPresented: $showCapture) {
            CaptureView(prefill: capturePrefill)
        }
        .onAppear {
            if faceLock { locked = true; unlock() }
            watcher.scan()
        }
        .onChange(of: phase) { _, p in
            if p == .background {
                if faceLock { locked = true }
                Backup.autoBackupIfNeeded(SharedStore.container.mainContext)
            }
            if p == .active {
                if locked { unlock() }
                watcher.scan()
            }
        }
    }

    /// iOS 18–25：自己画的玻璃底栏
    @ViewBuilder
    private var legacyTabs: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $tab) {
                WorkbenchView(tab: $tab) { prefill in
                    capturePrefill = prefill
                    showCapture = true
                }
                .toolbar(.hidden, for: .tabBar)
                .tag(0)
                HomeView()
                    .toolbar(.hidden, for: .tabBar)
                    .tag(1)
                CalorieTab()
                    .toolbar(.hidden, for: .tabBar)
                    .tag(4)
                StatsView()
                    .toolbar(.hidden, for: .tabBar)
                    .tag(2)
                MineView()
                    .toolbar(.hidden, for: .tabBar)
                    .tag(3)
            }
            .tint(Theme.accent)

            GlassTabBar(tab: $tab) {
                capturePrefill = []
                showCapture = true
            }
            .ignoresSafeArea(.keyboard)
        }
    }

    private func unlock() {
        let ctx = LAContext()
        var err: NSError?
        if ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) {
            ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "解锁晴账，查看你的账本") { ok, _ in
                DispatchQueue.main.async {
                    if ok { withAnimation(.easeOut(duration: 0.25)) { locked = false } }
                }
            }
        } else {
            locked = false
        }
    }
}

/// iOS 26：系统原生液态玻璃底栏。往下滑自动缩小，右边独立的圆形「说一句」按钮
@available(iOS 26.0, *)
struct NativeTabs: View {
    @Binding var tab: Int
    let onCapture: ([ParsedItem]) -> Void
    @State private var lastTab = 0
    private let micTab = 9

    var body: some View {
        TabView(selection: $tab) {
            Tab("工作台", systemImage: "square.grid.2x2.fill", value: 0) {
                WorkbenchView(tab: $tab, onCapture: onCapture)
            }
            Tab("账本", systemImage: "list.bullet.rectangle.portrait", value: 1) {
                HomeView()
            }
            Tab("热量", systemImage: "fork.knife", value: 4) {
                CalorieTab()
            }
            Tab("报告", systemImage: "chart.pie.fill", value: 2) {
                StatsView()
            }
            Tab("我的", systemImage: "person.crop.circle", value: 3) {
                MineView()
            }
            Tab("说一句", systemImage: "mic.fill", value: micTab, role: .search) {
                FlowBackground()
            }
        }
        .tint(Theme.accent)
        .tabBarMinimizeBehavior(.onScrollDown)
        .onChange(of: tab) { old, new in
            // 点右边的麦克风：不切页，直接弹出「说一句」
            if new == micTab {
                tab = old == micTab ? lastTab : old
                onCapture([])
            } else {
                lastTab = new
            }
        }
        .sensoryFeedback(.selection, trigger: tab)
    }
}

/// 底部导航里的「热量」：自己的导航栈，能进统计页
struct CalorieTab: View {
    @State private var path: [String] = Launch.tab == 4 && Launch.args.contains("-calStats") ? ["calstats"] : []
    var body: some View {
        NavigationStack(path: $path) {
            CalorieView()
                .navigationDestination(for: String.self) { r in
                    if r == "calstats" { CalorieStatsView() } else { CalorieView() }
                }
        }
    }
}

struct LockView: View {
    let onUnlock: () -> Void
    var body: some View {
        ZStack {
            FlowBackground()
            VStack(spacing: 18) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 84, height: 84)
                    .glassButton(42)
                Text("晴账已锁定")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Button(action: onUnlock) {
                    Text("用面容 ID 解锁")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 28)
                        .padding(.vertical, 13)
                        .background(Capsule().fill(Theme.accentGradient))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// 截图 / 演示用的示例账本（只在 -demo 启动参数下、只存在内存里）
enum Demo {
    struct Rng {
        var s: UInt64
        mutating func next() -> UInt64 {
            s &+= 0x9E37_79B9_7F4A_7C15
            var z = s
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func int(_ n: Int) -> Int { Int(next() % UInt64(max(1, n))) }
    }

    static func seed(_ ctx: ModelContext) {
        var r = Rng(s: 20261211)
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let plan: [(String, Int, Int, [String])] = [
            ("food", 1600, 5200, ["午饭", "晚饭", "早餐", "麻辣烫", "牛肉面", "轻食沙拉"]),
            ("food", 1200, 3800, ["午饭", "外卖", "便利店"]),
            ("drink", 1300, 3200, ["奶茶", "拿铁", "柠檬茶", "生椰拿铁"]),
            ("traffic", 300, 3600, ["地铁", "打车", "公交"]),
            ("shopping", 3900, 26900, ["衣服", "手机壳", "网购", "运动鞋"]),
            ("daily", 900, 6800, ["超市", "纸巾", "洗衣液"]),
            ("fun", 3500, 12800, ["电影", "游戏", "演出"]),
            ("beauty", 4900, 18900, ["面霜", "口红"]),
            ("pet", 2900, 9900, ["猫粮", "猫砂"])
        ]
        for back in 0..<72 {
            guard let day = cal.date(byAdding: .day, value: -back, to: today) else { continue }
            let n = r.int(3) + 1
            for _ in 0..<n {
                let p = plan[r.int(plan.count)]
                let cents = (p.1 + r.int(p.2 - p.1)) / 10 * 10
                let note = p.3[r.int(p.3.count)]
                let t = day.addingTimeInterval(Double(8 * 3600 + r.int(13 * 3600)))
                let src = ["voice", "voice", "screenshot", "manual"][r.int(4)]
                ctx.insert(Entry(cents: cents, isIncome: false, category: p.0, note: note, date: t, source: src))
            }
            let dc = cal.component(.day, from: day)
            let m = cal.component(.month, from: day)
            if dc == 10 {
                ctx.insert(Entry(cents: 1_250_000, isIncome: true, category: "salary",
                                 note: "\(m)月工资", date: day.addingTimeInterval(10 * 3600)))
            }
            if dc == 1 {
                ctx.insert(Entry(cents: 260_000, isIncome: false, category: "home",
                                 note: "房租", date: day.addingTimeInterval(9 * 3600)))
                ctx.insert(Entry(cents: 5_900, isIncome: false, category: "phone",
                                 note: "话费", date: day.addingTimeInterval(12 * 3600)))
            }
            if dc == 18 {
                ctx.insert(Entry(cents: 80_000, isIncome: true, category: "parttime",
                                 note: "设计小单", date: day.addingTimeInterval(20 * 3600)))
            }
            if dc == 6 {
                ctx.insert(Entry(cents: 12_800, isIncome: true, category: "invest",
                                 note: "基金收益", date: day.addingTimeInterval(15 * 3600)))
            }
        }
        seedLife(ctx, &r, today: today)
        try? ctx.save()
    }

    static func seedFood(_ ctx: ModelContext, _ r: inout Rng, today: Date) {
        CalorieProfile.enabled = true
        CalorieProfile.weightKg = 57.6
        CalorieProfile.targetKg = 54
        let menus: [[(String, String, Double)]] = [
            [("breakfast", "包子", 2), ("breakfast", "豆浆", 1), ("lunch", "牛肉面", 1), ("snack", "拿铁", 1), ("dinner", "米饭", 1), ("dinner", "番茄炒蛋", 1), ("dinner", "炒青菜", 1)],
            [("breakfast", "鸡蛋", 2), ("breakfast", "牛奶", 1), ("lunch", "黄焖鸡米饭", 1), ("snack", "苹果", 1), ("dinner", "沙拉", 1), ("dinner", "鸡胸肉", 1)],
            [("breakfast", "煎饼果子", 1), ("lunch", "麻辣烫", 1), ("snack", "奶茶", 1), ("dinner", "饺子", 15)],
            [("breakfast", "燕麦片", 1), ("breakfast", "酸奶", 1), ("lunch", "米饭", 1), ("lunch", "宫保鸡丁", 1), ("dinner", "汤面", 1), ("snack", "香蕉", 1)]
        ]
        let hours: [String: Int] = ["breakfast": 8, "lunch": 12, "snack": 15, "dinner": 19]
        let cal = Calendar.current
        let nowH = cal.component(.hour, from: Date())
        for back in 0..<35 {
            guard let day = cal.date(byAdding: .day, value: -back, to: today) else { continue }
            if back > 0 && r.int(100) < 12 { continue }
            for x in menus[r.int(menus.count)] {
                let h = hours[x.0] ?? 12
                if back == 0 && h > max(nowH, 13) { continue }
                guard let f = FoodDB.find(x.1) else { continue }
                let g = f.defaultUnit.grams * x.2
                let m = f.macros(grams: g)
                ctx.insert(FoodLog(name: f.name, kcal: f.kcal(grams: g), grams: g, protein: m.0, fat: m.1, carb: m.2, meal: x.0,
                                   date: day.addingTimeInterval(Double(h * 3600 + r.int(2400))), source: ["voice", "photo", "manual"][r.int(3)]))
            }
            if r.int(100) < 45 {
                let ex = [("跑步 30分钟", 280), ("快走 40分钟", 165), ("跳绳 20分钟", 210), ("瑜伽 45分钟", 120)][r.int(4)]
                ctx.insert(FoodLog(name: ex.0, kcal: ex.1, meal: "exercise", date: day.addingTimeInterval(Double(7 * 3600)), source: "voice"))
            }
            if back % 3 == 0 {
                ctx.insert(WeightLog(day: day, kg: 57.6 + Double(back) * 0.045 + Double(r.int(5)) * 0.06))
            }
        }
    }

    static func seedLife(_ ctx: ModelContext, _ r: inout Rng, today: Date) {
        let cal = Calendar.current
        let hs: [(String, String)] = [("喝水", "drop.fill"), ("运动", "figure.run"), ("阅读", "book.fill"), ("早睡", "moon.fill"), ("背单词", "character.book.closed.fill")]
        var habits: [Habit] = []
        for (i, h) in hs.enumerated() {
            let hb = Habit(name: h.0, symbol: h.1, colorIndex: i, order: i)
            ctx.insert(hb)
            habits.append(hb)
        }
        for back in 0..<40 {
            guard let d = cal.date(byAdding: .day, value: -back, to: today) else { continue }
            for (i, h) in habits.enumerated() {
                let chance = [92, 60, 70, 45, 55][i]
                if back == 0 && i >= 2 { continue }
                if r.int(100) < chance { ctx.insert(HabitLog(habitID: h.id, day: d, count: i == 0 ? 2 + r.int(4) : 1)) }
            }
            if r.int(100) < 75 {
                let m = [25, 25, 45, 60, 30][r.int(5)]
                ctx.insert(FocusSession(start: d.addingTimeInterval(Double(9 * 3600 + r.int(9 * 3600))), minutes: m, label: ["专注", "学习", "工作"][r.int(3)]))
            }
        }
        let todoList: [(String, Int, Int?)] = [("交季度报告", 0, 17), ("给妈妈打电话", 0, nil), ("预约牙医", 2, 15), ("买猫粮", 1, nil), ("续费云盘会员", 5, nil)]
        for t in todoList {
            var due: Date? = cal.date(byAdding: .day, value: t.1, to: today)
            if let h = t.2, let dd = due { due = cal.date(bySettingHour: h, minute: 0, second: 0, of: dd) }
            if t.2 == nil && t.1 == 0 { due = nil }
            ctx.insert(TodoItem(title: t.0, due: due))
        }
        let done = TodoItem(title: "整理发票", due: nil)
        done.done = true
        done.doneAt = Date()
        ctx.insert(done)
        seedFood(ctx, &r, today: today)
        if let d1 = cal.date(byAdding: .day, value: 18, to: today) { ctx.insert(Countdown(title: "元旦旅行出发", date: d1)) }
        if let d2 = cal.date(byAdding: .day, value: 47, to: today) { ctx.insert(Countdown(title: "妈妈生日", date: d2)) }
    }
}
