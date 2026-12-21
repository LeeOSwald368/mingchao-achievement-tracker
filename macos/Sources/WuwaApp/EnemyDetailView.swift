import SwiftUI

/// 敌人图鉴详情面板：大图样貌 + 分类 + 提到它的成就。
struct EnemyDetailView: View {
    @Environment(AppModel.self) private var model
    let enemy: Enemy

    private var related: [Achievement] { model.achievements(for: enemy) }

    var body: some View {
        Form {
            Section {
                VStack(spacing: Theme.spacingM) {
                    EnemyImage(enemy: enemy)
                        .frame(maxWidth: .infinity)
                        .frame(height: 200)
                        .background(Theme.enemyImageBackdrop, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(spacing: 4) {
                        Text(enemy.name)
                            .font(.title3)
                            .bold()
                        if !enemy.caption.isEmpty {
                            Text(enemy.caption)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            Section("分类") {
                LabeledContent("级别", value: enemy.level.isEmpty ? "—" : enemy.level)
                LabeledContent("种类", value: enemy.kind.isEmpty ? "—" : enemy.kind)
                if !enemy.special.isEmpty {
                    LabeledContent("特殊分类", value: enemy.special)
                }
                if !enemy.materials.isEmpty {
                    LabeledContent("掉落素材") {
                        Text(enemy.materials.joined(separator: "、"))
                            .multilineTextAlignment(.trailing)
                    }
                }
                LabeledContent("图鉴 ID", value: enemy.id)
                if let url = enemy.wikiURL {
                    Link(destination: url) {
                        Label("在库街区 wiki 查看词条", systemImage: "arrow.up.right.square")
                    }
                }
            }
            Section("提到它的成就（\(related.count)）") {
                if related.isEmpty {
                    Text("没有成就提到这个敌人。")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(related) { achievement in
                        Button {
                            model.openAchievement(achievement)
                        } label: {
                            HStack(alignment: .top, spacing: Theme.spacingS) {
                                Image(systemName: Theme.statusSymbol(model.currentStatus(achievement.id)))
                                    .foregroundStyle(Theme.statusColor(model.currentStatus(achievement.id)))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(achievement.title)
                                        .lineLimit(1)
                                    Text(achievement.description)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("在成就列表里查看「\(achievement.title)」")
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
