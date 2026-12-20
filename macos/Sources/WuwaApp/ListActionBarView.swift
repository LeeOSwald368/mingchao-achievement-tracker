import SwiftUI

/// 列表上方操作栏：全选 / 反选（作用于当前筛选结果）。
struct ListActionBarView: View {
    @Environment(AppModel.self) private var model

    @State private var showExclusiveAlert = false
    @State private var pendingAction: BulkAction = .selectAll

    private enum BulkAction {
        case selectAll
        case invert

        var title: String {
            switch self {
            case .selectAll: "全选"
            case .invert: "反选"
            }
        }
    }

    var body: some View {
        HStack(spacing: Theme.spacingS) {
            Text("对当前列表 \(model.filtered.count(where: { !model.isBlocked($0.id) })) 条生效")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Spacer()
            Button("全选", systemImage: "checkmark.circle") { request(.selectAll) }
                .help("把当前列表的所有成就标为已完成")
            Button("反选", systemImage: "arrow.triangle.2.circlepath") { request(.invert) }
                .help("反转当前列表所有成就的状态（已完成 ↔ 进行中）")
            Button("全不选", systemImage: "xmark.circle", action: model.markAllUndone)
                .help("把当前列表的所有成就改回进行中（也会解除二选一锁定）")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(model.filtered.isEmpty)
        .padding(.horizontal, Theme.spacingL)
        .padding(.vertical, 6)
        .alert("当前列表包含 \(model.exclusivePairsInFiltered.count) 组二选一成就", isPresented: $showExclusiveAlert) {
            Button("取消", role: .cancel) {}
            Button("继续\(pendingAction.title)") { perform(pendingAction) }
        } message: {
            Text("每组二选一只能获得其中一个，请先核对：\n\(pairListText)")
        }
    }

    private func request(_ action: BulkAction) {
        pendingAction = action
        if model.exclusivePairsInFiltered.isEmpty {
            perform(action)
        } else {
            showExclusiveAlert = true
        }
    }

    private func perform(_ action: BulkAction) {
        switch action {
        case .selectAll: model.markAllDone()
        case .invert: model.invertSelection()
        }
    }

    private var pairListText: String {
        let pairs = model.exclusivePairsInFiltered
        let lines = pairs.prefix(8).map { $0.titles.joined(separator: " / ") }
        if pairs.count > 8 {
            return lines.joined(separator: "\n") + "\n… 等共 \(pairs.count) 组"
        }
        return lines.joined(separator: "\n")
    }
}
