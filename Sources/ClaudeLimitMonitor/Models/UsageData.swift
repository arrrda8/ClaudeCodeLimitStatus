import Foundation

struct UsageData: Codable {
    var dailyLimit: LimitInfo?
    var rateLimit: LimitInfo?
    var creditsRemaining: Double?
    var lastUpdated: Date

    struct LimitInfo: Codable {
        let used: Double
        let total: Double

        var remaining: Double { total - used }
        var percentage: Double { total > 0 ? (remaining / total) * 100 : 0 }
    }

    /// Returns the lowest remaining percentage across all limits
    var lowestPercentage: Double? {
        let percentages = [dailyLimit?.percentage, rateLimit?.percentage].compactMap { $0 }
        return percentages.min()
    }

    static let empty = UsageData(dailyLimit: nil, rateLimit: nil, creditsRemaining: nil, lastUpdated: Date())
}

enum UsageStatus {
    case notLoggedIn
    case loading
    case loaded(UsageData)
    case sessionExpired
    case error(String)
    case offline(UsageData) // cached data shown while offline
}
