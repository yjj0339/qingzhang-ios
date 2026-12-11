import SwiftUI
import SwiftData

struct AddEntryView: View {
    let editing: Entry?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx

    @State private var isIncome: Bool
    @State private var cat: String
    @State private var expr: String
    @State private var note: String
    @State private var date: Date
    @State private var tick = 0
    @State private var shake: CGFloat = 0
    @State private var savedToast = false
    @State private var savedCount = 0
    @FocusState private var noteFocused: Bool

    init(editing: Entry?) {
        self.editing = editing
        let demoFill = editing == nil && Launch.demo && Launch.showAdd
        _isIncome = State(initialValue: editing?.isIncome ?? false)
        _cat = State(initialValue: editing?.category ?? "food")
        _expr = State(initialValue: editing.map { Money.plain($0.cents) } ?? (demoFill ? "28+12.5" : ""))
        _note = State(initialValue: editing?.note ?? (demoFill ? "午饭和奶茶" : ""))
        _date = State(initialValue: editing?.date ?? Date())
    }

    private var value: Int? { Money.evaluate(expr) }
    private var hasOp: Bool { expr.contains("+") || expr.contains("−") }
    private var cats: [Category] { Cats.list(income: isIncome) }

    var body: some View {
        ZStack {
            FlowBackground()
            VStack(spacing: 14) {
                topBar
                amountPanel
                categoryGrid
                noteRow
                Spacer(minLength: 0)
                Keypad(onKey: press, doneTitle: editing == nil ? "完成" : "保存",
                       showAgain: editing == nil, onAgain: { save(again: true) }, onDone: { save(again: false) })
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 8)

            if savedToast {
                VStack {
                    Label("已记下，继续记下一笔", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.income)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .glassCard(20)
                        .padding(.top, 64)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .presentationDetents([.large])
        .presentationCornerRadius(34)
        .presentationDragIndicator(.visible)
        .sensoryFeedback(.selection, trigger: tick)
        .sensoryFeedback(.success, trigger: savedCount)
        .onChange(of: isIncome) { _, inc in
            if !Cats.list(income: inc).contains(where: { $0.id == cat }) {
                cat = Cats.list(income: inc)[0].id
            }
        }
    }

    private var topBar: some View {
        HStack {
            Button("取消") { dismiss() }
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Theme.sub)
                .frame(width: 60, alignment: .leading)
            Spacer()
            SegToggle(income: $isIncome)
            Spacer()
            if let e = editing {
                Button {
                    ctx.delete(e)
                    dismiss()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Theme.warn)
                }
                .frame(width: 60, alignment: .trailing)
            } else {
                Color.clear.frame(width: 60, height: 1)
            }
        }
    }

    private var amountPanel: some View {
        let c = Cats.get(cat)
        return HStack(alignment: .center, spacing: 14) {
            CatIcon(cat: c, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(hasOp ? expr : c.name)
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.sub)
                    .lineLimit(1)
                    .truncationMode(.head)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("¥")
                        .font(Theme.money(22, .medium))
                    Text(displayAmount)
                        .font(Theme.money(42))
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                .foregroundStyle(expr.isEmpty ? Theme.faint : (isIncome ? Theme.income : Theme.ink))
                .monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .glassCard(26)
        .offset(x: shake)
        .animation(.snappy(duration: 0.15), value: expr)
    }

    private var displayAmount: String {
        if expr.isEmpty { return "0.00" }
        if hasOp { return Money.str(value ?? 0) }
        return expr
    }

    private var categoryGrid: some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 6), count: 5)
        return LazyVGrid(columns: cols, spacing: 10) {
            ForEach(cats) { c in
                Button {
                    tick += 1
                    withAnimation(.snappy(duration: 0.22)) { cat = c.id }
                } label: {
                    VStack(spacing: 5) {
                        CatIcon(cat: c, size: 44)
                            .overlay(
                                Circle().stroke(c.color, lineWidth: cat == c.id ? 2 : 0)
                                    .padding(-3)
                            )
                            .scaleEffect(cat == c.id ? 1.06 : 1)
                        Text(c.name)
                            .font(.system(size: 12, weight: cat == c.id ? .semibold : .regular))
                            .foregroundStyle(cat == c.id ? Theme.ink : Theme.sub)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 14)
        .glassCard(26)
    }

    private var noteRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "square.and.pencil")
                .foregroundStyle(Theme.faint)
            TextField("添加备注", text: $note)
                .font(.system(size: 15))
                .foregroundStyle(Theme.ink)
                .focused($noteFocused)
                .submitLabel(.done)
            DatePicker("", selection: $date, displayedComponents: .date)
                .labelsHidden()
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .tint(Theme.accent)
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .glassCard(20)
    }

