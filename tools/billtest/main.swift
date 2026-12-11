import Foundation
import CoreGraphics
import ImageIO

// 截图识别测试：真 Vision OCR + BillParser，对照 expect.json
// 用法：billtest <fixtures 目录>

struct Exp: Decodable { let cents: Int; let income: Bool?; let merchant: String?; let date: String?; let cat: String? }
struct Case: Decodable { let file: String; let items: [Exp] }

let dir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "tools/billtest/fixtures"
let df = DateFormatter()
df.dateFormat = "yyyy-MM-dd HH:mm"
let fallback = df.date(from: "2026-12-11 21:00")!

// —— 不用图片的小测试：OCR 常见错字 ——
var unitFails = 0
func unit(_ s: String, _ cents: Int?, _ sign: Int = 0) {
    let r = BillParser.pureAmount(s)
    let ok = (r?.cents == cents) && (cents == nil || r?.sign == sign)
    if !ok { unitFails += 1; print("✗ UNIT \(s) → \(String(describing: r)) want \(String(describing: cents)) \(sign)") }
}
unit("-35.00", 3500, -1); unit("一35.00", 3500, -1); unit("¥19.90", 1990); unit("Y19.90", 1990); unit("+88.00", 8800, 1)
unit("¥1,234.56", 123456); unit("35.00元", 3500); unit("2026", nil); unit("35", nil); unit("-¥3.00", 300, -1); unit("￥ 8.5", 850)
unit("－128.60", 12860, -1)
print("UNIT_FAILS=\(unitFails)")

let data = try! Data(contentsOf: URL(fileURLWithPath: dir + "/expect.json"))
let cases = try! JSONDecoder().decode([Case].self, from: data)
var fails = 0, total = 0

for c in cases {
    let url = URL(fileURLWithPath: dir + "/" + c.file) as CFURL
    guard let src = CGImageSourceCreateWithURL(url, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        print("✗ 读不到 \(c.file)"); fails += 1; continue
    }
    let lines = await BillParser.ocr(img)
    let bills = BillParser.parse(lines, fallbackDate: fallback)
    print("▶ \(c.file)  OCR \(lines.count) 行")
    for l in lines.sorted(by: { $0.y < $1.y }) { print(String(format: "    %.3f %.3f h%.3f  ", l.x, l.y, l.h) + l.text) }
    for b in bills {
        print("   = \(b.isIncome ? "+" : "-")\(b.cents) 「\(b.merchant)」 \(b.date.map { df.string(from: $0) } ?? "-")\(b.hasTime ? "" : "(无时间)") cat=\(BillParser.category(for: b)) page=\(b.page) src=\(b.source)")
    }
    var problems: [String] = []
    if bills.count != c.items.count { problems.append("条数 \(bills.count) ≠ \(c.items.count)") }
    for (i, e) in c.items.enumerated() where i < bills.count {
        total += 1
        let b = bills[i]
        var p: [String] = []
        if b.cents != e.cents { p.append("金额 \(b.cents)≠\(e.cents)") }
        if let inc = e.income, inc != b.isIncome { p.append("收支反了") }
        if let m = e.merchant, !b.merchant.contains(m) { p.append("商家「\(b.merchant)」≠「\(m)」") }
        if let d = e.date, df.string(from: b.date ?? .distantPast) != d { p.append("时间 \(df.string(from: b.date ?? .distantPast))≠\(d)") }
        if let cat = e.cat, BillParser.category(for: b) != cat { p.append("分类 \(BillParser.category(for: b))≠\(cat)") }
        if !p.isEmpty { problems.append("#\(i + 1) " + p.joined(separator: "，")) }
    }
    if problems.isEmpty { print("   ✓ 通过") } else { fails += 1; print("   ✗ FAIL " + problems.joined(separator: "；")) }
}
print("BILL_CASES=\(cases.count) BILL_FAILS=\(fails) ITEMS=\(total)")
