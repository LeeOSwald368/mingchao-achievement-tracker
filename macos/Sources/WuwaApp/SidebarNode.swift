import Foundation

/// 侧边栏的层级节点：分组节点带 `children`（合集），其余为叶子。
struct SidebarNode: Identifiable, Hashable {
    let id: String
    let title: String
    let symbol: String
    let scope: Scope
    let badge: Int
    var children: [SidebarNode]?
}
