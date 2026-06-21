import Foundation

struct UsageData: Codable {
    var dailyLimit: LimitInfo?
    var rateLimit: LimitInfo?
    var extraUsage: LimitInfo?
    var creditsRemaining: Double?
    var lastUpdated: Date

    struct LimitInfo: Codable {
        let used: Double
        let total: Double
        var resetsAt: Date?

        var remaining: Double { total - used }
        var percentage: Double { total > 0 ? (remaining / total) * 100 : 0 }
    }

    /// Returns the lowest remaining percentage across session + weekly limits.
    var lowestPercentage: Double? {
        let percentages = [dailyLimit?.percentage, rateLimit?.percentage].compactMap { $0 }
        return percentages.min()
    }

    /// Reset date of whichever limit is currently most constrained (lowest remaining %).
    var nextRelevantReset: Date? {
        let session = dailyLimit
        let weekly = rateLimit
        switch (session, weekly) {
        case let (s?, w?):
            return s.percentage <= w.percentage ? s.resetsAt : w.resetsAt
        case let (s?, nil):
            return s.resetsAt
        case let (nil, w?):
            return w.resetsAt
        default:
            return nil
        }
    }

    static let empty = UsageData(dailyLimit: nil, rateLimit: nil, extraUsage: nil, creditsRemaining: nil, lastUpdated: Date())
}

enum UsageStatus {
    case notLoggedIn
    case loading
    case loaded(UsageData)
    case sessionExpired
    case error(String)
    case offline(UsageData) // cached data shown while offline
}
