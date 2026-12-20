import Foundation

struct Source: Codable, Equatable {
    let wikiItemId: String
    let title: String
    let org: String
    let wikiUpdatedAt: String
    let fetchedAt: String
    let fingerprint: String
}
