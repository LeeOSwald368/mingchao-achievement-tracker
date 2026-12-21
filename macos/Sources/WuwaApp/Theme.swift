import SwiftUI

enum Theme {
    static let spacingXS: CGFloat = 4
    static let spacingS: CGFloat = 8
    static let spacingM: CGFloat = 12
    static let spacingL: CGFloat = 16
    static let windowMinWidth: CGFloat = 940
    static let windowMinHeight: CGFloat = 620

    /// 默认 UI 弹簧：临界阻尼（response 0.32 / 无回弹）。
    static let springUI = Animation.spring(response: 0.32, dampingFraction: 1.0)
    /// 动量场景才用的轻微回弹弹簧。
    static let springSnappy = Animation.spring(response: 0.28, dampingFraction: 0.82)

    /// 隐藏成就徽标的红色（对齐 wuwatracker 的 destructive 红胶囊）。
    static let hiddenBadge = Color(red: 0.79, green: 0.25, blue: 0.23)

    /// 敌人样貌图 / 图鉴卡片的底色（浅色、深色模式自适应）。
    static let enemyImageBackdrop = Color.primary.opacity(0.05)
    static let enemyCardBackground = Color.primary.opacity(0.05)

    static func sectionSymbol(_ name: String) -> String {
        switch name {
        case "索拉漫行": "sparkles"
        case "长路留迹": "figure.walk"
        case "铿锵刃鸣": "flame"
        case "诸音声轨": "waveform"
        default: "folder"
        }
    }

    static func statusColor(_ status: String) -> Color {
        status == "done" ? .green : .orange
    }

    static func statusSymbol(_ status: String) -> String {
        status == "done" ? "checkmark.circle.fill" : "circle"
    }

    static func statusLabel(_ status: String) -> String {
        status == "done" ? "已完成" : "进行中"
    }
}
