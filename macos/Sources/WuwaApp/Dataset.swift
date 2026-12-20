import Foundation

struct Dataset: Codable, Equatable {
    let schema: Int
    let source: Source
    let achievements: [Achievement]
}
