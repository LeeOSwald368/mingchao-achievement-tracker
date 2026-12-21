import Foundation

/// 敌人图鉴数据集（wuwa enemies 生成的 enemies.json）。
struct EnemyDataset: Codable, Equatable {
    let schema: Int
    let source: EnemySource
    /// wiki 分类顺序（「种类」标签顺序 + 异相残象 / 梦魇残像），用于图鉴分组排序。
    let kinds: [String]
    let enemies: [Enemy]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schema = try container.decodeIfPresent(Int.self, forKey: .schema) ?? 1
        source = try container.decodeIfPresent(EnemySource.self, forKey: .source) ?? EnemySource()
        kinds = try container.decodeIfPresent([String].self, forKey: .kinds) ?? []
        enemies = try container.decodeIfPresent([Enemy].self, forKey: .enemies) ?? []
    }
}

struct EnemySource: Codable, Equatable {
    let catalogueId: String
    let title: String
    let url: String
    let fetchedAt: String
    let fingerprint: String

    init() {
        catalogueId = ""
        title = ""
        url = ""
        fetchedAt = ""
        fingerprint = ""
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        catalogueId = try container.decodeIfPresent(String.self, forKey: .catalogueId) ?? ""
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        url = try container.decodeIfPresent(String.self, forKey: .url) ?? ""
        fetchedAt = try container.decodeIfPresent(String.self, forKey: .fetchedAt) ?? ""
        fingerprint = try container.decodeIfPresent(String.self, forKey: .fingerprint) ?? ""
    }
}
