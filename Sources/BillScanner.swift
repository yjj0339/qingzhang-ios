import Foundation
import UIKit
import Vision
import Photos

/// 截图 → 账单。识别规则在 BillParser 里（云端用真 OCR 测过）
enum BillScanner {

    struct Result {
        var items: [ParsedItem]
        var raw: String        // 识别出的原文，给“查看识别原文”用
    }

    static func scan(_ image: UIImage, date: Date = Date()) async -> [ParsedItem] {
        await scanDetailed(image, date: date).items
    }

    static func scanDetailed(_ image: UIImage, date: Date = Date()) async -> Result {
        guard let cg = cgImage(image) else { return Result(items: [], raw: "") }
        let lines = await BillParser.ocr(cg)
        let raw = lines.sorted { $0.y < $1.y }.map { $0.text }.joined(separator: "\n")
        return Result(items: items(from: BillParser.parse(lines, fallbackDate: date)), raw: raw)
    }

    static func cgImage(_ image: UIImage) -> CGImage? {
        if let cg = image.cgImage { return cg }
        let r = UIGraphicsImageRenderer(size: image.size)
        return r.image { _ in image.draw(at: .zero) }.cgImage
    }

    static func items(from bills: [Bill]) -> [ParsedItem] {
        let mem = MerchantMemory.all
        return bills.map { b in
            let d = b.date ?? Date()
            var it = ParsedItem(kind: b.isIncome ? .income : .expense, cents: b.cents, date: d, source: "screenshot")
            it.hasTime = b.hasTime
            it.merchant = b.merchant
            it.title = !b.merchant.isEmpty ? b.merchant : (!b.goods.isEmpty ? b.goods : "\(b.source)支付")
            it.category = BillParser.category(for: b, memory: mem)
            let minute = Int(d.timeIntervalSince1970 / 60)
            it.fingerprint = b.hasTime ? "\(b.cents)|\(minute)" : "\(b.cents)|d\(minute / 1440)|\(BillParser.memoryKey(b.merchant))"
            return it
        }
    }

    /// 同一笔付款截了两张（支付成功页 + 账单详情）→ 只留信息多的那张
    static func dedupe(_ list: [ParsedItem]) -> [ParsedItem] {
        var out: [ParsedItem] = []
        for it in list {
            if let i = out.firstIndex(where: { $0.cents == it.cents && $0.kind == it.kind && abs($0.date.timeIntervalSince(it.date)) < 600 }) {
                if it.merchant.count > out[i].merchant.count { out[i] = it }
            } else {
                out.append(it)
            }
        }
        return out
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

/// 你改过的分类会被记住：下次同一个商家 / 同一种说法自动用你的分类
enum MerchantMemory {
    private static let key = "merchantMemory"
    static var all: [String: String] { (UserDefaults.standard.dictionary(forKey: key) as? [String: String]) ?? [:] }

    static func remember(_ name: String, _ cat: String) {
        let k = BillParser.memoryKey(name)
        guard k.count >= 2, k.count <= 24 else { return }
        var d = all
        d[k] = cat
        UserDefaults.standard.set(d, forKey: key)
    }

    static func lookup(_ name: String) -> String? {
        let k = BillParser.memoryKey(name)
        guard k.count >= 2 else { return nil }
        let d = all
        if let v = d[k] { return v }
        // “瑞幸生椰拿铁” 也能命中记住的 “瑞幸”
        return d.filter { $0.key.count >= 2 && k.contains($0.key) }.max { $0.key.count < $1.key.count }?.value
    }

    static func replaceAll(_ d: [String: String]) { UserDefaults.standard.set(d, forKey: key) }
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
                    out += await BillScanner.scan(img, date: a.creationDate ?? Date())
                }
            }
            await MainActor.run {
                self.found = BillScanner.dedupe(self.found + out)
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
