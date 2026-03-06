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
                // Step 1: Get org ID if we don't have it
                if settings.organizationId == nil {
                    let orgId = try await fetchOrganizationId(cookie: cookie)
                    settings.organizationId = orgId
                }

                guard let orgId = settings.organizationId else {
                    status = .error("Could not determine organization")
                    return
                }

                // Step 2: Fetch usage data
                let usage = try await fetchUsageData(orgId: orgId, cookie: cookie)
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
                    if let cached = settings.loadCachedUsageData() {
                        status = .offline(cached)
                    } else {
                        status = .error(msg)
                    }
                }
            } catch {
                if let cached = settings.loadCachedUsageData() {
                    status = .offline(cached)
                } else {
                    status = .error(error.localizedDescription)
                }
            }
        }
    }

    // MARK: - API Calls

    private func fetchOrganizationId(cookie: String) async throws -> String {
        let url = URL(string: "https://claude.ai/api/organizations")!
        let data = try await apiRequest(url: url, cookie: cookie)

        // Expected: array of orgs, take first one's UUID
        guard let orgs = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let firstOrg = orgs.first,
              let uuid = firstOrg["uuid"] as? String else {
            throw UsageError.parseError("Could not parse organization data")
        }
        return uuid
    }

    private func fetchUsageData(orgId: String, cookie: String) async throws -> UsageData {
        let url = URL(string: "https://claude.ai/api/organizations/\(orgId)/usage")!
        let data = try await apiRequest(url: url, cookie: cookie)

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw UsageError.parseError("Could not parse usage data")
        }

        return parseUsageResponse(json)
    }

    private nonisolated func parseUsageResponse(_ json: [String: Any]) -> UsageData {
        var daily: UsageData.LimitInfo?
        var rate: UsageData.LimitInfo?
        var credits: Double?

        if let dailyUsage = json["daily_usage"] as? [String: Any] ?? json["messageLimit"] as? [String: Any] {
            let used = (dailyUsage["used"] as? Double) ?? 0
            let total = (dailyUsage["total"] as? Double) ?? (dailyUsage["limit"] as? Double) ?? 0
            if total > 0 { daily = UsageData.LimitInfo(used: used, total: total) }
        }

        if let rateUsage = json["rate_limit"] as? [String: Any] {
            let used = (rateUsage["used"] as? Double) ?? 0
            let total = (rateUsage["total"] as? Double) ?? (rateUsage["limit"] as? Double) ?? 0
            if total > 0 { rate = UsageData.LimitInfo(used: used, total: total) }
        }

        if let c = json["credits_remaining"] as? Double ?? json["balance"] as? Double {
            credits = c
        }

        return UsageData(
            dailyLimit: daily,
            rateLimit: rate,
            creditsRemaining: credits,
            lastUpdated: Date()
        )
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
