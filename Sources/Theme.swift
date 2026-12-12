import SwiftUI

enum Theme {
    static let ink = Color(red: 0.10, green: 0.15, blue: 0.26)
    static let sub = Color(red: 0.43, green: 0.49, blue: 0.59)
    static let faint = Color(red: 0.62, green: 0.67, blue: 0.75)
    static let accent = Color(red: 0.25, green: 0.52, blue: 0.98)
    static let accent2 = Color(red: 0.30, green: 0.76, blue: 0.96)
    static let income = Color(red: 0.13, green: 0.65, blue: 0.55)
    static let warn = Color(red: 0.96, green: 0.45, blue: 0.40)
    static let line = Color(red: 0.10, green: 0.15, blue: 0.26).opacity(0.07)

    static let accentGradient = LinearGradient(colors: [Color(red: 0.33, green: 0.58, blue: 1.0),
                                                        Color(red: 0.30, green: 0.78, blue: 0.97)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)
    static func money(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

// 流动的浅蓝背景（Apple Watch 流动表盘的感觉，慢、柔）
struct FlowBackground: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { tl in
            let t = Float(tl.date.timeIntervalSinceReferenceDate)
            let a: Float = 0.5 + 0.13 * sin(t * 0.23)
            let b: Float = 0.5 + 0.11 * cos(t * 0.19)
            let c: Float = 0.5 + 0.09 * sin(t * 0.17 + 1.3)
            let d: Float = 0.5 + 0.09 * cos(t * 0.21 + 0.7)
            let e: Float = 0.5 + 0.10 * sin(t * 0.15 + 2.1)
            let pts: [SIMD2<Float>] = [
                SIMD2(0, 0), SIMD2(e, 0), SIMD2(1, 0),
                SIMD2(0, c), SIMD2(a, b), SIMD2(1, d),
                SIMD2(0, 1), SIMD2(1 - e, 1), SIMD2(1, 1)
            ]
            let cols: [Color] = [
                Color(red: 0.86, green: 0.93, blue: 1.00),
                Color(red: 0.93, green: 0.97, blue: 1.00),
                Color(red: 0.84, green: 0.95, blue: 0.98),
                Color(red: 0.95, green: 0.97, blue: 1.00),
                Color(red: 0.80, green: 0.89, blue: 1.00),
                Color(red: 0.90, green: 0.96, blue: 1.00),
                Color(red: 0.88, green: 0.97, blue: 0.97),
                Color(red: 0.94, green: 0.96, blue: 1.00),
                Color(red: 0.85, green: 0.91, blue: 1.00)
            ]
            MeshGradient(width: 3, height: 3, points: pts, colors: cols)
        }
        .ignoresSafeArea()
    }
}

// 玻璃卡片：iOS 26 起用系统原生「液态玻璃」（会折射背后的流动背景、按下有弹性高光），旧系统用磨砂材质
struct GlassCardModifier: ViewModifier {
    var radius: CGFloat
    var interactive = false
    var tint: Color? = nil
    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if #available(iOS 26.0, *) {
            content
                .glassEffect(Glass.regular.tint(tint.map { $0.opacity(0.16) } ?? Color.white.opacity(0.30)).interactive(interactive), in: shape)
                .shadow(color: Color(red: 0.2, green: 0.35, blue: 0.7).opacity(0.05), radius: 14, x: 0, y: 6)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .background(shape.fill(Color.white.opacity(0.35)))
                .overlay(shape.stroke(Color.white.opacity(0.7), lineWidth: 1))
                .shadow(color: Color(red: 0.2, green: 0.35, blue: 0.7).opacity(0.07), radius: 18, x: 0, y: 8)
        }
    }
}

extension View {
    func glassCard(_ radius: CGFloat = 26) -> some View { modifier(GlassCardModifier(radius: radius)) }
    /// 能点的玻璃（按钮、胶囊）：iOS 26 上按下去会有液态玻璃的弹性和高光
    func glassButton(_ radius: CGFloat = 999, tint: Color? = nil) -> some View {
        modifier(GlassCardModifier(radius: radius, interactive: true, tint: tint))
    }
}

/// 一组挨着的玻璃按钮：iOS 26 上放进同一个 GlassEffectContainer，靠近时会像水滴一样融合
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: () -> Content
    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content() }
        } else {
            content()
        }
    }
}

struct CatIcon: View {
    let cat: Category
    var size: CGFloat = 40
    var body: some View {
        ZStack {
            Circle().fill(
                LinearGradient(colors: [cat.color.opacity(0.22), cat.color.opacity(0.12)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            )
            Image(systemName: cat.symbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(cat.color)
        }
        .frame(width: size, height: size)
    }
}

// 支出 / 收入 切换
struct SegToggle: View {
    @Binding var income: Bool
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 0) {
            seg("支出", false)
            seg("收入", true)
        }
        .padding(4)
        .background(Capsule().fill(Color.white.opacity(0.6)))
        .overlay(Capsule().stroke(Color.white.opacity(0.9), lineWidth: 1))
        .sensoryFeedback(.selection, trigger: income)
    }

    private func seg(_ title: String, _ value: Bool) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.28)) { income = value }
        } label: {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(income == value ? Color.white : Theme.sub)
                .frame(width: 70, height: 32)
                .background {
                    if income == value {
                        Capsule()
                            .fill(value ? Theme.income : Theme.accent)
                            .matchedGeometryEffect(id: "seg", in: ns)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// 金额显示：小号 ¥ + 大号数字
struct MoneyText: View {
    let cents: Int
    var size: CGFloat = 40
    var color: Color = Theme.ink
    var prefix: String = ""
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(prefix + "¥")
                .font(Theme.money(size * 0.5, .medium))
            Text(Money.str(cents))
                .font(Theme.money(size))
                .contentTransition(.numericText())
        }
        .foregroundStyle(color)
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }
}

struct ProgressCapsule: View {
    let ratio: Double
    let color: Color
    var height: CGFloat = 8
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.ink.opacity(0.07))
                Capsule()
                    .fill(color)
                    .frame(width: ratio <= 0 ? 0 : max(height, g.size.width * min(1, ratio)))
            }
        }
        .frame(height: height)
    }
}
