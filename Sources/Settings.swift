import SwiftUI
import UIKit

/// 「我的」页：AI 与自动化
struct AISettingsSection: View {
    @EnvironmentObject private var watcher: ScreenshotWatcher
    @ObservedObject private var store = AIStore.shared
    @ObservedObject private var local = LocalLLM.shared
    @State private var showCenter = Launch.args.contains("-aiCenter")
    @State private var showGuide = false

    private var summary: String {
        var parts: [String] = []
        if local.isReady { parts.append("本地 " + local.spec.name) }
        else if local.phase == .downloading { parts.append("本地模型下载中 \(Int(local.progress * 100))%") }
        if AI.onDeviceAvailable && store.useAppleAI { parts.append("Apple 智能") }
        let n = store.usableCloud.count
        if n > 0 { parts.append("云端 \(n) 个") }
        if store.strategy == .rulesOnly { return "只用内置规则" }
        return parts.isEmpty ? "还没开启大模型，点这里设置" : parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(spacing: 0) {
            Button { showCenter = true } label: {
                HStack(spacing: 14) {
                    iconBox("sparkles", Theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AI 引擎").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink)
                        Text(summary).font(.system(size: 12)).foregroundStyle(Theme.faint).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.faint)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            divider
            HStack(spacing: 14) {
                iconBox("photo.badge.checkmark", Theme.income)
                VStack(alignment: .leading, spacing: 2) {
                    Text("截图自动记账").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink)
                    Text("打开 App 时自动识别新的支付截图").font(.system(size: 12)).foregroundStyle(Theme.faint)
                }
                Spacer()
                Toggle("", isOn: Binding(get: { watcher.authorized }, set: { on in
                    if on { watcher.enable() } else if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }))
                .labelsHidden()
                .tint(Theme.accent)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)

            divider
            Button { showGuide = true } label: {
                HStack(spacing: 14) {
                    iconBox("hand.tap.fill", Color(red: 0.63, green: 0.47, blue: 1.0))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("敲两下手机背面记账").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink)
                        Text("付完款不用开 App，敲背面自动截图记账").font(.system(size: 12)).foregroundStyle(Theme.faint)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.faint)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
        .glassCard(24)
        .sheet(isPresented: $showGuide) { BackTapGuide() }
        .sheet(isPresented: $showCenter) { AICenterView() }
    }

    private var divider: some View {
        Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 64)
    }

    private func iconBox(_ name: String, _ color: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 34, height: 34)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(color.opacity(0.14)))
    }

}

struct BackTapGuide: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ZStack {
            FlowBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("敲背面截图记账").font(.system(size: 24, weight: .bold, design: .rounded)).foregroundStyle(Theme.ink)
                        Spacer()
                        Button("完成") { dismiss() }.font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.accent)
                    }
                    step(1, "打开「快捷指令」App，点右上角 ＋ 新建快捷指令")
                    step(2, "添加操作「截屏」")
                    step(3, "再添加操作，搜索「晴账」，选「截图记账」，截图那一栏选上一步的「截屏」")
                    step(4, "给快捷指令起名「晴账截图记账」，保存")
                    step(5, "打开 设置 → 辅助功能 → 触控 → 轻点背面 → 轻点两下，选「晴账截图记账」")
                    VStack(alignment: .leading, spacing: 8) {
                        Label("以后付完款，停在支付成功页，敲两下手机背面就记好了", systemImage: "sparkles")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                        Text("也可以直接对 Siri 说：“用晴账记一笔”。")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.sub)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(22)
                }
                .padding(20)
            }
        }
        .presentationDetents([.large])
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(n)")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Theme.accentGradient))
            Text(text)
                .font(.system(size: 15))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            Spacer(minLength: 0)
        }
        .padding(16)
        .glassCard(20)
    }
}
