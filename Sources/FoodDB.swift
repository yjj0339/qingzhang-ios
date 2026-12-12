import Foundation
import SwiftUI

// MARK: - 内置食物库（每 100 克的热量和三大营养素，参考《中国食物成分表》和常见做法）

struct Food: Identifiable, Hashable, Codable {
    var id: String { name }
    var name: String
    var aliases: [String] = []
    var units: [FoodUnit] = []        // 第一个是默认份量
    var kcal: Double                  // 每 100 克
    var protein: Double = 0
    var fat: Double = 0
    var carb: Double = 0
    var custom = false

    var defaultUnit: FoodUnit { units.first ?? FoodUnit(name: "份", grams: 100) }
    func kcal(grams g: Double) -> Int { Int((kcal * g / 100).rounded()) }
    func macros(grams g: Double) -> (Double, Double, Double) { (protein * g / 100, fat * g / 100, carb * g / 100) }
    func unit(_ name: String) -> FoodUnit? { units.first { $0.name == name } }
}

struct FoodUnit: Hashable, Codable {
    var name: String
    var grams: Double
}

enum Meal: String, CaseIterable, Identifiable {
    case breakfast, lunch, dinner, snack, exercise
    var id: String { rawValue }
    var label: String {
        switch self {
        case .breakfast: return "早餐"
        case .lunch: return "午餐"
        case .dinner: return "晚餐"
        case .snack: return "加餐"
        case .exercise: return "运动"
        }
    }
    var symbol: String {
        switch self {
        case .breakfast: return "sunrise.fill"
        case .lunch: return "sun.max.fill"
        case .dinner: return "moon.stars.fill"
        case .snack: return "cup.and.saucer.fill"
        case .exercise: return "figure.run"
        }
    }
    var color: Color {
        switch self {
        case .breakfast: return Color(red: 1.0, green: 0.66, blue: 0.30)
        case .lunch: return Color(red: 0.30, green: 0.68, blue: 0.98)
        case .dinner: return Color(red: 0.55, green: 0.45, blue: 0.98)
        case .snack: return Color(red: 1.0, green: 0.48, blue: 0.62)
        case .exercise: return Color(red: 0.16, green: 0.72, blue: 0.55)
        }
    }
    static var eating: [Meal] { [.breakfast, .lunch, .dinner, .snack] }

    /// 没说哪一顿：按时间猜
    static func guess(_ d: Date) -> Meal {
        let h = Calendar.current.component(.hour, from: d)
        switch h {
        case 4..<10: return .breakfast
        case 10..<15: return .lunch
        case 17..<21: return .dinner
        default: return .snack
        }
    }
    static func from(text c: String) -> Meal? {
        if c.range(of: "早餐|早饭|早点|早上|今早|早晨", options: .regularExpression) != nil { return .breakfast }
        if c.range(of: "午餐|午饭|中饭|中午", options: .regularExpression) != nil { return .lunch }
        if c.range(of: "晚餐|晚饭|晚上|今晚", options: .regularExpression) != nil { return .dinner }
        if c.range(of: "夜宵|宵夜|加餐|零食|下午|点心", options: .regularExpression) != nil { return .snack }
        return nil
    }
}

