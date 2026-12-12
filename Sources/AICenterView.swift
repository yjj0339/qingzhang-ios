import SwiftUI

// MARK: - AI 引擎设置中心

struct AICenterView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = AIStore.shared
    @ObservedObject private var local = LocalLLM.shared
    @State private var showPicker = false
    @State private var editing: EditTarget? = nil
    @State private var confirmDeleteModel = false
    @State private var testText = ""
    @State private var testing = false
    @State private var testSpeed = ""
    @State private var testTask: Task<Void, Never>? = nil

    struct EditTarget: Identifiable {
        var provider: CloudProvider
        var isNew: Bool
        var id: UUID { provider.id }
    }

    var body: some View {
        ZStack {
            FlowBackground()
            ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 16) {
                    header
                    nowCard
                    strategyCard
                    replyCard.id("reply")
                    localCard
                    appleCard
                    cloudCard.id("cloud")
                    extraCard
                    privacyNote
                    Color.clear.frame(height: 30)
                }
                .padding(.horizontal, 18)
                .padding(.top, 18)
            }
            .scrollIndicators(.hidden)
            .onAppear {
                if Launch.args.contains("-aiScroll") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { proxy.scrollTo("cloud", anchor: .center) }
                }
                if Launch.args.contains("-aiStyle") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { proxy.scrollTo("reply", anchor: .top) }
                }
            }
            }
        }
        .presentationDetents([.large])
        .presentationCornerRadius(34)
        .sheet(isPresented: $showPicker) {
            ProviderPicker { preset in
                showPicker = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    editing = EditTarget(provider: CloudProvider.from(preset), isNew: true)
                }
            }
        }
        .sheet(item: $editing) { t in
            ProviderEditor(provider: t.provider, isNew: t.isNew)
        }
        .onAppear {
            local.refresh()
            if Launch.demo && store.providers.isEmpty { Demo.seedProviders() }
            // 模拟器截图用
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                if Launch.args.contains("-aiPicker") { showPicker = true }
                if Launch.args.contains("-aiEditor"), let p = store.providers.first { editing = EditTarget(provider: p, isNew: false) }
            }
        }
        .onDisappear { testTask?.cancel() }
    }

    // MARK: 头部

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("AI 引擎")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.ink)
                Text("手机里的模型 + 云端各家大模型，自动挑最合适的")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.sub)
            }
            Spacer()
            Button("完成") { dismiss() }
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.accent)
        }
    }

    private var nowCard: some View {
        let parse = AI.chain(.parse)
        let chat = AI.chain(.chat)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Circle().fill(chat.isEmpty ? Theme.faint : Theme.income).frame(width: 8, height: 8)
                Text(chat.isEmpty ? "现在只用内置规则" : "大模型已就绪")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.ink)
            }
            routeRow("waveform", "语音记账、读截图", parse)
            routeRow("bubble.left.and.text.bubble.right", "问答和分析", chat)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Theme.accent.opacity(0.10), Theme.accent2.opacity(0.06)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        )
        .glassCard(26)
    }

    private func routeRow(_ icon: String, _ title: String, _ chain: [AIEngineRef]) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Theme.accent.opacity(0.12)))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 12)).foregroundStyle(Theme.sub)
                if chain.isEmpty {
                    Text("内置规则（不用联网，也很准）").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                } else {
                    Text(chain.prefix(3).map { $0.label }.joined(separator: "  →  "))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if chain.count > 3 {
                        Text("还有 \(chain.count - 3) 个备用").font(.system(size: 11)).foregroundStyle(Theme.faint)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: 策略

    private var strategyCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("先用谁", "slider.horizontal.3")
            ForEach(AIStrategy.allCases) { s in
                Button {
                    withAnimation(.snappy) { store.strategy = s }
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: store.strategy == s ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 19))
                            .foregroundStyle(store.strategy == s ? Theme.accent : Theme.faint.opacity(0.7))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.label).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink)
                            if store.strategy == s {
                                Text(s.detail).font(.system(size: 12)).foregroundStyle(Theme.sub)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 8)
        .glassCard(24)
    }

    // MARK: 回答风格（约束 AI 别啰嗦）

    private var replyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("回答风格", "text.alignleft")
                .padding(.horizontal, -16)
            Picker("长度", selection: $store.replyLength) {
                ForEach(ReplyLength.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            Text(store.replyLength.detail)
                .font(.system(size: 12)).foregroundStyle(Theme.sub)
            Divider().opacity(0.5)
            Toggle(isOn: $store.plainReply) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("纯文字回答").font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink)
                    Text("不出现 #、*、--- 这些符号和花哨标题").font(.system(size: 12)).foregroundStyle(Theme.faint)
                }
            }
            .tint(Theme.accent)
            Divider().opacity(0.5)
            VStack(alignment: .leading, spacing: 6) {
                Text("我的额外要求").font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink)
                TextField("比如：叫我小晴；多用数字说话；不要劝我省钱", text: $store.replyRule, axis: .vertical)
                    .font(.system(size: 14))
                    .lineLimit(1...4)
                    .fieldBox()
                HStack(spacing: 6) {
                    ForEach(["说重点", "多用数字", "语气轻松", "别说教"], id: \.self) { chip in
                        Button {
                            let r = store.replyRule.trimmingCharacters(in: .whitespaces)
                            if !r.contains(chip) { store.replyRule = r.isEmpty ? chip : r + "；" + chip }
                        } label: {
                            Text("+ " + chip)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.accent)
                                .padding(.horizontal, 9).padding(.vertical, 5)
                                .background(Capsule().fill(Theme.accent.opacity(0.1)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Text("所有聊天、洞察和分析都会遵守这里的设置，回答也会被限制最长字数。")
                .font(.system(size: 11)).foregroundStyle(Theme.faint)
        }
        .padding(16)
        .glassCard(24)
    }

    // MARK: 本地模型

    private var localCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "iphone.gen3")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Theme.accentGradient))
                VStack(alignment: .leading, spacing: 2) {
                    Text("手机里的大模型").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text("通义千问 Qwen3 · 完全离线 · 不花钱 · 账单不出手机")
                        .font(.system(size: 12)).foregroundStyle(Theme.sub)
                }
                Spacer()
                if local.phase == .ready {
                    Toggle("", isOn: $local.enabled).labelsHidden().tint(Theme.accent)
                }
            }

            HStack(spacing: 10) {
                ForEach(LocalModelSpec.all) { m in modelOption(m) }
            }

            localStateView

            if !LocalLLM.deviceSupported {
                Label("模拟器里跑不了，装到 iPhone 上就能用", systemImage: "info.circle")
                    .font(.system(size: 12)).foregroundStyle(Theme.faint)
            }
        }
        .padding(18)
        .glassCard(26)
        .confirmationDialog("删除手机里的模型？", isPresented: $confirmDeleteModel, titleVisibility: .visible) {
            Button("删除，释放 \(LocalLLM.gb(local.spec.totalBytes))", role: .destructive) { local.delete() }
        } message: {
            Text("以后想用可以再下载。")
        }
    }

    private func modelOption(_ m: LocalModelSpec) -> some View {
        let on = local.selectedID == m.id
        let downloaded = local.isComplete(m)
        let busy = local.phase == .downloading
        return Button {
            guard !busy else { return }
            withAnimation(.snappy) { local.selectedID = m.id }
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    Text(m.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    if m.id == LocalModelSpec.recommendedID {
                        Text("推荐").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                            .background(Capsule().fill(Theme.accent))
                    }
                }
                Text(LocalLLM.gb(m.totalBytes) + (downloaded ? " · 已下载" : ""))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(downloaded ? Theme.income : Theme.sub)
                Text(m.note).font(.system(size: 11)).foregroundStyle(Theme.faint)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(on ? Theme.accent.opacity(0.10) : Color.white.opacity(0.5))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(on ? Theme.accent.opacity(0.7) : Theme.line, lineWidth: on ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
        .opacity(busy && !on ? 0.5 : 1)
    }

    @ViewBuilder
    private var localStateView: some View {
        switch local.phase {
        case .notDownloaded:
            VStack(alignment: .leading, spacing: 8) {
                Button { local.download() } label: {
                    Label("下载 \(local.spec.name)（\(LocalLLM.gb(local.spec.totalBytes))）", systemImage: "arrow.down.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Theme.accentGradient))
                }
                .buttonStyle(KeyPress())
                Text("从国内的魔搭社区下载，建议连 Wi-Fi。只要下一次，以后不联网也能用。这台手机内存 \(LocalModelSpec.ramText)。")
                    .font(.system(size: 12)).foregroundStyle(Theme.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .downloading, .paused:
            VStack(alignment: .leading, spacing: 8) {
                ProgressCapsule(ratio: local.progress, color: Theme.accent)
                    .frame(height: 8)
                HStack {
                    Text("\(Int(local.progress * 100))%  ·  \(LocalLLM.gb(Int64(Double(local.spec.totalBytes) * local.progress))) / \(LocalLLM.gb(local.spec.totalBytes))")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(Theme.ink)
                    Spacer()
                    Text(speedText).font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.sub)
                }
                HStack(spacing: 10) {
                    if local.phase == .downloading {
                        smallButton("暂停", "pause.fill", Theme.accent) { local.pause() }
                    } else {
                        smallButton("继续下载", "play.fill", Theme.accent) { local.resume() }
                    }
                    smallButton("取消", "xmark", Theme.warn) { local.delete() }
                    Spacer()
                }
                Text("可以切到别的 App，下载会在后台继续。")
                    .font(.system(size: 11)).foregroundStyle(Theme.faint)
            }
        case .failed(let msg):
            VStack(alignment: .leading, spacing: 8) {
                Label(msg, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.warn)
                smallButton("重试", "arrow.clockwise", Theme.accent) { local.download() }
            }
        case .ready:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.income)
                    Text(local.enabled ? "已就绪，占用 \(LocalLLM.gb(local.spec.totalBytes))" : "已下载，暂时关闭")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                    if local.loading { ProgressView().controlSize(.mini); Text("载入中").font(.system(size: 11)).foregroundStyle(Theme.faint) }
                    Spacer()
                }
                HStack(spacing: 10) {
                    smallButton(testing ? "停止" : "试一下", testing ? "stop.fill" : "sparkles", Theme.accent) { runLocalTest() }
                        .disabled(!LocalLLM.deviceSupported)
                    smallButton("删除", "trash", Theme.warn) { confirmDeleteModel = true }
                    Spacer()
                }
                if !testText.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(testText)
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.ink.opacity(0.88))
                            .fixedSize(horizontal: false, vertical: true)
                        if !testSpeed.isEmpty {
                            Text(testSpeed).font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.faint)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.55)))
                }
            }
        }
    }

    private var speedText: String {
        guard local.phase == .downloading, local.speed > 1000 else { return local.phase == .paused ? "已暂停" : "连接中…" }
        let left = Double(local.spec.totalBytes) * (1 - local.progress) / local.speed
        let mb = local.speed / 1_000_000
        let leftText = left > 90 ? "约 \(Int(left / 60)) 分钟" : "不到 2 分钟"
        return String(format: "%.1f MB/s · ", mb) + leftText
    }

    private func runLocalTest() {
        if testing { testTask?.cancel(); testing = false; return }
        testing = true
        testText = ""
        testSpeed = ""
        let t0 = Date()
        testTask = Task {
            var first: Date? = nil
            var count = 0
            do {
                for try await p in local.stream(system: "你是记账 App「晴账」里的助手，回答简洁友好。",
                                                messages: [ChatMsg(role: "user", content: "用两句话介绍一下你自己，再说说你能帮我做什么。")],
                                                maxTokens: 160, temperature: 0.6) {
                    if first == nil { first = Date() }
                    count += p.count
                    await MainActor.run { testText += p }
                }
                let total = Date().timeIntervalSince(first ?? t0)
                let wait = (first ?? Date()).timeIntervalSince(t0)
                await MainActor.run {
                    testSpeed = String(format: "首字 %.1f 秒 · 每秒约 %.0f 字", wait, Double(count) / max(total, 0.1))
                    testing = false
                }
            } catch {
                await MainActor.run { testText = "出错了：\(error.localizedDescription)"; testing = false }
            }
        }
    }

    // MARK: Apple 智能

    private var appleCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "wand.and.stars")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color(red: 0.63, green: 0.47, blue: 1.0))
                .frame(width: 42, height: 42)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color(red: 0.63, green: 0.47, blue: 1.0).opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text("Apple 智能").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink)
                Text(AI.onDeviceAvailable ? "系统自带，不用下载，也是离线的" : "这台手机没开 Apple 智能（需要 iOS 26 + 支持的机型）")
                    .font(.system(size: 12)).foregroundStyle(Theme.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle("", isOn: Binding(get: { store.useAppleAI && AI.onDeviceAvailable }, set: { store.useAppleAI = $0 }))
                .labelsHidden().tint(Theme.accent)
                .disabled(!AI.onDeviceAvailable)
        }
        .padding(16)
        .glassCard(24)
    }

    // MARK: 云端

    private var cloudCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                sectionTitle("云端大模型", "cloud.fill")
                Spacer()
                Button { showPicker = true } label: {
                    Label("添加", systemImage: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Capsule().fill(Theme.accentGradient))
                }
                .buttonStyle(KeyPress())
                .padding(.trailing, 16)
            }
            if store.providers.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("支持 DeepSeek、通义千问、豆包、Kimi、智谱、文心、混元、硅基流动、Claude、GPT、Gemini 等 20 多家，还能接自己电脑上的 Ollama 和任何兼容接口。")
                        .font(.system(size: 13)).foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("推荐：智谱 GLM-4-Flash、腾讯混元 lite、讯飞星火 lite 都有免费额度。")
                        .font(.system(size: 12)).foregroundStyle(Theme.faint)
                }
                .padding(.horizontal, 16).padding(.bottom, 12)
            } else {
                ForEach(Array(store.providers.enumerated()), id: \.element.id) { i, p in
                    if i > 0 { Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 70) }
                    providerRow(p, index: i)
                }
                Text("从上往下依次尝试，一个不行自动换下一个。长按可以调整顺序。")
                    .font(.system(size: 11)).foregroundStyle(Theme.faint)
                    .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 10)
            }
        }
        .padding(.top, 8)
        .glassCard(24)
    }

    private func providerRow(_ p: CloudProvider, index: Int) -> some View {
        Button { editing = EditTarget(provider: p, isNew: false) } label: {
            HStack(spacing: 12) {
                ProviderBadge(name: p.name, color: p.color, size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.name).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(p.model.isEmpty ? "还没选模型" : p.model)
                        .font(.system(size: 12)).foregroundStyle(Theme.sub).lineLimit(1)
                    statusLine(p)
                }
                Spacer()
                Toggle("", isOn: Binding(get: { p.enabled }, set: { v in store.update(p.id) { $0.enabled = v } }))
                    .labelsHidden().tint(Theme.accent)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if index > 0 {
                Button { move(index, -1) } label: { Label("上移", systemImage: "arrow.up") }
                Button { move(index, -index) } label: { Label("移到最前（最先用）", systemImage: "arrow.up.to.line") }
            }
            if index < store.providers.count - 1 {
                Button { move(index, 1) } label: { Label("下移", systemImage: "arrow.down") }
            }
            Button {
                Task {
                    let r = await CloudClient.test(p)
                    await MainActor.run {
                        store.update(p.id) {
                            if r.ok { $0.lastOK = Date(); $0.lastLatencyMs = r.ms; $0.lastError = nil } else { $0.lastError = r.message }
                        }
                    }
                }
            } label: { Label("测试连接", systemImage: "bolt.horizontal") }
            Button(role: .destructive) { withAnimation { store.remove(p) } } label: { Label("删除", systemImage: "trash") }
        }
    }

    @ViewBuilder
    private func statusLine(_ p: CloudProvider) -> some View {
        if !p.hasKey {
            Text("还没填密钥").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.warn)
        } else if let e = p.lastError {
            Text("✗ " + e).font(.system(size: 11)).foregroundStyle(Theme.warn).lineLimit(1)
        } else if let ms = p.lastLatencyMs {
            Text(String(format: "✓ 可用 · 上次 %.1f 秒", Double(ms) / 1000)).font(.system(size: 11)).foregroundStyle(Theme.income)
        } else {
            Text(p.auth == .none ? "不需要密钥，还没测试" : "已填密钥，还没测试").font(.system(size: 11)).foregroundStyle(Theme.faint)
        }
    }

    private func move(_ i: Int, _ d: Int) {
        let j = i + d
        guard j >= 0, j < store.providers.count else { return }
        withAnimation(.snappy) {
            var list = store.providers
            let item = list.remove(at: i)
            list.insert(item, at: j)
            store.providers = list
        }
    }

    // MARK: 其它

    private var extraCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "text.viewfinder")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.income)
                .frame(width: 42, height: 42)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Theme.income.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text("截图认不出时让 AI 再看一遍").font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink)
                Text("只发送截图里识别出的文字，不发图片").font(.system(size: 12)).foregroundStyle(Theme.faint)
            }
            Spacer()
            Toggle("", isOn: $store.aiForScreenshots).labelsHidden().tint(Theme.accent)
        }
        .padding(16)
        .glassCard(24)
    }

    private var privacyNote: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("隐私说明", systemImage: "lock.shield.fill")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.sub)
            Text("密钥存在系统钥匙串里，只在这台手机上。用手机里的模型和 Apple 智能时，所有内容都不出手机；用云端模型时，只发送这一次要处理的文字和必要的统计摘要。")
                .font(.system(size: 12)).foregroundStyle(Theme.faint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 6)
    }

    private func sectionTitle(_ t: String, _ icon: String) -> some View {
        Label(t, systemImage: icon)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Theme.sub)
            .padding(.horizontal, 16).padding(.vertical, 8)
    }

    private func smallButton(_ title: String, _ icon: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Capsule().fill(color.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }
}

