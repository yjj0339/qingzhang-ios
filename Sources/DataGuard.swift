import Foundation
import SwiftData

/// 账本保护：升级前先把数据库原样复制一份；数据库打不开时绝不悄悄换成空账本，而是用旧格式读出来自动搬回
enum StoreGuard {
    static let fm = FileManager.default

    static var protectFolder: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("数据保护", isDirectory: true)
    }
    /// 原数据库实在打不开时，新账本放这里（旧文件原样留着）
    static var fallbackURL: URL {
        let dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("qingzhang-recovered.store")
    }
    static var currentVersion: String {
        let s = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(s)(\(b))"
    }
    static var stamp: String { Fmt.make("yyyyMMdd-HHmmss").string(from: Date()) }

    /// 最近一次打开数据库出的问题（给「我的」页面显示）
    static var lastProblem: String? {
        get { UserDefaults.standard.string(forKey: "storeProblem") }
        set { UserDefaults.standard.set(newValue, forKey: "storeProblem") }
    }
    static var usingFallback: Bool {
        get { UserDefaults.standard.bool(forKey: "storeUsingFallback") }
        set { UserDefaults.standard.set(newValue, forKey: "storeUsingFallback") }
    }

    /// 打开数据库。顺序：正常打开 → 失败就把文件复制保护起来 → 用老版本格式读出来 → 搬进新账本
    static func open(schema: Schema) -> ModelContainer {
        let config = ModelConfiguration(schema: schema)
        let url = config.url
        if !usingFallback { protectBeforeUpgrade(url) }
        if !usingFallback, let c = try? ModelContainer(for: schema, configurations: config) { return c }
        if usingFallback, let c = try? ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: fallbackURL)) {
            return c
        }
        // 打不开：先原样保存，再想办法读出来
        copyStore(url, into: "打不开-\(stamp)")
        lastProblem = "原数据库打不开，已原样保存到「数据保护」，并自动搬回了能读出的记录"
        var rescued: Backup.File? = nil
        for old in legacySchemas {
            let cfg = ModelConfiguration(schema: old, url: url, allowsSave: false)
            if let c = try? ModelContainer(for: old, configurations: cfg) {
                rescued = Backup.snapshot(ModelContext(c), includeNew: false)
                break
            }
        }
        if let r = rescued, let data = Backup.encode(r) {
            try? fm.createDirectory(at: protectFolder, withIntermediateDirectories: true)
            try? data.write(to: protectFolder.appendingPathComponent("找回-\(stamp).json"), options: .atomic)
        }
        if let c = try? ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: fallbackURL)) {
            usingFallback = true
            if let r = rescued { _ = Backup.restore(r, into: ModelContext(c)) }
            return c
        }
        lastProblem = "数据库打不开，这次只能临时用（关掉 App 后新记的会丢）。旧数据已原样保存在「数据保护」"
        return try! ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }

    /// 以前版本的表结构（3.1 及以前没有热量、体重）
    static var legacySchemas: [Schema] {
        [Schema([Entry.self, TodoItem.self, Habit.self, HabitLog.self, FocusSession.self, Countdown.self])]
    }

    /// 版本变了（覆盖安装了新版）：打开前把数据库文件原样复制一份
    static func protectBeforeUpgrade(_ url: URL) {
        let last = UserDefaults.standard.string(forKey: "lastLaunchVersion")
        UserDefaults.standard.set(currentVersion, forKey: "lastLaunchVersion")
        guard last != currentVersion, fm.fileExists(atPath: url.path) else { return }
        copyStore(url, into: "升级前-\(last ?? "旧版")-\(stamp)")
    }

    static func copyStore(_ url: URL, into name: String) {
        guard fm.fileExists(atPath: url.path) else { return }
        let dir = protectFolder.appendingPathComponent(name, isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        for suffix in ["", "-shm", "-wal"] {
            let src = URL(fileURLWithPath: url.path + suffix)
            if fm.fileExists(atPath: src.path) {
                try? fm.copyItem(at: src, to: dir.appendingPathComponent(src.lastPathComponent))
            }
        }
        // 只留最近 6 份
        let all = ((try? fm.contentsOfDirectory(at: protectFolder, includingPropertiesForKeys: [.creationDateKey])) ?? [])
            .filter { $0.hasDirectoryPath }
            .sorted { ($0.lastPathComponent.suffix(15)) > ($1.lastPathComponent.suffix(15)) }
        for old in all.dropFirst(6) { try? fm.removeItem(at: old) }
    }

    /// 能用来找回的备份：自动备份 + 数据保护里的 json，新的在前
    struct Item: Identifiable {
        var id: URL { url }
        let url: URL
        let date: Date
        let entries: Int
        let total: Int
        let label: String
    }
    static func backups() -> [Item] {
        var out: [Item] = []
        for (dir, label) in [(Backup.autoFolder, "自动备份"), (protectFolder, "数据保护")] {
            let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            for u in files where u.pathExtension == "json" {
                guard let d = try? Data(contentsOf: u), let f = Backup.decode(d) else { continue }
                let total = f.entries.count + f.todos.count + f.logs.count + f.focus.count + f.countdowns.count + (f.foods?.count ?? 0)
                out.append(Item(url: u, date: f.exportedAt, entries: f.entries.count, total: total, label: label))
            }
        }
        return out.sorted { $0.date > $1.date }
    }
}
