import Foundation

struct Achievement: Codable, Identifiable, Hashable {
    let id: String
    let section: String
    let version: String
    let collection: String
    let title: String
    let description: String
    let reward: Reward?
    let hidden: Bool
    let tags: [String]
    /// 二选一互斥组 id：同组另一条成就与自己互斥。
    let exclusive: String?

    var rewardAmount: Int { Int(reward?.amount ?? 0) }

    var rewardText: String {
        if let item = reward?.item {
            "\(item) × \(rewardAmount)"
        } else {
            "无奖励"
        }
    }
}
