import Foundation

/// 侧边栏的筛选范围：一级是固定的状态范围与 4 个分组，二级是分组下的合集。
enum Scope: Hashable {
    case all
    case noted
    case hidden
    case blocked
    case section(String)
    case collection(section: String, name: String)

    var title: String {
        switch self {
        case .all: "全部成就"
        case .noted: "有备注"
        case .hidden: "隐藏成就"
        case .blocked: "无法获得"
        case .section(let name): name
        case .collection(_, let name): name
        }
    }

    var symbol: String {
        switch self {
        case .all: "tray.full"
        case .noted: "note.text"
        case .hidden: "eye.slash"
        case .blocked: "slash.circle"
        case .section(let name): Theme.sectionSymbol(name)
        case .collection: "folder"
        }
    }
}