enum FoodDB {
    // 名称|别名,别名|份量:克,份量:克|千卡|蛋白质|脂肪|碳水（每100克）
    private static let raw = """
    米饭|白米饭,大米饭,白饭|碗:180,小碗:120,大碗:260,份:200|116|2.6|0.3|25.9
    杂粮饭|糙米饭,五谷饭|碗:180|111|2.8|0.9|23
    白粥|粥,大米粥,稀饭|碗:300|46|1.1|0.3|9.9
    小米粥||碗:300|46|1.4|0.7|8.4
    八宝粥||碗:300,罐:360|80|2.2|0.9|16
    皮蛋瘦肉粥||碗:350|62|3.6|1.6|8.3
    馒头|白馒头|个:100|223|7|1.1|47
    花卷||个:90|214|6.4|1|45.6
    包子|肉包,肉包子,鲜肉包,猪肉包|个:80|227|7.9|9.6|28
    菜包|素包子,青菜包,菜包子|个:80|180|5.5|4.5|30
    叉烧包||个:60|255|8|8|38
    奶黄包||个:45|260|6|8|40
    小笼包|小笼|个:25,笼:200|230|9|10|26
    生煎|生煎包|个:45|240|8.5|11|27
    烧卖|烧麦|个:40|240|7|9|33
    饺子|水饺,猪肉饺子,韭菜饺子|个:20,盘:300,碗:300|240|9.5|11|26
    蒸饺||个:25|220|9|10|25
    馄饨|云吞,抄手|碗:350|100|5|3.5|13
    牛肉面|兰州拉面,拉面,红烧牛肉面|碗:550|95|5|2.5|13
    热干面||碗:350|160|5|5.5|23
    炸酱面||碗:400|150|6|5|20
    重庆小面|小面|碗:400|120|4|5|16
    汤面|面条,挂面,阳春面,清汤面|碗:400|95|3.2|1.5|17
    螺蛳粉||碗:550|110|3.5|4.5|14
    米线|米粉,桂林米粉,过桥米线|碗:500|90|3|2.5|14
    酸辣粉||碗:450|105|2|4.5|15
    凉皮||份:350|120|3|4|19
    肠粉||份:300|110|3|3|18
    炒面||份:350|180|5|8|22
    炒饭|蛋炒饭,扬州炒饭|份:350|190|5|7|27
    盖浇饭|盖饭|份:450|150|6|6|19
    黄焖鸡米饭|黄焖鸡|份:550|140|8|6|14
    卤肉饭||份:400|190|6|8|23
    咖喱饭||份:450|150|4.5|5.5|21
    麻辣烫||碗:600|80|4|4.5|7
    麻辣香锅||份:500|180|8|13|8
    火锅|涮火锅|份:800|110|8|7|4
    肉夹馍||个:180|260|10|11|30
    煎饼果子|煎饼|个:250|230|7|10|28
    手抓饼||个:130|300|6|16|34
    鸡蛋饼||个:150|220|7|10|25
    油条||根:60|386|6.9|17.6|51
    烧饼||个:100|300|8|10|45
    葱油饼||张:150|290|6|13|38
    面包|吐司,白吐司,白面包|片:35,个:80|280|8.5|5|50
    全麦面包|全麦吐司|片:35|246|9|3.5|45
    蛋糕|奶油蛋糕|块:100|348|6|15|50
    蛋挞||个:60|375|6|22|38
    月饼||个:100|420|6|18|58
    饼干|苏打饼干|片:8,包:50|450|8|18|66
    方便面|泡面|包:100,桶:110|470|9|21|60
    寿司||个:30,份:250|150|5|1.5|29
    饭团||个:110|180|4.5|3|33
    粽子|肉粽|个:150|220|6|8|31
    汤圆|元宵|个:20,碗:200|310|4|10|50
    年糕||份:200|154|3.3|0.6|34
    红薯|地瓜,烤红薯,蒸红薯|个:250|90|1.4|0.2|20
    紫薯||个:150|106|1.3|0.2|25
    玉米|玉米棒,煮玉米|根:150|112|4|1.2|22.8
    土豆|马铃薯|个:200|81|2.6|0.2|17.8
    燕麦片|燕麦,麦片|份:40,勺:15|367|15|6.7|61
    鸡蛋|水煮蛋,煮鸡蛋,白煮蛋,茶叶蛋,卤蛋,溏心蛋,鸡子|个:50|144|13.3|8.8|2.8
    煎蛋|荷包蛋|个:50|196|13.6|15|1
    蒸蛋|鸡蛋羹|碗:150|70|5.5|4.5|1.5
    鸡胸肉|鸡胸|块:150,份:150|133|24.6|3|0
    鸡腿|鸡腿肉,卤鸡腿|个:100|181|20|10.5|0
    炸鸡|炸鸡块,鸡块,鸡米花|块:40,份:200|280|18|17|13
    鸡排|炸鸡排|块:200|280|19|16|14
    鸡翅|炸鸡翅,烤翅,可乐鸡翅,鸡中翅|个:40|240|18|16|5
    牛肉|瘦牛肉,卤牛肉,酱牛肉|份:150|125|20|4.2|2
    牛排||块:200|200|24|11|0
    猪肉|瘦肉,猪瘦肉|份:150|143|20.3|6.2|1.5
    红烧肉|五花肉|块:30,份:200|395|14|35|2.4
    排骨|糖醋排骨,红烧排骨|块:40,份:250|264|17|20|5
    回锅肉||份:250|300|12|26|5
    烤鸭|北京烤鸭|份:200|436|16.6|38.4|6
    烤串|羊肉串,烤肉串,串串|串:30|210|18|14|3
    火腿肠|香肠,烤肠|根:60|212|14|10.4|15.6
    培根||片:15|310|15|27|2
    鱼|鱼肉,清蒸鱼,鲈鱼|份:200|105|17.5|3.5|0.5
    三文鱼||份:100|139|17.2|7.8|0
    虾|虾仁,白灼虾,大虾|只:15,份:150|90|18.6|0.8|1.5
    酸菜鱼||份:500|110|10|7|2
    水煮鱼||份:500|160|11|12|2
    豆腐|老豆腐,嫩豆腐|块:100,份:200|82|8.1|3.7|4.2
    麻婆豆腐||份:250|120|7|8.5|4
    豆浆|无糖豆浆|杯:300|31|3|1.6|1.2
    甜豆浆||杯:300|55|2.6|1.4|8
    豆腐脑|豆花|碗:300|35|1.9|0.8|4.5
    牛奶|纯牛奶,全脂牛奶|盒:250,杯:250|65|3.2|3.6|4.9
    脱脂牛奶||盒:250|33|3.4|0.1|4.9
    酸奶||杯:200,盒:100|86|2.8|2.7|12.9
    无糖酸奶||杯:200|62|3.5|3|5
    奶酪|芝士|片:20|328|25|23|3.5
    番茄炒蛋|西红柿炒蛋,西红柿炒鸡蛋,番茄炒鸡蛋|份:250|86|5|6|4
    宫保鸡丁||份:250|190|14|12|8
    鱼香肉丝||份:250|170|10|11|9
    青椒肉丝||份:250|140|10|9|5
    土豆丝|酸辣土豆丝|份:250|100|1.8|5.5|12
    地三鲜||份:250|150|2|11|11
    炒青菜|青菜,小白菜,蔬菜,炒菜,素菜,炒时蔬|份:200|60|2|4|4
    西兰花|西蓝花|份:200|36|4.1|0.6|4.3
    黄瓜||根:200|16|0.8|0.2|2.9
    番茄|西红柿|个:200|20|0.9|0.2|4
    沙拉|蔬菜沙拉,轻食沙拉,轻食|份:300|60|3|3|6
    关东煮||份:300|70|5|2.5|7
    鸭血粉丝汤||碗:450|60|3|2|8
    蛋花汤|紫菜蛋花汤,汤|碗:300|25|1.6|1.2|1.7
    绿豆汤||碗:300|40|1.5|0.1|8
    银耳汤|银耳羹|碗:300|40|0.3|0|10
    汉堡|牛肉汉堡,鸡腿堡,巨无霸|个:200|250|12|12|24
    薯条||份:110,小份:80,大份:150|312|3.4|15|41
    披萨|比萨|块:100,张:500|240|11|10|27
    热狗||个:120|260|10|15|21
    三明治||个:150|230|11|9|26
    苹果||个:180|53|0.4|0.2|13.7
    香蕉||根:100|93|1.4|0.2|22
    橙子|橙|个:150|48|0.8|0.2|11.1
    橘子|桔子,砂糖橘,沃柑|个:60|44|0.8|0.4|10
    葡萄|提子|串:200|45|0.4|0.3|10.3
    西瓜||块:300|31|0.5|0.3|6.8
    梨|梨子,雪梨|个:220|51|0.3|0.1|13
    草莓||颗:15,盒:250|32|1|0.2|7.1
    桃子|桃,水蜜桃|个:200|42|0.6|0.1|10.1
    芒果||个:200|60|0.8|0.4|15
    猕猴桃|奇异果|个:80|61|0.8|0.6|14.5
    蓝莓||盒:125|57|0.7|0.3|14.5
    火龙果||个:300|55|1.1|0.2|13.3
    牛油果||个:140|171|2|15.3|7.4
    樱桃|车厘子|颗:8,份:150|63|1.1|0.2|15
    哈密瓜||块:200|34|0.5|0.1|7.9
    柚子||瓣:40|42|0.8|0.2|9.5
    奶茶|珍珠奶茶,杨枝甘露|杯:500|60|0.8|2.5|9
    拿铁|生椰拿铁,咖啡拿铁,燕麦拿铁|杯:350|50|2.5|2.5|4.5
    美式|美式咖啡,黑咖啡,冰美式|杯:350|2|0.1|0|0.3
    可乐|可口可乐,百事可乐|罐:330,瓶:500|43|0|0|10.6
    无糖可乐|零度可乐,健怡可乐,零度|罐:330,瓶:500|0|0|0|0
    雪碧|七喜|罐:330,瓶:500|44|0|0|11
    果汁|橙汁,苹果汁|杯:300|45|0.5|0.1|10.5
    啤酒||罐:330,瓶:500|43|0.4|0|3.6
    红酒|葡萄酒|杯:150|85|0.1|0|2.6
    白酒||两:50,杯:50|298|0|0|0
    气泡水|苏打水,无糖气泡水|瓶:500|0|0|0|0
    运动饮料|宝矿力,脉动|瓶:500|25|0|0|6
    薯片||包:70|548|5.6|35|52
    巧克力||块:10,条:40|550|7|32|56
    冰淇淋|雪糕|个:80,支:80|200|3.5|11|22
    坚果|混合坚果,每日坚果|包:25|600|18|50|20
    花生|花生米|把:30|570|24.8|44.3|21.7
    瓜子||把:30|600|23|50|15
    糖葫芦|冰糖葫芦|串:150|130|0.6|0.2|32
    蜂蜜||勺:15|321|0.4|1.9|75.6
    白糖||勺:10|400|0|0|99.9
    蛋白粉|乳清蛋白|勺:30|390|78|6|8
    代餐奶昔|代餐|份:50|380|25|8|50
    """