struct ProviderBadge: View {
    let name: String
    let color: Color
    var size: CGFloat = 40
    var body: some View {
        Text(String(name.prefix(1)))
            .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                    .fill(LinearGradient(colors: [color.opacity(0.85), color], startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .shadow(color: color.opacity(0.25), radius: 4, x: 0, y: 2)
    }
}

// MARK: - 选择厂商

struct ProviderPicker: View {
    @Environment(\.dismiss) private var dismiss
    let onPick: (ProviderPreset) -> Void
    private let groups = ["国内", "海外", "本地网络", "自定义"]
    private let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        ZStack {
            FlowBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Text("添加云端模型").font(.system(size: 24, weight: .bold, design: .rounded)).foregroundStyle(Theme.ink)
                        Spacer()
                        Button("取消") { dismiss() }.font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.sub)
                    }
                    ForEach(groups, id: \.self) { g in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(g).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.sub).padding(.leading, 4)
                            LazyVGrid(columns: cols, spacing: 10) {
                                ForEach(Presets.all.filter { $0.region == g }) { p in
                                    Button { onPick(p) } label: { card(p) }.buttonStyle(KeyPress())
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .scrollIndicators(.hidden)
        }
        .presentationDetents([.large])
    }

    private func card(_ p: ProviderPreset) -> some View {
        HStack(spacing: 10) {
            ProviderBadge(name: p.name, color: p.color, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Text(p.tag.isEmpty ? (p.models.first ?? "任意模型") : p.tag)
                    .font(.system(size: 11)).foregroundStyle(p.tag.isEmpty ? Theme.faint : Theme.income)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .glassCard(18)
    }
}

// MARK: - 编辑一个云端模型

struct ProviderEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = AIStore.shared
    @State private var p: CloudProvider
    let isNew: Bool
    @State private var key: String
    @State private var showKey = false
    @State private var models: [String]
    @State private var fetching = false
    @State private var fetchMsg: String? = nil
    @State private var testing = false
    @State private var testResult: (ok: Bool, text: String)? = nil
    @State private var advanced = false
    @State private var confirmDelete = false
    @State private var modelSearch = ""

    init(provider: CloudProvider, isNew: Bool) {
        _p = State(initialValue: provider)
        self.isNew = isNew
        _key = State(initialValue: isNew ? "" : provider.key)
        let preset = provider.preset?.models ?? []
        var list = preset
        for m in provider.cachedModels where !list.contains(m) { list.append(m) }
        _models = State(initialValue: list)
        _advanced = State(initialValue: provider.presetID.hasPrefix("custom"))
    }

    private var preset: ProviderPreset? { p.preset }
    private var extraBodyValid: Bool {
        let t = p.extraBody.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return true }
        guard let d = t.data(using: .utf8) else { return false }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] != nil
    }
    private var canSave: Bool { !p.name.isEmpty && URL(string: p.baseURL)?.host != nil && !p.model.isEmpty && extraBodyValid }
    private var shownModels: [String] {
        let q = modelSearch.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty ? models : models.filter { $0.lowercased().contains(q) }
    }

