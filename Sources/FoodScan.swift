import Foundation
import UIKit
import SwiftUI
import Vision
import VisionKit

// MARK: - 云端看图（OpenAI 兼容 / Claude 格式都支持）

extension CloudClient {
    static func vision(_ p: CloudProvider, system: String, prompt: String, jpeg: Data, timeout: Double = 60) async throws -> String {
        guard let url = chatURL(p) else { throw AIError(message: "接口地址不对") }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = "POST"
        for (k, v) in headers(p, key: p.key) { req.setValue(v, forHTTPHeaderField: k) }
        let b64 = jpeg.base64EncodedString()
        var body: [String: Any] = ["model": p.visionModelName, "stream": false, "max_tokens": 900, "temperature": 0.2]
        switch p.proto {
        case .openai:
            body["messages"] = [
                ["role": "system", "content": system],
                ["role": "user", "content": [
                    ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + b64]],
                    ["type": "text", "text": prompt]
                ]]
            ]
        case .anthropic:
            body["system"] = system
            body["messages"] = [["role": "user", "content": [
                ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": b64]],
                ["type": "text", "text": prompt]
            ]]]
        }
        if let d = p.extraBody.data(using: .utf8), !p.extraBody.isEmpty,
           let extra = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            for (k, v) in extra { body[k] = v }
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        try check(resp, data)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw AIError(message: "返回内容看不懂") }
        switch p.proto {
        case .openai:
            let msg = (obj["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any]
            if let s = msg?["content"] as? String { return stripThink(s) }
            if let parts = msg?["content"] as? [[String: Any]] { return parts.compactMap { $0["text"] as? String }.joined() }
            throw AIError(message: "返回内容是空的")
        case .anthropic:
            return (obj["content"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined() ?? ""
        }
    }
}

// MARK: - AI 认食物

extension AI {
    static var canSeeFood: Bool { AIStore.shared.aiForFood && AIStore.shared.providers.contains { $0.canSee } }

    static let foodJSONRule = """
    只输出一个 JSON 数组，不要解释、不要代码块标记。每样食物一项：
    {"name":"米饭","grams":150,"kcal":174,"protein":3.9,"fat":0.5,"carb":38.9,"meal":"breakfast|lunch|dinner|snack|exercise"}
    - grams 是这一份的克数（饮料按毫升），kcal 是这一份的总热量（千卡），按中国常见做法和份量估计。
    - 运动（跑步、游泳等）写成 meal 为 exercise 的一项，kcal 是消耗的热量，name 写“跑步 30分钟”这样。
    - 没提到哪一顿就不写 meal。
    """

    /// 文字 → 食物（食物库里没有的，让大模型估）
    static func parseFood(_ text: String) async -> [ParsedItem]? {
        guard !chain(.parse).isEmpty else { return nil }
        let w = Int(CalorieProfile.weightKg)
        let system = "你是营养师，把用户说的吃喝和运动拆成多项，估算热量。用户体重约 \(w) 公斤。\n" + foodJSONRule
        guard let out = await complete(.parse, system: system, prompt: text, maxTokens: 700, temperature: 0.1) else { return nil }
        return decodeFoods(out.0, source: "voice")
    }

    /// 照片 → 食物（用能看图的云端模型）
    static func visionFood(_ image: UIImage) async -> (items: [ParsedItem], engine: String)? {
        guard AIStore.shared.aiForFood else { return nil }
        guard let jpeg = FoodScan.jpeg(image) else { return nil }
        let system = "你是专业营养师，擅长看照片估算中餐份量和热量。"
        let prompt = """
        认出照片里能吃的每一样东西，按碗盘大小估算克数和热量。如果是包装食品，name 写商品名，按整包估。照片里没有食物就输出 []。
        \(foodJSONRule)
        """
        for p in AIStore.shared.providers where p.canSee {
            do {
                let r = try await CloudClient.vision(p, system: system, prompt: prompt, jpeg: jpeg)
                if let items = decodeFoods(r, source: "photo") { return (items, p.name + " · " + p.visionModelName) }
                if r.contains("[]") { return ([], p.name) }
            } catch {
                continue
            }
        }
        return nil
    }

    struct RawFood: Decodable {
        let name: String?
        let grams: Double?
        let kcal: Double?
        let protein: Double?
        let fat: Double?
        let carb: Double?
        let meal: String?
    }

    static func decodeFoods(_ out: String, source: String) -> [ParsedItem]? {
        guard let s = out.firstIndex(of: "["), let e = out.lastIndex(of: "]"), s < e,
              let data = String(out[s...e]).data(using: .utf8),
              let raws = try? JSONDecoder().decode([RawFood].self, from: data) else { return nil }
        let items: [ParsedItem] = raws.compactMap { r in
            guard let name = r.name?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return nil }
            var it = ParsedItem(kind: .food, title: name, hasTime: true, source: source)
            it.grams = max(0, r.grams ?? 0)
            it.kcal = Int((r.kcal ?? 0).rounded())
            it.protein = r.protein ?? 0; it.fat = r.fat ?? 0; it.carb = r.carb ?? 0
            it.meal = Meal(rawValue: r.meal ?? "")?.rawValue ?? ""
            // 食物库里有的，用库里每 100 克的数据重新算，比模型估的准
            if it.meal != Meal.exercise.rawValue, it.grams > 0, let f = FoodDB.find(name) {
                it.kcal = f.kcal(grams: it.grams)
                let m = f.macros(grams: it.grams)
                it.protein = m.0; it.fat = m.1; it.carb = m.2
            }
            if it.kcal <= 0 && it.meal != Meal.exercise.rawValue { it.needsCheck = true }
            return it
        }
        return items
    }
}

// MARK: - 扫描：条形码 → 营养成分表 → AI 看图 → 本机识别

enum FoodScan {
    struct Result {
        var items: [ParsedItem] = []
        var how = ""          // 用什么方法认出来的
        var tip = ""
    }

    static func jpeg(_ image: UIImage, maxSide: CGFloat = 1024) -> Data? {
        let s = image.size
        let scale = min(1, maxSide / max(s.width, s.height))
        let size = CGSize(width: s.width * scale, height: s.height * scale)
        let img = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return img.jpegData(compressionQuality: 0.72)
    }

    /// 相机拍的照片带方向信息：先摆正、缩到合适大小，识别更准
    static func upright(_ image: UIImage, maxSide: CGFloat = 2048) -> UIImage {
        let s = image.size
        let scale = min(1, maxSide / max(s.width, s.height))
        if image.imageOrientation == .up && scale >= 1 { return image }
        let size = CGSize(width: (s.width * scale).rounded(), height: (s.height * scale).rounded())
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        return UIGraphicsImageRenderer(size: size, format: fmt).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }

    static func analyze(_ raw: UIImage, meal: Meal) async -> Result {
        let image = upright(raw)
        guard let cg = BillScanner.cgImage(image) else { return Result(tip: "图片读不出来") }
        // 1. 条形码
        if let code = await barcode(cg), let p = await lookupBarcode(code) {
            var r = Result(items: [p], how: "条形码 \(code)")
            r.items[0].meal = meal.rawValue
            return r
        }
        // 2. 营养成分表
        let lines = await BillParser.ocr(cg)
        let text = lines.sorted { $0.y < $1.y }.map { $0.text }.joined(separator: " ")
        if var label = NutritionLabel.parse(text) {
            label.meal = meal.rawValue
            return Result(items: [label], how: "营养成分表", tip: "按包装上的数字算的，吃了多少克改一下就行")
        }
        // 3. 云端看图
        if let v = await AI.visionFood(image), !v.items.isEmpty {
            return Result(items: v.items.map { var x = $0; if x.meal.isEmpty { x.meal = meal.rawValue }; return x }, how: v.engine,
                          tip: "份量是看图估的，点一下可以改克数")
        }
        // 4. 本机识别
        let guesses = await classify(cg)
        if !guesses.isEmpty {
            let items = guesses.prefix(3).map { f -> ParsedItem in
                var it = ParsedItem(kind: .food, title: f.name, hasTime: true, source: "scan")
                it.grams = f.defaultUnit.grams
                it.kcal = f.kcal(grams: it.grams)
                let m = f.macros(grams: it.grams)
                it.protein = m.0; it.fat = m.1; it.carb = m.2
                it.meal = meal.rawValue
                it.needsCheck = true
                return it
            }
            return Result(items: Array(items), how: "本机识别",
                          tip: AI.canSeeFood ? "AI 没认出来，先用本机识别的结果，不对的删掉" : "本机只能粗略认类别。在「AI 引擎」里加一个能看图的模型（智谱 glm-4v-flash 免费），认得更准")
        }
        return Result(tip: "没认出来。可以对着包装上的条形码或营养成分表再拍一次，或者直接说出来")
    }

    // MARK: 条形码

    static func barcode(_ cg: CGImage) async -> String? {
        await withCheckedContinuation { cont in
            let once = OnceFlag()
            let req = VNDetectBarcodesRequest { req, _ in
                let codes = (req.results as? [VNBarcodeObservation])?.compactMap { $0.payloadStringValue } ?? []
                once.run { cont.resume(returning: codes.first { $0.count >= 8 && $0.allSatisfy(\.isNumber) }) }
            }
            DispatchQueue.global(qos: .userInitiated).async {
                do { try VNImageRequestHandler(cgImage: cg).perform([req]) } catch { once.run { cont.resume(returning: nil) } }
            }
        }
    }

    /// Open Food Facts 公开商品库（只发送条形码数字）
    static func lookupBarcode(_ code: String) async -> ParsedItem? {
        if let cached = BarcodeMemory.get(code) { return cached }
        guard let url = URL(string: "https://world.openfoodfacts.org/api/v2/product/\(code).json?fields=product_name,product_name_zh,brands,nutriments,product_quantity,quantity,serving_quantity") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 12)
        req.setValue("QingZhang-iOS/3.2", forHTTPHeaderField: "User-Agent")
        guard let res = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: res.0) as? [String: Any],
              (obj["status"] as? Int) == 1, let p = obj["product"] as? [String: Any],
              let n = p["nutriments"] as? [String: Any] else { return nil }
        func num(_ k: String) -> Double? {
            if let d = n[k] as? Double { return d }
            if let i = n[k] as? Int { return Double(i) }
            if let s = n[k] as? String { return Double(s) }
            return nil
        }
        guard let kcal100 = num("energy-kcal_100g") ?? num("energy_100g").map({ $0 / 4.184 }), kcal100 >= 0 else { return nil }
        let zh = (p["product_name_zh"] as? String) ?? ""
        let name0 = zh.isEmpty ? ((p["product_name"] as? String) ?? "") : zh
        let brand = ((p["brands"] as? String) ?? "").components(separatedBy: ",").first ?? ""
        let name = name0.isEmpty ? (brand.isEmpty ? "包装食品" : brand) : (brand.isEmpty || name0.contains(brand) ? name0 : brand + " " + name0)
        var grams = 100.0
        if let q = p["serving_quantity"] as? Double, q > 0 { grams = q }
        else if let q = p["product_quantity"] as? Double, q > 0, q <= 1000 { grams = q }
        else if let s = p["product_quantity"] as? String, let q = Double(s), q > 0, q <= 1000 { grams = q }
        var it = ParsedItem(kind: .food, title: name, hasTime: true, source: "barcode")
        it.grams = grams
        it.kcal = Int((kcal100 * grams / 100).rounded())
        it.protein = (num("proteins_100g") ?? 0) * grams / 100
        it.fat = (num("fat_100g") ?? 0) * grams / 100
        it.carb = (num("carbohydrates_100g") ?? 0) * grams / 100
        it.merchant = "per100:\(kcal100)"
        BarcodeMemory.set(code, it)
        return it
    }

    // MARK: 本机图像分类（不联网，粗略）

    static let labelMap: [String: String] = [
        "pizza": "披萨", "hamburger": "汉堡", "cheeseburger": "汉堡", "burger": "汉堡", "sandwich": "三明治", "hotdog": "热狗", "hot_dog": "热狗",
        "french_fries": "薯条", "fries": "薯条", "fried_chicken": "炸鸡", "chicken": "鸡腿", "sushi": "寿司", "dumpling": "饺子", "dumplings": "饺子",
        "noodle": "汤面", "noodles": "汤面", "ramen": "牛肉面", "spaghetti": "炒面", "pasta": "炒面", "rice": "米饭", "fried_rice": "炒饭",
        "porridge": "白粥", "congee": "白粥", "soup": "蛋花汤", "salad": "沙拉", "bread": "面包", "toast": "面包", "bun": "包子", "steamed_bun": "馒头",
        "cake": "蛋糕", "cupcake": "蛋糕", "cookie": "饼干", "biscuit": "饼干", "egg": "鸡蛋", "fried_egg": "煎蛋", "steak": "牛排", "beef": "牛肉",
        "pork": "猪肉", "fish": "鱼", "salmon": "三文鱼", "shrimp": "虾", "tofu": "豆腐", "corn": "玉米", "potato": "土豆", "sweet_potato": "红薯",
        "apple": "苹果", "banana": "香蕉", "orange": "橙子", "mandarin": "橘子", "grape": "葡萄", "watermelon": "西瓜", "pear": "梨", "strawberry": "草莓",
        "peach": "桃子", "mango": "芒果", "kiwi": "猕猴桃", "blueberry": "蓝莓", "cherry": "樱桃", "pineapple": "火龙果", "avocado": "牛油果",
        "broccoli": "西兰花", "cucumber": "黄瓜", "tomato": "番茄", "vegetable": "炒青菜", "ice_cream": "冰淇淋", "chocolate": "巧克力",
        "coffee": "拿铁", "latte": "拿铁", "cappuccino": "拿铁", "espresso": "美式", "tea": "奶茶", "milk": "牛奶", "yogurt": "酸奶", "juice": "果汁",
        "beer": "啤酒", "wine": "红酒", "cola": "可乐", "soda": "可乐", "chips": "薯片", "nuts": "坚果", "peanut": "花生", "dessert": "蛋糕",
        "donut": "蛋糕", "doughnut": "蛋糕", "pancake": "鸡蛋饼", "waffle": "蛋糕", "croissant": "面包", "bagel": "面包", "burrito": "煎饼果子",
        "taco": "煎饼果子", "kebab": "烤串", "skewer": "烤串", "hot_pot": "火锅", "curry": "咖喱饭", "bento": "盖浇饭", "meal": "盖浇饭"
    ]

    static func classify(_ cg: CGImage) async -> [Food] {
        await withCheckedContinuation { cont in
            let once = OnceFlag()
            let req = VNClassifyImageRequest { req, _ in
                let obs = (req.results as? [VNClassificationObservation]) ?? []
                var out: [Food] = []
                for o in obs where o.confidence > 0.08 {
                    let id = o.identifier.lowercased()
                    let key = labelMap.keys.first { id == $0 || id.hasSuffix("_" + $0) || id.hasPrefix($0 + "_") }
                    if let k = key, let name = labelMap[k], let f = FoodDB.find(name), !out.contains(f) { out.append(f) }
                    if out.count >= 3 { break }
                }
                once.run { cont.resume(returning: out) }
            }
            DispatchQueue.global(qos: .userInitiated).async {
                do { try VNImageRequestHandler(cgImage: cg).perform([req]) } catch { once.run { cont.resume(returning: []) } }
            }
        }
    }
}