    static let builtIn: [Food] = raw.split(separator: "\n").compactMap { line in
        let p = line.trimmingCharacters(in: .whitespaces).split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard p.count == 7, let k = Double(p[3]) else { return nil }
        let units: [FoodUnit] = p[2].split(separator: ",").compactMap {
            let u = $0.split(separator: ":")
            guard u.count == 2, let g = Double(u[1]) else { return nil }
            return FoodUnit(name: String(u[0]), grams: g)
        }
        return Food(name: p[0], aliases: p[1].split(separator: ",").map(String.init), units: units,
                    kcal: k, protein: Double(p[4]) ?? 0, fat: Double(p[5]) ?? 0, carb: Double(p[6]) ?? 0)
    }

    // MARK: 自己加的常用食物

    private static let customKey = "customFoods.v1"
    static var custom: [Food] {
        get {
            guard let d = UserDefaults.standard.data(forKey: customKey),
                  let l = try? JSONDecoder().decode([Food].self, from: d) else { return [] }
            return l
        }
        set { if let d = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(d, forKey: customKey) } }
    }
    static func addCustom(_ f: Food) {
        var l = custom.filter { $0.name != f.name }
        var x = f; x.custom = true
        l.insert(x, at: 0)
        custom = Array(l.prefix(200))
    }

    static var all: [Food] { custom + builtIn }

    /// 名字 → 食物（自定义的优先）
    static func find(_ name: String) -> Food? {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return nil }
        return all.first { $0.name == n || $0.aliases.contains(n) }
    }

    static func search(_ q: String) -> [Food] {
        let t = q.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return all }
        return all.filter { f in f.name.contains(t) || f.aliases.contains { $0.contains(t) } || t.contains(f.name) }
    }

    /// 所有名字（含别名），长的在前，方便从一句话里找
    static var keys: [(String, Food)] {
        var out: [(String, Food)] = []
        for f in all {
            out.append((f.name, f))
            for a in f.aliases where a.count >= 1 { out.append((a, f)) }
        }
        return out.sorted { $0.0.count > $1.0.count }
    }

    /// 通用份量（食物自己没定义这个单位时用）
    static let genericUnits: [String: Double] = [
        "碗": 250, "小碗": 150, "大碗": 350, "杯": 300, "小杯": 250, "中杯": 350, "大杯": 500, "个": 100, "份": 250,
        "小份": 180, "大份": 350, "盘": 300, "块": 50, "片": 30, "根": 100, "条": 100, "瓶": 500, "罐": 330,
        "听": 330, "盒": 250, "包": 50, "袋": 50, "勺": 15, "把": 30, "串": 30, "只": 50, "颗": 10, "粒": 2,
        "张": 150, "支": 80, "笼": 200, "桶": 110, "瓣": 40, "口": 15
    ]
}

