import Foundation
import SwiftData

/// 备份 / 恢复：所有数据导出成一个 JSON 文件；每天自动在“文件 App → 我的 iPhone → 晴账”里留一份
enum Backup {

    struct E: Codable { var id: UUID; var cents: Int; var isIncome: Bool; var category: String; var note: String; var date: Date; var createdAt: Date; var source: String; var fingerprint: String }
    struct T: Codable { var id: UUID; var title: String; var due: Date?; var done: Bool; var doneAt: Date?; var createdAt: Date }
    struct H: Codable { var id: UUID; var name: String; var symbol: String; var colorIndex: Int; var order: Int; var createdAt: Date }
    struct L: Codable { var habitID: UUID; var day: Date; var count: Int }
    struct F: Codable { var start: Date; var minutes: Int; var label: String }
    struct C: Codable { var id: UUID; var title: String; var date: Date; var symbol: String; var createdAt: Date }
    struct FD: Codable { var id: UUID; var name: String; var kcal: Int; var grams: Double; var protein: Double; var fat: Double; var carb: Double; var meal: String; var date: Date; var source: String }
    struct W: Codable { var day: Date; var kg: Double }

    struct File: Codable {
        var app = "晴账"
        var version = 1
        var exportedAt = Date()
        var entries: [E] = []
        var todos: [T] = []
        var habits: [H] = []
        var logs: [L] = []
        var focus: [F] = []
        var countdowns: [C] = []
        var foods: [FD]? = nil
        var weights: [W]? = nil
        var memory: [String: String] = [:]
        var budget: Int = 0
    }

    /// includeNew = false：读老版本数据库时用（那时还没有热量、体重这两张表）
    static func snapshot(_ ctx: ModelContext, includeNew: Bool = true) -> File {
        var f = File()
        f.entries = ((try? ctx.fetch(FetchDescriptor<Entry>())) ?? []).map {
            E(id: $0.id, cents: $0.cents, isIncome: $0.isIncome, category: $0.category, note: $0.note, date: $0.date,
              createdAt: $0.createdAt, source: $0.source, fingerprint: $0.fingerprint)
        }
        f.todos = ((try? ctx.fetch(FetchDescriptor<TodoItem>())) ?? []).map {
            T(id: $0.id, title: $0.title, due: $0.due, done: $0.done, doneAt: $0.doneAt, createdAt: $0.createdAt)
        }
        f.habits = ((try? ctx.fetch(FetchDescriptor<Habit>())) ?? []).map {
            H(id: $0.id, name: $0.name, symbol: $0.symbol, colorIndex: $0.colorIndex, order: $0.order, createdAt: $0.createdAt)
        }
        f.logs = ((try? ctx.fetch(FetchDescriptor<HabitLog>())) ?? []).map { L(habitID: $0.habitID, day: $0.day, count: $0.count) }
        f.focus = ((try? ctx.fetch(FetchDescriptor<FocusSession>())) ?? []).map { F(start: $0.start, minutes: $0.minutes, label: $0.label) }
        f.countdowns = ((try? ctx.fetch(FetchDescriptor<Countdown>())) ?? []).map {
            C(id: $0.id, title: $0.title, date: $0.date, symbol: $0.symbol, createdAt: $0.createdAt)
        }
        if includeNew {
            f.foods = ((try? ctx.fetch(FetchDescriptor<FoodLog>())) ?? []).map {
                FD(id: $0.id, name: $0.name, kcal: $0.kcal, grams: $0.grams, protein: $0.protein, fat: $0.fat, carb: $0.carb, meal: $0.meal, date: $0.date, source: $0.source)
            }
            f.weights = ((try? ctx.fetch(FetchDescriptor<WeightLog>())) ?? []).map { W(day: $0.day, kg: $0.kg) }
        }
        f.memory = MerchantMemory.all
        f.budget = UserDefaults.standard.integer(forKey: "budgetYuan")
        return f
    }

    static func encode(_ f: File) -> Data? {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return try? enc.encode(f)
    }

    static func decode(_ d: Data) -> File? {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(File.self, from: d)
    }

    /// 导出到临时文件，给分享面板用
    static func exportFile(_ ctx: ModelContext) -> URL? {
        guard let data = encode(snapshot(ctx)) else { return nil }
        let name = "晴账备份-\(Fmt.make("yyyyMMdd-HHmm").string(from: Date())).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do { try data.write(to: url, options: .atomic); return url } catch { return nil }
    }

