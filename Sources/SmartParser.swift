import Foundation

enum ItemKind: String, Codable, CaseIterable {
    case expense, income, todo, habit, focus, countdown, food

    var label: String {
        switch self {
        case .expense: return "支出"
        case .income: return "收入"
        case .todo: return "待办"
        case .habit: return "打卡"
        case .focus: return "专注"
        case .countdown: return "倒数日"
        case .food: return "热量"
        }
    }
    var symbol: String {
        switch self {
        case .expense: return "arrow.up.right.circle.fill"
        case .income: return "arrow.down.left.circle.fill"
        case .todo: return "checklist"
        case .habit: return "flame.fill"
        case .focus: return "timer"
        case .countdown: return "hourglass"
        case .food: return "fork.knife"
        }
    }
}

/// 一句话 / 一张截图解析出来的一条记录（保存前可以改）
struct ParsedItem: Identifiable, Equatable {
    var id = UUID()
    var kind: ItemKind
    var cents: Int = 0
    var category: String = "other"
    var title: String = ""
    var date: Date = Date()
    var hasTime: Bool = false
    var count: Int = 1
    var minutes: Int = 0
    var source: String = "voice"
    var fingerprint: String = ""
    var merchant: String = ""
    // 热量打卡用
    var kcal: Int = 0
    var grams: Double = 0
    var protein: Double = 0
    var fat: Double = 0
    var carb: Double = 0
    var meal: String = ""
    var needsCheck = false          // 食物库里没有、热量是估的
}

enum SmartParser {

    // MARK: 中文数字 → 阿拉伯数字

    private static let digitMap: [Character: Int] = [
        "零": 0, "〇": 0, "一": 1, "二": 2, "两": 2, "俩": 2, "三": 3, "四": 4,
        "五": 5, "六": 6, "七": 7, "八": 8, "九": 9
    ]
    private static let unitMap: [Character: Int] = ["十": 10, "百": 100, "千": 1000, "万": 10000]

    /// "三十五" -> 35, "一百二" -> 120, "两千五" -> 2500, "十八" -> 18
    static func cnInt(_ s: String) -> Int? {
        let chars = Array(s)
        if chars.isEmpty { return nil }
        if chars.allSatisfy({ digitMap[$0] != nil }) && chars.count > 1 {
            // 逐位读：一二三 -> 123
            return chars.reduce(0) { $0 * 10 + (digitMap[$1] ?? 0) }
        }
        var total = 0, section = 0, num = 0
        var lastUnit = 1
        for c in chars {
            if let d = digitMap[c] {
                num = d
            } else if let u = unitMap[c] {
                if u == 10000 {
                    section = (section + num) * u
                    total += section
                    section = 0
                } else {
                    section += (num == 0 && u == 10 ? 1 : num) * u
                }
                num = 0
                lastUnit = u
            } else {
                return nil
            }
        }
        // “一百二” 末位省略单位：按上一个单位的 1/10
        if num > 0 && lastUnit >= 100 && chars.count >= 2 && digitMap[chars[chars.count - 1]] != nil
            && unitMap[chars[chars.count - 2]] != nil {
            section += num * (lastUnit / 10)
            num = 0
        }
        return total + section + num
    }