// MARK: - 运动消耗（MET 估算：千卡 = MET × 体重kg × 小时）

enum Exercise {
    static let table: [(String, String, Double)] = [
        ("跑步", "跑步|慢跑|夜跑|晨跑|跑了", 9.8), ("快走", "快走|健走", 4.3), ("散步", "散步|走路|遛弯|走了", 3.3),
        ("骑车", "骑车|骑行|单车|动感单车", 7.5), ("游泳", "游泳|游了", 8.0), ("跳绳", "跳绳", 11.0),
        ("瑜伽", "瑜伽|普拉提", 2.8), ("健身", "健身|撸铁|力量训练|练腿|练胸|练背", 5.0), ("跳操", "跳操|帕梅拉|有氧操|健身操", 6.5),
        ("篮球", "篮球", 6.5), ("羽毛球", "羽毛球", 5.5), ("足球", "足球|踢球", 7.0), ("网球", "网球", 7.3),
        ("爬山", "爬山|登山|徒步", 6.5), ("跳舞", "跳舞|舞蹈", 5.0), ("爬楼梯", "爬楼梯|爬楼", 8.0), ("乒乓球", "乒乓球", 4.0),
        ("滑雪", "滑雪", 7.0), ("椭圆机", "椭圆机", 5.0), ("划船机", "划船机|划船", 7.0)
    ]

