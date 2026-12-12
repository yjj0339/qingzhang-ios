import SwiftUI
import SwiftData

// 一笔账。金额用“分”存，避免小数误差。
@Model
final class Entry {
    var id: UUID = UUID()
    var cents: Int = 0
    var isIncome: Bool = false
    var category: String = "food"
    var note: String = ""
    var date: Date = Date()
    var createdAt: Date = Date()
    var source: String = "manual"      // manual / voice / screenshot / shortcut
    var fingerprint: String = ""       // 截图去重用

    init(cents: Int, isIncome: Bool, category: String, note: String = "", date: Date = Date(),
         source: String = "manual", fingerprint: String = "") {
        self.id = UUID()
        self.cents = cents
        self.isIncome = isIncome
        self.category = category
        self.note = note
        self.date = date
        self.createdAt = Date()
        self.source = source
        self.fingerprint = fingerprint
    }
}

@Model
final class TodoItem {
    var id: UUID = UUID()
    var title: String = ""
    var due: Date? = nil
    var done: Bool = false
    var doneAt: Date? = nil
    var createdAt: Date = Date()
    init(title: String, due: Date? = nil) {
        self.id = UUID(); self.title = title; self.due = due; self.createdAt = Date()
    }
}

@Model
final class Habit {
    var id: UUID = UUID()
    var name: String = ""
    var symbol: String = "checkmark"
    var colorIndex: Int = 0
    var order: Int = 0
    var createdAt: Date = Date()
    init(name: String, symbol: String, colorIndex: Int, order: Int) {
        self.id = UUID(); self.name = name; self.symbol = symbol; self.colorIndex = colorIndex; self.order = order
        self.createdAt = Date()
    }
}

@Model
final class HabitLog {
    var habitID: UUID = UUID()
    var day: Date = Date()
    var count: Int = 1
    init(habitID: UUID, day: Date, count: Int = 1) {
        self.habitID = habitID; self.day = day; self.count = count
    }
}

@Model
final class FocusSession {
    var start: Date = Date()
    var minutes: Int = 25
    var label: String = "专注"
    init(start: Date, minutes: Int, label: String) {
        self.start = start; self.minutes = minutes; self.label = label
    }
}

/// 吃了什么 / 运动消耗了多少（meal = breakfast / lunch / dinner / snack / exercise）
@Model
final class FoodLog {
    var id: UUID = UUID()
    var name: String = ""
    var kcal: Int = 0
    var grams: Double = 0
    var protein: Double = 0
    var fat: Double = 0
    var carb: Double = 0
    var meal: String = "snack"
    var date: Date = Date()
    var source: String = "manual"     // manual / voice / scan / barcode / label / photo
    var createdAt: Date = Date()
    init(name: String, kcal: Int, grams: Double = 0, protein: Double = 0, fat: Double = 0, carb: Double = 0,
         meal: String, date: Date = Date(), source: String = "manual") {
        self.id = UUID(); self.name = name; self.kcal = kcal; self.grams = grams
        self.protein = protein; self.fat = fat; self.carb = carb
        self.meal = meal; self.date = date; self.source = source; self.createdAt = Date()
    }
    var isExercise: Bool { meal == "exercise" }
}

/// 体重记录（每天一条）
@Model
final class WeightLog {
    var id: UUID = UUID()
    var day: Date = Date()
    var kg: Double = 0
    init(day: Date, kg: Double) { self.id = UUID(); self.day = day; self.kg = kg }
}

@Model
final class Countdown {
    var id: UUID = UUID()
    var title: String = ""
    var date: Date = Date()
    var symbol: String = "calendar"
    var createdAt: Date = Date()
    init(title: String, date: Date, symbol: String = "calendar") {
        self.id = UUID(); self.title = title; self.date = date; self.symbol = symbol; self.createdAt = Date()
    }
    var daysLeft: Int {
        Calendar.current.dateComponents([.day], from: Date().startOfDay, to: date.startOfDay).day ?? 0
    }
}

