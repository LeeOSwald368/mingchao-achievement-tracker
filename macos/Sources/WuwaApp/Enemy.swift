import Foundation

/// 敌人图鉴条目（来自库街区 wiki 游戏图鉴 · 敌人）。
struct Enemy: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    /// 样貌图地址（库街区 CDN），由 EnemyImageStore 缓存到本地。
    let image: String
    /// 对应的 wiki 词条 id；没有独立词条的敌人为空串。
    let entryId: String
    /// 级别：海啸 / 怒涛 / 巨浪 / 轻波 / 人类敌对生物。
    let level: String
    /// 种类：呓语种 / 啸叫种 / … / 机傀。
    let kind: String
    /// 特殊分类：异相残象 / 梦魇残像。
    let special: String
    /// 掉落素材。
    let materials: [String]

    /// 图鉴分组：优先种类，其次异相残象 / 梦魇残像这类特殊分类。
    var group: String {
        if !kind.isEmpty { return kind }
        if !special.isEmpty { return special }
        return "其他"
    }

    /// 卡片副标题：级别 · 分组。
    var caption: String {
        [level, group].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var wikiURL: URL? {
        entryId.isEmpty ? nil : URL(string: "https://wiki.kurobbs.com/mc/item/\(entryId)")
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        image = try container.decodeIfPresent(String.self, forKey: .image) ?? ""
        entryId = try container.decodeIfPresent(String.self, forKey: .entryId) ?? ""
        level = try container.decodeIfPresent(String.self, forKey: .level) ?? ""
        kind = try container.decodeIfPresent(String.self, forKey: .kind) ?? ""
        special = try container.decodeIfPresent(String.self, forKey: .special) ?? ""
        materials = try container.decodeIfPresent([String].self, forKey: .materials) ?? []
    }
}
