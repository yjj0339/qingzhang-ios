import AppIntents
import SwiftData
import UIKit

/// App 和快捷指令共用同一个数据库
enum SharedStore {
    static let container: ModelContainer = {
        let schema = Schema(allModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: Launch.demo)
        if let c = try? ModelContainer(for: schema, configurations: config) { return c }
        return try! ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }()
}

/// 快捷指令：「截屏」→「晴账截图记账」。配合 设置→辅助功能→触控→轻点背面，敲两下手机背面就记好账
struct ScreenshotBillIntent: AppIntent {
    static var title: LocalizedStringResource = "截图记账"
    static var description = IntentDescription("识别微信、支付宝等支付截图，自动记一笔账")

    @Parameter(title: "截图")
    var image: IntentFile

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let ui = UIImage(data: image.data) else {
            return .result(dialog: "没有读到图片")
        }
        let items = await BillScanner.scan(ui).filter { $0.kind == .expense || $0.kind == .income }
        if items.isEmpty {
            return .result(dialog: "这张截图里没找到支付金额")
        }
        let tagged = items.map { var x = $0; x.source = "shortcut"; return x }
        let r = Saver.save(tagged, ctx: SharedStore.container.mainContext)
        if r.saved == 0 {
            return .result(dialog: "这笔已经记过了")
        }
        let first = tagged[0]
        let what = first.title.isEmpty ? Cats.get(first.category).name : first.title
        let total = tagged.reduce(0) { $0 + $1.cents }
        let msg = r.saved == 1 ? "已记账：\(what) ¥\(Money.str(first.cents))（\(Cats.get(first.category).name)）"
                               : "已记账 \(r.saved) 笔，共 ¥\(Money.str(total))"
        return .result(dialog: IntentDialog(stringLiteral: msg))
    }
}

/// 快捷指令 / Siri：「用晴账记一笔」→ 说一句话
struct QuickNoteIntent: AppIntent {
    static var title: LocalizedStringResource = "晴账记一笔"
    static var description = IntentDescription("一句话记账、加待办、打卡")

    @Parameter(title: "内容", requestValueDialog: "要记什么？")
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        var items = SmartParser.parse(text)
        if AI.available, let r = await AI.parse(text, allowLocal: false) { items = r }
        if items.isEmpty { return .result(dialog: "没听懂，换个说法试试") }
        let tagged = items.map { var x = $0; x.source = "shortcut"; return x }
        let r = Saver.save(tagged, ctx: SharedStore.container.mainContext)
        let desc = tagged.prefix(3).map { it -> String in
            switch it.kind {
            case .expense: return "\(it.title) ¥\(Money.str(it.cents))"
            case .income: return "收入 ¥\(Money.str(it.cents))"
            default: return "\(it.kind.label)：\(it.title)"
            }
        }.joined(separator: "，")
        return .result(dialog: IntentDialog(stringLiteral: "好的，记了 \(r.saved) 条：\(desc)"))
    }
}

struct QingZhangShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ScreenshotBillIntent(),
                    phrases: ["用\(.applicationName)截图记账", "\(.applicationName)截图记账"],
                    shortTitle: "截图记账",
                    systemImageName: "camera.viewfinder")
        AppShortcut(intent: QuickNoteIntent(),
                    phrases: ["用\(.applicationName)记一笔", "\(.applicationName)记一笔"],
                    shortTitle: "记一笔",
                    systemImageName: "mic.fill")
    }
}