    var body: some View {
        ZStack {
            FlowBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Button("取消") { cancel() }.font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.sub)
                        Spacer()
                        Button(isNew ? "添加" : "保存") { save() }
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(canSave ? Theme.accent : Theme.faint)
                            .disabled(!canSave)
                    }
                    HStack(spacing: 14) {
                        ProviderBadge(name: p.name.isEmpty ? "?" : p.name, color: p.color, size: 52)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(p.name.isEmpty ? "自定义" : p.name)
                                .font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(Theme.ink)
                            Text(p.proto.label + (preset?.tag.isEmpty == false ? " · " + preset!.tag : ""))
                                .font(.system(size: 12)).foregroundStyle(Theme.sub)
                        }
                    }

                    if let note = preset?.note, !note.isEmpty {
                        Label(note, systemImage: "lightbulb.fill")
                            .font(.system(size: 12)).foregroundStyle(Theme.sub)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(red: 1, green: 0.85, blue: 0.4).opacity(0.18)))
                    }

                    group("密钥 API Key") {
                        HStack {
                            Group {
                                if showKey { TextField(p.auth == .none ? "不需要" : "粘贴你的密钥", text: $key) }
                                else { SecureField(p.auth == .none ? "不需要" : "粘贴你的密钥", text: $key) }
                            }
                            .font(.system(size: 15, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .disabled(p.auth == .none)
                            Button { showKey.toggle() } label: {
                                Image(systemName: showKey ? "eye.slash" : "eye").foregroundStyle(Theme.faint)
                            }
                            if UIPasteboard.general.hasStrings {
                                Button("粘贴") { key = (UIPasteboard.general.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
                                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent)
                            }
                        }
                        .fieldBox()
                        if let u = preset?.keyURL, !u.isEmpty, let url = URL(string: u) {
                            Link(destination: url) {
                                Label("去官网申请密钥", systemImage: "arrow.up.right.square")
                                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accent)
                            }
                        }
                    }

                    group("模型") {
                        TextField("模型名，比如 deepseek-chat", text: $p.model)
                            .font(.system(size: 15, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .fieldBox()
                        if models.count > 8 {
                            TextField("搜索模型", text: $modelSearch)
                                .font(.system(size: 13))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .fieldBox()
                        }
                        if !shownModels.isEmpty {
                            FlowChips(items: Array(shownModels.prefix(60)), selected: p.model) { p.model = $0 }
                        }
                        HStack(spacing: 10) {
                            Button { fetchModels() } label: {
                                HStack(spacing: 5) {
                                    if fetching { ProgressView().controlSize(.mini) } else { Image(systemName: "arrow.down.circle") }
                                    Text("获取全部模型")
                                }
                                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent)
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(Capsule().fill(Theme.accent.opacity(0.12)))
                            }
                            .buttonStyle(.plain)
                            .disabled(fetching)
                            if let m = fetchMsg {
                                Text(m).font(.system(size: 12)).foregroundStyle(m.hasPrefix("✓") ? Theme.income : Theme.warn).lineLimit(2)
                            }
                        }
                    }

                    group("识图模型（拍食物算热量用）") {
                        TextField(p.preset?.vision == "=" ? "留空 = 用上面的模型" : "比如 glm-4v-flash，留空表示不用", text: Binding(
                            get: { p.visionModel ?? (p.preset?.vision == "=" ? "" : (p.preset?.vision ?? "")) },
                            set: { v in
                                let t = v.trimmingCharacters(in: .whitespaces)
                                p.visionModel = (p.preset?.vision == "=" && t.isEmpty) ? "=" : t
                            }))
                            .font(.system(size: 15, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .fieldBox()
                        Text("拍一张饭菜照片，用这个模型认出是什么、估算份量和热量。需要模型支持看图。")
                            .font(.system(size: 11)).foregroundStyle(Theme.faint)
                    }

                    group("连接测试") {
                        HStack(spacing: 10) {
                            Button { test() } label: {
                                HStack(spacing: 6) {
                                    if testing { ProgressView().controlSize(.mini).tint(.white) } else { Image(systemName: "bolt.fill") }
                                    Text(testing ? "测试中…" : "测试一下")
                                }
                                .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 16).padding(.vertical, 9)
                                .background(Capsule().fill(Theme.accentGradient))
                            }
                            .buttonStyle(KeyPress())
                            .disabled(testing || !canSave)
                            if let r = testResult {
                                Text(r.text).font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(r.ok ? Theme.income : Theme.warn)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    Button { withAnimation(.snappy) { advanced.toggle() } } label: {
                        HStack {
                            Text("高级设置").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.sub)
                            Image(systemName: advanced ? "chevron.up" : "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.faint)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if advanced { advancedSection }

                    if !isNew {
                        Button(role: .destructive) { confirmDelete = true } label: {
                            Text("删除这个模型")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.warn)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .glassCard(16)
                        }
                        .buttonStyle(.plain)
                    }
                    Color.clear.frame(height: 20)
                }
                .padding(20)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .presentationDetents([.large])
        .interactiveDismissDisabled(isNew && !key.isEmpty)
        .confirmationDialog("删除「\(p.name)」？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) { store.remove(p); dismiss() }
        }
    }

    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            group("名称") {
                TextField("显示的名字", text: $p.name).font(.system(size: 15)).fieldBox()
            }
            group("接口地址") {
                TextField("https://…/v1", text: $p.baseURL)
                    .font(.system(size: 14, design: .monospaced))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .fieldBox()
                Text("实际请求：" + (CloudClient.chatURL(p)?.absoluteString ?? "地址不对"))
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.faint)
                    .lineLimit(2)
            }
            group("接口格式") {
                Picker("", selection: $p.proto) {
                    ForEach(AIProtocol.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            group("密钥放在哪") {
                Picker("", selection: $p.auth) {
                    ForEach(AuthStyle.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.menu)
                .tint(Theme.accent)
            }
            group("回答风格（温度 \(String(format: "%.1f", p.temperature))）") {
                Slider(value: $p.temperature, in: 0...1.5, step: 0.1).tint(Theme.accent)
                HStack {
                    Text("严谨").font(.system(size: 11)).foregroundStyle(Theme.faint)
                    Spacer()
                    Text("有创意").font(.system(size: 11)).foregroundStyle(Theme.faint)
                }
            }
            group("最长回答") {
                Stepper(value: $p.maxTokens, in: 256...16384, step: 256) {
                    Text("\(p.maxTokens) 个 token").font(.system(size: 14).monospacedDigit()).foregroundStyle(Theme.ink)
                }
            }
            group("额外请求头（每行一个 名字: 值）") {
                TextEditor(text: $p.extraHeaders)
                    .font(.system(size: 13, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 60)
                    .fieldBox()
            }
            group("额外请求参数（JSON）") {
                TextEditor(text: $p.extraBody)
                    .font(.system(size: 13, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 60)
                    .fieldBox()
                if !extraBodyValid {
                    Text("不是正确的 JSON，比如 {\"top_p\": 0.8}").font(.system(size: 11)).foregroundStyle(Theme.warn)
                }
            }
        }
        .transition(.opacity)
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.sub)
            content()
        }
    }

    private func save() {
        store.upsert(p, key: p.auth == .none ? "" : key)
        dismiss()
    }

    private func cancel() {
        if isNew { Keychain.set("provider." + p.id.uuidString, "") }
        dismiss()
    }

    private func fetchModels() {
        fetching = true
        fetchMsg = nil
        let snapshot = p
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                let list = try await CloudClient.listModels(snapshot, key: k)
                await MainActor.run {
                    fetching = false
                    if list.isEmpty { fetchMsg = "对方没有返回模型列表，手动填模型名就行" }
                    else {
                        var merged = list
                        for m in (preset?.models ?? []).reversed() where !merged.contains(m) { merged.insert(m, at: 0) }
                        models = merged
                        p.cachedModels = list
                        fetchMsg = "✓ 找到 \(list.count) 个模型"
                    }
                }
            } catch {
                await MainActor.run { fetching = false; fetchMsg = error.localizedDescription }
            }
        }
    }

    private func test() {
        testing = true
        testResult = nil
        // 先把密钥存起来，测试要用
        Keychain.set("provider." + p.id.uuidString, p.auth == .none ? "" : key.trimmingCharacters(in: .whitespacesAndNewlines))
        let snapshot = p
        Task {
            let r = await CloudClient.test(snapshot)
            await MainActor.run {
                testing = false
                if r.ok {
                    p.lastOK = Date(); p.lastLatencyMs = r.ms; p.lastError = nil
                    testResult = (true, String(format: "✓ 连上了，用时 %.1f 秒", Double(r.ms) / 1000))
                } else {
                    p.lastError = r.message
                    testResult = (false, "✗ " + r.message)
                }
            }
        }
    }
}

/// 自动换行的选择小标签
struct FlowChips: View {
    let items: [String]
    let selected: String
    let onTap: (String) -> Void

    var body: some View {
        WrapLayout(spacing: 7) {
            ForEach(items, id: \.self) { m in
                Button { onTap(m) } label: {
                    Text(m)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(m == selected ? .white : Theme.ink.opacity(0.8))
                        .lineLimit(1)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Capsule().fill(m == selected ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.6))))
                        .overlay(Capsule().strokeBorder(Theme.line, lineWidth: m == selected ? 0 : 1))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct WrapLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(ProposedViewSize(width: maxW, height: nil))
            if x > 0 && x + s.width > maxW { y += rowH + spacing; x = 0; rowH = 0 }
            x += s.width + spacing
            rowH = max(rowH, s.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, maxW), height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            if x > bounds.minX && x + s.width > bounds.maxX { y += rowH + spacing; x = bounds.minX; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: min(s.width, bounds.width), height: s.height))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}

extension View {
    func fieldBox() -> some View {
        self
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.65)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
    }
}
