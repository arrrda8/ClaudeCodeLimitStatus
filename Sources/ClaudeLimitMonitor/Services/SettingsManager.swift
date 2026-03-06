import Foundation

class SettingsManager: ObservableObject {
    static let shared = SettingsManager()

    private let defaults = UserDefaults.standard

    enum Keys {
        static let pollingInterval = "pollingInterval"
        static let cachedUsageData = "cachedUsageData"
        static let organizationId = "organizationId"
    }

    @Published var pollingInterval: TimeInterval {
        didSet { defaults.set(pollingInterval, forKey: Keys.pollingInterval) }
    }

    init() {
        let saved = defaults.double(forKey: Keys.pollingInterval)
        self.pollingInterval = saved > 0 ? saved : 300 // default 5 minutes
    }

    func cacheUsageData(_ data: UsageData) {
        if let encoded = try? JSONEncoder().encode(data) {
            defaults.set(encoded, forKey: Keys.cachedUsageData)
        }
    }

    func loadCachedUsageData() -> UsageData? {
        guard let data = defaults.data(forKey: Keys.cachedUsageData),
              let usage = try? JSONDecoder().decode(UsageData.self, from: data) else {
            return nil
        }
        return usage
    }

    var organizationId: String? {
        get { defaults.string(forKey: Keys.organizationId) }
        set { defaults.set(newValue, forKey: Keys.organizationId) }
    }
}
