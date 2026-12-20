import Foundation

/// 详情列表的状态筛选：全部 / 已完成 / 进行中。
enum StatusFilter: String, CaseIterable, Identifiable {
    case all
    case done
    case doing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "全部"
        case .done: "已完成"
        case .doing: "进行中"
        }
    }

    /// 二选一被锁定的条目不算「进行中」，也不算「已完成」。
    func matches(status: String, blocked: Bool) -> Bool {
        switch self {
        case .all: true
        case .done: status == "done"
        case .doing: status != "done" && !blocked
        }
    }
}
