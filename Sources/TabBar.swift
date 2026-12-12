import SwiftUI

// 底部毛玻璃导航 + 旁边的「记一笔」圆形按钮（iOS 26 风格，不挡内容）
struct GlassTabBar: View {
    @Binding var tab: Int
    let onAdd: () -> Void
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 2) {
                item(0, "工作台", "square.grid.2x2.fill")
                item(1, "账本", "list.bullet.rectangle.portrait")
                item(4, "热量", "fork.knife")
                item(2, "报告", "chart.pie.fill")
                item(3, "我的", "person.crop.circle")
            }
            .padding(5)
            .glassCard(32)
            AddButton(action: onAdd, icon: "mic.fill")
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 2)
        .sensoryFeedback(.selection, trigger: tab)
    }

    private func item(_ i: Int, _ title: String, _ icon: String) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.3)) { tab = i }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(tab == i ? Theme.accent : Theme.sub)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background {
                if tab == i {
                    Capsule()
                        .fill(Theme.accent.opacity(0.12))
                        .matchedGeometryEffect(id: "tabSel", in: ns)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
