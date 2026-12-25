import Foundation

/// 按每条成就的 updatedAt 做 last-write-wins 合并，保证两台 Mac 双向同步时不互相覆盖进度。
enum ProgressMerger {
    static func merge(
        local: [String: ProgressEntry],
        remote: [String: ProgressEntry]
    ) -> [String: ProgressEntry] {
        var result = local
        for (id, remoteEntry) in remote {
            guard let localEntry = result[id] else {
                result[id] = remoteEntry
                continue
            }
            if isNewer(remoteEntry, than: localEntry) {
                result[id] = remoteEntry
            }
        }
        return result
    }

    private static func isNewer(_ lhs: ProgressEntry, than rhs: ProgressEntry) -> Bool {
        if lhs == rhs { return false }
        let leftDate = date(from: lhs.updatedAt) ?? .distantPast
        let rightDate = date(from: rhs.updatedAt) ?? .distantPast
        if leftDate != rightDate { return leftDate > rightDate }
        // 同一时间戳冲突时用确定性规则打破平局，确保两端收敛到同一结果。
        if lhs.note.isEmpty != rhs.note.isEmpty { return !lhs.note.isEmpty }
        if lhs.status != rhs.status { return lhs.status > rhs.status }
        return lhs.note > rhs.note
    }

    static func date(from string: String?) -> Date? {
        guard let string, !string.isEmpty else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: string) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: string)
    }
}
