import SwiftUI

struct AchievementListRow: View {
    @Environment(AppModel.self) private var model
    let achievement: Achievement

    private var status: String { model.currentStatus(achievement.id) }
    private var note: String { model.currentNote(achievement.id) }
    private var blocked: Bool { model.isBlocked(achievement.id) }
    private var partnerTitle: String? { model.exclusivePartner(of: achievement)?.title }
    /// 成就文案里提到的敌人（列表里显示样貌缩略图）。
    private var relatedEnemies: [Enemy] { model.enemies(in: achievement) }

    private var statusHelp: String {
        if blocked {
            if let partnerTitle { return "无法获得：与「\(partnerTitle)」二选一且对方已完成；点击改选这个" }
            return "二选一已锁定；点击改选这个"
        }
        if let partnerTitle { return "点击切换：进行中 ↔ 已完成（与「\(partnerTitle)」二选一）" }
        return "点击切换：进行中 ↔ 已完成"
    }

    var body: some View {
        HStack(alignment: .center, spacing: Theme.spacingM) {
            Button(action: { model.cycleStatus(achievement.id) }) {
                Image(systemName: blocked ? "slash.circle" : Theme.statusSymbol(status))
                    .font(.title3)
                    .foregroundStyle(blocked ? .secondary : Theme.statusColor(status))
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: status == "done")
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(statusHelp)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(achievement.title)
                        .font(.headline)
                    if let seal = achievement.exclusive, !seal.isEmpty {
                        Text("二选一")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                            .help(partnerTitle.map { "与「\($0)」互斥：完成其中一个，另一个无法获得" } ?? "二选一互斥成就")
                    }
                    if achievement.hidden {
                        Text("隐藏")
                            .font(.caption)
                            .fontWeight(.medium)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 1.5)
                            .background(Theme.hiddenBadge, in: Capsule())
                            .help("隐藏成就")
                    }
                    if !note.isEmpty {
                        Image(systemName: "note.text")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .help("有备注")
                    }
                    if !relatedEnemies.isEmpty {
                        HStack(spacing: 3) {
                            ForEach(relatedEnemies.prefix(4)) { enemy in
                                EnemyImage(enemy: enemy)
                                    .frame(width: 22, height: 22)
                                    .background(Theme.enemyImageBackdrop, in: Circle())
                                    .clipShape(Circle())
                            }
                            if relatedEnemies.count > 4 {
                                Text("+\(relatedEnemies.count - 4)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .help(relatedEnemies.map(\.name).joined(separator: "、"))
                    }
                }
                Text(achievement.description)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("v\(achievement.version) · \(achievement.section) · \(achievement.collection)")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: Theme.spacingS)
            if achievement.reward != nil, achievement.rewardAmount > 0 {
                RewardPillView(amount: achievement.rewardAmount)
            } else {
                Text(achievement.rewardText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button("进行中") { model.setStatus(achievement.id, "doing") }
            Button("已完成") { model.setStatus(achievement.id, "done") }
            if !note.isEmpty {
                Divider()
                Button("清除备注", role: .destructive) { model.setNote(achievement.id, "") }
            }
        }
    }
}
