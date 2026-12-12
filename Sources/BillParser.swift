import Foundation
import CoreGraphics
import Vision

/// 截图识别核心：只依赖 Vision，不碰界面。云端 Mac 上用同一份代码跑真 OCR 测准确率。
struct OCRLine {
    var text: String
    var x: Double, y: Double, w: Double, h: Double   // 0~1，原点在左上
    var maxX: Double { x + w }
    var maxY: Double { y + h }
    var midY: Double { y + h / 2 }
}

struct Bill: Equatable {
    var cents: Int
    var isIncome: Bool
    var merchant: String = ""
    var goods: String = ""
    var date: Date? = nil
    var hasTime: Bool = false
    var source: String = "截图"
    var catHint: String? = nil      // 能直接确定的分类（支付宝“账单分类”、红包、退款…）
    var page: String = "detail"     // detail / list / order / text
}

enum BillParser {

    // MARK: - OCR

    static func ocr(_ cg: CGImage) async -> [OCRLine] {
        await withCheckedContinuation { cont in
            let once = OnceFlag()
            let req = VNRecognizeTextRequest { req, _ in
                let obs = (req.results as? [VNRecognizedTextObservation]) ?? []
                let lines = obs.compactMap { o -> OCRLine? in
                    guard let t = o.topCandidates(1).first?.string else { return nil }
                    let b = o.boundingBox
                    return OCRLine(text: t, x: Double(b.minX), y: Double(1 - b.maxY), w: Double(b.width), h: Double(b.height))
                }
                once.run { cont.resume(returning: lines) }
            }
            req.recognitionLevel = .accurate
            req.recognitionLanguages = ["zh-Hans", "en-US"]
            req.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: cg, orientation: .up)
            DispatchQueue.global(qos: .userInitiated).async {
                do { try handler.perform([req]) } catch { once.run { cont.resume(returning: []) } }
            }
        }
    }

    // MARK: - 文字清洗

    static func norm(_ s: String) -> String {
        var t = ""
        for ch in s {
            if let v = ch.unicodeScalars.first?.value, v >= 0xFF10, v <= 0xFF19, let u = UnicodeScalar(v - 0xFEE0) {
                t.append(Character(u)); continue
            }
            switch ch {
            case "￥": t.append("¥")
            case "－", "−", "–", "—": t.append("-")
            case "＋": t.append("+")
            case "：": t.append(":")
            case "．": t.append(".")
            default: t.append(ch)
            }
        }
        return t.trimmingCharacters(in: .whitespaces)
    }

    // MARK: - 金额

    struct Amt {
        let cents: Int
        let sign: Int        // -1 支出 / +1 收入 / 0 没写
        let line: OCRLine
    }

    /// 整行就是金额：-35.00 / ¥19.90 / +88.00 / 35.00元 / 一35.00（减号被认成“一”）/ Y19.90（¥ 被认成 Y）
    private static let pureRe = try! NSRegularExpression(pattern:
        "^([+\\-一]?)\\s*([¥Y])?\\s*([+\\-]?)\\s*(\\d{1,3}(?:,\\d{3})+|\\d+)(?:\\.(\\d{1,2}))?\\s*(元)?$")

    static func pureAmount(_ raw: String) -> (cents: Int, sign: Int)? {
        let t = norm(raw).replacingOccurrences(of: " ", with: "")
        guard let m = pureRe.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) else { return nil }
        func g(_ i: Int) -> String? { Range(m.range(at: i), in: t).map { String(t[$0]) } }
        let s1 = g(1) ?? "", yuan = g(2) ?? "", s2 = g(3) ?? "", frac = g(5), unit = g(6)
        // 光秃秃的整数（年份、单号、页码）不算金额
        if frac == nil && yuan.isEmpty && unit == nil && s1.isEmpty && s2.isEmpty { return nil }
        if frac == nil && yuan.isEmpty && unit == nil && s1 == "一" { return nil }
        guard let ip = Int((g(4) ?? "").replacingOccurrences(of: ",", with: "")) else { return nil }
        var f = 0
        if let fr = frac { f = fr.count == 1 ? (Int(fr) ?? 0) * 10 : (Int(fr) ?? 0) }
        let cents = ip * 100 + f
        guard cents > 0, cents < 100_000_000 else { return nil }
        let sg = s1 + s2
        let sign = sg.contains("+") ? 1 : (sg.isEmpty ? 0 : -1)
        return (cents, sign)
    }

    private static let numRe = try! NSRegularExpression(pattern: "[¥Y]?\\s*(\\d{1,3}(?:,\\d{3})+|\\d+)(?:\\.(\\d{1,2}))?")

    static func firstNumber(_ s: String) -> Int? {
        let t = norm(s)
        guard let m = numRe.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
              let r1 = Range(m.range(at: 1), in: t), let ip = Int(t[r1].replacingOccurrences(of: ",", with: "")) else { return nil }
        var f = 0
        if let r2 = Range(m.range(at: 2), in: t) { let fr = String(t[r2]); f = fr.count == 1 ? (Int(fr) ?? 0) * 10 : (Int(fr) ?? 0) }
        let c = ip * 100 + f
        return c > 0 ? c : nil
    }

    // MARK: - 时间

    private static let fullTimeRe = try! NSRegularExpression(pattern:
        "(20\\d{2})\\s*[-年/.]\\s*(\\d{1,2})\\s*[-月/.]\\s*(\\d{1,2})\\s*日?\\s*(\\d{1,2})[:：](\\d{2})(?:[:：](\\d{2}))?")
    private static let fullDateRe = try! NSRegularExpression(pattern: "(20\\d{2})\\s*[-年/.]\\s*(\\d{1,2})\\s*[-月/.]\\s*(\\d{1,2})")
    private static let mdTimeRe = try! NSRegularExpression(pattern: "(\\d{1,2})\\s*[月\\-/.]\\s*(\\d{1,2})\\s*日?\\s*(\\d{1,2})[:：](\\d{2})")
    private static let relTimeRe = try! NSRegularExpression(pattern: "(今天|昨天|前天)\\s*(\\d{1,2})[:：](\\d{2})")
    private static let mdRe = try! NSRegularExpression(pattern: "(\\d{1,2})月(\\d{1,2})日")
    private static let hmRe = try! NSRegularExpression(pattern: "^(\\d{1,2})[:：](\\d{2})$")

    /// 认出各种时间写法，返回 (时间, 有没有具体几点)
    static func parseTime(_ raw: String, now: Date) -> (Date, Bool)? {
        let t = norm(raw)
        let cal = Calendar.current
        let ns = NSRange(t.startIndex..., in: t)
        func grab(_ m: NSTextCheckingResult, _ i: Int) -> Int? { Range(m.range(at: i), in: t).flatMap { Int(t[$0]) } }
        func make(_ y: Int?, _ mo: Int, _ d: Int, _ h: Int?, _ mi: Int?) -> Date? {
            var c = DateComponents()
            c.year = y ?? cal.component(.year, from: now); c.month = mo; c.day = d
            c.hour = h ?? 12; c.minute = mi ?? 0
            guard mo >= 1, mo <= 12, d >= 1, d <= 31, (h ?? 0) < 24, (mi ?? 0) < 60, var date = cal.date(from: c) else { return nil }
            // 没写年份又跑到未来了 → 是去年的
            if y == nil && date > now.addingTimeInterval(86400) { date = cal.date(byAdding: .year, value: -1, to: date) ?? date }
            return date
        }
        if let m = fullTimeRe.firstMatch(in: t, range: ns), let mo = grab(m, 2), let d = grab(m, 3),
           let date = make(grab(m, 1), mo, d, grab(m, 4), grab(m, 5)) { return (date, true) }
        if let m = relTimeRe.firstMatch(in: t, range: ns), let r = Range(m.range(at: 1), in: t) {
            let back = ["今天": 0, "昨天": -1, "前天": -2][String(t[r])] ?? 0
            let day = cal.date(byAdding: .day, value: back, to: now.startOfDayBP) ?? now
            if let d = cal.date(bySettingHour: grab(m, 2) ?? 12, minute: grab(m, 3) ?? 0, second: 0, of: day) { return (d, true) }
        }
        if let m = mdTimeRe.firstMatch(in: t, range: ns), let mo = grab(m, 1), let d = grab(m, 2),
           let date = make(nil, mo, d, grab(m, 3), grab(m, 4)) { return (date, true) }
        if let m = fullDateRe.firstMatch(in: t, range: ns), let mo = grab(m, 2), let d = grab(m, 3),
           let date = make(grab(m, 1), mo, d, nil, nil) { return (date, false) }
        if let m = mdRe.firstMatch(in: t, range: ns), let mo = grab(m, 1), let d = grab(m, 2),
           let date = make(nil, mo, d, nil, nil) { return (date, false) }
        if t.hasPrefix("今天") || t.hasPrefix("昨天") {
            let back = t.hasPrefix("昨天") ? -1 : 0
            if let d = cal.date(byAdding: .day, value: back, to: now.startOfDayBP) {
                return (cal.date(bySettingHour: 12, minute: 0, second: 0, of: d) ?? d, false)
            }
        }
        return nil
    }

    // MARK: - 词表

    static let timeLabels = ["支付时间", "交易时间", "创建时间", "付款时间", "转账时间", "收款时间", "到账时间", "下单时间", "消费时间", "退款时间"]
    static let payeeLabels = ["收款方", "收款人", "对方账户", "交易对方", "付款给", "转账给", "商户名称", "商家名称", "收款商户", "店铺名称"]
    static let goodsLabels = ["商品说明", "商品名称", "商品", "转账说明", "订单信息", "交易说明"]
    static let companyLabels = ["商户全称", "收款方全称", "商家全称"]
    static let orderLabels = ["实付款", "实付金额", "实际支付", "本单实付", "实付", "支付金额", "付款金额", "订单金额", "合计", "总计", "需付款", "应付金额", "消费金额", "交易金额"]
    static let summaryWords = ["支出", "收入", "合计", "总计", "共支出", "共收入", "本月", "月支出", "月收入", "收支"]
    static let noiseWords = ["支付成功", "交易成功", "付款成功", "当前状态", "账单详情", "账单分类", "交易单号", "商户单号", "订单号", "订单编号",
                             "完成", "返回", "微信支付", "支付宝", "零钱通", "零钱", "余额宝", "花呗", "银行卡", "储蓄卡", "信用卡", "全部账单",
                             "账单", "联系商家", "申请电子凭证", "对此订单有疑问", "服务", "备注", "添加备注", "标签", "分类", "计入收支",
                             "不计入收支", "更多", "查看", "收支统计", "筛选", "收单机构", "支付方式", "付款方式", "查看账单", "常见问题",
                             "发起群收款", "去评价", "再来一单", "订单详情", "已完成", "订单已完成", "申请退款", "联系客服", "复制",
                             "可在支付宝", "推荐服务", "帮助", "费用明细", "优惠", "配送费", "打包费", "包装费"]
    static let platformWords: [(String, String)] = [("美团外卖", "美团外卖"), ("美团", "美团"), ("饿了么", "饿了么"), ("淘宝", "淘宝"),
                                                     ("天猫", "天猫"), ("京东", "京东"), ("拼多多", "拼多多"), ("抖音", "抖音"),
                                                     ("滴滴", "滴滴出行"), ("12306", "12306"), ("携程", "携程"), ("大众点评", "大众点评")]
    static let knownCompanies: [(String, String)] = [
        ("三快在线", "美团"), ("拉扎斯", "饿了么"), ("瑞幸咖啡", "瑞幸咖啡"), ("滴滴", "滴滴出行"), ("寻梦信息", "拼多多"),
        ("天猫", "天猫"), ("京东", "京东"), ("盒马", "盒马"), ("星巴克", "星巴克"), ("肯德基", "肯德基"), ("麦当劳", "麦当劳"),
        ("中国移动", "中国移动"), ("中国联通", "中国联通"), ("中国电信", "中国电信"), ("蜜雪冰城", "蜜雪冰城"), ("喜茶", "喜茶"),
        ("哈啰", "哈啰出行"), ("高德", "高德打车"), ("铁路", "12306"), ("携程", "携程"), ("淘宝", "淘宝"), ("抖音", "抖音"),
        ("便利蜂", "便利蜂"), ("全家", "全家"), ("罗森", "罗森"), ("沃尔玛", "沃尔玛"), ("山姆", "山姆"), ("永辉", "永辉超市")
    ]
    /// 支付宝账单分类 → 晴账分类
    static let alipayCats: [(String, String)] = [
        ("餐饮美食", "food"), ("服饰装扮", "shopping"), ("服饰鞋包", "shopping"), ("日用百货", "daily"), ("家居家装", "daily"),
        ("数码电器", "shopping"), ("运动户外", "shopping"), ("美容美发", "beauty"), ("美妆", "beauty"), ("母婴亲子", "shopping"),
        ("宠物", "pet"), ("交通出行", "traffic"), ("爱车养车", "traffic"), ("住房物业", "home"), ("酒店旅游", "travel"),
        ("文化休闲", "fun"), ("休闲娱乐", "fun"), ("教育培训", "study"), ("医疗健康", "health"), ("生活服务", "daily"),
        ("充值缴费", "phone"), ("公益捐赠", "gift"), ("亲友代付", "gift"), ("投资理财", "invest"), ("退款", "refund")
    ]

    static func isNoise(_ raw: String) -> Bool {
        let t = norm(raw)
        if t.count <= 1 { return true }
        if noiseWords.contains(where: { t == $0 || (t.hasPrefix($0) && t.count <= $0.count + 2) }) { return true }
        if pureAmount(t) != nil { return true }
        if t.range(of: "^[\\d:\\-/年月日\\s.%]+$", options: .regularExpression) != nil { return true }
        if t.range(of: "^[\\d\\s]{10,}$", options: .regularExpression) != nil { return true }
        if timeLabels.contains(where: { t.hasPrefix($0) }) { return true }
        if parseTime(t, now: Date()) != nil && t.count <= 22 { return true }
        return false
    }

    static func sameRow(_ l: OCRLine, _ lines: [OCRLine]) -> [OCRLine] {
        let tol = max(l.h, 0.012) * 0.75
        return lines.filter { !($0.text == l.text && $0.x == l.x) && abs($0.midY - l.midY) < tol }
    }

    /// “标签 值” —— 可能同一行，也可能被拆成同一水平线上的两段
    static func valueFor(_ labels: [String], _ lines: [OCRLine]) -> String? {
        for label in labels {
            for l in lines {
                let t = norm(l.text)
                guard t.hasPrefix(label) else { continue }
                let rest = String(t.dropFirst(label.count)).trimmingCharacters(in: CharacterSet(charactersIn: " :：\t"))
                if rest.count >= 1 && !labels.contains(where: { rest.hasPrefix($0) }) { return rest }
                if let v = sameRow(l, lines).filter({ $0.x > l.x }).sorted(by: { $0.x < $1.x }).first {
                    return norm(v.text)
                }
            }
        }
        return nil
    }

    static func cleanMerchant(_ raw: String) -> String {
        var t = norm(raw)
        let prefixes = ["扫二维码付款-给", "扫二维码付款给", "扫码付款-给", "付款给", "二维码收款-来自", "二维码收款", "转账-转给", "转账-来自",
                        "转账给", "微信红包-来自", "微信红包-发给", "微信红包-", "微信转账-", "退款-", "收款方:", "收款方"]
        for p in prefixes where t.hasPrefix(p) { t = String(t.dropFirst(p.count)); break }
        for (k, v) in knownCompanies where t.contains(k) && (t.contains("有限公司") || t.contains("公司")) { return v }
        if t.hasSuffix("有限公司") || t.hasSuffix("有限责任公司") || t.hasSuffix("股份有限公司") {
            t = t.replacingOccurrences(of: "(股份)?有限(责任)?公司$", with: "", options: .regularExpression)
            t = t.replacingOccurrences(of: "[(（][^)）]*[)）]", with: "", options: .regularExpression)
        }
        // 末尾的箭头 “›” 常被认成 “，” “>”；分店名 “(春熙路店)” 去掉，标题更干净
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: " -:·•>›，,。.、》"))
        t = t.replacingOccurrences(of: "[(（][^)）]{1,12}店[)）]$", with: "", options: .regularExpression)
        return t.trimmingCharacters(in: CharacterSet(charactersIn: " -:·•>›，,。.、》"))
    }

    static func detectSource(_ all: String) -> String {
        let wx = ["微信", "零钱", "财付通", "当前状态", "商户全称", "收单机构", "已存入零钱"].filter { all.contains($0) }.count
        let ali = ["支付宝", "余额宝", "花呗", "账单分类", "交易成功", "创建时间", "收款方全称", "蚂蚁", "标签和备注"].filter { all.contains($0) }.count
        if wx == 0 && ali == 0 {
            if let p = platformWords.first(where: { all.contains($0.0) }) { return p.1 }
            if all.contains("银行") { return "银行" }
            return "截图"
        }
        return ali > wx ? "支付宝" : "微信"
    }

    // MARK: - 总入口

    static func parse(_ raw: [OCRLine], fallbackDate: Date = Date()) -> [Bill] {
        let lines = raw.map { var l = $0; l.text = norm($0.text); return l }
            .filter { !$0.text.isEmpty }
            .sorted { $0.y < $1.y }
        if lines.isEmpty { return [] }
        let all = lines.map { $0.text }.joined(separator: "\n")
        let src = detectSource(all)

        let amounts: [Amt] = lines.compactMap { l in
            guard let r = pureAmount(l.text) else { return nil }
            return Amt(cents: r.cents, sign: r.sign, line: l)
        }

        // 1) 订单页：“实付 ¥7.50”
        if let order = parseOrder(lines, all: all, src: src, amounts: amounts, fallbackDate: fallbackDate) { return [order] }

        // 2) 账单列表：好几笔差不多大的金额靠右排着
        let rightSide = amounts.filter { $0.line.maxX > 0.6 }
        if rightSide.count >= 2 {
            let hs = rightSide.map { $0.line.h }.sorted()
            let median = hs[hs.count / 2]
            let similar = rightSide.filter { $0.line.h < median * 1.3 && $0.line.h > median * 0.75 }
            let biggest = amounts.max { $0.line.h < $1.line.h }!
            let dominant = biggest.line.h > median * 1.45
            if similar.count >= 2 && !dominant {
                let list = parseList(similar, lines: lines, src: src, fallbackDate: fallbackDate)
                if !list.isEmpty { return list }
            }
        }

        // 3) 详情页 / 支付成功页：一个最大的金额
        if let big = amounts.max(by: { $0.line.h < $1.line.h }) {
            return [parseDetail(big, lines: lines, all: all, src: src, fallbackDate: fallbackDate)]
        }

        // 4) 短信 / 通知：“消费人民币19.90元”
        if let t = parseText(all, src: src, fallbackDate: fallbackDate) { return [t] }
        return []
    }

    // MARK: - 详情页

    static func parseDetail(_ big: Amt, lines: [OCRLine], all: String, src: String, fallbackDate: Date) -> Bill {
        var merchant = ""
        var titleLine = ""
        // 金额正上方最近的一行，就是微信/支付宝详情页顶上的商家名
        let above = lines.filter { ln in ln.maxY <= big.line.y + 0.01 && big.line.y - ln.maxY < 0.16 && !isNoise(ln.text)
            && !payeeLabels.contains(where: { ln.text.hasPrefix($0) }) }
            .sorted { $0.maxY > $1.maxY }
        if let a = above.first { titleLine = a.text; merchant = cleanMerchant(a.text) }
        if merchant.isEmpty || merchant.count < 2, let v = valueFor(payeeLabels, lines) { merchant = cleanMerchant(v) }
        // 支付宝支付成功页：商家在金额下面
        if merchant.isEmpty {
            let below = lines.filter { $0.y >= big.line.maxY && $0.y - big.line.maxY < 0.08 && !isNoise($0.text) }
            if let b = below.first { merchant = cleanMerchant(b.text) }
        }
        if merchant.isEmpty, let v = valueFor(companyLabels, lines) { merchant = cleanMerchant(v) }
        let goods = valueFor(goodsLabels, lines) ?? ""
        if merchant.isEmpty && !goods.isEmpty { merchant = cleanMerchant(goods) }

        // 收入还是支出
        let expenseWords = ["对方已收钱", "待对方收款", "支付成功", "付款成功", "已支付", "扣款成功"]
        let incomeWords = ["已存入零钱", "已存入", "收款成功", "已收款", "到账成功", "退款成功", "已退款到", "收益发放", "已入账"]
        var isIncome: Bool
        if big.sign != 0 { isIncome = big.sign > 0 }
        else if expenseWords.contains(where: { all.contains($0) }) { isIncome = false }
        else { isIncome = incomeWords.contains(where: { all.contains($0) }) }

        var b = Bill(cents: big.cents, isIncome: isIncome, merchant: merchant, goods: goods, source: src)
        // 时间：先找带标签的，再找任意完整时间
        if let tv = valueFor(timeLabels, lines), let r = parseTime(tv, now: fallbackDate) { b.date = r.0; b.hasTime = r.1 }
        if b.date == nil {
            for l in lines { if let r = parseTime(l.text, now: fallbackDate), r.1 { b.date = r.0; b.hasTime = true; break } }
        }
        if b.date == nil { b.date = fallbackDate; b.hasTime = true }
        b.catHint = hint(all: all, title: titleLine + " " + merchant + " " + goods, isIncome: isIncome, lines: lines)
        return b
    }

    static func hint(all: String, title: String, isIncome: Bool, lines: [OCRLine]) -> String? {
        if let c = valueFor(["账单分类"], lines) {
            if c.contains("转账红包") { return isIncome ? "redpack" : "gift" }
            if let m = alipayCats.first(where: { c.contains($0.0) }) {
                if isIncome && !["refund", "invest"].contains(m.1) { return nil }
                return m.1
            }
        }
        if title.contains("红包") { return isIncome ? "redpack" : "gift" }
        if title.contains("退款") || all.contains("退款成功") { return isIncome ? "refund" : nil }
        if isIncome && (title.contains("收益") || title.contains("余额宝")) { return "invest" }
        if isIncome && title.contains("转账") { return "redpack" }
        return nil
    }

    // MARK: - 列表页

    static func parseList(_ amts: [Amt], lines: [OCRLine], src: String, fallbackDate: Date) -> [Bill] {
        var out: [Bill] = []
        for a in amts {
            let row = sameRow(a.line, lines).filter { $0.maxX <= a.line.x + 0.02 }
            // 汇总行：“支出 ¥1,234.56”
            if row.contains(where: { r in summaryWords.contains(where: { r.text.hasPrefix($0) }) && r.text.count <= 6 }) { continue }
            let titleCands = row.filter { !isNoise($0.text) }.sorted { $0.x < $1.x }
            var titleLine = titleCands.first
            if titleLine == nil {
                // 标题比金额稍高一点
                titleLine = lines.filter { $0.maxX < a.line.x && $0.maxY <= a.line.midY && a.line.y - $0.maxY < 0.03 && !isNoise($0.text) }
                    .max { $0.y < $1.y }
            }
            let title = titleLine?.text ?? ""
            if title.isEmpty && src == "截图" { continue }
            // 标题下面一行：时间（支付宝还会带分类）
            var date: Date? = nil, hasTime = false, sub = ""
            let anchorY = titleLine?.maxY ?? a.line.maxY
            let anchorX = titleLine?.x ?? 0
            let belowLines = lines.filter { $0.y >= anchorY - 0.004 && $0.y - anchorY < 0.035 && abs($0.x - anchorX) < 0.12 && $0.maxX < a.line.x + 0.05 }
            for l in belowLines + row {
                if date == nil, let r = parseTime(l.text, now: fallbackDate) { date = r.0; hasTime = r.1 }
                sub += " " + l.text
            }
            var b = Bill(cents: a.cents, isIncome: a.sign > 0, merchant: cleanMerchant(title), source: src)
            if a.sign == 0 && (title.contains("收款") || title.contains("红包-来自") || title.contains("退款")) { b.isIncome = true }
            b.date = date ?? fallbackDate
            b.hasTime = date == nil ? false : hasTime
            b.page = "list"
            if let m = alipayCats.first(where: { sub.contains($0.0) }), !b.isIncome || ["refund", "invest"].contains(m.1) { b.catHint = m.1 }
            else { b.catHint = hint(all: "", title: title, isIncome: b.isIncome, lines: []) }
            out.append(b)
        }
        return out
    }

    // MARK: - 订单页（美团 / 淘宝 / 京东…）

    /// 一段文字里最后一个“不是优惠”的 ¥ 金额：“共减¥19.75 合计¥26.15” → 26.15
    private static let rowAmtRe = try! NSRegularExpression(pattern:
        "(减|优惠|省|折扣|券|红包|立减|到手|原价|运费)?\\s*[¥Y]\\s*(\\d{1,3}(?:,\\d{3})+|\\d+)(?:\\.(\\d{1,2}))?")
    static func payAmount(in s: String) -> Int? {
        let ns = s as NSString
        var last: Int? = nil
        for m in rowAmtRe.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            if m.range(at: 1).location != NSNotFound { continue }
            let ip = ns.substring(with: m.range(at: 2)).replacingOccurrences(of: ",", with: "")
            var fp = m.range(at: 3).location != NSNotFound ? ns.substring(with: m.range(at: 3)) : "00"
            if fp.count == 1 { fp += "0" }
            if let i = Int(ip), let f = Int(fp) { last = i * 100 + f }
        }
        return last
    }

    static func parseOrder(_ lines: [OCRLine], all: String, src: String, amounts: [Amt], fallbackDate: Date) -> Bill? {
        var found: (cents: Int, line: OCRLine)? = nil
        outer: for label in orderLabels {
            for l in lines where l.text.contains(label) {
                let after = l.text.components(separatedBy: label).dropFirst().joined()
                let head = after.trimmingCharacters(in: CharacterSet(charactersIn: " :：\t")).first
                // 标签后面要么紧跟金额，要么什么都没有（金额在同一行右边）
                guard head == nil || head == "¥" || head == "Y" || head!.isNumber || after.contains("¥") else { continue }
                if let c = payAmount(in: after) { found = (c, l); break outer }
                if let c = firstNumber(after), after.contains(".") || after.contains("元") {
                    found = (c, l); break outer
                }
                let row = sameRow(l, lines).filter { $0.x > l.x }.sorted { $0.x < $1.x }.map { $0.text }.joined(separator: " ")
                if let c = payAmount(in: row) { found = (c, l); break outer }
                if let v = sameRow(l, lines).filter({ $0.x > l.x }).compactMap({ x in pureAmount(x.text).map { ($0.cents, x) } }).first {
                    found = (v.0, v.1); break outer
                }
            }
        }
        guard let f = found else { return nil }
        // 有更大号的详情金额时（比如微信详情页里出现“优惠”），听详情页的；但电商的大号“到手价/券后价”不算
        if let big = amounts.max(by: { $0.line.h < $1.line.h }), big.line.h > f.line.h * 1.5 {
            let bigRow = ([big.line] + sameRow(big.line, lines)).map { $0.text }.joined()
            let promo = ["到手", "券后", "预估", "原价"].contains { bigRow.contains($0) }
            if !promo && !all.contains("订单编号") { return nil }
        }
        let platform = platformWords.first { all.contains($0.0) }?.1 ?? ""
        let shop = lines.first { l in (l.text.contains("店") || l.text.contains("旗舰")) && !isNoise(l.text) && l.text.count <= 24 && !l.text.contains("商店") }?.text
        var b = Bill(cents: f.cents, isIncome: false, merchant: cleanMerchant(shop ?? platform), source: src == "截图" && !platform.isEmpty ? platform : src)
        b.goods = platform
        b.page = "order"
        if let tv = valueFor(timeLabels, lines), let r = parseTime(tv, now: fallbackDate) { b.date = r.0; b.hasTime = r.1 }
        if b.date == nil { b.date = fallbackDate; b.hasTime = true }
        if b.merchant.isEmpty { b.merchant = platform }
        return b
    }

    // MARK: - 短信 / 通知

    private static let smsRe = try! NSRegularExpression(pattern:
        "(支出|消费|付款|支付|扣款|转出|取现|收入|存入|转入|入账|退款|到账)[^\\d\\n]{0,14}?(?:人民币|RMB|CNY)?\\s*[¥]?(\\d{1,3}(?:,\\d{3})+|\\d+)\\.(\\d{2})")

    static func parseText(_ all: String, src: String, fallbackDate: Date) -> Bill? {
        let t = all.replacingOccurrences(of: "\n", with: "")
        guard let m = smsRe.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
              let rv = Range(m.range(at: 1), in: t), let ri = Range(m.range(at: 2), in: t), let rf = Range(m.range(at: 3), in: t),
              let ip = Int(t[ri].replacingOccurrences(of: ",", with: "")) else { return nil }
        let verb = String(t[rv])
        let income = ["收入", "存入", "转入", "入账", "退款", "到账"].contains(verb)
        var b = Bill(cents: ip * 100 + (Int(t[rf]) ?? 0), isIncome: income, source: src)
        b.page = "text"
        // “在瑞幸咖啡快捷支付”
        if let r = t.range(of: "在([^在，,。]{2,16}?)(?:快捷支付|消费|支付|付款)", options: .regularExpression) {
            b.merchant = String(t[r]).replacingOccurrences(of: "^在", with: "", options: .regularExpression)
                .replacingOccurrences(of: "(快捷支付|消费|支付|付款)$", with: "", options: .regularExpression)
        }
        if let r = parseTime(t, now: fallbackDate) { b.date = r.0; b.hasTime = r.1 } else { b.date = fallbackDate; b.hasTime = true }
        if income && verb == "退款" { b.catHint = "refund" }
        return b
    }

    // MARK: - 分类

    /// 记忆（你改过的）> 支付宝分类/红包等确定信息 > 关键词
    static func category(for b: Bill, memory: [String: String] = [:]) -> String {
        if let m = memory[memoryKey(b.merchant)], !m.isEmpty { return m }
        if let h = b.catHint { return h }
        let c = SmartParser.category(for: b.merchant + " " + b.goods, income: b.isIncome)
        if c != "other" && c != "otherin" { return c }
        return SmartParser.category(for: b.source, income: b.isIncome)
    }

    static func memoryKey(_ s: String) -> String {
        norm(s).lowercased().replacingOccurrences(of: "[\\s()（）\\-·]", with: "", options: .regularExpression)
    }
}

final class OnceFlag {
    private var done = false
    private let lock = NSLock()
    func run(_ f: () -> Void) {
        lock.lock(); defer { lock.unlock() }
        if !done { done = true; f() }
    }
}

extension Date {
    var startOfDayBP: Date { Calendar.current.startOfDay(for: self) }
}
