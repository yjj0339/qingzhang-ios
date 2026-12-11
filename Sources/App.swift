import SwiftUI
import SwiftData
import LocalAuthentication

@main
struct QingZhangApp: App {
    let container: ModelContainer

    init() {
        let config = ModelConfiguration(isStoredInMemoryOnly: Launch.demo)
        do {
            container = try ModelContainer(for: Entry.self, configurations: config)
        } catch {
            container = try! ModelContainer(for: Entry.self,
                                            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
        if Launch.demo { Demo.seed(container.mainContext) }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.light)
        }
        .modelContainer(container)
    }
}

struct RootView: View {
    @State private var tab: Int = Launch.tab
    @State private var showAdd: Bool = Launch.showAdd
    @AppStorage("faceLock") private var faceLock = false
    @State private var locked = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $tab) {
                HomeView()
                    .toolbar(.hidden, for: .tabBar)
                    .tag(0)
                StatsView()
                    .toolbar(.hidden, for: .tabBar)
                    .tag(1)
                MineView()
                    .toolbar(.hidden, for: .tabBar)
                    .tag(2)
            }
            .tint(Theme.accent)

            GlassTabBar(tab: $tab) { showAdd = true }
                .ignoresSafeArea(.keyboard)

            if locked {
                LockView { unlock() }
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .sheet(isPresented: $showAdd) {
            AddEntryView(editing: nil)
        }
        .onAppear {
            if faceLock { locked = true; unlock() }
        }
        .onChange(of: phase) { _, p in
            if p == .background && faceLock { locked = true }
            if p == .active && locked { unlock() }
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
                    .glassCard(42)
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
                ctx.insert(Entry(cents: cents, isIncome: false, category: p.0, note: note, date: t))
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
        try? ctx.save()
    }
}
