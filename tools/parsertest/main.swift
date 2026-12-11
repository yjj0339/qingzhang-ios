import Foundation

let f = DateFormatter()
f.dateFormat = "MM-dd HH:mm"
var fails = 0
func show(_ s: String) -> [ParsedItem] {
    let r = SmartParser.parse(s)
    print("▶ \(s)  [\(SmartParser.normalizeNumbers(s))]")
    for it in r {
        print("   \(it.kind.rawValue)\t\(it.cents)\t\(it.category)\t\(it.title)\t\(f.string(from: it.date))\(it.hasTime ? "*" : "")\tx\(it.count) \(it.minutes)m")
    }
    return r
}
func expect(_ s: String, _ kinds: [ItemKind], cents: [Int] = [], cats: [String] = []) {
    let r = show(s)
    var ok = r.map { $0.kind } == kinds
    if ok && !cents.isEmpty { ok = r.map { $0.cents }.filter { $0 > 0 } == cents }
    if ok && !cats.isEmpty { ok = r.filter { $0.kind == .expense || $0.kind == .income }.map { $0.category } == cats }
    if !ok { fails += 1; print("   ✗ FAIL expected \(kinds) \(cents) \(cats)") }
}
print("cnInt 三十五=\(SmartParser.cnInt("三十五") ?? -1) 一百二=\(SmartParser.cnInt("一百二") ?? -1) 两千五=\(SmartParser.cnInt("两千五") ?? -1) 十八=\(SmartParser.cnInt("十八") ?? -1) 一百零五=\(SmartParser.cnInt("一百零五") ?? -1)")
expect("午饭三十五，打车十八块", [.expense, .expense], cents: [3500, 1800], cats: ["food", "traffic"])
expect("瑞幸生椰拿铁十九块九", [.expense], cents: [1990], cats: ["drink"])
expect("明天下午三点开会", [.todo])
expect("今天喝了两杯水", [.habit])
expect("跑步打卡", [.habit])
expect("工资到账一万二", [.income], cents: [1200000], cats: ["salary"])
expect("专注学习了四十五分钟", [.focus])
expect("下个月20号妈妈生日倒数", [.countdown])
expect("昨天晚饭58，看电影二十五元", [.expense, .expense], cents: [5800, 2500], cats: ["food", "fun"])
expect("淘宝买衣服199.9", [.expense], cents: [19990], cats: ["shopping"])
expect("坐3号线地铁4块", [.expense], cents: [400], cats: ["traffic"])
expect("提醒我周五交报告", [.todo])
expect("收到红包88", [.income], cents: [8800])
expect("买了2杯奶茶花了三十", [.expense], cents: [3000], cats: ["drink"])
expect("房租两千六", [.expense], cents: [260000], cats: ["home"])
expect("午饭35 打车18 晚上8点健身", [.expense, .expense, .todo])
print("FAILS=\(fails)")
expect("下周三下午2点半去银行办卡", [.todo])
expect("看了30页书", [.habit])
expect("今天跑了5公里", [.habit])
expect("早餐包子豆浆8块5", [.expense], cents: [850], cats: ["food"])
expect("报销到账356.5", [.income], cents: [35650])
expect("给猫买猫粮129", [.expense], cents: [12900], cats: ["pet"])
print("FAILS2=\(fails)")
expect("明天 下午3点 开会", [.todo])
print("FAILS3=\(fails)")
expect("瑞星拿铁十九快九", [.expense], cents: [1990], cats: ["drink"])
expect("大车二十三", [.expense], cents: [2300], cats: ["traffic"])
expect("工资到帐八千五", [.income], cents: [850000], cats: ["salary"])
print("FAILS4=\(fails)")
