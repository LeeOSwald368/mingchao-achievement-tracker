import SwiftUI

struct DetailView: View {
    @Environment(AppModel.self) private var model
    @State private var inspectorShown = false

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            SummaryStripView()
            ListActionBarView()
            Divider()
            if model.dataset == nil {
                ContentUnavailableView {
                    Label("还没有本地成就数据", systemImage: "tray")
                } description: {
                    Text("点击工具栏的「拉取最新」，会调用内置的 wuwa 从库街区 wiki 拉取成就合集。")
                }
            } else if model.filtered.isEmpty {
                ContentUnavailableView("没有匹配的成就", systemImage: "magnifyingglass")
            } else {
                List(selection: $model.selectedAchievementID) {
                    ForEach(model.groupedFiltered) { group in
                        Section {
                            ForEach(group.items) { achievement in
                                AchievementListRow(achievement: achievement)
                                    .tag(achievement.id)
                            }
                        } header: {
                            CollectionSectionHeader(group: group, showSection: showsSectionInHeader)
                        }
                    }
                }
                .listStyle(.inset)
                .alternatingRowBackgrounds()
            }
        }
        .navigationTitle((model.selectedScope ?? .all).title)
        .searchable(text: $model.searchText, placement: .toolbar, prompt: "搜索成就")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("状态", selection: $model.statusFilter) {
                    ForEach(StatusFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .help("按状态筛选：全部 / 已完成 / 进行中")
                Picker("版本", selection: $model.versionFilter) {
                    Text("全部版本").tag("")
                    ForEach(model.versions, id: \.self) { version in
                        Text("v\(version)").tag(version)
                    }
                }
                .pickerStyle(.menu)
                .help("按版本筛选")
                Button("重新读取", systemImage: "arrow.clockwise", action: model.reloadFromDisk)
                    .help("重新读取本地数据 (⌘R)")
                Button("拉取最新", systemImage: "arrow.down.circle", action: model.update)
                    .disabled(model.busy || model.cliURL == nil)
                    .help("从库街区 wiki 拉取最新成就合集 (⌘U)")
                if model.busy {
                    ProgressView()
                        .controlSize(.small)
                }
            }
        }
        .inspector(isPresented: $inspectorShown) {
            inspectorContent
        }
        .onAppear {
            // 从敌人图鉴跳回某条成就时，直接展开详情面板
            inspectorShown = model.selectedAchievementID != nil
        }
        .onChange(of: model.selectedAchievementID) { _, newValue in
            model.selectionChanged(to: newValue)
            if newValue != nil {
                inspectorShown = true
            }
        }
        .onChange(of: inspectorShown) { _, shown in
            if !shown, model.selectedAchievementID != nil {
                model.selectedAchievementID = nil
                model.selectionChanged(to: nil)
            }
        }
    }

    private var showsSectionInHeader: Bool {
        switch model.selectedScope ?? .all {
        case .section, .collection: false
        default: true
        }
    }

    @ViewBuilder
    private var inspectorContent: some View {
        if let achievement = model.selectedAchievement {
            AchievementInspectorView(achievement: achievement)
        } else {
            ContentUnavailableView("未选择成就", systemImage: "sidebar.right")
        }
    }
}
