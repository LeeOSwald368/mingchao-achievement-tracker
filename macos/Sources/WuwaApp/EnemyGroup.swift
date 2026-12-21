import Foundation

/// 敌人图鉴的分组：同一「种类」下的敌人。
struct EnemyGroup: Identifiable {
    /// 分组名（种类 / 异相残象 / 梦魇残像 / 其他）。
    let id: String
    let items: [Enemy]
}
