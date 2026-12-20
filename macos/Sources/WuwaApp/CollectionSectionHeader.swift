import SwiftUI

/// 列表的二级标题：小字分组名 + 合集名 + 完成进度（已完成 / 总数 · 百分比）。
struct CollectionSectionHeader: View {
    let group: CollectionGroup
    let showSection: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if showSection {
                Text(group.section)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(group.collection)
                    .font(.headline)
                Spacer()
                Text("\(group.doneCount) / \(group.totalCount) · \(group.percentText)")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.primary)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(group.doneCount)))
            }
        }
        .textCase(nil)
        .padding(.vertical, 2)
    }
}
