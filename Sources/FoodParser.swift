import Foundation

// MARK: - 一句话 → 吃了什么、多少热量（本地食物库，离线、马上出结果）

enum FoodParser {

    static let eatPattern = "吃|喝了|喝掉|喝个|喝一|早餐|早饭|午饭|午餐|中饭|晚饭|晚餐|夜宵|宵夜|加餐|零食|下午茶|大卡|千卡|卡路里|kcal"
    static func hasEatIntent(_ c: String) -> Bool { c.range(of: eatPattern, options: [.regularExpression, .caseInsensitive]) != nil }

    private static let mealHour: [Meal: Int] = [.breakfast: 8, .lunch: 12, .dinner: 18, .snack: 15]

    /// 单位：长的在前
    static var unitNames: [String] {
        var s = Set(FoodDB.genericUnits.keys)
        for f in FoodDB.all { for u in f.units { s.insert(u.name) } }
        for u in ["克", "g", "G", "毫升", "ml", "ML", "斤", "两", "千克", "kg", "公斤", "升"] { s.insert(u) }
        return s.sorted { $0.count > $1.count }
    }

    /// “二两米饭”“3两面” → 按克算（一两 = 50 克）
    static func preprocess(_ raw: String) -> String {
        var t = SmartParser.fixASR(raw)
        let re = try! NSRegularExpression(pattern: "([0-9]+(?:\\.[0-9]+)?|[一二三四五六七八九十半])两(?![个杯碗次天周块元份盘瓶罐])")
        let ns = t as NSString
        var out = t
        for m in re.matches(in: t, range: NSRange(location: 0, length: ns.length)).reversed() {
            let n = ns.substring(with: m.range(at: 1))
            let v: Double = n == "半" ? 0.5 : (Double(n) ?? Double(SmartParser.cnInt(n) ?? 1))
            out = (out as NSString).replacingCharacters(in: m.range, with: "\(Int(v * 50))克")
        }
        t = SmartParser.normalizeNumbers(out)
        t = t.replacingOccurrences(of: "一半", with: "半")
        // “汉堡 520 大卡”：热量数字贴回前面的食物，免得被空格拆成两句
        t = t.replacingOccurrences(of: "\\s*(\\d+)\\s*(大卡|千卡|kcal|KCAL|Kcal|卡路里)", with: "$1$2", options: .regularExpression)
        return t
    }

    /// 热量页里说的话：没说“吃”也都当食物 / 运动
    static func parse(_ raw: String, base: Date = Date()) -> [ParsedItem] {
        let text = preprocess(raw)
        var items: [ParsedItem] = []
        var meal: Meal? = nil
        var lastDate: (date: Date, hasTime: Bool, found: Bool)? = nil
        for clause in SmartParser.splitClauses(text) {
            let d0 = SmartParser.parseDate(clause, base: base)
            let d = d0.found ? d0 : (lastDate ?? d0)
            if d0.found { lastDate = d0 }
            if let m = Meal.from(text: clause) { meal = m }
            items += parseClause(clause, date: d.date, hasTime: d.hasTime, meal: meal, allowUnknown: true)
        }
        return items
    }

