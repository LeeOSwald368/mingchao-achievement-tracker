import SwiftUI

/// 独立模块：库街区 wiki「敌人图鉴」，展示每个敌人的样貌图、级别与种类。
struct EnemyCatalogueView: View {
    @Environment(AppModel.self) private var model
    @State private var inspectorShown = false

    private let columns = [
        GridItem(.adaptive(minimum: 132, maximum: 190), spacing: Theme.spacingM, alignment: .top)
    ]

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            summaryStrip
            Divider()
            content
        }
        .navigationTitle(Scope.enemies.title)
        .searchable(text: $model.enemySearchText, placement: .toolbar, prompt: "搜索敌人")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("级别", selection: $model.enemyLevelFilter) {
                    Text("全部级别").tag("")
                    ForEach(model.enemyLevels, id: \.self) { level in
                        Text(level).tag(level)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .help("按级别筛选")
                Picker("种类", selection: $model.enemyKindFilter) {
                    Text("全部种类").tag("")
                    ForEach(model.enemyKinds, id: \.self) { kind in
                        Text(kind).tag(kind)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .help("按种类筛选")
                Button("刷新图鉴", systemImage: "arrow.down.circle", action: model.updateEnemies)
                    .disabled(model.enemyBusy || model.cliURL == nil)
                    .help("从库街区 wiki 拉取最新敌人图鉴")
                if model.enemyBusy {
                    ProgressView()
                        .controlSize(.small)
                }
            }
        }
        .inspector(isPresented: $inspectorShown) {
            inspectorContent
        }
        .onAppear {
            inspectorShown = model.selectedEnemyID != nil
        }
        .onChange(of: model.selectedEnemyID) { _, newValue in
            inspectorShown = newValue != nil
        }
        .onChange(of: inspectorShown) { _, shown in
            if !shown, model.selectedEnemyID != nil {
                model.selectedEnemyID = nil
            }
        }
    }

    @ViewBuilder
    private var inspectorContent: some View {
        if let enemy = model.selectedEnemy {
            EnemyDetailView(enemy: enemy)
        } else {
            ContentUnavailableView("未选择敌人", systemImage: "sidebar.right")
        }
    }

    private var summaryStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: Theme.spacingM) {
                Label("敌人 \(model.enemies.count)", systemImage: Scope.enemies.symbol)
                    .font(.callout.weight(.medium))
                    .monospacedDigit()
                Text("当前显示 \(model.filteredEnemies.count) 个")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer(minLength: Theme.spacingS)
                if !model.enemyStatusMessage.isEmpty {
                    Text(model.enemyStatusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            if !model.enemyErrorMessage.isEmpty {
                Text(model.enemyErrorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .lineLimit(3)
            }
        }
        .padding(.horizontal, Theme.spacingL)
        .padding(.vertical, 8)
        .background(.bar)
    }

    @ViewBuilder
    private var content: some View {
        if model.enemies.isEmpty {
            ContentUnavailableView {
                Label("还没有敌人图鉴数据", systemImage: Scope.enemies.symbol)
            } description: {
                Text("点击工具栏的「刷新图鉴」，会调用内置的 wuwa 从库街区 wiki 拉取敌人图鉴。")
            }
        } else if model.filteredEnemies.isEmpty {
            ContentUnavailableView("没有匹配的敌人", systemImage: "magnifyingglass")
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.spacingL) {
                    ForEach(model.groupedEnemies) { group in
                        VStack(alignment: .leading, spacing: Theme.spacingS) {
                            HStack(spacing: 6) {
                                Text(group.id)
                                    .font(.headline)
                                Text("\(group.items.count)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            LazyVGrid(columns: columns, alignment: .leading, spacing: Theme.spacingM) {
                                ForEach(group.items) { enemy in
                                    EnemyCardView(
                                        enemy: enemy,
                                        selected: model.selectedEnemyID == enemy.id
                                    )
                                    .onTapGesture {
                                        model.selectedEnemyID = enemy.id
                                        inspectorShown = true
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(Theme.spacingL)
            }
        }
    }
}

/// 图鉴卡片：样貌图 + 名字 + 级别·种类。
struct EnemyCardView: View {
    let enemy: Enemy
    let selected: Bool

    var body: some View {
        VStack(spacing: 6) {
            EnemyImage(enemy: enemy)
                .frame(maxWidth: .infinity)
                .frame(height: 92)
                .background(Theme.enemyImageBackdrop, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(enemy.name)
                .font(.callout.weight(.medium))
                .lineLimit(1)
            Text(enemy.caption.isEmpty ? "—" : enemy.caption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(Theme.spacingS)
        .background(Theme.enemyCardBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 2)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .help(enemy.caption.isEmpty ? enemy.name : "\(enemy.name)（\(enemy.caption)）")
    }
}
