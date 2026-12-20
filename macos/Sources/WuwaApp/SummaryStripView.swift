import SwiftUI

struct SummaryStripView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: Theme.spacingM) {
                ProgressView(value: model.progressFraction)
                    .progressViewStyle(.linear)
                    .frame(width: 170)
                    .animation(reduceMotion ? nil : Theme.springUI, value: model.progressFraction)
                Text("\(model.doneCount) / \(model.total)")
                    .font(.callout.weight(.medium))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(model.doneCount)))
                Text(model.percentText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Text("星声 \(model.doneReward) / \(model.totalReward)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                if model.blockedCount > 0 {
                    Text("无法获得 \(model.blockedCount)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: Theme.spacingS)
                if !model.statusMessage.isEmpty {
                    Text(model.statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            if !model.errorMessage.isEmpty {
                Text(model.errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .lineLimit(3)
            }
        }
        .padding(.horizontal, Theme.spacingL)
        .padding(.vertical, 8)
        .background(.bar)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.statusMessage)
    }
}
