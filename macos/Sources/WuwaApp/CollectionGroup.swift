import Foundation

/// 详情列表的分组：同一个合集下的成就，用来做二级标题。
struct CollectionGroup: Identifiable {
    let id: String
    let section: String
    let collection: String
    let items: [Achievement]
    /// 整个合集（不受筛选影响）的已完成数与总数，用于二级标题的百分比。
    let doneCount: Int
    let totalCount: Int

    var fraction: Double { totalCount == 0 ? 0 : Double(doneCount) / Double(totalCount) }
    var percentText: String {
        (fraction * 100).formatted(.number.precision(.fractionLength(0))) + "%"
    }
}
