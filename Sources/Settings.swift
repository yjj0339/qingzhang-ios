import SwiftUI
import UIKit

/// 「我的」页：AI 与自动化
struct AISettingsSection: View {
    @EnvironmentObject private var watcher: ScreenshotWatcher
    @AppStorage("aiEndpoint") private var endpoint: String = ""
    @AppStorage("aiModel") private var model: String = ""
    @State private var key: String = Keychain.get("aiKey") ?? ""
    @State private var expanded = false
    @State private var testing = false
    @State private var testResult: String? = nil
    @State private var showGuide = false

    var body: some View {
        VStack(spacing: 0) {
            // AI 状态
            Button { withAnimation(.snappy) { expanded.toggle() } } label: {
                HStack(spacing: 14) {
                    iconBox("sparkles", Theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AI 引擎").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink)
                        Text(AI.statusText).font(.system(size: 12)).foregroundStyle(Theme.faint)
                    }
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.faint)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                VStack(alignment: .leading, spacing: 10) {
                    Text(AI.onDeviceAvailable
                         ? "这台 iPhone 支持本机 Apple 智能，已自动启用（不联网、免费）。也可以再填一个云端模型作为备用。"
                         : "可以填一个云端大模型的 API Key（比如智谱 GLM-4-Flash 免费版，到 open.bigmodel.cn 注册领取）。不填也能用内置智能解析。")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)
                    field("API Key", text: $key, secure: true)
                    field("接口地址（默认智谱）", text: $endpoint, secure: false)
                    field("模型（默认 glm-4-flash）", text: $model, secure: false)
                    HStack {
                        Button {
                            Keychain.set("aiKey", key.trimmingCharacters(in: .whitespacesAndNewlines))
                            test()
                        } label: {
                            HStack(spacing: 6) {
                                if testing { ProgressView().controlSize(.mini) }
                                Text("保存并测试")
                            }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16).padding(.vertical, 9)
                            .background(Capsule().fill(Theme.accentGradient))
                        }
                        .buttonStyle(KeyPress())
                        if let r = testResult {
                            Text(r).font(.system(size: 12, weight: .medium))
                                .foregroundStyle(r.hasPrefix("✓") ? Theme.income : Theme.warn)
                                .lineLimit(2)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
                .transition(.opacity)
            }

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

    @ViewBuilder
    private func field(_ title: String, text: Binding<String>, secure: Bool) -> some View {
        Group {
            if secure { SecureField(title, text: text) } else { TextField(title, text: text) }
        }
        .font(.system(size: 14))
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.6)))
    }

    private func test() {
        testing = true
        testResult = nil
        Task {
            let r = await AI.ask(system: "只回答两个字：可以", prompt: "能用吗", timeout: 12)
            await MainActor.run {
                testing = false
                testResult = r == nil ? "✗ 连接失败，检查 Key 和网络" : "✓ 已连接 \(AI.statusText)"
            }
        }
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