    private var currentSegment: String {
        String(expr.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "+" || $0 == "−" }).last ?? "")
    }

    private func press(_ k: String) {
        tick += 1
        noteFocused = false
        switch k {
        case "⌫":
            if !expr.isEmpty { expr.removeLast() }
        case "+", "−":
            if expr.isEmpty { return }
            if let last = expr.last, last == "+" || last == "−" || last == "." { expr.removeLast() }
            expr.append(k)
        case ".":
            let seg = currentSegment
            if seg.contains(".") { return }
            expr += seg.isEmpty ? "0." : "."
        default:
            let seg = currentSegment
            var key = k
            if key == "00" && (seg.isEmpty || seg == "0" || seg.contains(".")) { key = "0" }
            if let dot = seg.firstIndex(of: "."), seg.distance(from: dot, to: seg.endIndex) > 2 { return }
            if seg.replacingOccurrences(of: ".", with: "").count >= 8 { return }
            if seg == "0" { expr.removeLast() }
            expr += key
        }
    }

    private func save(again: Bool) {
        guard let cents = value, cents > 0 else {
            withAnimation(.default) { shake = 12 }
            withAnimation(.spring(response: 0.25, dampingFraction: 0.2).delay(0.05)) { shake = 0 }
            return
        }
        if let e = editing {
            e.cents = cents
            e.isIncome = isIncome
            e.category = cat
            e.note = note.trimmingCharacters(in: .whitespaces)
            e.date = date
        } else {
            let when = Calendar.current.isDateInToday(date) ? Date() : date
            ctx.insert(Entry(cents: cents, isIncome: isIncome, category: cat,
                             note: note.trimmingCharacters(in: .whitespaces), date: when))
        }
        try? ctx.save()
        savedCount += 1
        if again {
            expr = ""
            note = ""
            withAnimation(.snappy) { savedToast = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                withAnimation(.easeOut) { savedToast = false }
            }
        } else {
            dismiss()
        }
    }
}

struct Keypad: View {
    let onKey: (String) -> Void
    let doneTitle: String
    let showAgain: Bool
    let onAgain: () -> Void
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            row(["7", "8", "9"], extra: "⌫")
            row(["4", "5", "6"], extra: "+")
            row(["1", "2", "3"], extra: "−")
            HStack(spacing: 8) {
                key(".")
                key("0")
                if showAgain {
                    Button(action: onAgain) {
                        Text("再记")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .glassCard(18)
                    }
                    .buttonStyle(KeyPress())
                } else {
                    key("00")
                }
                Button(action: onDone) {
                    Text(doneTitle)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.accentGradient))
                        .shadow(color: Theme.accent.opacity(0.3), radius: 10, x: 0, y: 5)
                }
                .buttonStyle(KeyPress())
            }
        }
    }

    private func row(_ keys: [String], extra: String) -> some View {
        HStack(spacing: 8) {
            ForEach(keys, id: \.self) { key($0) }
            key(extra)
        }
    }

    private func key(_ k: String) -> some View {
        Button { onKey(k) } label: {
            Group {
                if k == "⌫" {
                    Image(systemName: "delete.left").font(.system(size: 20, weight: .medium))
                } else {
                    Text(k).font(.system(size: 24, weight: .medium, design: .rounded))
                }
            }
            .foregroundStyle(k == "+" || k == "−" ? Theme.accent : Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 54)
            .glassCard(18)
        }
        .buttonStyle(KeyPress())
    }
}

struct KeyPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .brightness(configuration.isPressed ? -0.03 : 0)
            .animation(.snappy(duration: 0.12), value: configuration.isPressed)
    }
}
