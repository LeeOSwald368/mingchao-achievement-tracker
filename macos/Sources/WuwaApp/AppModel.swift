import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class AppModel {
    var dataset: Dataset?
    var entries: [String: ProgressEntry] = [:]
    var busy = false
    var statusMessage = ""
    var errorMessage = ""

    // MARK: - 敌人图鉴（独立模块）

    var enemyDataset: EnemyDataset?
    var enemies: [Enemy] = []
    var enemySearchText = ""
    var enemyKindFilter = ""
    var enemyLevelFilter = ""
    var selectedEnemyID: String?
    var enemyBusy = false
    var enemyStatusMessage = ""
    var enemyErrorMessage = ""

    var selectedScope: Scope? = .all
    var statusFilter: StatusFilter = .all
    var searchText = ""
    var versionFilter = ""
    var selectedAchievementID: String?
    var noteDraft = ""

    let dataDir: URL
    let cliURL: URL?
    private let runner: CLIRunner?
    /// id → 成就；二选一 id → 搭档 id（loadLocal 时构建，避免热路径反复扫描全表）。
    private var achievementsByID: [String: Achievement] = [:]
    private var exclusivePartners: [String: String] = [:]
    /// id → 敌人；成就 id → 提到的敌人 / 敌人 id → 提到它的成就。
    private var enemiesByID: [String: Enemy] = [:]
    private var enemyMatcher: EnemyMatcher?
    private var achievementEnemies: [String: [Enemy]] = [:]
    private var enemyAchievements: [String: [Achievement]] = [:]
    private var loadedEnemyFingerprint = ""
    /// 敌人样貌图缓存（内存 + 磁盘）。
    let imageStore: EnemyImageStore
    let iCloudSync = ICloudSyncManager()

    init() {
        let env = ProcessInfo.processInfo.environment
        if let customDir = env["WUWA_DATA_DIR"], !customDir.isEmpty {
            dataDir = URL(filePath: customDir)
        } else {
            dataDir = URL.applicationSupportDirectory.appending(path: "WuwaAchievements", directoryHint: .isDirectory)
        }
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        cliURL = Self.locateCLI()
        runner = cliURL.map { CLIRunner(executable: $0) }
        imageStore = EnemyImageStore(directory: dataDir.appending(path: "enemy-images", directoryHint: .isDirectory))
        loadLocal()
        iCloudSync.loadLocalEntries = { [weak self] in self?.entries ?? [:] }
        iCloudSync.applyMergedEntries = { [weak self] merged in self?.applyMergedEntries(merged) }
        iCloudSync.start()
        // 调试：WUWA_SEARCH=关键词 启动时预填搜索
        if let search = env["WUWA_SEARCH"], !search.isEmpty {
            searchText = search
        }
        // 调试：WUWA_SCOPE=enemies 启动时直接进「敌人图鉴」模块
        if env["WUWA_SCOPE"] == "enemies" {
            selectedScope = .enemies
        }
        // 调试/截图：预选中指定成就或敌人（敌人支持 id 或名称）
        if let achievementID = env["WUWA_SELECT_ACHIEVEMENT"], !achievementID.isEmpty {
            selectedAchievementID = achievementID
            selectionChanged(to: achievementID)
        }
        if let enemyQuery = env["WUWA_SELECT_ENEMY"], !enemyQuery.isEmpty {
            selectedScope = .enemies
            selectedEnemyID = enemies.first(where: { $0.id == enemyQuery || $0.name == enemyQuery })?.id ?? enemyQuery
        }
        // 截图模式：固定浅色外观与干净状态文案，不触发后台拉取
        if env["WUWA_SCREENSHOT"] == "1" {
            NSApplication.shared.appearance = NSAppearance(named: .aqua)
            statusMessage = "已同步最新成就合集"
        } else if runner != nil {
            // 启动时自动拉取库街区 wiki 的最新成就合集与敌人图鉴
            Task {
                self.updateEnemies()
                self.update()
            }
        }
    }

    var dataPath: String { dataDir.appending(path: "achievements.json").path(percentEncoded: false) }
    var progressPath: String { dataDir.appending(path: "progress.json").path(percentEncoded: false) }
    var enemyPath: String { dataDir.appending(path: "enemies.json").path(percentEncoded: false) }

    static func locateCLI() -> URL? {
        var candidates: [URL] = []
        if let env = ProcessInfo.processInfo.environment["WUWA_CLI"] {
            candidates.append(URL(filePath: env))
        }
        if let res = Bundle.main.resourceURL {
            candidates.append(res.appending(path: "bin/wuwa"))
            candidates.append(res.appending(path: "wuwa"))
        }
        // 开发态：源码位于 <项目>/macos/Sources/WuwaApp/AppModel.swift
        let projectRoot = URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        candidates.append(projectRoot.appending(path: "target/release/wuwa"))
        candidates.append(URL(filePath: "/usr/local/bin/wuwa"))
        candidates.append(URL(filePath: "/opt/homebrew/bin/wuwa"))
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0.path(percentEncoded: false)) }
    }

    func loadLocal() {
        let fileManager = FileManager.default
        if let data = fileManager.contents(atPath: dataPath),
           let dataset = try? JSONDecoder().decode(Dataset.self, from: data) {
            self.dataset = dataset
            rebuildIndexes(for: dataset)
        }
        if let data = fileManager.contents(atPath: enemyPath),
           let enemyDataset = try? JSONDecoder().decode(EnemyDataset.self, from: data) {
            self.enemyDataset = enemyDataset
            enemies = enemyDataset.enemies
            if loadedEnemyFingerprint != enemyDataset.source.fingerprint {
                // 图鉴内容变了（样貌图可能也换了），清掉旧图重新下载
                if !loadedEnemyFingerprint.isEmpty { imageStore.resetCache() }
                loadedEnemyFingerprint = enemyDataset.source.fingerprint
            }
        }
        rebuildEnemyIndexes()
        rebuildEnemyMatches()
        if let data = fileManager.contents(atPath: progressPath),
           let file = try? JSONDecoder().decode(ProgressFile.self, from: data) {
            entries = file.entries
        } else {
            entries = [:]
        }
    }

    private func rebuildIndexes(for dataset: Dataset) {
        var byID: [String: Achievement] = [:]
        var groups: [String: [String]] = [:]
        for achievement in dataset.achievements {
            byID[achievement.id] = achievement
            if let group = achievement.exclusive, !group.isEmpty {
                groups[group, default: []].append(achievement.id)
            }
        }
        var partners: [String: String] = [:]
        for ids in groups.values where ids.count == 2 {
            partners[ids[0]] = ids[1]
            partners[ids[1]] = ids[0]
        }
        achievementsByID = byID
        exclusivePartners = partners
    }

    private func rebuildEnemyIndexes() {
        enemiesByID = Dictionary(enemies.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        enemyMatcher = EnemyMatcher(enemies: enemies)
    }

    /// 成就文案里出现敌人名 → 记录「成就↔敌人」双向关系（标题 + 描述一起匹配）。
    private func rebuildEnemyMatches() {
        var byAchievement: [String: [Enemy]] = [:]
        var byEnemy: [String: [Achievement]] = [:]
        if let matcher = enemyMatcher, let dataset {
            for achievement in dataset.achievements {
                let hits = matcher.matches(in: "\(achievement.title)\n\(achievement.description)")
                guard !hits.isEmpty else { continue }
                byAchievement[achievement.id] = hits
                for enemy in hits {
                    byEnemy[enemy.id, default: []].append(achievement)
                }
            }
        }
        achievementEnemies = byAchievement
        enemyAchievements = byEnemy
    }

    // MARK: - 后端调用

    private func run(_ arguments: [String]) async -> CLIRunner.Result {
        guard let runner else {
            return CLIRunner.Result(status: -1, output: "找不到 wuwa 可执行文件（应随 App 打包在 Resources/bin/wuwa）")
        }
        return await runner.run(arguments)
    }

    func update() {
        guard !busy else { return }
        busy = true
        statusMessage = "正在从库街区 wiki 拉取最新成就合集…"
        errorMessage = ""
        Task {
            let result = await run(["update", "--data", dataPath, "--progress", progressPath])
            busy = false
            loadLocal()
            let text = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
            if result.status == 0 {
                statusMessage = text.split(separator: "\n").last.map(String.init) ?? "已更新"
            } else {
                errorMessage = text.isEmpty ? "更新失败（退出码 \(result.status)）" : text
                statusMessage = ""
            }
        }
    }

    /// 拉取敌人图鉴（独立数据文件 enemies.json + 本地样貌图缓存）。
    func updateEnemies() {
        guard !enemyBusy else { return }
        enemyBusy = true
        enemyStatusMessage = "正在从库街区 wiki 拉取敌人图鉴…"
        enemyErrorMessage = ""
        Task {
            let result = await run(["enemies", "--data", enemyPath])
            enemyBusy = false
            loadLocal()
            let text = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
            if result.status == 0 {
                enemyStatusMessage = text.split(separator: "\n").last.map(String.init) ?? "已更新图鉴"
            } else {
                enemyErrorMessage = text.isEmpty ? "拉取图鉴失败（退出码 \(result.status)）" : text
                enemyStatusMessage = ""
            }
        }
    }

    func reloadFromDisk() {
        loadLocal()
        statusMessage = "已重新读取本地数据"
        errorMessage = ""
    }

    // MARK: - 进度

    func currentStatus(_ id: String) -> String { entries[id]?.status == "done" ? "done" : "doing" }
    func currentNote(_ id: String) -> String { entries[id]?.note ?? "" }

    /// 只有两种状态：进行中 ↔ 已完成。
    func cycleStatus(_ id: String) {
        if isBlocked(id) {
            // 被互斥锁定：点击直接改选这个
            setStatus(id, "done")
        } else {
            setStatus(id, currentStatus(id) == "done" ? "doing" : "done")
        }
    }

    func setStatus(_ id: String, _ status: String) {
        errorMessage = ""
        applyStatus(id, status, stamp: Self.isoNow())
        persistEntries()
    }

    /// 写入状态；完成二选一成就时，把另一条自动改回「进行中」。
    private func applyStatus(_ id: String, _ status: String, stamp: String) {
        if status == "done", let partner = exclusivePartner(ofID: id), currentStatus(partner.id) == "done" {
            entries[partner.id] = ProgressEntry(status: "doing", note: currentNote(partner.id), updatedAt: stamp)
        }
        entries[id] = ProgressEntry(status: status, note: currentNote(id), updatedAt: stamp)
    }

    /// 当前筛选结果里涉及到的二选一组（每组只列一次，附两条成就标题）。
    var exclusivePairsInFiltered: [ExclusivePair] {
        var seen = Set<String>()
        var pairs: [ExclusivePair] = []
        for achievement in filtered {
            guard let group = achievement.exclusive, !group.isEmpty, !seen.contains(group) else { continue }
            seen.insert(group)
            var titles = [achievement.title]
            if let partner = exclusivePartner(of: achievement) {
                titles.append(partner.title)
            }
            pairs.append(ExclusivePair(id: group, titles: titles))
        }
        return pairs
    }

    // MARK: - 二选一互斥

    /// 与自己互斥的另一条成就。
    func exclusivePartner(of achievement: Achievement) -> Achievement? {
        exclusivePartner(ofID: achievement.id)
    }

    func exclusivePartner(ofID id: String) -> Achievement? {
        guard let partnerID = exclusivePartners[id] else { return nil }
        return achievementsByID[partnerID]
    }

    /// 对方已完成 → 这条成就已无法获得（二选一锁定）。
    func isBlocked(_ id: String) -> Bool {
        guard let partnerID = exclusivePartners[id] else { return false }
        return currentStatus(partnerID) == "done" && currentStatus(id) != "done"
    }

    func setNote(_ id: String, _ note: String) {
        errorMessage = ""
        Task {
            let result = await run(["note", id, note, "--data", dataPath, "--progress", progressPath])
            if result.status != 0 { errorMessage = result.output }
            loadLocal()
            if result.status == 0 { iCloudSync.scheduleSync() }
        }
    }

    // MARK: - 批量操作（作用于当前筛选结果）

    /// 把当前列表所有成就标为已完成。
    func markAllDone() {
        let targets = filtered
        guard !targets.isEmpty else { return }
        let stamp = Self.isoNow()
        var changed = 0
        var skipped = 0
        for achievement in targets where currentStatus(achievement.id) != "done" {
            if let partner = exclusivePartner(of: achievement), currentStatus(partner.id) == "done" {
                skipped += 1  // 二选一：对方已完成，这条无法获得
                continue
            }
            applyStatus(achievement.id, "done", stamp: stamp)
            changed += 1
        }
        persistEntries()
        errorMessage = ""
        statusMessage = skipped > 0
            ? "已将 \(changed) 条标为已完成（\(skipped) 条二选一已锁定，跳过）"
            : "已将 \(changed) 条标为已完成"
    }

    /// 全不选：把当前列表所有成就改回进行中（也会解除二选一锁定）。
    func markAllUndone() {
        let targets = filtered
        guard !targets.isEmpty else { return }
        let stamp = Self.isoNow()
        var changed = 0
        for achievement in targets {
            if currentStatus(achievement.id) == "done" || isBlocked(achievement.id) {
                entries[achievement.id] = ProgressEntry(
                    status: "doing",
                    note: currentNote(achievement.id),
                    updatedAt: stamp
                )
                changed += 1
            }
        }
        persistEntries()
        errorMessage = ""
        statusMessage = "已将 \(changed) 条改回进行中"
    }

    /// 反转当前列表所有成就的状态：已完成 ↔ 进行中。
    /// 先按当前状态快照算出目标状态，再统一写入，避免二选一互斥时受遍历顺序影响。
    func invertSelection() {
        let targets = filtered
        guard !targets.isEmpty else { return }
        let stamp = Self.isoNow()
        var desired: [String: String] = [:]
        for achievement in targets {
            if isBlocked(achievement.id) {
                desired[achievement.id] = "done"     // 锁定的一侧反转 → 改选它
            } else {
                desired[achievement.id] = currentStatus(achievement.id) == "done" ? "doing" : "done"
            }
        }
        var chosenGroups = Set<String>()
        var changed = 0
        for achievement in targets {
            guard let status = desired[achievement.id] else { continue }
            if status == "done", let group = achievement.exclusive, !group.isEmpty {
                if chosenGroups.contains(group) {
                    // 同一组二选一只允许一个已完成，后来的保持进行中
                    applyStatus(achievement.id, "doing", stamp: stamp)
                    changed += 1
                    continue
                }
                chosenGroups.insert(group)
            }
            applyStatus(achievement.id, status, stamp: stamp)
            changed += 1
        }
        persistEntries()
        errorMessage = ""
        statusMessage = "已反转 \(changed) 条的状态"
    }

    private struct ProgressPayload: Encodable {
        let schema: Int
        let updatedAt: String
        let entries: [String: ProgressEntry]
    }

    private static func isoNow() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: Date.now)
    }

    /// 直接按 CLI 的同一格式写回 progress.json（批量操作不用逐条调命令行）。
    private func persistEntries() {
        writeEntriesToDisk()
        iCloudSync.scheduleSync()
    }

    private func writeEntriesToDisk() {
        let payload = ProgressPayload(schema: 1, updatedAt: Self.isoNow(), entries: entries)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(payload) else { return }
        do {
            try data.write(to: URL(fileURLWithPath: progressPath), options: .atomic)
        } catch {
            errorMessage = "写入进度失败：\(error.localizedDescription)"
        }
    }

    /// iCloud 合并结果落盘：若用户正在编辑当前备注草稿且未改动过内容，则同步刷新草稿。
    private func applyMergedEntries(_ merged: [String: ProgressEntry]) {
        let selectedID = selectedAchievementID
        let oldNote = selectedID.map { currentNote($0) } ?? ""
        entries = merged
        writeEntriesToDisk()
        if let selectedID, noteDraft == oldNote {
            noteDraft = currentNote(selectedID)
        }
    }

    // MARK: - 选择与备注草稿

    func selectionChanged(to id: String?) {
        noteDraft = id.map { currentNote($0) } ?? ""
    }

    func saveNote() {
        guard let id = selectedAchievementID else { return }
        setNote(id, noteDraft.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func clearNote() {
        guard let id = selectedAchievementID else { return }
        noteDraft = ""
        setNote(id, "")
    }

    // MARK: - 派生数据

    var selectedAchievement: Achievement? {
        guard let selectedAchievementID else { return nil }
        return achievementsByID[selectedAchievementID]
    }

    // MARK: - 敌人图鉴（独立模块）

    var selectedEnemy: Enemy? {
        guard let selectedEnemyID else { return nil }
        return enemiesByID[selectedEnemyID]
    }

    /// 级别筛选顺序：海啸 → 怒涛 → 巨浪 → 轻波 → 人类敌对生物。
    var enemyLevels: [String] {
        let order = ["海啸", "怒涛", "巨浪", "轻波", "人类敌对生物"]
        var seen: [String] = []
        for enemy in enemies where !enemy.level.isEmpty && !seen.contains(enemy.level) {
            seen.append(enemy.level)
        }
        return seen.sorted {
            (order.firstIndex(of: $0) ?? order.count) < (order.firstIndex(of: $1) ?? order.count)
        }
    }

    var enemyKinds: [String] {
        enemyDataset?.kinds ?? []
    }

    var filteredEnemies: [Enemy] {
        let query = enemySearchText.trimmingCharacters(in: .whitespaces)
        return enemies.filter { enemy in
            // 种类筛选同时匹配「种类」和「异相残象 / 梦魇残像」这类特殊分类
            if !enemyKindFilter.isEmpty,
               enemy.kind != enemyKindFilter,
               enemy.special != enemyKindFilter {
                return false
            }
            if !enemyLevelFilter.isEmpty, enemy.level != enemyLevelFilter { return false }
            if !query.isEmpty {
                let haystack = "\(enemy.name) \(enemy.level) \(enemy.kind) \(enemy.special) \(enemy.materials.joined(separator: " "))"
                if !haystack.localizedStandardContains(query) { return false }
            }
            return true
        }
    }

    /// 图鉴分组：按 wiki「种类」标签顺序排列（异相残象 / 梦魇残像排在种类之后）。
    var groupedEnemies: [EnemyGroup] {
        var buckets: [String: [Enemy]] = [:]
        var order: [String] = []
        for enemy in filteredEnemies {
            let key = enemy.group
            if buckets[key] == nil {
                buckets[key] = []
                order.append(key)
            }
            buckets[key, default: []].append(enemy)
        }
        let rank = enemyKinds
        return order.sorted { lhs, rhs in
            let left = rank.firstIndex(of: lhs) ?? rank.count
            let right = rank.firstIndex(of: rhs) ?? rank.count
            if left != right { return left < right }
            return lhs < rhs
        }.compactMap { key in
            buckets[key].map { EnemyGroup(id: key, items: $0) }
        }
    }

    /// 成就标题 / 描述里提到的敌人（用于成就列表与详情里显示样貌）。
    func enemies(in achievement: Achievement) -> [Enemy] {
        achievementEnemies[achievement.id] ?? []
    }

    /// 提到这个敌人的成就（图鉴详情里反向列出）。
    func achievements(for enemy: Enemy) -> [Achievement] {
        enemyAchievements[enemy.id] ?? []
    }

    /// 从成就跳进敌人图鉴并选中这个敌人。
    func openEnemy(_ enemy: Enemy) {
        enemySearchText = ""
        enemyKindFilter = ""
        enemyLevelFilter = ""
        selectedEnemyID = enemy.id
        selectedScope = .enemies
    }

    /// 从图鉴跳回成就列表并选中这条成就。
    func openAchievement(_ achievement: Achievement) {
        selectedEnemyID = nil
        statusFilter = .all
        versionFilter = ""
        searchText = ""
        selectedAchievementID = achievement.id
        selectionChanged(to: achievement.id)
        selectedScope = .all
    }

    var versions: [String] {
        guard let dataset else { return [] }
        return Set(dataset.achievements.map(\.version)).sorted { lhs, rhs in
            let left = lhs.split(separator: ".").compactMap { Int($0) }
            let right = rhs.split(separator: ".").compactMap { Int($0) }
            return (left.first ?? 0, left.count > 1 ? left[1] : 0) < (right.first ?? 0, right.count > 1 ? right[1] : 0)
        }
    }

    var sections: [String] {
        guard let dataset else { return [] }
        var seen: [String] = []
        for achievement in dataset.achievements where !seen.contains(achievement.section) {
            seen.append(achievement.section)
        }
        return seen
    }

    /// 各范围的数量：除「无法获得」外，统计都排除被二选一锁定的条目。
    func count(for scope: Scope) -> Int {
        guard let dataset else { return 0 }
        if scope == .blocked { return blockedCount }
        if scope == .enemies { return enemies.count }
        return dataset.achievements.count(where: { matches($0, scope: scope) && !isBlocked($0.id) })
    }

    private func matches(_ achievement: Achievement, scope: Scope) -> Bool {
        switch scope {
        case .all: true
        case .noted: !currentNote(achievement.id).isEmpty
        case .hidden: achievement.hidden
        case .blocked: isBlocked(achievement.id)
        case .section(let name): achievement.section == name
        case .collection(let section, let name):
            achievement.section == section && achievement.collection == name
        case .enemies:
            false
        }
    }

    /// 某个分组下的合集名（按截图顺序，未知合集按系列归并 + 编号排序）。
    func collectionNames(for section: String) -> [String] {
        guard let dataset else { return [] }
        return CollectionOrder.sortedCollections(section: section, achievements: dataset.achievements)
    }

    /// 侧边栏树：状态范围（叶子）+ 4 个分组（可展开出合集）。
    var sidebarNodes: [SidebarNode] {
        var nodes: [SidebarNode] = [
            SidebarNode(id: "enemies", title: Scope.enemies.title, symbol: Scope.enemies.symbol, scope: .enemies, badge: enemies.count),
            SidebarNode(id: "all", title: Scope.all.title, symbol: Scope.all.symbol, scope: .all, badge: total),
            SidebarNode(id: "noted", title: Scope.noted.title, symbol: Scope.noted.symbol, scope: .noted, badge: count(for: .noted)),
            SidebarNode(id: "hidden", title: Scope.hidden.title, symbol: Scope.hidden.symbol, scope: .hidden, badge: count(for: .hidden)),
            SidebarNode(id: "blocked", title: Scope.blocked.title, symbol: Scope.blocked.symbol, scope: .blocked, badge: blockedCount)
        ]
        for section in sections {
            let children = collectionNames(for: section).map { name in
                let scope = Scope.collection(section: section, name: name)
                return SidebarNode(
                    id: "collection-\(section)-\(name)",
                    title: name,
                    symbol: "folder",
                    scope: scope,
                    badge: count(for: scope),
                    children: nil
                )
            }
            nodes.append(
                SidebarNode(
                    id: "section-\(section)",
                    title: section,
                    symbol: Theme.sectionSymbol(section),
                    scope: .section(section),
                    badge: count(for: .section(section)),
                    children: children
                )
            )
        }
        return nodes
    }

    /// 当前筛选结果按 (分组, 合集) 分组，并按分组顺序 + 合集排序规则排列，供列表的二级标题使用。
    var groupedFiltered: [CollectionGroup] {
        var buckets: [String: [Achievement]] = [:]
        var meta: [String: (section: String, collection: String)] = [:]
        for achievement in filtered {
            let key = "\(achievement.section)|\(achievement.collection)"
            if buckets[key] == nil {
                buckets[key] = []
                meta[key] = (achievement.section, achievement.collection)
            }
            buckets[key, default: []].append(achievement)
        }
        var totals: [String: Int] = [:]
        var dones: [String: Int] = [:]
        if let dataset {
            for achievement in dataset.achievements {
                let key = "\(achievement.section)|\(achievement.collection)"
                if !isBlocked(achievement.id) {
                    totals[key, default: 0] += 1
                }
                if currentStatus(achievement.id) == "done" {
                    dones[key, default: 0] += 1
                }
            }
        }
        var rank: [String: (Int, Int)] = [:]
        for (sectionIndex, section) in sections.enumerated() {
            for (collectionIndex, name) in collectionNames(for: section).enumerated() {
                rank["\(section)|\(name)"] = (sectionIndex, collectionIndex)
            }
        }
        return buckets.keys.sorted { lhs, rhs in
            let left = rank[lhs] ?? (Int.max, Int.max)
            let right = rank[rhs] ?? (Int.max, Int.max)
            if left != right { return left < right }
            return lhs < rhs
        }.compactMap { key in
            guard let items = buckets[key], let info = meta[key] else { return nil }
            return CollectionGroup(
                id: key,
                section: info.section,
                collection: info.collection,
                items: items,
                doneCount: dones[key] ?? 0,
                totalCount: totals[key] ?? items.count
            )
        }
    }

    var filtered: [Achievement] {
        guard let dataset else { return [] }
        let scope = selectedScope ?? .all
        let query = searchText.trimmingCharacters(in: .whitespaces)
        return dataset.achievements.filter { achievement in
            if !matches(achievement, scope: scope) { return false }
            if !statusFilter.matches(status: currentStatus(achievement.id), blocked: isBlocked(achievement.id)) { return false }
            if !versionFilter.isEmpty, achievement.version != versionFilter { return false }
            if !query.isEmpty {
                let haystack = "\(achievement.title) \(achievement.description) \(achievement.collection) \(achievement.section) \(achievement.tags.joined(separator: " ")) \(achievement.id)"
                if !haystack.localizedStandardContains(query) { return false }
            }
            return true
        }
    }

    /// 有效总数：排除「无法获得」（被二选一锁定）的条目。
    var total: Int {
        dataset?.achievements.count(where: { !isBlocked($0.id) }) ?? 0
    }
    var doneCount: Int { dataset?.achievements.count(where: { currentStatus($0.id) == "done" }) ?? 0 }
    /// 进行中：未完成且没有被二选一锁定。
    var doingCount: Int {
        dataset?.achievements.count(where: { currentStatus($0.id) != "done" && !isBlocked($0.id) }) ?? 0
    }
    /// 无法获得：二选一里对方已完成的条目。
    var blockedCount: Int {
        dataset?.achievements.count(where: { isBlocked($0.id) }) ?? 0
    }
    /// 可获得的星声总数：二选一组只计一次（最多只能拿其中一个）。
    var totalReward: Int {
        guard let dataset else { return 0 }
        var seenGroups = Set<String>()
        var sum = 0
        for achievement in dataset.achievements {
            if let group = achievement.exclusive, !group.isEmpty {
                if seenGroups.contains(group) { continue }
                seenGroups.insert(group)
            }
            sum += achievement.rewardAmount
        }
        return sum
    }
    var doneReward: Int {
        dataset?.achievements
            .filter { currentStatus($0.id) == "done" }
            .reduce(0) { $0 + $1.rewardAmount } ?? 0
    }
    var progressFraction: Double { total == 0 ? 0 : Double(doneCount) / Double(total) }
    var percentText: String {
        let percent = total == 0 ? 0 : Double(doneCount) * 100 / Double(total)
        return percent.formatted(.number.precision(.fractionLength(1))) + "%"
    }
}
