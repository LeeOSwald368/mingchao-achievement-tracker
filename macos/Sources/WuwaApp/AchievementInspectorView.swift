import SwiftUI

struct AchievementInspectorView: View {
    @Environment(AppModel.self) private var model
    let achievement: Achievement

    private var status: String { model.currentStatus(achievement.id) }
    private var statusBinding: Binding<String> {
        Binding(get: { status }, set: { model.setStatus(achievement.id, $0) })
    }

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(achievement.title)
                        .font(.title3)
                        .bold()
                    Text(achievement.description)
                        .foregroundStyle(.secondary)
                }
            }
            Section("状态") {
                if model.isBlocked(achievement.id) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("无法获得", systemImage: "slash.circle")
                            .foregroundStyle(.secondary)
                        if let partner = model.exclusivePartner(of: achievement) {
                            Text("与「\(partner.title)」二选一，对方已完成。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Button("改选这个") { model.setStatus(achievement.id, "done") }
                    }
                } else {
                    Picker("状态", selection: statusBinding) {
                        Text("进行中").tag("doing")
                        Text("已完成").tag("done")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }
            Section("信息") {
                LabeledContent("版本", value: "v\(achievement.version)")
                LabeledContent("分组", value: achievement.section)
                LabeledContent("合集", value: achievement.collection)
                LabeledContent("奖励") {
                    if achievement.reward != nil, achievement.rewardAmount > 0 {
                        RewardPillView(amount: achievement.rewardAmount)
                    } else {
                        Text(achievement.rewardText)
                    }
                }
                if achievement.hidden {
                    LabeledContent("标记", value: "隐藏成就")
                }
                if let partner = model.exclusivePartner(of: achievement) {
                    LabeledContent("二选一", value: partner.title)
                }
                LabeledContent("ID", value: achievement.id)
            }
            let relatedEnemies = model.enemies(in: achievement)
            if !relatedEnemies.isEmpty {
                Section("涉及敌人（\(relatedEnemies.count)）") {
                    ForEach(relatedEnemies) { enemy in
                        Button {
                            model.openEnemy(enemy)
                        } label: {
                            HStack(spacing: Theme.spacingM) {
                                EnemyImage(enemy: enemy)
                                    .frame(width: 44, height: 44)
                                    .background(Theme.enemyImageBackdrop, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(enemy.name)
                                        .font(.callout.weight(.medium))
                                    Text(enemy.caption.isEmpty ? "—" : enemy.caption)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("在敌人图鉴里查看「\(enemy.name)」")
                    }
                }
            }
            Section("备注") {
                TextField("攻略 / 注意事项 / 进度…", text: $model.noteDraft, axis: .vertical)
                    .lineLimit(4...10)
                HStack {
                    Button("清除", action: model.clearNote)
                        .disabled(model.currentNote(achievement.id).isEmpty)
                    Spacer()
                    Button("保存备注", action: model.saveNote)
                        .buttonStyle(.borderedProminent)
                        .disabled(model.noteDraft == model.currentNote(achievement.id))
                }
            }
        }
        .formStyle(.grouped)
    }
}
