import Foundation
import SwiftData

/// 把解析出来的记录存进对应的模块
enum Saver {
    @discardableResult
    static func save(_ items: [ParsedItem], ctx: ModelContext) -> (saved: Int, skipped: Int) {
        var saved = 0, skipped = 0
        var insertedMoney: [(Int, Bool, Date)] = []
        let existingFP: Set<String> = {
            let d = FetchDescriptor<Entry>(predicate: #Predicate { $0.fingerprint != "" })
            return Set(((try? ctx.fetch(d)) ?? []).map { $0.fingerprint })
        }()
        for it in items {
            switch it.kind {
            case .expense, .income:
                if !it.fingerprint.isEmpty && existingFP.contains(it.fingerprint) { skipped += 1; continue }
                if it.source == "screenshot" && isNearDuplicate(it, ctx: ctx, batch: insertedMoney) { skipped += 1; continue }
                insertedMoney.append((it.cents, it.kind == .income, it.date))
                let cat = Cats.get(it.category)
                let note = it.title == cat.name ? "" : it.title
                ctx.insert(Entry(cents: it.cents, isIncome: it.kind == .income, category: it.category,
                                 note: note, date: it.date, source: it.source, fingerprint: it.fingerprint))
            case .todo:
                let due: Date? = (it.hasTime || !Calendar.current.isDateInToday(it.date)) ? it.date : nil
                ctx.insert(TodoItem(title: it.title, due: due))
            case .habit:
                let habit = findOrCreateHabit(it.title, ctx: ctx)
                let day = it.date.startOfDay
                let hid = habit.id
                let d = FetchDescriptor<HabitLog>(predicate: #Predicate { $0.habitID == hid && $0.day == day })
                if let log = (try? ctx.fetch(d))?.first {
                    log.count += it.count
                } else {
                    ctx.insert(HabitLog(habitID: hid, day: day, count: it.count))
                }
            case .focus:
                ctx.insert(FocusSession(start: it.date, minutes: max(1, it.minutes), label: it.title.isEmpty ? "专注" : it.title))
            case .countdown:
                ctx.insert(Countdown(title: it.title, date: it.date.startOfDay))
            case .food:
                let meal = it.meal.isEmpty ? Meal.guess(it.date).rawValue : it.meal
                ctx.insert(FoodLog(name: it.title.isEmpty ? "食物" : it.title, kcal: max(0, it.kcal), grams: it.grams,
                                   protein: it.protein, fat: it.fat, carb: it.carb, meal: meal, date: it.date,
                                   source: it.source))
            }
            saved += 1
        }
        try? ctx.save()
        return (saved, skipped)
    }

    /// 截图记的这笔，是不是之前已经记过了（截过别的页面、或者先用语音记了）
    static func isNearDuplicate(_ it: ParsedItem, ctx: ModelContext, batch: [(Int, Bool, Date)]) -> Bool {
        let income = it.kind == .income
        if batch.contains(where: { $0.0 == it.cents && $0.1 == income && abs($0.2.timeIntervalSince(it.date)) < 600 }) { return true }
        guard it.hasTime else { return false }
        let c = it.cents
        let lo = it.date.addingTimeInterval(-3 * 3600), hi = it.date.addingTimeInterval(3 * 3600)
        let d = FetchDescriptor<Entry>(predicate: #Predicate { $0.cents == c && $0.date >= lo && $0.date <= hi })
        let near = ((try? ctx.fetch(d)) ?? []).filter { $0.isIncome == income }
        return near.contains { e in
            let gap = abs(e.date.timeIntervalSince(it.date))
            // 截图对截图：10 分钟内同金额；截图对语音/手记：3 小时内同金额
            return e.source == "screenshot" ? gap < 600 : gap < 3 * 3600
        }
    }

    static func findOrCreateHabit(_ name: String, ctx: ModelContext) -> Habit {
        let all = (try? ctx.fetch(FetchDescriptor<Habit>())) ?? []
        if let h = all.first(where: { $0.name == name || name.contains($0.name) || $0.name.contains(name) }) { return h }
        let symbol = SmartParser.habitWords.first { name.contains($0.0) }?.1 ?? "checkmark.circle.fill"
        let h = Habit(name: name.isEmpty ? "打卡" : name, symbol: symbol, colorIndex: all.count, order: all.count)
        ctx.insert(h)
        return h
    }

    /// 第一次打开时放几个常用习惯
    static func seedHabitsIfNeeded(ctx: ModelContext) {
        let key = "seededHabits"
        if UserDefaults.standard.bool(forKey: key) { return }
        UserDefaults.standard.set(true, forKey: key)
        let defaults: [(String, String)] = [("喝水", "drop.fill"), ("运动", "figure.run"), ("阅读", "book.fill"), ("早睡", "moon.fill")]
        for (i, d) in defaults.enumerated() {
            ctx.insert(Habit(name: d.0, symbol: d.1, colorIndex: i, order: i))
        }
        try? ctx.save()
    }
}
