import SwiftUI
import UIKit
import SwiftData
import PhotosUI
import Photos

/// AI 速记：说一句话 / 选几张截图 → 自动拆成账单、待办、打卡… → 确认保存
struct CaptureView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    @StateObject private var voice = VoiceInput()

    @State private var items: [ParsedItem]
    @State private var typed = ""
    @State private var showTyping = false
    @State private var refining = false
    @State private var scanning = false
    @State private var picks: [PhotosPickerItem] = []
    @State private var showKeypad = false
    @State private var savedCount = 0
    @State private var toast: String? = nil
    @State private var hintIndex = 0
    @State private var lastBatch: Set<UUID> = []      // 上一句话识别出来的条目（改文字后整批替换）
    @State private var editingVoice = false
    @State private var ocrRaw = ""
    @State private var showRaw = false
    @State private var editingItem: ParsedItem? = nil
    @State private var aiScanned = false
    @ObservedObject private var local = LocalLLM.shared
    @Query private var habitsQ: [Habit]
    @FocusState private var typingFocused: Bool

    private let hints = [
        "午饭三十五，打车十八块",
        "明天下午三点开会，提醒我带电脑",
        "今天喝了两杯水，跑步打卡",
        "工资到账一万二",
        "专注学习了四十五分钟",
        "下个月20号妈妈生日倒数"
    ]

    init(prefill: [ParsedItem] = []) {
        _items = State(initialValue: prefill.isEmpty && Launch.demo && Launch.args.contains("-capture")
                       ? SmartParser.parse("午饭三十五，瑞幸生椰拿铁十九块九，明天下午三点开会，今天喝了两杯水")
                       : prefill)
    }

    var body: some View {
        ZStack {
            FlowBackground()
            VStack(spacing: 14) {
                topBar
                transcriptCard
                if items.isEmpty {
                    hintCard
                    Spacer(minLength: 0)
                } else {
                    resultList
                }
                bottomControls
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            if let t = toast {
                VStack {
                    Label(t, systemImage: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.income)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .glassCard(20)
                        .padding(.top, 60)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .presentationDetents([.large])
        .presentationCornerRadius(34)
        .presentationDragIndicator(.visible)
        .sensoryFeedback(.success, trigger: savedCount)
        .sensoryFeedback(.impact(weight: .light), trigger: voice.isRecording)
        .onChange(of: voice.finalTick) { _, _ in
            if !voice.finalText.isEmpty { handleText(voice.finalText, replaceLast: false) }
        }
        .onAppear {
            voice.vocabulary = habitsQ.map { $0.name } + Array(MerchantMemory.all.keys.prefix(60))
            voice.warmUp()
            local.warmUp()
        }
        .sheet(item: $editingItem) { it in
            EditParsedSheet(item: it) { updated in
                if let i = items.firstIndex(where: { $0.id == updated.id }) { items[i] = updated }
            }
        }
        .sheet(isPresented: $showRaw) { RawTextSheet(text: ocrRaw) }
        .onChange(of: picks) { _, newPicks in
            if !newPicks.isEmpty { scanPicks(newPicks) }
        }
        .sheet(isPresented: $showKeypad) { AddEntryView(editing: nil) }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_600_000_000)
                withAnimation(.easeInOut(duration: 0.4)) { hintIndex = (hintIndex + 1) % hints.count }
            }
        }
    }

    // MARK: 顶部

    private var topBar: some View {
        HStack {
            GlassIconButton(title: "关闭", systemImage: "xmark") { voice.stop(); dismiss() }
            Spacer()
            VStack(spacing: 2) {
                Text("AI 速记")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.ink)
                HStack(spacing: 4) {
                    Circle().fill(AI.available ? Theme.income : Theme.accent).frame(width: 6, height: 6)
                    Text(AI.statusText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.sub)
                }
            }
            Spacer()
            GlassIconButton(title: "打字", systemImage: showTyping ? "keyboard.chevron.compact.down" : "keyboard") {
                showTyping.toggle()
                if showTyping { typingFocused = true }
            }
        }
    }

    private var transcriptCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showTyping {
                HStack {
                    TextField("打一句话，比如：午饭35 打车18", text: $typed, axis: .vertical)
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.ink)
                        .focused($typingFocused)
                        .submitLabel(.done)
                        .onSubmit { submitTyped() }
                    Button {
                        submitTyped()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(typed.isEmpty ? Theme.faint : Theme.accent)
                    }
                    .disabled(typed.isEmpty)
                }
            } else if voice.preparing {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在准备本机语音模型（第一次需要联网下载一下）…")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.sub)
                }
            } else if voice.isRecording || !voice.text.isEmpty {
                Text(voice.text.isEmpty ? "正在听…" : voice.text)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(voice.text.isEmpty ? Theme.faint : Theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .animation(.easeOut(duration: 0.15), value: voice.text)
                if !voice.isRecording && !voice.text.isEmpty {
                    HStack(spacing: 14) {
                        Button {
                            typed = voice.text
                            editingVoice = true
                            showTyping = true
                            typingFocused = true
                        } label: {
                            Label("听错了？改文字", systemImage: "pencil")
                        }
                        if !voice.engineName.isEmpty {
                            Text(voice.engineName).foregroundStyle(Theme.faint)
                        }
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.accent)
                }
            } else {
                Text("点下面的麦克风，说一句话就行")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.sub)
            }
            if let e = voice.errorText {
                Text(e).font(.system(size: 12)).foregroundStyle(Theme.warn)
            }
            if refining || scanning {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(scanning ? (aiScanned ? "AI 正在读截图…" : "正在识别截图里的账单…") : "AI 正在精修…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.accent)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 90, alignment: .topLeading)
        .glassCard(26)
    }

    private var hintCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("试试这样说")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.sub)
            Text("“\(hints[hintIndex])”")
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.ink)
                .id(hintIndex)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            Rectangle().fill(Theme.line).frame(height: 1)
            VStack(alignment: .leading, spacing: 10) {
                capability("arrow.up.right.circle.fill", Theme.accent, "一句话记多笔账，自动分好类")
                capability("photo.on.rectangle.angled", Color(red: 0.13, green: 0.65, blue: 0.55), "选微信 / 支付宝截图，自动识别金额和商家")
                capability("checklist", Color(red: 1.0, green: 0.58, blue: 0.33), "说时间就变成待办，到点提醒")
                capability("flame.fill", Color(red: 1.0, green: 0.47, blue: 0.63), "“喝了两杯水”“跑步了” 自动打卡")
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(26)
    }

    private func capability(_ icon: String, _ color: Color, _ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 28, height: 28)
                .background(Circle().fill(color.opacity(0.14)))
            Text(text)
                .font(.system(size: 14))
                .foregroundStyle(Theme.ink.opacity(0.8))
        }
    }

    // MARK: 结果

    private var resultList: some View {
        VStack(spacing: 10) {
            HStack {
                Text("识别到 \(items.count) 条")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text("点一条可以修改")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.faint)
                Spacer()
                if !ocrRaw.isEmpty {
                    Button("识别原文") { showRaw = true }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.accent)
                        .padding(.trailing, 8)
                }
                Button("清空") { withAnimation { items.removeAll(); voice.text = ""; ocrRaw = "" } }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.sub)
            }
            .padding(.horizontal, 4)
            ScrollView {
                VStack(spacing: 10) {
                    ForEach($items) { $it in
                        ParsedCard(item: $it) {
                            withAnimation(.snappy) { items.removeAll { $0.id == it.id } }
                        }
                        .onTapGesture { editingItem = it }
                        .transition(.asymmetric(insertion: .scale(scale: 0.92).combined(with: .opacity), removal: .opacity))
                    }
                }
                .padding(.bottom, 4)
            }
            .scrollIndicators(.hidden)
            Button {
                saveAll()
            } label: {
                Text("全部保存（\(items.count)）")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.accentGradient))
                    .shadow(color: Theme.accent.opacity(0.3), radius: 10, x: 0, y: 5)
            }
            .buttonStyle(KeyPress())
        }
    }

    // MARK: 底部：麦克风 + 截图 + 键盘

    private var bottomControls: some View {
        HStack(alignment: .center) {
            PhotosPicker(selection: $picks, maxSelectionCount: 9, matching: .images, photoLibrary: .shared()) {
                sideButton("photo.on.rectangle.angled", "截图记账")
            }
            Spacer()
            MicButton(recording: voice.isRecording, level: voice.level) {
                if voice.isRecording { voice.stop() } else { showTyping = false; voice.start() }
            }
            Spacer()
            Button { showKeypad = true } label: {
                sideButton("number", "键盘记账")
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.top, 4)
    }

    private func sideButton(_ icon: String, _ title: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 56, height: 56)
                .glassCard(28)
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.sub)
        }
    }

    // MARK: 逻辑

    private func submitTyped() {
        let t = typed
        typed = ""
        if editingVoice {
            editingVoice = false
            voice.text = t
            handleText(t, replaceLast: true)
        } else {
            handleText(t, replaceLast: false)
        }
    }

    /// 用你以前改过的分类
    private func applyMemory(_ list: [ParsedItem]) -> [ParsedItem] {
        list.map { x in
            var it = x
            if it.kind == .expense || it.kind == .income, let c = MerchantMemory.lookup(it.title),
               Cats.list(income: it.kind == .income).contains(where: { $0.id == c }) { it.category = c }
            return it
        }
    }

    private func handleText(_ text: String, replaceLast: Bool) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let quick = applyMemory(Recognizer.parse(t))
        withAnimation(.snappy) {
            if replaceLast { items.removeAll { lastBatch.contains($0.id) } }
            items += quick
        }
        lastBatch = Set(quick.map { $0.id })
        guard !AI.chain(.parse).isEmpty else { return }
        refining = true
        let quickIDs = Set(quick.map { $0.id })
        Task {
            let refined = await AI.parse(t)
            await MainActor.run {
                refining = false
                if let r = refined, !r.isEmpty {
                    withAnimation(.snappy) {
                        items.removeAll { quickIDs.contains($0.id) }
                        let refinedItems = applyMemory(r.map { var x = $0; x.source = "voice"; return x })
                        items += refinedItems
                        lastBatch = Set(refinedItems.map { $0.id })
                    }
                }
            }
        }
    }

    private func scanPicks(_ list: [PhotosPickerItem]) {
        scanning = true
        aiScanned = false
        Task {
            var found: [ParsedItem] = []
            var raws: [String] = []
            for p in list {
                if let data = try? await p.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    // 用截图拍下的时间当付款时间（页面上没写时间时）
                    var shotDate = Date()
                    if let id = p.itemIdentifier,
                       let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject,
                       let d = asset.creationDate { shotDate = d }
                    let r = await BillScanner.scanDetailed(img, date: shotDate)
                    var got: [ParsedItem] = []
                    // 1) 手机里有模型（下载好的 Qwen / Apple 智能）：先让它读懂整张截图，更准，内容不出手机
                    if !r.raw.isEmpty, AI.localAvailable, let ai = await AI.parseOCR(r.raw, shotDate: shotDate, localOnly: true) {
                        await MainActor.run { aiScanned = true }
                        got = applyMemory(ai)
                    }
                    // 2) 规则识别兜底
                    if got.isEmpty { got = r.items }
                    // 3) 规则也认不出来，才交给云端模型看一遍识别出的文字
                    if got.isEmpty, !r.raw.isEmpty, let ai = await AI.parseOCR(r.raw, shotDate: shotDate) {
                        await MainActor.run { aiScanned = true }
                        got = applyMemory(ai)
                    }
                    found += got
                    raws.append(r.raw)
                }
            }
            found = BillScanner.dedupe(found)
            await MainActor.run {
                scanning = false
                picks = []
                ocrRaw = raws.joined(separator: "\n\n———— 下一张 ————\n\n")
                withAnimation(.snappy) { items += found }
                if found.isEmpty { voice.errorText = "截图里没找到支付金额，换一张账单详情页试试" }
            }
        }
    }

    private func saveAll() {
        let r = Saver.save(items, ctx: ctx)
        savedCount += 1
        var msg = "已保存 \(r.saved) 条"
        if r.skipped > 0 { msg += "，\(r.skipped) 条重复已跳过" }
        withAnimation(.snappy) { toast = msg; items = []; voice.text = "" }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { dismiss() }
    }
}

