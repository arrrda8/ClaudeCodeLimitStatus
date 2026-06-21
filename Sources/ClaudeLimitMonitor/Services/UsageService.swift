import Foundation

@MainActor
class UsageService: ObservableObject {
    @Published var status: UsageStatus = .notLoggedIn

    private var pollTimer: Timer?
    private let settings = SettingsManager.shared
    private let auth = AuthManager.shared

    func startPolling() {
        fetchUsage()
        restartTimer()
    }

    func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    func restartTimer() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: settings.pollingInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.fetchUsage()
            }
        }
    }

    func fetchUsage() {
        guard let cookie = auth.sessionCookie else {
            status = .notLoggedIn
            return
        }

        status = .loading

        Task {
            do {
                if settings.organizationId == nil {
                    let orgId = try await fetchOrganizationId(cookie: cookie)
                    settings.organizationId = orgId
                }

                guard let orgId = settings.organizationId else {
                    status = .error("Could not determine organization")
                    return
                }

                let usage = try await discoverAndFetchUsage(orgId: orgId, cookie: cookie)
                settings.cacheUsageData(usage)
                status = .loaded(usage)

            } catch let error as UsageError {
                switch error {
                case .sessionExpired:
                    auth.markSessionExpired()
                    status = .sessionExpired
                case .networkError:
                    if let cached = settings.loadCachedUsageData() {
                        status = .offline(cached)
                    } else {
                        status = .error("Network unavailable")
                    }
                case .parseError(let msg):
                    status = .error(msg)
                }
            } catch {
                status = .error(error.localizedDescription)
            }
        }
    }

    // MARK: - API Calls

    private func fetchOrganizationId(cookie: String) async throws -> String {
        let url = URL(string: "https://claude.ai/api/organizations")!
        let data = try await apiRequest(url: url, cookie: cookie)

        guard let orgs = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let firstOrg = orgs.first,
              let uuid = firstOrg["uuid"] as? String else {
            throw UsageError.parseError("Could not parse organization data")
        }
        return uuid
    }

    private func discoverAndFetchUsage(orgId: String, cookie: String) async throws -> UsageData {
        let endpoints = [
            "https://claude.ai/api/organizations/\(orgId)/usage",
            "https://claude.ai/api/organizations/\(orgId)/rate_limits",
            "https://claude.ai/api/organizations/\(orgId)/settings",
        ]

        var allResponses: [String: Any] = [:]

        for endpoint in endpoints {
            let endpointName = endpoint.components(separatedBy: "/").last ?? endpoint
            let url = URL(string: endpoint)!
            do {
                let data = try await apiRequest(url: url, cookie: cookie)

                if let json = try? JSONSerialization.jsonObject(with: data) {
                    if let dict = json as? [String: Any] {
                        allResponses.merge(dict) { _, new in new }
                    } else if let arr = json as? [[String: Any]] {
                        allResponses[endpointName] = arr
                    }
                    allResponses["_raw_\(endpointName)"] = json
                }
            } catch {
                // Endpoint not available, continue with others
            }
        }

        return parseUsageResponse(allResponses)
    }

    private nonisolated func parseUsageResponse(_ json: [String: Any]) -> UsageData {
        var session: UsageData.LimitInfo?
        var weekly: UsageData.LimitInfo?
        var extraUsage: UsageData.LimitInfo?

        // Claude.ai API structure:
        // five_hour: { utilization: 77.0, resets_at: "..." }  → Session/5-hour usage (77% used)
        // seven_day: { utilization: 7.0, resets_at: "..." }   → Weekly usage (7% used)
        // extra_usage: { is_enabled: true, monthly_limit: 15000, used_credits: 10043, utilization: 66.95, resets_at: "..." }

        if let fiveHour = json["five_hour"] as? [String: Any],
           let utilization = fiveHour["utilization"] as? Double {
            session = UsageData.LimitInfo(
                used: utilization,
                total: 100,
                resetsAt: Self.parseDate(fiveHour["resets_at"])
            )
        }

        if let sevenDay = json["seven_day"] as? [String: Any],
           let utilization = sevenDay["utilization"] as? Double {
            weekly = UsageData.LimitInfo(
                used: utilization,
                total: 100,
                resetsAt: Self.parseDate(sevenDay["resets_at"])
            )
        }

        if let extra = json["extra_usage"] as? [String: Any],
           let isEnabled = extra["is_enabled"] as? Bool, isEnabled,
           let monthlyLimit = extra["monthly_limit"] as? Double,
           let usedCredits = extra["used_credits"] as? Double {
            extraUsage = UsageData.LimitInfo(
                used: usedCredits,
                total: monthlyLimit,
                resetsAt: Self.parseDate(extra["resets_at"])
            )
        }

        return UsageData(
            dailyLimit: session,
            rateLimit: weekly,
            extraUsage: extraUsage,
            creditsRemaining: extraUsage.map { $0.remaining },
            lastUpdated: Date()
        )
    }

    private nonisolated static func parseDate(_ raw: Any?) -> Date? {
        guard let str = raw as? String, !str.isEmpty else { return nil }
        return ResetDateParser.parse(str)
    }

    // MARK: - HTTP

    private nonisolated func apiRequest(url: URL, cookie: String) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("sessionKey=\(cookie)", forHTTPHeaderField: "Cookie")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw UsageError.networkError
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw UsageError.networkError
        }

        if httpResponse.statusCode == 401 || httpResponse.statusCode == 403 {
            throw UsageError.sessionExpired
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            throw UsageError.parseError("HTTP \(httpResponse.statusCode)")
        }

        return data
    }
}

enum UsageError: Error {
    case sessionExpired
    case networkError
    case parseError(String)
}

/// ISO8601DateFormatter is thread-safe since macOS 10.12; keep formatters at file scope.
private enum ResetDateParser {
    nonisolated(unsafe) static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    nonisolated(unsafe) static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func parse(_ s: String) -> Date? {
        fractional.date(from: s) ?? plain.date(from: s)
    }
}
