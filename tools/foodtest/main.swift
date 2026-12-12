import Foundation

// 热量识别测试：一句话 → 食物 / 运动 / 记账，检查名字、份量、热量
var fails = 0
var cases = 0

func check(_ text: String, _ expect: [(String, Int)], recognizer: Bool = false, kinds: [String]? = nil) {
    cases += 1
    let items = recognizer ? Recognizer.parse(text) : FoodParser.parse(text)
    let got = items.map { "\($0.kind.rawValue):\($0.title):\($0.kcal > 0 ? $0.kcal : $0.cents)" }.joined(separator: " | ")
    var ok = true
    if let k = kinds {
        if items.map({ $0.kind.rawValue }) != k { ok = false }
    }
    if !expect.isEmpty {
        let foods = items.filter { $0.kind == .food }
        if foods.count != expect.count { ok = false }
        for (i, e) in expect.enumerated() where i < foods.count {
            if !foods[i].title.hasPrefix(e.0) { ok = false }
            if e.1 > 0 && abs(foods[i].kcal - e.1) > max(8, e.1 / 12) { ok = false }
        }
    }
    if !ok { fails += 1 }
    print((ok ? "OK   " : "FAIL ") + text + "  =>  " + got)
}

check("早餐两个包子一杯豆浆", [("包子", 363), ("豆浆", 93)])
check("午饭一碗牛肉面加个卤蛋", [("牛肉面", 523), ("鸡蛋", 72)])
check("晚饭吃了二两饺子", [("饺子", 240)])
check("下午喝了一大杯奶茶", [("奶茶", 405)])
check("跑步5公里", [("跑步", 300)])
check("吃了一个汉堡 520 大卡", [("汉堡", 520)])
check("半碗米饭", [("米饭", 104)])
check("米饭200克", [("米饭", 232)])
check("一份宫保鸡丁一碗米饭", [("宫保鸡丁", 475), ("米饭", 209)])
check("吃了一盒草莓", [("草莓", 80)])
check("喝了一罐可乐", [("可乐", 142)])
check("来了个肉夹馍", [("肉夹馍", 468)])
check("跳绳20分钟", [("跳绳", 213)])
check("吃了一份螺狮粉", [("螺狮粉", 0)])
check("早上两个鸡蛋一杯牛奶，中午黄焖鸡米饭", [("鸡蛋", 144), ("牛奶", 163), ("黄焖鸡米饭", 770)])
// 全局一句话：钱照样记账，吃的记热量
check("午饭35", [], recognizer: true, kinds: ["expense"])
check("早餐吃了两个包子", [("包子", 363)], recognizer: true, kinds: ["food"])
check("喝了两杯水", [], recognizer: true, kinds: ["habit"])
check("明天下午三点开会", [], recognizer: true, kinds: ["todo"])
check("瑞幸生椰拿铁19.9", [], recognizer: true, kinds: ["expense"])
check("午饭三十五，晚上吃了一碗米饭", [("米饭", 209)], recognizer: true, kinds: ["expense", "food"])

check("牛肉面25块", [("牛肉面", 523)])
check("午饭牛肉面25块，下午一杯奶茶", [("奶茶", 300)], recognizer: true, kinds: ["expense", "food"])
check("明天记得买奶茶", [], recognizer: true, kinds: ["todo"])
check("一杯拿铁", [("拿铁", 0)], recognizer: true, kinds: ["food"])
check("吃了2块蛋糕", [("蛋糕", 0)])

print("FOOD_CASES=\(cases) FOOD_FAILS=\(fails)")
