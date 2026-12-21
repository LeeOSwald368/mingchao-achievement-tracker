import Foundation

/// 成就文案 → 敌人匹配。
/// 按名字从长到短查找：先匹配「梦魇·无冠者」，后面的「无冠者」就不会在同一段文字里重复命中。
struct EnemyMatcher {
    private let entries: [(name: String, enemy: Enemy)]

    init(enemies: [Enemy]) {
        entries = enemies
            .filter { $0.name.count >= 2 }
            .sorted { $0.name.count > $1.name.count }
            .map { ($0.name, $0) }
    }

    /// 返回文案里提到的敌人（按名字长度顺序，去重）。
    func matches(in text: String) -> [Enemy] {
        guard !text.isEmpty, !entries.isEmpty else { return [] }
        var covered: [Range<String.Index>] = []
        var found: [Enemy] = []
        var foundIDs = Set<String>()
        for entry in entries {
            var searchStart = text.startIndex
            while searchStart < text.endIndex,
                  let range = text.range(of: entry.name, range: searchStart..<text.endIndex) {
                if !covered.contains(where: { $0.overlaps(range) }) {
                    covered.append(range)
                    if foundIDs.insert(entry.enemy.id).inserted {
                        found.append(entry.enemy)
                    }
                }
                searchStart = range.upperBound
            }
        }
        return found
    }
}