struct MicButton: View {
    let recording: Bool
    let level: Float
    let action: () -> Void
    @State private var pulse = false

    var body: some View {
        Button(action: action) {
            ZStack {
                if recording {
                    Circle()
                        .fill(Theme.accent.opacity(0.18))
                        .frame(width: 96 + CGFloat(level) * 50, height: 96 + CGFloat(level) * 50)
                        .animation(.easeOut(duration: 0.1), value: level)
                    Circle()
                        .stroke(Theme.accent.opacity(0.35), lineWidth: 2)
                        .frame(width: 112, height: 112)
                        .scaleEffect(pulse ? 1.25 : 0.95)
                        .opacity(pulse ? 0 : 1)
                        .animation(.easeOut(duration: 1.2).repeatForever(autoreverses: false), value: pulse)
                }
                Circle()
                    .fill(recording ? AnyShapeStyle(Theme.warn) : AnyShapeStyle(Theme.accentGradient))
                    .frame(width: 84, height: 84)
                    .shadow(color: (recording ? Theme.warn : Theme.accent).opacity(0.4), radius: 18, x: 0, y: 8)
                Image(systemName: recording ? "stop.fill" : "mic.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 130, height: 130)
        }
        .buttonStyle(KeyPress())
        .onChange(of: recording) { _, r in pulse = r }
        .accessibilityLabel(recording ? "停止录音" : "开始说话")
    }
}

/// 识别结果卡片：可以改类型、改分类、删掉
struct ParsedCard: View {
    @Binding var item: ParsedItem
    let onDelete: () -> Void

    private var color: Color {
        switch item.kind {
        case .expense: return Cats.get(item.category).color
        case .income: return Theme.income
        case .todo: return Color(red: 1.0, green: 0.58, blue: 0.33)
        case .habit: return Color(red: 1.0, green: 0.47, blue: 0.63)
        case .focus: return Color(red: 0.63, green: 0.47, blue: 1.0)
        case .countdown: return Color(red: 0.27, green: 0.75, blue: 0.90)
        case .food: return (Meal(rawValue: item.meal) ?? .snack).color
        }
    }
    private var icon: String {
        (item.kind == .expense || item.kind == .income) ? Cats.get(item.category).symbol : item.kind.symbol
    }
    private var detail: String {
        let df = item.hasTime ? Fmt.make("M月d日 HH:mm") : Fmt.make("M月d日")
        switch item.kind {
        case .expense, .income:
            var s = Cats.get(item.category).name + " · " + Fmt.dayTitle(item.date)
            if item.source == "screenshot" { s += " · 截图" }
            return s
        case .todo: return Fmt.due(item.date, hasTime: item.hasTime)
        case .habit: return "打卡 \(item.count) 次 · " + Fmt.dayTitle(item.date)
        case .focus: return "\(item.minutes) 分钟"
        case .countdown: return df.string(from: item.date)
        case .food:
            let m = Meal(rawValue: item.meal) ?? Meal.guess(item.date)
            if m == .exercise { return "运动消耗 · " + Fmt.dayTitle(item.date) }
            var s = m.label
            if item.grams > 0 { s += " · \(Int(item.grams.rounded()))克" }
            if item.needsCheck { s += " · 热量待确认" }
            return s
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(color.opacity(0.16))
                Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(color)
            }
            .frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    kindMenu
                    Text(item.title.isEmpty ? item.kind.label : item.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                }
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.faint)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if item.kind == .food {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(item.kcal > 0 ? (item.meal == "exercise" ? "-" : "") + "\(item.kcal)" : "?")
                        .font(Theme.money(18))
                        .foregroundStyle(item.kcal > 0 ? Theme.ink : Theme.warn)
                        .monospacedDigit()
                    Text("千卡").font(.system(size: 9)).foregroundStyle(Theme.faint)
                }
            }
            if item.kind == .expense || item.kind == .income {
                Text((item.kind == .income ? "+" : "-") + Money.str(item.cents))
                    .font(Theme.money(18))
                    .foregroundStyle(item.kind == .income ? Theme.income : Theme.ink)
                    .monospacedDigit()
            }
            Button(action: onDelete) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.faint)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Theme.ink.opacity(0.05)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .glassCard(22)
        .contextMenu {
            if item.kind == .expense || item.kind == .income {
                ForEach(Cats.list(income: item.kind == .income)) { c in
                    Button {
                        item.category = c.id
                        MerchantMemory.remember(item.merchant.isEmpty ? item.title : item.merchant, c.id)
                    } label: { Label(c.name, systemImage: c.symbol) }
                }
            }
        }
    }

    private var kindMenu: some View {
        Menu {
            ForEach(ItemKind.allCases, id: \.self) { k in
                Button {
                    item.kind = k
                    if k == .expense && !Cats.expense.contains(where: { $0.id == item.category }) {
                        item.category = SmartParser.category(for: item.title, income: false)
                    }
                    if k == .income && !Cats.incomeList.contains(where: { $0.id == item.category }) {
                        item.category = SmartParser.category(for: item.title, income: true)
                    }
                } label: { Label(k.label, systemImage: k.symbol) }
            }
        } label: {
            Text(item.kind.label)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(color)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(color.opacity(0.14)))
        }
    }
}

