import Foundation

/// 合集二级标题的排序规则：
/// 1. 优先按游戏内截图给出的顺序（`preferredOrder`）；
/// 2. wiki 新增、截图里还没有的合集，走后备规则：同系列（`·一`、`·二`… 中文序号）归并、按序号排，
///    系列之间按「系列最早版本」再按「wiki 首次出现」。
enum CollectionOrder {
    /// 按游戏内成就页的合集顺序（4 个分组，共 37 个合集）。
    static let preferredOrder: [String: [String]] = [
        "索拉漫行": [
            "索拉的大地·瑝珑", "瑝珑的足迹·一", "瑝珑的足迹·二", "黑海岸的足迹·一",
            "瑝珑的足迹·三", "瑝珑的足迹·四", "索拉的大地·黎那汐塔", "黎那汐塔的足迹·一",
            "黎那汐塔的足迹·二", "黎那汐塔的足迹·三", "荒野的呼唤", "索拉的大地·拉海洛",
            "拉海洛的足迹·一", "索拉的大地·罗伊冰原", "索拉的大地·黯原"
        ],
        "长路留迹": [
            "漂泊之旅·一", "漂泊之旅·二", "漂泊之旅·三", "与你的印迹",
            "世间百态·一", "世间百态·二"
        ],
        "铿锵刃鸣": [
            "战斗的记忆", "来自深塔·一", "来自深塔·二", "来自深塔·三",
            "战斗的技巧·一", "战斗的技巧·二", "战斗的技巧·三", "战斗的技巧·四", "战斗的技巧·五",
            "战斗的回响", "意外体验"
        ],
        "诸音声轨": [
            "成长之路", "别域的友谊", "声骸数据", "潮汐万象"
        ]
    ]

    static func versionTuple(_ version: String) -> (Int, Int) {
        let parts = version.split(separator: ".").compactMap { Int($0) }
        return (parts.first ?? 0, parts.count > 1 ? parts[1] : 0)
    }

    /// 「瑝珑的足迹·三」 -> (series: "瑝珑的足迹", ordinal: 3)；「索拉的大地·瑝珑」-> (全名, 0)
    static func seriesAndOrdinal(_ name: String) -> (series: String, ordinal: Int) {
        guard let dot = name.lastIndex(of: "·") else { return (name, 0) }
        let suffix = String(name[name.index(after: dot)...])
        guard let ordinal = numeral(suffix) else { return (name, 0) }
        return (String(name[..<dot]), ordinal)
    }

    static func numeral(_ text: String) -> Int? {
        let digits: [Character: Int] = [
            "一": 1, "二": 2, "三": 3, "四": 4, "五": 5,
            "六": 6, "七": 7, "八": 8, "九": 9
        ]
        if text == "十" { return 10 }
        if text.count == 1, let value = digits[text.first!] { return value }
        if text.count == 2, text.first == "十", let value = text.last.flatMap({ digits[$0] }) { return 10 + value }
        if text.count == 2, text.last == "十", let value = text.first.flatMap({ digits[$0] }) { return value * 10 }
        if text.count == 3, text.last == "十", let tens = text.first.flatMap({ digits[$0] }), let ones = digits[text[text.index(text.startIndex, offsetBy: 1)]] {
            return tens * 10 + ones
        }
        return nil
    }

    /// 返回某个分组内排好序的合集名：截图顺序优先，未知合集按后备规则排在后面。
    static func sortedCollections(section: String, achievements: [Achievement]) -> [String] {
        let actual = Set(achievements.filter { $0.section == section }.map(\.collection))
        var ordered: [String] = []
        if let preferred = preferredOrder[section] {
            for name in preferred where actual.contains(name) {
                ordered.append(name)
            }
        }
        let known = Set(ordered)
        let remaining = actual.subtracting(known)
        if !remaining.isEmpty {
            ordered += fallbackSorted(section: section, names: remaining, achievements: achievements)
        }
        return ordered
    }

    /// 后备排序：同系列归并 + 版本/首次出现顺序。
    private static func fallbackSorted(section: String, names: Set<String>, achievements: [Achievement]) -> [String] {
        struct Info {
            let series: String
            let ordinal: Int
            let firstIndex: Int
            var minVersion: (Int, Int)
        }
        var infos: [String: Info] = [:]
        for (index, achievement) in achievements.enumerated() where achievement.section == section && names.contains(achievement.collection) {
            let version = versionTuple(achievement.version)
            let key = seriesAndOrdinal(achievement.collection)
            if var info = infos[achievement.collection] {
                if version < info.minVersion { info.minVersion = version }
                infos[achievement.collection] = info
            } else {
                infos[achievement.collection] = Info(
                    series: key.series,
                    ordinal: key.ordinal,
                    firstIndex: index,
                    minVersion: version
                )
            }
        }
        var seriesFirst: [String: Int] = [:]
        var seriesMinVersion: [String: (Int, Int)] = [:]
        for info in infos.values {
            seriesFirst[info.series] = min(seriesFirst[info.series] ?? info.firstIndex, info.firstIndex)
            if let current = seriesMinVersion[info.series] {
                if info.minVersion < current { seriesMinVersion[info.series] = info.minVersion }
            } else {
                seriesMinVersion[info.series] = info.minVersion
            }
        }
        return infos.keys.sorted { lhs, rhs in
            guard let left = infos[lhs], let right = infos[rhs] else { return lhs < rhs }
            let leftSeriesVersion = seriesMinVersion[left.series] ?? left.minVersion
            let rightSeriesVersion = seriesMinVersion[right.series] ?? right.minVersion
            if leftSeriesVersion != rightSeriesVersion { return leftSeriesVersion < rightSeriesVersion }
            if left.series == right.series { return left.ordinal < right.ordinal }
            let leftSeriesFirst = seriesFirst[left.series] ?? left.firstIndex
            let rightSeriesFirst = seriesFirst[right.series] ?? right.firstIndex
            if leftSeriesFirst != rightSeriesFirst { return leftSeriesFirst < rightSeriesFirst }
            return lhs < rhs
        }
    }
}
