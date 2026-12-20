import Foundation

/// 当前列表里涉及的一组二选一成就（用于全选/反选的核对提示）。
struct ExclusivePair: Identifiable, Equatable {
    let id: String
    let titles: [String]
}
