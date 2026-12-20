import Foundation

struct ProgressEntry: Codable, Equatable {
    var status: String
    var note: String
    var updatedAt: String?
}