enum Palette {
    static let colors: [Color] = [
        Color(red: 0.25, green: 0.52, blue: 0.98), Color(red: 0.13, green: 0.65, blue: 0.55),
        Color(red: 1.00, green: 0.58, blue: 0.33), Color(red: 0.63, green: 0.47, blue: 1.00),
        Color(red: 1.00, green: 0.47, blue: 0.63), Color(red: 0.27, green: 0.75, blue: 0.90),
        Color(red: 0.95, green: 0.70, blue: 0.25)
    ]
    static func color(_ i: Int) -> Color { colors[((i % colors.count) + colors.count) % colors.count] }
}

let allModels: [any PersistentModel.Type] = [Entry.self, TodoItem.self, Habit.self, HabitLog.self, FocusSession.self, Countdown.self, FoodLog.self, WeightLog.self]

struct Category: Identifiable {
    let id: String
    let name: String
    let symbol: String
    let color: Color
    let income: Bool
}

private func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color {
    Color(red: r / 255, green: g / 255, blue: b / 255)
}

enum Cats {
    static let expense: [Category] = [
        Category(id: "food", name: "餐饮", symbol: "fork.knife", color: rgb(255, 149, 84), income: false),
        Category(id: "drink", name: "奶茶咖啡", symbol: "cup.and.saucer.fill", color: rgb(196, 140, 98), income: false),
        Category(id: "traffic", name: "交通", symbol: "tram.fill", color: rgb(84, 148, 255), income: false),
        Category(id: "shopping", name: "购物", symbol: "bag.fill", color: rgb(255, 120, 160), income: false),
        Category(id: "daily", name: "日用", symbol: "basket.fill", color: rgb(52, 190, 170), income: false),
        Category(id: "fun", name: "娱乐", symbol: "gamecontroller.fill", color: rgb(160, 120, 255), income: false),
        Category(id: "home", name: "居住", symbol: "house.fill", color: rgb(100, 120, 230), income: false),
        Category(id: "phone", name: "通讯", symbol: "iphone", color: rgb(70, 190, 230), income: false),
        Category(id: "health", name: "医疗", symbol: "cross.case.fill", color: rgb(240, 100, 100), income: false),
        Category(id: "study", name: "学习", symbol: "book.fill", color: rgb(90, 170, 120), income: false),
        Category(id: "travel", name: "旅行", symbol: "airplane", color: rgb(60, 170, 255), income: false),
        Category(id: "gift", name: "人情", symbol: "gift.fill", color: rgb(250, 110, 120), income: false),
        Category(id: "pet", name: "宠物", symbol: "pawprint.fill", color: rgb(230, 160, 70), income: false),
        Category(id: "beauty", name: "美妆", symbol: "sparkles", color: rgb(240, 130, 200), income: false),
        Category(id: "other", name: "其他", symbol: "ellipsis", color: rgb(150, 160, 180), income: false)
    ]
    static let incomeList: [Category] = [
        Category(id: "salary", name: "工资", symbol: "banknote.fill", color: rgb(40, 180, 140), income: true),
        Category(id: "bonus", name: "奖金", symbol: "star.fill", color: rgb(250, 180, 60), income: true),
        Category(id: "parttime", name: "兼职", symbol: "briefcase.fill", color: rgb(84, 148, 255), income: true),
        Category(id: "invest", name: "理财", symbol: "chart.line.uptrend.xyaxis", color: rgb(120, 110, 240), income: true),
        Category(id: "redpack", name: "红包", symbol: "envelope.fill", color: rgb(245, 95, 95), income: true),
        Category(id: "refund", name: "退款", symbol: "arrow.uturn.backward", color: rgb(60, 190, 200), income: true),
        Category(id: "otherin", name: "其他", symbol: "ellipsis", color: rgb(150, 160, 180), income: true)
    ]
    static let all: [Category] = expense + incomeList

    static func get(_ id: String) -> Category {
        all.first { $0.id == id } ?? expense[expense.count - 1]
    }
    static func list(income: Bool) -> [Category] { income ? incomeList : expense }
}