    /// “跑步30分钟”“跑了5公里”“走了8000步”“游泳一个小时”
    static func parse(_ c: String, weightKg: Double) -> (name: String, kcal: Int, minutes: Int)? {
        guard let hit = table.first(where: { c.range(of: $0.1, options: .regularExpression) != nil }) else { return nil }
        let w = weightKg > 20 ? weightKg : 60
        func num(_ pattern: String) -> Double? {
            guard let m = try? NSRegularExpression(pattern: pattern).firstMatch(in: c, range: NSRange(c.startIndex..., in: c)),
                  let r = Range(m.range(at: 1), in: c) else { return nil }
            return Double(c[r])
        }
        if let steps = num("(\\d+(?:\\.\\d+)?)\\s*(?:步)") , steps >= 100 {
            return ("走路", Int((steps * 0.0006 * w).rounded()), Int(steps / 100))
        }
        if let km = num("(\\d+(?:\\.\\d+)?)\\s*(?:公里|km|千米)") {
            let perKm: Double = hit.0 == "跑步" ? 1.036 : (hit.0 == "骑车" ? 0.3 : (hit.0 == "游泳" ? 4.0 : 0.6))
            let minutes = Int(km * (hit.0 == "跑步" ? 6 : (hit.0 == "骑车" ? 3 : 12)))
            return (hit.0, Int((km * perKm * w).rounded()), minutes)
        }
        var minutes: Double? = nil
        if let h = num("(\\d+(?:\\.\\d+)?)\\s*(?:个小时|小时|h)") { minutes = h * 60 }
        if c.contains("半小时") || c.contains("半个小时") { minutes = (minutes ?? 0) + 30 }
        if let m = num("(\\d+)\\s*(?:分钟|分)") { minutes = (minutes ?? 0) + m }
        guard let mins = minutes, mins > 0 else { return nil }
        return (hit.0, Int((hit.2 * w * mins / 60).rounded()), Int(mins))
    }
}