/// 扫过的条形码记在手机上，下次不用联网
enum BarcodeMemory {
    struct Saved: Codable { var name: String; var grams: Double; var kcal: Int; var p: Double; var f: Double; var c: Double }
    static let key = "barcodeFoods.v1"
    static func get(_ code: String) -> ParsedItem? {
        guard let d = UserDefaults.standard.data(forKey: key), let m = try? JSONDecoder().decode([String: Saved].self, from: d),
              let s = m[code] else { return nil }
        var it = ParsedItem(kind: .food, title: s.name, hasTime: true, source: "barcode")
        it.grams = s.grams; it.kcal = s.kcal; it.protein = s.p; it.fat = s.f; it.carb = s.c
        return it
    }
    static func set(_ code: String, _ it: ParsedItem) {
        var m: [String: Saved] = [:]
        if let d = UserDefaults.standard.data(forKey: key), let x = try? JSONDecoder().decode([String: Saved].self, from: d) { m = x }
        m[code] = Saved(name: it.title, grams: it.grams, kcal: it.kcal, p: it.protein, f: it.fat, c: it.carb)
        if let d = try? JSONEncoder().encode(m) { UserDefaults.standard.set(d, forKey: key) }
    }
}

// MARK: - 包装背面的「营养成分表」

enum NutritionLabel {
    static func parse(_ raw: String) -> ParsedItem? {
        let t = raw.replacingOccurrences(of: "：", with: ":").replacingOccurrences(of: "，", with: ",")
        guard t.contains("能量") || t.lowercased().contains("energy") || t.contains("营养成分") else { return nil }
        func first(_ p: String, in s: String) -> (Double, String)? {
            guard let m = try? NSRegularExpression(pattern: p, options: .caseInsensitive).firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
                  let r = Range(m.range(at: 1), in: s), let v = Double(s[r]) else { return nil }
            let unit = m.numberOfRanges > 2 ? (Range(m.range(at: 2), in: s).map { String(s[$0]) } ?? "") : ""
            return (v, unit)
        }
        // 能量：千焦 → 千卡
        var kcal: Double? = nil
        if let e = first("能量[^0-9]{0,8}(\\d+(?:\\.\\d+)?)\\s*(千焦|kJ|KJ|kj|千卡|kcal|大卡)", in: t) ?? first("(\\d+(?:\\.\\d+)?)\\s*(千焦|kJ|KJ|kj)", in: t) {
            kcal = e.1.contains("焦") || e.1.lowercased() == "kj" ? e.0 / 4.184 : e.0
        }
        guard let k0 = kcal, k0 > 0, k0 < 1000 else { return nil }
        var protein = first("蛋白质[^0-9]{0,6}(\\d+(?:\\.\\d+)?)\\s*(克|g)", in: t)?.0
        var fat = first("脂肪[^0-9]{0,6}(\\d+(?:\\.\\d+)?)\\s*(克|g)", in: t)?.0
        var carb = first("碳水化合物[^0-9]{0,6}(\\d+(?:\\.\\d+)?)\\s*(克|g)", in: t)?.0
        // 表格被拆成两列时：能量后面依次是 蛋白质、脂肪、碳水
        if protein == nil || fat == nil || carb == nil,
           let eRange = t.range(of: "(千焦|kJ|KJ|kj)", options: .regularExpression) {
            let rest = String(t[eRange.upperBound...])
            let re = try! NSRegularExpression(pattern: "(\\d+(?:\\.\\d+)?)\\s*(?:克|g)")
            let nums = re.matches(in: rest, range: NSRange(rest.startIndex..., in: rest)).prefix(3).compactMap { m in
                Range(m.range(at: 1), in: rest).flatMap { Double(rest[$0]) }
            }
            if nums.count == 3 { protein = protein ?? nums[0]; fat = fat ?? nums[1]; carb = carb ?? nums[2] }
        }
        // 每 100 克 / 每份(30 克)
        var basis = 100.0
        if let b = first("每\\s*(\\d+(?:\\.\\d+)?)\\s*(克|g|毫升|ml|mL)", in: t) { basis = b.0 }
        else if let b = first("每份[^0-9]{0,4}(\\d+(?:\\.\\d+)?)\\s*(克|g|毫升|ml)", in: t) { basis = b.0 }
        let per100 = k0 * 100 / max(1, basis)
        // 净含量
        var grams = basis
        if let n = first("净含量[^0-9]{0,4}(\\d+(?:\\.\\d+)?)\\s*(千克|kg|克|g|毫升|ml|mL|升|L)", in: t) {
            let mult: Double = (n.1 == "千克" || n.1.lowercased() == "kg" || n.1 == "升" || n.1 == "L") ? 1000 : 1
            let g = n.0 * mult
            if g > 0 && g <= 1000 { grams = g }
        }
        var it = ParsedItem(kind: .food, title: "包装食品", hasTime: true, source: "label")
        it.grams = grams
        it.kcal = Int((per100 * grams / 100).rounded())
        let f = grams / max(1, basis)
        it.protein = (protein ?? 0) * f
        it.fat = (fat ?? 0) * f
        it.carb = (carb ?? 0) * f
        it.merchant = "per100:\(per100)"
        it.needsCheck = true
        return it
    }
}

// MARK: - 相机拍照

struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    static var available: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let vc = UIImagePickerController()
        vc.sourceType = Self.available ? .camera : .photoLibrary
        vc.delegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { parent.onImage(img) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

// MARK: - 实时扫条形码（相机对着包装就行）

struct BarcodeScanner: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    static var available: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128])],
                                           qualityLevel: .balanced, recognizesMultipleItems: false,
                                           isHighFrameRateTrackingEnabled: false, isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {
        if !vc.isScanning { try? vc.startScanning() }
    }
    static func dismantleUIViewController(_ vc: DataScannerViewController, coordinator: Coordinator) { vc.stopScanning() }
    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        var done = false
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }
        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in addedItems {
                if case .barcode(let b) = item, let code = b.payloadStringValue, code.count >= 8 {
                    done = true
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    onCode(code)
                    return
                }
            }
        }
    }
}
