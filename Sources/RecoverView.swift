import SwiftUI
import SwiftData

/// 「我的 › 找回数据」：列出自动备份和升级前保护的记录，点一下搬回来（已有的不会重复）
struct RecoverView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var items: [StoreGuard.Item] = []
    @State private var picked: StoreGuard.Item? = nil
    @State private var msg: String? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let p = StoreGuard.lastProblem {
                        Label(p, systemImage: "exclamationmark.shield")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.warn)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .glassCard(22)
                    }
                    Text("晴账每天自动备份一次，覆盖安装新版前也会先把账本原样保存。点一份就能搬回来，手机上已有的记录不会重复。")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.sub)
                        .padding(.horizontal, 4)
                    if items.isEmpty {
                        Text("还没有找到备份。\n可以在「文件 › 我的 iPhone › 晴账 › 自动备份」里看看，或用「从备份恢复」选别处存的备份文件。")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.sub)
                            .padding(18)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .glassCard(22)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(items) { it in
                                Button { picked = it } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: it.label == "自动备份" ? "clock.arrow.circlepath" : "lock.shield")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(Theme.accent)
                                            .frame(width: 34, height: 34)
                                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.accent.opacity(0.12)))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(Fmt.make("M月d日 HH:mm").string(from: it.date))
                                                .font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                                            Text("\(it.label) · \(it.entries) 笔账，共 \(it.total) 条记录")
                                                .font(.system(size: 12)).foregroundStyle(Theme.sub)
                                        }
                                        Spacer()
                                        Text("找回").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent)
                                    }
                                    .padding(.horizontal, 16).padding(.vertical, 12)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if it.id != items.last?.id { Divider().padding(.leading, 62) }
                            }
                        }
                        .padding(.vertical, 4)
                        .glassCard(22)
                    }
                }
                .padding(18)
            }
            .background { FlowBackground() }
            .navigationTitle("找回数据")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton(title: "关闭") { dismiss() } } }
            .onAppear { items = StoreGuard.backups() }
            .confirmationDialog(picked.map { "把 \(Fmt.make("M月d日 HH:mm").string(from: $0.date)) 的 \($0.entries) 笔账搬回来？" } ?? "",
                                isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } }), titleVisibility: .visible) {
                Button("找回") { restore() }
                Button("取消", role: .cancel) { picked = nil }
            }
            .alert(msg ?? "", isPresented: Binding(get: { msg != nil }, set: { if !$0 { msg = nil } })) {
                Button("好", role: .cancel) {}
            }
        }
    }

    private func restore() {
        guard let it = picked, let d = try? Data(contentsOf: it.url), let f = Backup.decode(d) else {
            msg = "这份备份读不出来"; picked = nil; return
        }
        let n = Backup.restore(f, into: ctx)
        msg = n > 0 ? "找回来了，新增 \(n) 条记录" : "这份备份里的记录手机上都有了"
        picked = nil
    }
}
