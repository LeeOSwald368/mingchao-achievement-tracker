import SwiftUI

/// 奖励胶囊：数字 + 星声图标（仿 wuwatracker 的显示方式）。
struct RewardPillView: View {
    let amount: Int

    var body: some View {
        HStack(spacing: 4) {
            Text("\(amount)")
                .font(.callout.weight(.medium))
                .monospacedDigit()
            if let image = AstriteIcon.image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 18, height: 18)
            } else {
                Image(systemName: "sparkle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Color.primary.opacity(0.08), in: Capsule())
        .overlay {
            Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1)
        }
        .accessibilityLabel("奖励星声 \(amount)")
    }
}