enum Money {
    private static let grouping: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = ","
        f.maximumFractionDigits = 0
        return f
    }()

    /// 12345 -> "123.45"，带千分位
    static func str(_ cents: Int) -> String {
        let v = abs(cents)
        let y = grouping.string(from: NSNumber(value: v / 100)) ?? "\(v / 100)"
        let f = v % 100
        let body = f == 0 ? y : y + String(format: ".%02d", f)
        return cents < 0 ? "-" + body : body
    }

    /// 不带千分位、去掉多余的 0：1250 -> "12.5"
    static func plain(_ cents: Int) -> String {
        let y = cents / 100
        let f = cents % 100
        if f == 0 { return "\(y)" }
        if f % 10 == 0 { return "\(y).\(f / 10)" }
        return String(format: "%d.%02d", y, f)
    }

    static func parseCents(_ s: String) -> Int? {
        if s.isEmpty { return nil }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        if parts.count > 2 { return nil }
        guard let y = Int(parts[0].isEmpty ? "0" : String(parts[0])) else { return nil }
        var f = 0
        if parts.count == 2 {
            let fs = String(parts[1].prefix(2)).padding(toLength: 2, withPad: "0", startingAt: 0)
            f = Int(fs) ?? 0
        }
        return y * 100 + f
    }

    /// 计算 “28+12.5−3” 这样的算式，返回分
    static func evaluate(_ expr: String) -> Int? {
        var total = 0
        var cur = ""
        var sign = 1
        var any = false
        for ch in expr {
            if ch == "+" || ch == "−" {
                if let c = parseCents(cur) { total += sign * c; any = true }
                cur = ""
                sign = ch == "+" ? 1 : -1
            } else {
                cur.append(ch)
            }
        }
        if let c = parseCents(cur) { total += sign * c; any = true }
        return any ? total : nil
    }
}

extension Date {
    var startOfDay: Date { Calendar.current.startOfDay(for: self) }
    var startOfMonth: Date {
        Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: self)) ?? self
    }
    func addingMonths(_ n: Int) -> Date {
        Calendar.current.date(byAdding: .month, value: n, to: self) ?? self
    }
    func sameMonth(_ other: Date) -> Bool {
        Calendar.current.isDate(self, equalTo: other, toGranularity: .month)
    }
}

enum Fmt {
    static func make(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = pattern
        return f
    }
    static let monthDayWeek = make("M月d日 EEE")
    static let month = make("M月")
    static let yearMonth = make("yyyy年M月")
    static let year = make("yyyy")
    static let time = make("HH:mm")
    static let csv = make("yyyy-MM-dd HH:mm")

    /// 待办时间：今天 15:00 / 明天 / 12月20日 周日（0 点和 12 点视为"没写时间"）
    static func due(_ d: Date, hasTime: Bool? = nil) -> String {
        let cal = Calendar.current
        let h = cal.component(.hour, from: d), m = cal.component(.minute, from: d)
        let timed = hasTime ?? !((h == 12 || h == 0) && m == 0)
        let t = timed ? " " + time.string(from: d) : ""
        if cal.isDateInToday(d) { return "今天" + t }
        if cal.isDateInTomorrow(d) { return "明天" + t }
        if let n = cal.dateComponents([.day], from: Date().startOfDay, to: d.startOfDay).day, n == 2 { return "后天" + t }
        return make("M月d日 EEE").string(from: d) + t
    }

    static func dayTitle(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "今天 · " + make("EEE").string(from: d) }
        if cal.isDateInYesterday(d) { return "昨天 · " + make("EEE").string(from: d) }
        return monthDayWeek.string(from: d)
    }
}

// 启动参数（只给截图测试用）
enum Launch {
    static let args = ProcessInfo.processInfo.arguments
    static var demo: Bool { args.contains("-demo") }
    static var showAdd: Bool { args.contains("-showAdd") }
    /// 截图测试直接打开某个页面：-calorie / -calStats
    static var route: [String] {
        if let i = args.firstIndex(of: "-route"), i + 1 < args.count { return [args[i + 1]] }
        if args.contains("-calStats") { return ["calorie", "calstats"] }
        if args.contains("-calorie") || args.contains("-foodVoice") || args.contains("-foodLib") || args.contains("-foodGoal") { return ["calorie"] }
        return []
    }
    static var tab: Int {
        if let i = args.firstIndex(of: "-tab"), i + 1 < args.count { return Int(args[i + 1]) ?? 0 }
        return 0
    }
}
