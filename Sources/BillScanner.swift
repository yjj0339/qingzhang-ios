import Foundation
import UIKit
import Vision
import Photos

/// 识别微信 / 支付宝 / 银行 / 美团等支付截图，变成账单
enum BillScanner {

    struct Line {
        let text: String
        let box: CGRect   // Vision 坐标：0~1，原点在左下
    }

    static func ocr(_ image: UIImage) async -> [Line] {
        guard let cg = image.cgImage else { return [] }
        return await withCheckedContinuation { cont in
            let once = Once()
            let req = VNRecognizeTextRequest { req, _ in
                let obs = (req.results as? [VNRecognizedTextObservation]) ?? []
                let lines = obs.compactMap { o -> Line? in
                    guard let t = o.topCandidates(1).first?.string else { return nil }
                    return Line(text: t, box: o.boundingBox)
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

    static func scan(_ image: UIImage) async -> [ParsedItem] {
        let lines = await ocr(image)
        return parse(lines)
    }

    // MARK: 解析

    private static let amountRe = try! NSRegularExpression(pattern: "^([+\\-−–－]?)\\s*[¥￥]?\\s*([+\\-−–－]?)\\s*(\\d{1,3}(?:,\\d{3})*|\\d+)\\.(\\d{2})(?:元)?$")
    private static let timeRe = try! NSRegularExpression(pattern: "(20\\d{2})[-年/.](\\d{1,2})[-月/.](\\d{1,2})日?\\s*(\\d{1,2}):(\\d{2})(?::(\\d{2}))?")
    private static let shortTimeRe = try! NSRegularExpression(pattern: "(?:(\\d{1,2})月(\\d{1,2})日|今天|昨天)\\s*(\\d{1,2}):(\\d{2})")

    struct Amount {
        let cents: Int
        let signed: Int   // -1 支出, +1 收入, 0 未知
        let line: Line
    }

    static func amountOf(_ s: String) -> (Int, Int)? {
        let t = s.replacingOccurrences(of: " ", with: "")
        guard let m = amountRe.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
              let ri = Range(m.range(at: 3), in: t), let rf = Range(m.range(at: 4), in: t) else { return nil }
        let intPart = Int(t[ri].replacingOccurrences(of: ",", with: "")) ?? 0
        let cents = intPart * 100 + (Int(t[rf]) ?? 0)
        var sign = 0
        let s1 = Range(m.range(at: 1), in: t).map { String(t[$0]) } ?? ""
        let s2 = Range(m.range(at: 2), in: t).map { String(t[$0]) } ?? ""
        let sg = s1 + s2
        if sg.contains("+") { sign = 1 } else if !sg.isEmpty { sign = -1 }
        return cents > 0 ? (cents, sign) : nil
    }

    static func findTime(_ lines: [Line]) -> Date? {
        let cal = Calendar.current
        for l in lines {
            let t = l.text
            if let m = timeRe.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) {
                func g(_ i: Int) -> Int? { Range(m.range(at: i), in: t).flatMap { Int(t[$0]) } }
                var c = DateComponents()
                c.year = g(1); c.month = g(2); c.day = g(3); c.hour = g(4); c.minute = g(5); c.second = g(6) ?? 0
                if let d = cal.date(from: c) { return d }
            }
        }
        return nil
    }

    static func shortTime(_ t: String) -> Date? {
        let cal = Calendar.current
        guard let m = shortTimeRe.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) else { return nil }
        func g(_ i: Int) -> Int? { Range(m.range(at: i), in: t).flatMap { Int(t[$0]) } }
        var day = Date().startOfDay
        if t.contains("昨天") { day = cal.date(byAdding: .day, value: -1, to: day) ?? day }
        if let mo = g(1), let d = g(2) {
            var c = cal.dateComponents([.year], from: Date())
            c.month = mo; c.day = d
            day = cal.date(from: c) ?? day
            if day > Date() { day = cal.date(byAdding: .year, value: -1, to: day) ?? day }
        }
        return cal.date(bySettingHour: g(3) ?? 12, minute: g(4) ?? 0, second: 0, of: day)
    }

    static let labelWords = ["商户全称", "收款方全称", "收款方", "商品说明", "商品", "对方账户", "交易对方", "付款给", "收款人", "转账给", "对方", "商家"]
    static let noiseWords = ["支付成功", "交易成功", "当前状态", "支付时间", "创建时间", "付款方式", "支付方式", "账单详情", "账单分类",
                             "交易单号", "商户单号", "订单号", "完成", "返回", "微信支付", "支付宝", "零钱", "余额宝", "花呗", "银行卡",
                             "储蓄卡", "信用卡", "全部账单", "账单", "联系商家", "申请电子凭证", "对此订单有疑问", "服务", "备注", "添加备注",
                             "标签", "分类", "计入收支", "更多", "查看", "收支统计", "本月", "支出", "收入", "筛选"]

    static func isNoise(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.count <= 1 { return true }
        if noiseWords.contains(where: { t == $0 || t.hasPrefix($0) }) { return true }
        if amountOf(t) != nil { return true }
        if t.range(of: "^[\\d:：\\-/年月日\\s.]+$", options: .regularExpression) != nil { return true }
        return false
    }

    static func parse(_ lines: [Line]) -> [ParsedItem] {
        if lines.isEmpty { return [] }
        let all = lines.map { $0.text }.joined(separator: "\n")
        let source: String = {
            if all.contains("支付宝") || all.contains("花呗") || all.contains("余额宝") || all.contains("交易成功") { return "支付宝" }
            if all.contains("微信") || all.contains("零钱") || all.contains("支付成功") { return "微信" }
            if all.contains("美团") { return "美团" }
            return "截图"
        }()
        let amounts: [Amount] = lines.compactMap { l in
            guard let r = amountOf(l.text) else { return nil }
            return Amount(cents: r.0, signed: r.1, line: l)
        }
        if amounts.isEmpty { return [] }

        // 字号最大的金额是不是明显比其他大？是 → 详情页（一笔）
        let sorted = amounts.sorted { $0.line.box.height > $1.line.box.height }
        let big = sorted[0]
        let isDetail = amounts.count == 1 || big.line.box.height > (sorted.count > 1 ? sorted[1].line.box.height * 1.35 : 0)

        if isDetail {
            var merchant = ""
            // 1) 标签：值 在同一行
            for label in labelWords {
                if let l = lines.first(where: { $0.text.hasPrefix(label) }) {
                    let rest = l.text.dropFirst(label.count).trimmingCharacters(in: CharacterSet(charactersIn: " :：")).trimmingCharacters(in: .whitespaces)
                    if rest.count >= 2 { merchant = rest; break }
                    if let v = sameRow(l, lines).first(where: { !isNoise($0.text) }) { merchant = v.text; break }
                }
            }
            // 2) 金额正上方的那行（微信详情页 / 支付成功页）
            if merchant.isEmpty {
                let above = lines.filter { $0.box.minY > big.line.box.maxY && $0.box.minY - big.line.box.maxY < 0.12 && !isNoise($0.text) }
                    .sorted { $0.box.minY < $1.box.minY }
                if let a = above.first { merchant = a.text }
            }
            let isIncome = big.signed > 0 || all.contains("收款成功") || all.contains("已收款") || all.contains("已存入零钱") || (all.contains("收入") && big.signed >= 0 && !all.contains("支出"))
            let date = findTime(lines) ?? Date()
            var it = ParsedItem(kind: isIncome ? .income : .expense, cents: big.cents, date: date, source: "screenshot")
            it.merchant = merchant
            it.title = merchant.isEmpty ? "\(source)支付" : merchant
            it.category = SmartParser.category(for: merchant + " " + String(all.prefix(200)), income: isIncome)
            it.fingerprint = "\(big.cents)|\(merchant)|\(Int(date.timeIntervalSince1970 / 60))"
            return [it]
        }

        // 账单列表：每个金额一行
        var items: [ParsedItem] = []
        for a in amounts {
            let row = sameRow(a.line, lines).filter { !isNoise($0.text) && $0.box.maxX <= a.line.box.minX + 0.02 }
            let merchant = row.sorted { $0.box.minX < $1.box.minX }.first?.text ?? ""
            // 下面一行的时间
            let below = lines.filter { $0.box.maxY < a.line.box.minY && a.line.box.minY - $0.box.maxY < 0.05 }
            let date = below.compactMap { shortTime($0.text) }.first ?? shortTime(row.map { $0.text }.joined()) ?? Date()
            let isIncome = a.signed > 0
            var it = ParsedItem(kind: isIncome ? .income : .expense, cents: a.cents, date: date, source: "screenshot")
            it.merchant = merchant
            it.title = merchant.isEmpty ? "\(source)账单" : merchant
            it.category = SmartParser.category(for: merchant, income: isIncome)
            it.fingerprint = "\(a.cents)|\(merchant)|\(Int(date.timeIntervalSince1970 / 60))"
            items.append(it)
        }
        return items
    }

    static func sameRow(_ l: Line, _ lines: [Line]) -> [Line] {
        let mid = l.box.midY
        let h = max(l.box.height, 0.012)
        return lines.filter { $0.text != l.text && abs($0.box.midY - mid) < h * 0.7 }
    }
}

final class Once {
    private var done = false
    private let lock = NSLock()
    func run(_ f: () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        if !done { done = true; f() }
    }
}

/// 打开 App 时自动看看相册里有没有新的支付截图
final class ScreenshotWatcher: ObservableObject {
    @Published var found: [ParsedItem] = []
    @Published var scanning = false
    @Published var authorized = PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized
        || PHPhotoLibrary.authorizationStatus(for: .readWrite) == .limited

    private let lastKey = "lastScreenshotScan"

    func enable() {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
            DispatchQueue.main.async {
                self.authorized = status == .authorized || status == .limited
                if self.authorized {
                    // 第一次打开：只看最近 1 天的
                    if UserDefaults.standard.object(forKey: self.lastKey) == nil {
                        UserDefaults.standard.set(Date().addingTimeInterval(-86400).timeIntervalSince1970, forKey: self.lastKey)
                    }
                    self.scan()
                }
            }
        }
    }

    func scan() {
        guard authorized, !scanning else { return }
        let since = Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: lastKey))
        let opts = PHFetchOptions()
        opts.predicate = NSPredicate(format: "(mediaSubtypes & %d) != 0 AND creationDate > %@",
                                     PHAssetMediaSubtype.photoScreenshot.rawValue, since as NSDate)
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        opts.fetchLimit = 12
        let assets = PHAsset.fetchAssets(with: .image, options: opts)
        if assets.count == 0 { return }
        scanning = true
        var list: [PHAsset] = []
        assets.enumerateObjects { a, _, _ in list.append(a) }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastKey)
        Task {
            var out: [ParsedItem] = []
            for a in list {
                if let img = await Self.loadImage(a) {
                    out += await BillScanner.scan(img)
                }
            }
            await MainActor.run {
                self.found += out
                self.scanning = false
            }
        }
    }

    static func loadImage(_ asset: PHAsset) async -> UIImage? {
        await withCheckedContinuation { cont in
            let o = PHImageRequestOptions()
            o.deliveryMode = .highQualityFormat
            o.isNetworkAccessAllowed = true
            o.isSynchronous = false
            var done = false
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 1400, height: 3000),
                                                  contentMode: .aspectFit, options: o) { img, _ in
                if done { return }
                done = true
                cont.resume(returning: img)
            }
        }
    }
}