    /// 把句子里的中文数字换成阿拉伯数字（"三十五块五" -> "35块5"，"三点五" -> "3.5"）
    static func normalizeNumbers(_ text: String) -> String {
        let numeric = Set("零〇一二两俩三四五六七八九十百千万")
        let skipWords = ["一起", "一下", "一点儿", "一直", "一定", "一样", "一些", "一会", "万一", "一般", "统一", "一切", "唯一", "第一", "一边"]
        var out = ""
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if numeric.contains(c) {
                // 跳过常见词
                var skipped = false
                for w in skipWords {
                    let wc = Array(w)
                    if i + wc.count <= chars.count && Array(chars[i..<(i + wc.count)]) == wc {
                        out += w
                        i += wc.count
                        skipped = true
                        break
                    }
                }
                if skipped { continue }
                var j = i
                while j < chars.count && numeric.contains(chars[j]) { j += 1 }
                let run = String(chars[i..<j])
                if run == "两" || run == "俩", j < chars.count, "个杯次天周块元".contains(chars[j]) {
                    out += "2"
                } else if let v = cnInt(run) {
                    out += String(v)
                } else {
                    out += run
                }
                i = j
                // “三点五” 小数
                if i + 1 < chars.count && chars[i] == "点" && numeric.contains(chars[i + 1]) && "零〇一二三四五六七八九".contains(chars[i + 1]) {
                    var k = i + 1
                    var frac = ""
                    while k < chars.count, let d = digitMap[chars[k]] { frac += String(d); k += 1 }
                    let isClock = k < chars.count && "分".contains(chars[k])
                    if !isClock { out += "." + frac; i = k }
                }
            } else {
                out.append(c)
                i += 1
            }
        }
        return out
    }

    // MARK: 金额

    /// 在一段话里找金额（分）。优先：带 块/元/¥ 的数字 → “花了/付了”后面的数字 → 最后一个数字
    static func findAmount(_ s: String) -> Int? {
        let t = s.replacingOccurrences(of: "，", with: ",")
        // 1) ¥35.5 / 35.5元 / 35块5 / 3块8毛
        let currency = try! NSRegularExpression(pattern: "[¥￥]\\s*(\\d+(?:\\.\\d{1,2})?)|(\\d+(?:\\.\\d{1,2})?)\\s*(?:块钱|块|元|圆|rmb|RMB)(?:\\s*(\\d)\\s*(?:毛|角)?)?")
        if let m = currency.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) {
            var base: Double = 0
            if let r = Range(m.range(at: 1), in: t) { base = Double(t[r]) ?? 0 }
            if let r = Range(m.range(at: 2), in: t) { base = Double(t[r]) ?? 0 }
            if let r = Range(m.range(at: 3), in: t), let d = Double(t[r]) { base += d / 10 }
            if base > 0 { return Int((base * 100).rounded()) }
        }
        // 2) 花了/付了/消费 35
        let verb = try! NSRegularExpression(pattern: "(?:花了|花|付了|付|用了|消费|共|一共|总共|收到|收入|赚了|到账|进账|工资|报销|退款)\\s*(\\d+(?:\\.\\d{1,2})?)")
        if let m = verb.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
           let r = Range(m.range(at: 1), in: t), let v = Double(t[r]), v > 0 {
            return Int((v * 100).rounded())
        }
        // 3) 最后一个“不是时间/数量”的数字
        let any = try! NSRegularExpression(pattern: "(?<![\\d.])(\\d+(?:\\.\\d{1,2})?)(?![\\d.]|\\s*(?:点|号|日|月|年|分钟|分|小时|个小时|杯|次|天|周|公里|km|页|个|岁|楼|号线|:|：))")
        let ms = any.matches(in: t, range: NSRange(t.startIndex..., in: t))
        for m in ms.reversed() {
            if let r = Range(m.range(at: 1), in: t), let v = Double(t[r]), v > 0 {
                // 前面紧挨“周/星期/第”的不算
                let start = r.lowerBound
                if start > t.startIndex {
                    let prev = t[t.index(before: start)]
                    if "周第期".contains(prev) { continue }
                }
                return Int((v * 100).rounded())
            }
        }
        return nil
    }

    // MARK: 分类

    static let keywordMap: [(String, [String])] = [
        ("drink", ["奶茶", "咖啡", "拿铁", "美式", "瑞幸", "星巴克", "喜茶", "蜜雪", "茶百道", "古茗", "霸王茶姬", "一点点", "库迪", "manner", "Manner", "茶颜", "奈雪", "柠檬茶", "果茶", "饮料", "可乐"]),
        ("food", ["饭", "餐", "早餐", "午餐", "晚餐", "夜宵", "宵夜", "外卖", "美团", "饿了么", "肯德基", "KFC", "麦当劳", "汉堡", "火锅", "烧烤", "面", "粉", "饺子", "包子", "零食", "水果", "便利店", "食堂", "麻辣烫", "沙拉", "必胜客", "海底捞", "德克士", "吃"]),
        ("traffic", ["打车", "滴滴", "地铁", "公交", "高铁", "火车", "出租", "加油", "停车", "高德", "曹操", "T3", "哈啰", "单车", "共享", "过路费", "ETC", "交通"]),
        ("travel", ["机票", "酒店", "民宿", "携程", "飞猪", "去哪儿", "旅游", "旅行", "门票", "景区"]),
        ("shopping", ["淘宝", "天猫", "京东", "拼多多", "抖音商城", "买", "衣服", "鞋", "裤", "包", "数码", "耳机", "手机壳", "优衣库", "唯品会", "得物", "闲鱼", "网购", "快递"]),
        ("daily", ["超市", "日用", "纸巾", "洗衣", "牙膏", "洗发", "盒马", "山姆", "沃尔玛", "永辉", "朴朴", "叮咚", "物美", "生活用品"]),
        ("fun", ["电影", "游戏", "KTV", "演唱会", "演出", "剧本杀", "密室", "会员", "爱奇艺", "腾讯视频", "优酷", "B站", "网易云", "QQ音乐", "Steam", "switch", "充值"]),
        ("home", ["房租", "水费", "电费", "燃气", "物业", "宽带", "租金", "水电"]),
        ("phone", ["话费", "流量", "移动", "联通", "电信", "充话费"]),
        ("health", ["医院", "药", "挂号", "体检", "牙", "诊所", "医保"]),
        ("study", ["书", "课", "学费", "培训", "考试", "文具", "网课", "教材"]),
        ("gift", ["红包", "礼物", "份子", "请客", "人情", "送礼", "随礼"]),
        ("pet", ["猫", "狗", "宠物", "猫粮", "狗粮", "猫砂", "疫苗"]),
        ("beauty", ["口红", "面膜", "护肤", "化妆", "美甲", "理发", "剪头", "香水", "面霜"])
    ]
    static let incomeMap: [(String, [String])] = [
        ("salary", ["工资", "薪水", "发薪", "月薪"]),
        ("bonus", ["奖金", "年终奖", "提成", "绩效"]),
        ("parttime", ["兼职", "外快", "稿费", "接单", "副业"]),
        ("invest", ["理财", "基金", "股票", "利息", "分红", "收益"]),
        ("redpack", ["红包", "转账"]),
        ("refund", ["退款", "报销", "返现", "退"])
    ]

    static func category(for text: String, income: Bool) -> String {
        let map = income ? incomeMap : keywordMap
        // 取命中关键词最长的分类（"给猫买猫粮"：猫粮 > 买），一样长取靠前的
        var best: (cat: String, len: Int)? = nil
        for (cat, words) in map {
            for w in words where text.localizedCaseInsensitiveContains(w) {
                if best == nil || w.count > best!.len { best = (cat, w.count) }
            }
        }
        return best?.cat ?? (income ? "otherin" : "other")
    }

    // MARK: 日期

    static func parseDate(_ text: String, base: Date = Date()) -> (date: Date, hasTime: Bool, found: Bool) {
        let cal = Calendar.current
        var day = base.startOfDay
        var found = false
        let rel: [(String, Int)] = [("大后天", 3), ("后天", 2), ("明天", 1), ("明早", 1), ("明晚", 1), ("今天", 0), ("今早", 0), ("今晚", 0), ("昨天", -1), ("昨晚", -1), ("前天", -2)]
        for (w, n) in rel where text.contains(w) {
            day = cal.date(byAdding: .day, value: n, to: base.startOfDay) ?? day
            found = true
            break
        }
        // 周X / 星期X / 下周X
        let wk = try! NSRegularExpression(pattern: "(下下|下|这|本)?(?:周|星期|礼拜)([一二三四五六日天1-7])")
        if !found, let m = wk.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let r2 = Range(m.range(at: 2), in: text) {
            let map: [String: Int] = ["一": 2, "1": 2, "二": 3, "2": 3, "三": 4, "3": 4, "四": 5, "4": 5, "五": 6, "5": 6, "六": 7, "6": 7, "日": 1, "天": 1, "7": 1]
            let target = map[String(text[r2])] ?? 2
            var prefix = ""
            if let r1 = Range(m.range(at: 1), in: text) { prefix = String(text[r1]) }
            let todayW = cal.component(.weekday, from: base)
            // 以周一为一周开始
            func idx(_ w: Int) -> Int { (w + 5) % 7 }  // 周一=0 … 周日=6
            var diff = idx(target) - idx(todayW)
            if prefix == "下" { diff += 7 } else if prefix == "下下" { diff += 14 } else if diff < 0 { diff += 7 }
            day = cal.date(byAdding: .day, value: diff, to: base.startOfDay) ?? day
            found = true
        }
        // X月X日 / X号
        let md = try! NSRegularExpression(pattern: "(?:(\\d{4})[年\\-/])?(\\d{1,2})[月\\-/](\\d{1,2})[日号]?")
        if let m = md.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let rm = Range(m.range(at: 2), in: text), let rd = Range(m.range(at: 3), in: text),
           let mo = Int(text[rm]), let d = Int(text[rd]), (1...12).contains(mo), (1...31).contains(d) {
            var comps = cal.dateComponents([.year], from: base)
            if let ry = Range(m.range(at: 1), in: text), let y = Int(text[ry]) { comps.year = y }
            comps.month = mo
            comps.day = d
            if let dd = cal.date(from: comps) { day = dd; found = true }
        } else {
            let hao = try! NSRegularExpression(pattern: "(\\d{1,2})[号日](?!\\d|线)")
            if let m = hao.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let r = Range(m.range(at: 1), in: text), let d = Int(text[r]), (1...31).contains(d) {
                let nextMonth = text.contains("下个月") || text.contains("下月")
                var comps = cal.dateComponents([.year, .month], from: nextMonth ? base.addingMonths(1) : base)
                comps.day = d
                if let dd = cal.date(from: comps) { day = dd; found = true }
            }
        }
        // 时间：下午3点半 / 15:30 / 晚上8点
        var hasTime = false
        var hour = -1, minute = 0
        let hm = try! NSRegularExpression(pattern: "(\\d{1,2})[:：](\\d{2})")
        let dian = try! NSRegularExpression(pattern: "(\\d{1,2})\\s*点\\s*(半|(\\d{1,2})\\s*分?)?")
        if let m = hm.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let rh = Range(m.range(at: 1), in: text), let rmn = Range(m.range(at: 2), in: text) {
            hour = Int(text[rh]) ?? -1
            minute = Int(text[rmn]) ?? 0
        } else if let m = dian.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let rh = Range(m.range(at: 1), in: text) {
            hour = Int(text[rh]) ?? -1
            if let r2 = Range(m.range(at: 2), in: text), text[r2] == "半" { minute = 30 }
            if let r3 = Range(m.range(at: 3), in: text) { minute = Int(text[r3]) ?? 0 }
        }
        if hour >= 0 && hour <= 24 {
            let pm = ["下午", "晚上", "今晚", "明晚", "傍晚", "晚"].contains { text.contains($0) }
            if pm && hour < 12 { hour += 12 }
            if text.contains("中午") && hour < 6 { hour += 12 }
            day = cal.date(bySettingHour: min(hour, 23), minute: min(minute, 59), second: 0, of: day) ?? day
            hasTime = true
            found = true
        }
        if !hasTime && cal.isDate(day, inSameDayAs: base) { return (base, false, found) }
        if !hasTime { day = cal.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day }
        return (day, hasTime, found)
    }

    // MARK: 一句话 → 多条记录

    static let habitWords: [(String, String)] = [
        ("喝水", "drop.fill"), ("跑步", "figure.run"), ("运动", "figure.run"), ("健身", "dumbbell.fill"),
        ("读书", "book.fill"), ("阅读", "book.fill"), ("冥想", "leaf.fill"), ("早睡", "moon.fill"),
        ("早起", "sunrise.fill"), ("背单词", "character.book.closed.fill"), ("散步", "figure.walk"),
        ("瑜伽", "figure.mind.and.body"), ("护肤", "sparkles"), ("吃药", "pills.fill"), ("学习", "graduationcap.fill")
    ]

    static let habitAliases: [(String, String)] = [
        ("喝水", "喝.{0,5}水"), ("跑步", "跑.{0,4}(步|公里|km)|跑步"), ("阅读", "(读|看).{0,4}书|阅读"),
        ("运动", "运动|锻炼"), ("健身", "健身|撸铁|练腿|练胸"), ("背单词", "背.{0,3}单词"), ("早睡", "早睡"),
        ("早起", "早起"), ("冥想", "冥想"), ("散步", "散步|遛弯"), ("瑜伽", "瑜伽"), ("吃药", "吃.{0,2}药"), ("护肤", "护肤")
    ]

    static func matchHabit(_ c: String) -> (String, String)? {
        for (name, pattern) in habitAliases where c.range(of: pattern, options: .regularExpression) != nil {
            let sym = habitWords.first { $0.0 == name }?.1 ?? "checkmark.circle.fill"
            return (name, sym)
        }
        return habitWords.first { c.contains($0.0) }
    }

    static func splitClauses(_ text: String) -> [String] {
        var t = text
        for sep in ["然后", "还有", "另外", "以及", "再加上"] { t = t.replacingOccurrences(of: sep, with: "，") }
        let parts = t.components(separatedBy: CharacterSet(charactersIn: "，,。；;、！!？?\n"))
        var out: [String] = []
        for p in parts {
            let numCount = (try? NSRegularExpression(pattern: "\\d+").numberOfMatches(in: p, range: NSRange(p.startIndex..., in: p))) ?? 0
            let frags = numCount >= 2 ? p.split(whereSeparator: { $0 == " " || $0 == "\u{3000}" }).map(String.init) : [p.trimmingCharacters(in: .whitespaces)]
            for frag in frags {
                let hasCJK = frag.range(of: "\\p{Han}", options: .regularExpression) != nil
                let onlyAmount = frag.range(of: "^[¥￥]?\\d+(\\.\\d+)?(块钱|块|元)?$", options: .regularExpression) != nil
                if let last = out.last, (!hasCJK || onlyAmount) || last.range(of: "\\d", options: .regularExpression) == nil && frag.range(of: "^[¥￥]?\\d", options: .regularExpression) != nil {
                    out[out.count - 1] = last + frag
                } else {
                    out.append(frag)
                }
            }
        }
        return out.filter { !$0.isEmpty }
    }

    /// 语音识别常见的同音错字（“三十快”→“三十块”，“瑞星”→“瑞幸”…）
    static let asrFixes: [(String, String)] = [
        ("瑞星", "瑞幸"), ("瑞心", "瑞幸"), ("肯德鸡", "肯德基"), ("麦当老", "麦当劳"), ("饿了吗", "饿了么"), ("饿了嘛", "饿了么"),
        ("拿贴", "拿铁"), ("星巴哥", "星巴克"), ("蜜雪冰成", "蜜雪冰城"), ("美团外买", "美团外卖"), ("外买", "外卖"),
        ("到帐", "到账"), ("转帐", "转账"), ("记帐", "记账"), ("打的", "打车"), ("滴滴打的", "滴滴打车"),
        ("话废", "话费"), ("房祖", "房租"), ("工姿", "工资"), ("公资", "工资"), ("块前", "块钱"), ("快钱", "块钱")
    ]
    static func fixASR(_ s: String) -> String {
        var t = s
        for (a, b) in asrFixes { t = t.replacingOccurrences(of: a, with: b) }
        // 数字后面的“快/圆/原”其实是“块/元”
        t = t.replacingOccurrences(of: "([0-9一二三四五六七八九十两百千万])[快筷]", with: "$1块", options: .regularExpression)
        t = t.replacingOccurrences(of: "([0-9一二三四五六七八九十两百千万])[圆原园]", with: "$1元", options: .regularExpression)
        // “大车18” → “打车18”
        t = t.replacingOccurrences(of: "大车(?=[0-9一二三四五六七八九十两])", with: "打车", options: .regularExpression)
        return t
    }

    static func parse(_ raw: String, base: Date = Date()) -> [ParsedItem] {
        let text = normalizeNumbers(fixASR(raw))
        var items: [ParsedItem] = []
        var lastDate: (date: Date, hasTime: Bool, found: Bool)? = nil
        for clause in splitClauses(text) {
            let d = parseDate(clause, base: base)
            // 没说日期就沿用上一句的日期（“昨天午饭30，晚饭50”）
            let date = d.found ? d : (lastDate ?? d)
            if d.found { lastDate = d }
            if let item = parseClause(clause, date: date.date, hasTime: date.hasTime) { items.append(item) }
        }
        return items
    }

    private static func clean(_ s: String) -> String {
        var t = s
        let patterns = [
            "\\d+号线", "(下下|下|这|本|上)?个?(周|星期|礼拜)[一二三四五六日天1-7]", "(下|这|本|上)个?月",
            "(\\d{4}[年\\-/])?\\d{1,2}[月\\-/]\\d{1,2}[日号]?", "\\d{1,2}[号日](?!\\d)",
            "(上午|下午|晚上|中午|早上|傍晚|凌晨)?\\d{1,2}[:：]\\d{2}", "(上午|下午|晚上|中午|早上|傍晚|凌晨)?\\d{1,2}点(半|\\d{1,2}分?)?",
            "[¥￥]?\\d+(\\.\\d+)?\\s*(块钱|块|元|毛|角|杯|次|组|页|公里|km|分钟|个小时|小时)?\\d?"
        ]
        for p in patterns { t = t.replacingOccurrences(of: p, with: "", options: .regularExpression) }
        t = t.replacingOccurrences(of: "^(给|帮|替)[^买]{1,4}买", with: "买", options: .regularExpression)
        let junk = ["提醒我", "记得", "别忘了", "不要忘了", "帮我记", "记一下", "记一笔", "大后天", "后天", "明天", "今天", "昨天", "前天",
                    "今早", "今晚", "明早", "明晚", "昨晚", "花了", "付了", "用了", "消费了", "一共", "总共", "打卡", "待办", "倒数日", "倒数", "倒计时",
                    "上午", "下午", "晚上", "中午", "早上", "傍晚"]
        for j in junk { t = t.replacingOccurrences(of: j, with: "") }
        if t.hasPrefix("我") { t.removeFirst() }
        t = t.replacingOccurrences(of: "了", with: "")
        return t.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "的在去给坐要，,")))
    }

    static func parseClause(_ c: String, date: Date, hasTime: Bool) -> ParsedItem? {
        let amount = findAmount(c)

        // 倒数日
        if ["倒数", "倒计时", "纪念日", "生日", "还有几天", "考试那天", "放假"].contains(where: { c.contains($0) }) && amount == nil {
            var it = ParsedItem(kind: .countdown, title: clean(c), date: date)
            if it.title.isEmpty { it.title = "重要的日子" }
            return it
        }
        // 专注
        if ["专注", "番茄", "学习了", "工作了"].contains(where: { c.contains($0) }),
           let m = try? NSRegularExpression(pattern: "(\\d+)\\s*(分钟|小时|个小时)").firstMatch(in: c, range: NSRange(c.startIndex..., in: c)),
           let r = Range(m.range(at: 1), in: c), let v = Int(c[r]) {
            let isHour = Range(m.range(at: 2), in: c).map { c[$0].contains("时") } ?? false
            let label = c.contains("学习") ? "学习" : (c.contains("工作") ? "工作" : "专注")
            return ParsedItem(kind: .focus, title: label, date: date, minutes: isHour ? v * 60 : v)
        }
        // 打卡
        if amount == nil || c.contains("打卡") {
            if let hw = matchHabit(c),
               c.contains("打卡") || c.contains("了") || c.contains("完") || c.contains("喝") || c.contains("过") {
                var count = 1
                if let m = try? NSRegularExpression(pattern: "(\\d+)\\s*(杯|次|组)").firstMatch(in: c, range: NSRange(c.startIndex..., in: c)),
                   let r = Range(m.range(at: 1), in: c) { count = max(1, Int(c[r]) ?? 1) }
                return ParsedItem(kind: .habit, title: hw.0, date: date, count: count)
            }
        }
        // 收入
        let incomeHints = ["工资", "收入", "收到", "赚了", "赚", "奖金", "到账", "进账", "报销", "退款", "返现", "发了", "分红", "利息", "收益", "转给我", "红包收"]
        if let a = amount, incomeHints.contains(where: { c.contains($0) }) {
            var it = ParsedItem(kind: .income, cents: a, title: clean(c), date: date)
            it.category = category(for: c, income: true)
            if it.title.isEmpty { it.title = Cats.get(it.category).name }
            return it
        }
        // 待办：有时间词/提醒词，且没有金额
        let todoHints = ["提醒", "记得", "别忘", "待办", "要", "需要", "开会", "预约", "交", "截止", "约", "去", "买", "打电话", "回复", "联系", "取", "寄"]
        if amount == nil, todoHints.contains(where: { c.contains($0) }) || hasTime {
            var t = clean(c)
            if t.isEmpty { t = c }
            return ParsedItem(kind: .todo, title: t, date: date, hasTime: hasTime)
        }
        // 支出
        if let a = amount {
            var it = ParsedItem(kind: .expense, cents: a, title: clean(c), date: date)
            it.category = category(for: c, income: false)
            if it.title.isEmpty { it.title = Cats.get(it.category).name }
            return it
        }
        // 什么都不像：当待办
        let t = clean(c)
        if t.count >= 2 { return ParsedItem(kind: .todo, title: t, date: date, hasTime: hasTime) }
        return nil
    }
}