    /// 一个分句里的食物（可能好几样：“两个包子一杯豆浆”）
    static func parseClause(_ c: String, date: Date, hasTime: Bool, meal: Meal?, allowUnknown: Bool) -> [ParsedItem] {
        if let ex = Exercise.parse(c, weightKg: CalorieProfile.weightKg) {
            var it = ParsedItem(kind: .food, title: "\(ex.name) \(ex.minutes)分钟", date: date, hasTime: hasTime)
            it.kcal = ex.kcal
            it.meal = Meal.exercise.rawValue
            return [it]
        }
        let m = meal ?? Meal.from(text: c) ?? Meal.guess(hasTime ? date : Date())
        var when = date
        if !hasTime, let h = mealHour[m] {
            when = Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: date) ?? date
        }
        let explicit = explicitKcal(c)
        var foods = matchFoods(c).map { hit -> ParsedItem in
            var it = ParsedItem(kind: .food, title: hit.food.name, date: when, hasTime: true)
            it.grams = hit.grams
            it.kcal = hit.food.kcal(grams: hit.grams)
            let mac = hit.food.macros(grams: hit.grams)
            it.protein = mac.0; it.fat = mac.1; it.carb = mac.2
            it.meal = m.rawValue
            return it
        }
        if let k = explicit, foods.count == 1 { foods[0].kcal = k }
        if foods.isEmpty && allowUnknown {
            let name = cleanName(c)
            guard name.count >= 1 else { return [] }
            var it = ParsedItem(kind: .food, title: name, date: when, hasTime: true)
            it.kcal = explicit ?? 0
            it.meal = m.rawValue
            it.needsCheck = explicit == nil
            return [it]
        }
        return foods
    }

    struct Hit { let food: Food; let grams: Double; let range: Range<String.Index> }

    static func matchFoods(_ clause: String) -> [Hit] {
        // 先去掉“早餐”“午饭”这种词，免得“饭”被当成米饭
        var c = clause
        for w in ["早餐", "早饭", "早点", "午饭", "午餐", "中饭", "晚饭", "晚餐", "夜宵", "宵夜", "下午茶", "吃饭", "饭后", "饭前"] {
            c = c.replacingOccurrences(of: w, with: String(repeating: "＿", count: w.count))
        }
        // 钱不是份量：“牛肉面25块”“¥18”“19.9元”
        c = c.replacingOccurrences(of: "[¥￥]\\s*\\d+(?:\\.\\d+)?|\\d+(?:\\.\\d+)?\\s*(?:块钱|元)|\\d+(?:\\.\\d+)?\\s*块(?![\\p{Han}])", with: "＿", options: .regularExpression)
        var taken: [Range<String.Index>] = []
        var found: [(Range<String.Index>, Food)] = []
        for (key, food) in FoodDB.keys {
            var from = c.startIndex
            while from < c.endIndex, let r = c.range(of: key, range: from..<c.endIndex) {
                if !taken.contains(where: { $0.overlaps(r) }) {
                    taken.append(r)
                    found.append((r, food))
                }
                from = r.upperBound
            }
        }
        found.sort { $0.0.lowerBound < $1.0.lowerBound }
        var hits: [Hit] = []
        var prevEnd = c.startIndex
        for (i, (r, food)) in found.enumerated() {
            let before = String(c[prevEnd..<r.lowerBound])
            let nextStart = i + 1 < found.count ? found[i + 1].0.lowerBound : c.endIndex
            let after = String(c[r.upperBound..<nextStart])
            let g = grams(for: food, before: before, after: after)
            hits.append(Hit(food: food, grams: g, range: r))
            prevEnd = r.upperBound
        }
        return hits
    }

    /// 份量：前面的“2碗”“半个”“一大杯”，或后面的“200克”“一个”
    static func grams(for food: Food, before: String, after: String) -> Double {
        let units = unitNames.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        let pre = try! NSRegularExpression(pattern: "(\\d+(?:\\.\\d+)?|半)?\\s*(大|小|中)?\\s*(\(units))?\\s*的?\\s*$")
        let post = try! NSRegularExpression(pattern: "^\\s*(\\d+(?:\\.\\d+)?|半)\\s*(大|小|中)?\\s*(\(units))")
        func read(_ s: String, _ re: NSRegularExpression) -> (Double?, String?, String?)? {
            let ns = s as NSString
            guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
            func g(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i)) }
            let q = g(1).map { $0 == "半" ? 0.5 : (Double($0) ?? 1) }
            if q == nil && g(3) == nil { return nil }
            return (q, g(2), g(3))
        }
        let r = read(before, pre) ?? read(after, post)
        let qty = r?.0 ?? 1
        let size = r?.1
        guard let unit = r?.2 else { return qty * food.defaultUnit.grams }
        switch unit.lowercased() {
        case "克", "g", "毫升", "ml": return qty
        case "斤": return qty * 500
        case "两": return qty * 50
        case "千克", "kg", "公斤", "升": return qty * 1000
        default: break
        }
        if let s = size, let u = food.unit(s + unit) { return qty * u.grams }
        var base = food.unit(unit)?.grams ?? food.defaultUnit.grams
        if food.unit(unit) == nil, let gen = FoodDB.genericUnits[unit], food.units.isEmpty { base = gen }
        if let s = size { base *= (s == "大" ? 1.35 : (s == "小" ? 0.7 : 1)) }
        return qty * base
    }

    static func explicitKcal(_ c: String) -> Int? {
        guard let m = try? NSRegularExpression(pattern: "(\\d+)\\s*(?:大卡|千卡|kcal|卡路里|卡)", options: .caseInsensitive)
            .firstMatch(in: c, range: NSRange(c.startIndex..., in: c)),
              let r = Range(m.range(at: 1), in: c) else { return nil }
        return Int(c[r])
    }

    static func cleanName(_ c: String) -> String {
        var t = c
        let junk = ["早餐", "早饭", "午饭", "午餐", "中饭", "晚饭", "晚餐", "夜宵", "宵夜", "加餐", "零食", "下午茶", "今天", "昨天", "今早", "今晚",
                    "早上", "中午", "晚上", "吃了", "喝了", "吃", "喝", "了", "我", "一共", "大概", "帮我", "记一下", "热量"]
        t = t.replacingOccurrences(of: "\\d+\\s*(大卡|千卡|kcal|卡路里|卡)", with: "", options: [.regularExpression, .caseInsensitive])
        for j in junk { t = t.replacingOccurrences(of: j, with: "") }
        t = t.replacingOccurrences(of: "^\\s*(\\d+(\\.\\d+)?|半)?\\s*(个|碗|杯|份|盘|块|片|根|瓶|罐|盒|包|袋)", with: "", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "的，,。")))
    }
}