// MARK: - 每天该吃多少（Mifflin-St Jeor）

enum CalorieProfile {
    static var d: UserDefaults { .standard }
    static var male: Bool { get { d.object(forKey: "kc.male") as? Bool ?? false } set { d.set(newValue, forKey: "kc.male") } }
    static var age: Int { get { d.object(forKey: "kc.age") as? Int ?? 28 } set { d.set(newValue, forKey: "kc.age") } }
    static var heightCm: Double { get { d.object(forKey: "kc.height") as? Double ?? 165 } set { d.set(newValue, forKey: "kc.height") } }
    static var weightKg: Double { get { d.object(forKey: "kc.weight") as? Double ?? 58 } set { d.set(newValue, forKey: "kc.weight") } }
    static var targetKg: Double { get { d.object(forKey: "kc.targetW") as? Double ?? 0 } set { d.set(newValue, forKey: "kc.targetW") } }
    /// 1.2 久坐 / 1.375 轻度 / 1.55 中度 / 1.725 很活跃
    static var activity: Double { get { d.object(forKey: "kc.act") as? Double ?? 1.375 } set { d.set(newValue, forKey: "kc.act") } }
    /// -1 减脂 / 0 保持 / 1 增肌
    static var goal: Int { get { d.object(forKey: "kc.goal") as? Int ?? -1 } set { d.set(newValue, forKey: "kc.goal") } }
    /// 手动指定的每日目标（0 = 自动算）
    static var manualTarget: Int { get { d.integer(forKey: "kc.manual") } set { d.set(newValue, forKey: "kc.manual") } }
    /// 打开过热量打卡：语音里说“吃了什么”也会顺手记热量
    static var enabled: Bool { get { d.bool(forKey: "kc.on") } set { d.set(newValue, forKey: "kc.on") } }

    static var bmr: Double {
        10 * weightKg + 6.25 * heightCm - 5 * Double(age) + (male ? 5 : -161)
    }
    static var tdee: Int { Int(bmr * activity) }
    static var autoTarget: Int {
        let t = Double(tdee) + (goal < 0 ? -450 : (goal > 0 ? 300 : 0))
        return max(male ? 1500 : 1200, Int((t / 10).rounded()) * 10)
    }
    static var target: Int { manualTarget > 0 ? manualTarget : autoTarget }
    static var bmi: Double { weightKg / pow(heightCm / 100, 2) }

    /// 三大营养素目标（克）：蛋白质按体重，脂肪 28%，剩下给碳水
    static var macroTargets: (protein: Double, fat: Double, carb: Double) {
        let t = Double(target)
        let p = weightKg * (goal < 0 ? 1.6 : (goal > 0 ? 1.8 : 1.2))
        let f = t * 0.28 / 9
        let c = max(50, (t - p * 4 - f * 9) / 4)
        return (p.rounded(), f.rounded(), c.rounded())
    }
    static var goalLabel: String { goal < 0 ? "减脂" : (goal > 0 ? "增肌" : "保持") }
}