/// 点一条识别结果 → 改金额、名称、分类、时间。改过的分类会被记住。
struct EditParsedSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var item: ParsedItem
    @State private var amountText: String
    private let original: ParsedItem
    let onSave: (ParsedItem) -> Void

    init(item: ParsedItem, onSave: @escaping (ParsedItem) -> Void) {
        _item = State(initialValue: item)
        _amountText = State(initialValue: item.cents > 0 ? Money.plain(item.cents) : "")
        original = item
        self.onSave = onSave
    }

    private var isMoney: Bool { item.kind == .expense || item.kind == .income }

    var body: some View {
        NavigationStack {
            ZStack {
                FlowBackground()
                ScrollView {
                    VStack(spacing: 14) {
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                ForEach(ItemKind.allCases, id: \.self) { k in
                                    Button {
                                        item.kind = k
                                        if (k == .expense || k == .income) && !Cats.list(income: k == .income).contains(where: { $0.id == item.category }) {
                                            item.category = SmartParser.category(for: item.title, income: k == .income)
                                        }
                                    } label: {
                                        Label(k.label, systemImage: k.symbol)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(item.kind == k ? .white : Theme.ink)
                                            .padding(.horizontal, 12).padding(.vertical, 8)
                                            .background(Capsule().fill(item.kind == k ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.7))))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .scrollIndicators(.hidden)

                        VStack(spacing: 0) {
                            row("名称") {
                                TextField(isMoney ? "商家或用途" : "内容", text: $item.title)
                                    .multilineTextAlignment(.trailing)
                            }
                            if isMoney {
                                Divider().padding(.leading, 16)
                                row("金额") {
                                    TextField("0.00", text: $amountText)
                                        .keyboardType(.decimalPad)
                                        .multilineTextAlignment(.trailing)
                                        .font(Theme.money(20))
                                }
                            }
                            if item.kind == .food {
                                Divider().padding(.leading, 16)
                                row("热量") {
                                    TextField("千卡", value: $item.kcal, format: .number)
                                        .keyboardType(.numberPad)
                                        .multilineTextAlignment(.trailing)
                                        .font(Theme.money(20))
                                }
                                Divider().padding(.leading, 16)
                                row("份量") {
                                    TextField("克", value: $item.grams, format: .number)
                                        .keyboardType(.decimalPad)
                                        .multilineTextAlignment(.trailing)
                                }
                                Divider().padding(.leading, 16)
                                row("哪一顿") {
                                    Picker("", selection: $item.meal) {
                                        ForEach(Meal.allCases) { Text($0.label).tag($0.rawValue) }
                                    }
                                    .labelsHidden()
                                }
                            }
                            if item.kind == .habit {
                                Divider().padding(.leading, 16)
                                row("次数") { Stepper("\(item.count) 次", value: $item.count, in: 1...99) }
                            }
                            if item.kind == .focus {
                                Divider().padding(.leading, 16)
                                row("时长") { Stepper("\(item.minutes) 分钟", value: $item.minutes, in: 1...600, step: 5) }
                            }
                            Divider().padding(.leading, 16)
                            row("时间") {
                                DatePicker("", selection: $item.date,
                                           displayedComponents: item.kind == .countdown ? [.date] : [.date, .hourAndMinute])
                                    .labelsHidden()
                            }
                        }
                        .glassCard(22)

                        if isMoney {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 12) {
                                ForEach(Cats.list(income: item.kind == .income)) { c in
                                    Button { item.category = c.id } label: {
                                        VStack(spacing: 5) {
                                            CatIcon(cat: c, size: 42)
                                                .overlay(Circle().stroke(c.color, lineWidth: item.category == c.id ? 2.5 : 0).padding(-3))
                                            Text(c.name)
                                                .font(.system(size: 11, weight: item.category == c.id ? .bold : .regular))
                                                .foregroundStyle(item.category == c.id ? Theme.ink : Theme.sub)
                                                .lineLimit(1)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(16)
                            .glassCard(22)
                            Text("改过的分类会记住，下次同一家自动用这个分类")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.faint)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("修改这一条")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { ConfirmButton { save() } }
            }
        }
        .presentationDetents([.large])
    }

    private func row<V: View>(_ title: String, @ViewBuilder _ content: () -> V) -> some View {
        HStack {
            Text(title).font(.system(size: 15)).foregroundStyle(Theme.sub)
            Spacer(minLength: 12)
            content()
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 50)
    }

    private func save() {
        var it = item
        if isMoney, let c = Money.parseCents(amountText.trimmingCharacters(in: .whitespaces)), c > 0 { it.cents = c }
        if it.date != original.date { it.hasTime = true }
        if isMoney && (it.category != original.category || it.title != original.title) {
            MerchantMemory.remember(it.title, it.category)
            if !original.merchant.isEmpty { MerchantMemory.remember(original.merchant, it.category) }
        }
        if it.title != original.title { it.merchant = it.title }
        onSave(it)
        dismiss()
    }
}

/// 截图识别出来的原文，识别不准时可以看看哪里认错了
struct RawTextSheet: View {
    @Environment(\.dismiss) private var dismiss
    let text: String
    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text.isEmpty ? "（没有识别到文字）" : text)
                    .font(.system(size: 14, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .navigationTitle("截图识别原文")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { ConfirmButton { dismiss() } }
                ToolbarItem(placement: .topBarLeading) {
                    ShareLink(item: text) { Image(systemName: "square.and.arrow.up") }
                }
            }
        }
    }
}