// MARK: - 全局“一句话”：记账、待办、打卡、热量一起认

enum Recognizer {
    /// “午饭35”“奶茶18块”是钱；“2碗米饭”“520大卡”“30分钟”不是
    static func looksLikeMoney(_ c: String) -> Bool {
        if c.range(of: "[¥￥]|\\d\\s*(块|元)", options: .regularExpression) != nil { return true }
        let units = (FoodParser.unitNames + ["大卡", "千卡", "卡", "kcal", "分钟", "分", "小时", "公里", "km", "步", "次", "点", "号", "日", "月", "年", "岁", "天", "周", "人"])
            .map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        return c.range(of: "(?<![\\d.])\\d+(\\.\\d+)?(?![\\d.]|\\s*(\(units)))", options: .regularExpression) != nil
    }

    static func parse(_ raw: String, base: Date = Date()) -> [ParsedItem] {
        let text = FoodParser.preprocess(raw)
        var items: [ParsedItem] = []
        var lastDate: (date: Date, hasTime: Bool, found: Bool)? = nil
        var meal: Meal? = nil
        for clause in SmartParser.splitClauses(text) {
            let d0 = SmartParser.parseDate(clause, base: base)
            let d = d0.found ? d0 : (lastDate ?? d0)
            if d0.found { lastDate = d0 }
            if let m = Meal.from(text: clause) { meal = m }
            let money = looksLikeMoney(clause)
            let eat = FoodParser.hasEatIntent(clause)
            let isHabit = SmartParser.matchHabit(clause) != nil
            // “早餐吃了两个包子一杯豆浆”“下午一杯奶茶”：只记热量（“买奶茶”“提醒我…”还是待办）
            let todoHint = clause.range(of: "提醒|记得|别忘|待办|要|需要|买|预约|开会|去|交|约", options: .regularExpression) != nil
            if !money && !isHabit && (eat || (!todoHint && !FoodParser.matchFoods(clause).isEmpty)) {
                let foods = FoodParser.parseClause(clause, date: d.date, hasTime: d.hasTime, meal: meal, allowUnknown: true)
                if !foods.isEmpty { items += foods; continue }
            }
            let plain = SmartParser.parseClause(clause, date: d.date, hasTime: d.hasTime)
            if let b = plain { items.append(b) }
            guard CalorieProfile.enabled else { continue }
            // “午饭吃了牛肉面 25 块”：记一笔钱，同时记热量
            if money && eat {
                items += FoodParser.parseClause(clause, date: d.date, hasTime: d.hasTime, meal: meal, allowUnknown: false)
            }
            // “跑步 30 分钟”：打卡，同时算消耗
            if let ex = Exercise.parse(clause, weightKg: CalorieProfile.weightKg) {
                var it = ParsedItem(kind: .food, title: "\(ex.name) \(ex.minutes)分钟", date: d.date, hasTime: d.hasTime)
                it.kcal = ex.kcal
                it.meal = Meal.exercise.rawValue
                items.append(it)
            }
        }
        return items
    }
}