    /// 合并恢复：已经有的（同一个 id）跳过，不会重复
    @discardableResult
    static func restore(_ f: File, into ctx: ModelContext) -> Int {
        var added = 0
        let haveE = Set(((try? ctx.fetch(FetchDescriptor<Entry>())) ?? []).map { $0.id })
        for e in f.entries where !haveE.contains(e.id) {
            let x = Entry(cents: e.cents, isIncome: e.isIncome, category: e.category, note: e.note, date: e.date, source: e.source, fingerprint: e.fingerprint)
            x.id = e.id; x.createdAt = e.createdAt
            ctx.insert(x); added += 1
        }
        let haveT = Set(((try? ctx.fetch(FetchDescriptor<TodoItem>())) ?? []).map { $0.id })
        for t in f.todos where !haveT.contains(t.id) {
            let x = TodoItem(title: t.title, due: t.due)
            x.id = t.id; x.done = t.done; x.doneAt = t.doneAt; x.createdAt = t.createdAt
            ctx.insert(x); added += 1
        }
        let existingHabits = (try? ctx.fetch(FetchDescriptor<Habit>())) ?? []
        var habitMap: [UUID: UUID] = [:]     // 备份里的习惯 id → 手机上的习惯 id（同名合并）
        for h in f.habits {
            if let same = existingHabits.first(where: { $0.id == h.id || $0.name == h.name }) {
                habitMap[h.id] = same.id
            } else {
                let x = Habit(name: h.name, symbol: h.symbol, colorIndex: h.colorIndex, order: h.order)
                x.id = h.id; x.createdAt = h.createdAt
                ctx.insert(x); habitMap[h.id] = h.id; added += 1
            }
        }
        let haveL = Set(((try? ctx.fetch(FetchDescriptor<HabitLog>())) ?? []).map { "\($0.habitID)|\($0.day.timeIntervalSince1970)" })
        for l in f.logs {
            let hid = habitMap[l.habitID] ?? l.habitID
            if haveL.contains("\(hid)|\(l.day.timeIntervalSince1970)") { continue }
            ctx.insert(HabitLog(habitID: hid, day: l.day, count: l.count)); added += 1
        }
        let haveF = Set(((try? ctx.fetch(FetchDescriptor<FocusSession>())) ?? []).map { $0.start.timeIntervalSince1970 })
        for s in f.focus where !haveF.contains(s.start.timeIntervalSince1970) {
            ctx.insert(FocusSession(start: s.start, minutes: s.minutes, label: s.label)); added += 1
        }
        let haveC = Set(((try? ctx.fetch(FetchDescriptor<Countdown>())) ?? []).map { $0.id })
        for c in f.countdowns where !haveC.contains(c.id) {
            let x = Countdown(title: c.title, date: c.date, symbol: c.symbol)
            x.id = c.id; x.createdAt = c.createdAt
            ctx.insert(x); added += 1
        }
        let haveFD = Set(((try? ctx.fetch(FetchDescriptor<FoodLog>())) ?? []).map { $0.id })
        for x in f.foods ?? [] where !haveFD.contains(x.id) {
            let l = FoodLog(name: x.name, kcal: x.kcal, grams: x.grams, protein: x.protein, fat: x.fat, carb: x.carb, meal: x.meal, date: x.date, source: x.source)
            l.id = x.id
            ctx.insert(l); added += 1
        }
        let haveW = Set(((try? ctx.fetch(FetchDescriptor<WeightLog>())) ?? []).map { $0.day.timeIntervalSince1970 })
        for w in f.weights ?? [] where !haveW.contains(w.day.timeIntervalSince1970) {
            ctx.insert(WeightLog(day: w.day, kg: w.kg)); added += 1
        }
        var mem = MerchantMemory.all
        for (k, v) in f.memory where mem[k] == nil { mem[k] = v }
        MerchantMemory.replaceAll(mem)
        if UserDefaults.standard.integer(forKey: "budgetYuan") == 0 && f.budget > 0 {
            UserDefaults.standard.set(f.budget, forKey: "budgetYuan")
        }
        try? ctx.save()
        return added
    }

    // MARK: 自动备份（文件 App 里能看到）

    static var autoFolder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("自动备份", isDirectory: true)
    }

    /// 每天最多一份，保留最近 14 天
    static func autoBackupIfNeeded(_ ctx: ModelContext) {
        if Launch.demo { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: autoFolder, withIntermediateDirectories: true)
        let today = Fmt.make("yyyy-MM-dd").string(from: Date())
        let url = autoFolder.appendingPathComponent("晴账-\(today).json")
        let f = snapshot(ctx)
        if f.entries.isEmpty && f.todos.isEmpty && f.logs.isEmpty && f.focus.isEmpty && f.countdowns.isEmpty { return }
        // 今天已经有一份、而且记录比现在多（比如账本刚出过问题）：留着旧的，不覆盖
        if let d = try? Data(contentsOf: url), let old = decode(d), old.entries.count > f.entries.count {
            let alt = autoFolder.appendingPathComponent("晴账-\(today)-b.json")
            if let data = encode(f) { try? data.write(to: alt, options: .atomic) }
            return
        }
        if let data = encode(f) { try? data.write(to: url, options: .atomic) }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "lastAutoBackup")
        let files = ((try? fm.contentsOfDirectory(at: autoFolder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for old in files.dropFirst(14) { try? fm.removeItem(at: old) }
    }

    static var lastAutoBackup: Date? {
        let t = UserDefaults.standard.double(forKey: "lastAutoBackup")
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }
}
