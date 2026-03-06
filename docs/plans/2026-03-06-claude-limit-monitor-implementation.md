# Claude Limit Monitor - Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Build a native macOS menubar app that shows Claude usage limits (daily, rate, credits) with auto-polling and secure session management.

**Architecture:** Swift Package Manager executable that creates an NSStatusItem-based menubar app. WKWebView for claude.ai authentication, Keychain for session storage, SwiftUI Popover for the dropdown UI. No Xcode project needed - builds via `swift build`.

**Tech Stack:** Swift 6.1, SwiftUI, AppKit (NSStatusItem), WebKit (WKWebView), Security (Keychain), Swift Package Manager

---

### Task 1: Project Scaffold + Minimal Menubar App

**Files:**
- Create: `Package.swift`
- Create: `Sources/ClaudeLimitMonitor/main.swift`
- Create: `Sources/ClaudeLimitMonitor/AppDelegate.swift`
- Create: `Sources/ClaudeLimitMonitor/Info.plist`

**Step 1: Create Package.swift**

```swift
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ClaudeLimitMonitor",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "ClaudeLimitMonitor",
            path: "Sources/ClaudeLimitMonitor"
        )
    ]
)
```

**Step 2: Create AppDelegate.swift with minimal menubar item**

```swift
import AppKit
import SwiftUI

class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Hide dock icon
        NSApp.setActivationPolicy(.accessory)

        // Create status bar item
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "cloud.fill", accessibilityDescription: "Claude Monitor")
            button.title = " --%"
            button.action = #selector(togglePopover)
            button.target = self
        }

        // Create popover
        popover = NSPopover()
        popover.contentSize = NSSize(width: 280, height: 320)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(
            rootView: PopoverView()
        )
    }

    @objc func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }
}
```

**Step 3: Create main.swift entry point**

```swift
import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
```

**Step 4: Create a placeholder PopoverView**

Create `Sources/ClaudeLimitMonitor/Views/PopoverView.swift`:

```swift
import SwiftUI

struct PopoverView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Claude Usage")
                .font(.headline)
            Text("Not logged in")
                .foregroundColor(.secondary)
            Divider()
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
        }
        .padding()
        .frame(width: 260)
    }
}
```

**Step 5: Build and test**

Run: `swift build 2>&1`
Expected: Build succeeds

Run: `.build/debug/ClaudeLimitMonitor &` (test manually, then Ctrl+C or click Quit)
Expected: Cloud icon appears in menubar with "--%", clicking shows popover

**Step 6: Commit**

```bash
git init
git add Package.swift Sources/
git commit -m "feat: scaffold menubar app with status item and popover"
```

---

### Task 2: Models + Settings Manager

**Files:**
- Create: `Sources/ClaudeLimitMonitor/Models/UsageData.swift`
- Create: `Sources/ClaudeLimitMonitor/Services/SettingsManager.swift`

**Step 1: Create UsageData model**

```swift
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
```

**Step 2: Create SettingsManager**

```swift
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
```

**Step 3: Build**

Run: `swift build 2>&1`
Expected: Build succeeds

**Step 4: Commit**

```bash
git add Sources/
git commit -m "feat: add UsageData model and SettingsManager"
```

---

### Task 3: Keychain Manager (Auth Storage)

**Files:**
- Create: `Sources/ClaudeLimitMonitor/Services/KeychainManager.swift`

**Step 1: Create KeychainManager**

```swift
import Foundation
import Security

struct KeychainManager {
    private static let service = "com.claudelimitmonitor.session"
    private static let accountCookie = "sessionKey"
    private static let accountAllCookies = "allCookies"

    // MARK: - Session Cookie (primary auth token)

    static func saveSessionCookie(_ cookie: String) -> Bool {
        delete(account: accountCookie) // remove old value first
        let data = Data(cookie.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountCookie,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        return status == errSecSuccess
    }

    static func loadSessionCookie() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountCookie,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - All Cookies (for full session restoration)

    static func saveAllCookies(_ cookies: [[String: String]]) -> Bool {
        delete(account: accountAllCookies)
        guard let data = try? JSONEncoder().encode(cookies) else { return false }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountAllCookies,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    static func loadAllCookies() -> [[String: String]]? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountAllCookies,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode([[String: String]].self, from: data)
    }

    // MARK: - Cleanup

    static func deleteAll() {
        delete(account: accountCookie)
        delete(account: accountAllCookies)
    }

    private static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
```

**Step 2: Build**

Run: `swift build 2>&1`
Expected: Build succeeds

**Step 3: Commit**

```bash
git add Sources/
git commit -m "feat: add KeychainManager for secure session storage"
```

---

### Task 4: AuthManager + Login Window (WKWebView)

**Files:**
- Create: `Sources/ClaudeLimitMonitor/Services/AuthManager.swift`
- Create: `Sources/ClaudeLimitMonitor/Views/LoginWindowController.swift`

**Step 1: Create AuthManager**

```swift
import Foundation
import WebKit

@MainActor
class AuthManager: ObservableObject {
    static let shared = AuthManager()

    @Published var isLoggedIn: Bool = false
    @Published var sessionCookie: String?

    private var loginWindowController: LoginWindowController?

    init() {
        // Try to restore session from Keychain
        if let cookie = KeychainManager.loadSessionCookie() {
            self.sessionCookie = cookie
            self.isLoggedIn = true
        }
    }

    func showLoginWindow() {
        if loginWindowController == nil {
            loginWindowController = LoginWindowController { [weak self] cookies in
                self?.handleLoginSuccess(cookies: cookies)
            }
        }
        loginWindowController?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func handleLoginSuccess(cookies: [HTTPCookie]) {
        // Extract sessionKey cookie
        if let sessionCookie = cookies.first(where: { $0.name == "sessionKey" }) {
            self.sessionCookie = sessionCookie.value
            _ = KeychainManager.saveSessionCookie(sessionCookie.value)
        }

        // Save all claude.ai cookies for API requests
        let cookieDicts = cookies.filter { $0.domain.contains("claude.ai") }.map { cookie in
            [
                "name": cookie.name,
                "value": cookie.value,
                "domain": cookie.domain,
                "path": cookie.path
            ]
        }
        _ = KeychainManager.saveAllCookies(cookieDicts)

        isLoggedIn = true
        loginWindowController?.close()
    }

    func markSessionExpired() {
        isLoggedIn = false
        sessionCookie = nil
    }

    func signOut() {
        isLoggedIn = false
        sessionCookie = nil
        KeychainManager.deleteAll()
        SettingsManager.shared.organizationId = nil
        loginWindowController?.clearWebData()
    }
}
```

**Step 2: Create LoginWindowController**

```swift
import AppKit
import WebKit

class LoginWindowController: NSWindowController, WKNavigationDelegate {
    private var webView: WKWebView!
    private let onLoginSuccess: ([HTTPCookie]) -> Void

    init(onLoginSuccess: @escaping ([HTTPCookie]) -> Void) {
        self.onLoginSuccess = onLoginSuccess

        // Create isolated data store (don't share with Safari)
        let config = WKWebViewConfiguration()
        let dataStore = WKWebsiteDataStore.nonPersistent()
        config.websiteDataStore = dataStore

        let webView = WKWebView(frame: .zero, configuration: config)
        self.webView = webView

        // Restore saved cookies if any
        if let savedCookies = KeychainManager.loadAllCookies() {
            for dict in savedCookies {
                if let name = dict["name"], let value = dict["value"],
                   let domain = dict["domain"], let path = dict["path"] {
                    var properties: [HTTPCookiePropertyKey: Any] = [
                        .name: name, .value: value, .domain: domain, .path: path
                    ]
                    if let cookie = HTTPCookie(properties: properties) {
                        dataStore.httpCookieStore.setCookie(cookie)
                    }
                }
            }
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 640),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Claude Login"
        window.center()
        window.contentView = webView

        super.init(window: window)
        webView.navigationDelegate = self
    }

    required init?(coder: NSCoder) { fatalError() }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        let url = URL(string: "https://claude.ai/login")!
        webView.load(URLRequest(url: url))
    }

    func clearWebData() {
        webView.configuration.websiteDataStore.removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            modifiedSince: .distantPast
        ) {}
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let url = webView.url else { return }

        // Detect successful login: user lands on claude.ai (not /login)
        let urlString = url.absoluteString
        if urlString.hasPrefix("https://claude.ai") && !urlString.contains("/login") {
            // Extract cookies
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                let claudeCookies = cookies.filter { $0.domain.contains("claude.ai") }
                if claudeCookies.contains(where: { $0.name == "sessionKey" }) {
                    DispatchQueue.main.async {
                        self?.onLoginSuccess(claudeCookies)
                    }
                }
            }
        }
    }
}
```

**Step 3: Build**

Run: `swift build 2>&1`
Expected: Build succeeds

**Step 4: Commit**

```bash
git add Sources/
git commit -m "feat: add AuthManager and WKWebView login window"
```

---

### Task 5: UsageService (API Polling)

**Files:**
- Create: `Sources/ClaudeLimitMonitor/Services/UsageService.swift`

**Step 1: Create UsageService**

This is the core service. It needs to:
1. Fetch the organization ID
2. Fetch usage data using that org ID
3. Parse the response into UsageData
4. Handle errors gracefully

```swift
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
        // Try the settings/billing endpoint which typically contains usage info
        let url = URL(string: "https://claude.ai/api/organizations/\(orgId)/usage")!
        let data = try await apiRequest(url: url, cookie: cookie)

        // Parse the response - the exact structure needs to be verified
        // We'll build a flexible parser that handles different response shapes
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw UsageError.parseError("Could not parse usage data")
        }

        return parseUsageResponse(json)
    }

    private func parseUsageResponse(_ json: [String: Any]) -> UsageData {
        // Flexible parser - extracts what it can find
        var daily: UsageData.LimitInfo?
        var rate: UsageData.LimitInfo?
        var credits: Double?

        // Try common response structures
        if let dailyUsage = json["daily_usage"] as? [String: Any] ?? json["messageLimit"] as? [String: Any] {
            let used = (dailyUsage["used"] as? Double) ?? (dailyUsage["remaining"] != nil ? 0 : 0)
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

    private func apiRequest(url: URL, cookie: String) async throws -> Data {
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
```

**Step 2: Build**

Run: `swift build 2>&1`
Expected: Build succeeds

**Step 3: Commit**

```bash
git add Sources/
git commit -m "feat: add UsageService with API polling and error handling"
```

---

### Task 6: Full PopoverView UI

**Files:**
- Modify: `Sources/ClaudeLimitMonitor/Views/PopoverView.swift`

**Step 1: Replace PopoverView with full implementation**

```swift
import SwiftUI

struct PopoverView: View {
    @ObservedObject var auth = AuthManager.shared
    @ObservedObject var usage: UsageService
    @ObservedObject var settings = SettingsManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Claude Usage")
                .font(.headline)

            switch usage.status {
            case .notLoggedIn:
                notLoggedInView
            case .loading:
                loadingView
            case .loaded(let data):
                usageView(data: data, offline: false)
            case .offline(let data):
                usageView(data: data, offline: true)
            case .sessionExpired:
                sessionExpiredView
            case .error(let message):
                errorView(message: message)
            }

            Divider()
            actionButtons
        }
        .padding()
        .frame(width: 260)
    }

    // MARK: - Subviews

    private var notLoggedInView: some View {
        VStack(spacing: 8) {
            Text("Not logged in")
                .foregroundColor(.secondary)
            Button("Sign In") { auth.showLoginWindow() }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
    }

    private var loadingView: some View {
        HStack {
            ProgressView()
                .scaleEffect(0.7)
            Text("Loading...")
                .foregroundColor(.secondary)
        }
    }

    private func usageView(data: UsageData, offline: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if offline {
                Label("Offline - showing cached data", systemImage: "wifi.slash")
                    .font(.caption)
                    .foregroundColor(.orange)
            }

            if let daily = data.dailyLimit {
                LimitBarView(
                    title: "Daily Limit",
                    percentage: daily.percentage,
                    detail: "\(Int(daily.used)) / \(Int(daily.total))"
                )
            }

            if let rate = data.rateLimit {
                LimitBarView(
                    title: "Rate Limit",
                    percentage: rate.percentage,
                    detail: nil
                )
            }

            if let credits = data.creditsRemaining {
                HStack {
                    Text("Credits:")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(String(format: "$%.2f remaining", credits))
                        .font(.caption.bold())
                }
            }

            Text(timeAgoText(from: data.lastUpdated))
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }

    private var sessionExpiredView: some View {
        VStack(spacing: 8) {
            Label("Session expired", systemImage: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
            Button("Sign In Again") { auth.showLoginWindow() }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
    }

    private func errorView(message: String) -> some View {
        VStack(spacing: 4) {
            Label("Error", systemImage: "xmark.circle")
                .foregroundColor(.red)
            Text(message)
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    private var actionButtons: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(action: { usage.fetchUsage() }) {
                Label("Refresh Now", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .disabled(!auth.isLoggedIn)

            Divider()

            if auth.isLoggedIn {
                Button(action: {
                    auth.signOut()
                    usage.stopPolling()
                }) {
                    Label("Sign Out", systemImage: "arrow.right.square")
                }
                .buttonStyle(.borderless)
            }

            Button(action: {
                NSApplication.shared.terminate(nil)
            }) {
                Label("Quit", systemImage: "xmark.circle")
            }
            .buttonStyle(.borderless)
        }
    }

    // MARK: - Helpers

    private func timeAgoText(from date: Date) -> String {
        let seconds = Int(-date.timeIntervalSinceNow)
        if seconds < 60 { return "Updated just now" }
        if seconds < 3600 { return "Updated \(seconds / 60) min ago" }
        return "Updated \(seconds / 3600)h ago"
    }
}

// MARK: - LimitBarView

struct LimitBarView: View {
    let title: String
    let percentage: Double
    let detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Text("\(Int(percentage))%")
                    .font(.caption.bold())
                    .foregroundColor(colorForPercentage(percentage))
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.gray.opacity(0.2))
                    RoundedRectangle(cornerRadius: 3)
                        .fill(colorForPercentage(percentage))
                        .frame(width: geo.size.width * min(percentage / 100, 1.0))
                }
            }
            .frame(height: 8)

            if let detail {
                Text(detail)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func colorForPercentage(_ pct: Double) -> Color {
        if pct > 50 { return .green }
        if pct > 20 { return .yellow }
        return .red
    }
}
```

**Step 2: Build**

Run: `swift build 2>&1`
Expected: Build succeeds

**Step 3: Commit**

```bash
git add Sources/
git commit -m "feat: complete PopoverView with usage bars and actions"
```

---

### Task 7: Wire Everything Together in AppDelegate

**Files:**
- Modify: `Sources/ClaudeLimitMonitor/AppDelegate.swift`

**Step 1: Update AppDelegate to connect all services**

```swift
import AppKit
import SwiftUI
import Combine

class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private let auth = AuthManager.shared
    private let usageService = UsageService()
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            button.action = #selector(togglePopover)
            button.target = self
        }

        popover = NSPopover()
        popover.contentSize = NSSize(width: 280, height: 320)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(
            rootView: PopoverView(usage: usageService)
        )

        // Observe usage status to update menubar
        usageService.$status
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in self?.updateMenuBarDisplay(status) }
            .store(in: &cancellables)

        // Observe login state
        auth.$isLoggedIn
            .receive(on: DispatchQueue.main)
            .sink { [weak self] loggedIn in
                if loggedIn {
                    self?.usageService.startPolling()
                } else {
                    self?.updateMenuBarDisplay(.notLoggedIn)
                }
            }
            .store(in: &cancellables)

        // Observe polling interval changes
        SettingsManager.shared.$pollingInterval
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.usageService.restartTimer()
            }
            .store(in: &cancellables)

        // Initial state
        updateMenuBarDisplay(auth.isLoggedIn ? .loading : .notLoggedIn)
        if auth.isLoggedIn {
            usageService.startPolling()
        }
    }

    @objc func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func updateMenuBarDisplay(_ status: UsageStatus) {
        guard let button = statusItem.button else { return }

        let symbolName: String
        let title: String
        let color: NSColor

        switch status {
        case .notLoggedIn:
            symbolName = "cloud.fill"
            title = " --"
            color = .systemGray

        case .loading:
            symbolName = "cloud.fill"
            title = " ..."
            color = .systemGray

        case .loaded(let data):
            let pct = data.lowestPercentage ?? 0
            symbolName = "cloud.fill"
            title = " \(Int(pct))%"
            color = pct > 50 ? .systemGreen : pct > 20 ? .systemYellow : .systemRed

        case .offline(let data):
            let pct = data.lowestPercentage ?? 0
            symbolName = "cloud.fill"
            title = " \(Int(pct))%"
            color = .systemGray

        case .sessionExpired:
            symbolName = "exclamationmark.icloud.fill"
            title = ""
            color = .systemOrange

        case .error:
            symbolName = "xmark.icloud.fill"
            title = ""
            color = .systemRed
        }

        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Claude")
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        button.image = image?.withSymbolConfiguration(config)
        button.contentTintColor = color

        let attributed = NSAttributedString(
            string: title,
            attributes: [.foregroundColor: color, .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)]
        )
        button.attributedTitle = attributed
    }
}
```

**Step 2: Build and test**

Run: `swift build 2>&1`
Expected: Build succeeds

Run manually: `.build/debug/ClaudeLimitMonitor` (test login flow, verify menubar updates)

**Step 3: Commit**

```bash
git add Sources/
git commit -m "feat: wire AppDelegate to services with reactive menubar updates"
```

---

### Task 8: Settings View

**Files:**
- Create: `Sources/ClaudeLimitMonitor/Views/SettingsWindowController.swift`

**Step 1: Create SettingsWindowController**

```swift
import AppKit
import SwiftUI

class SettingsWindowController: NSWindowController {
    static let shared = SettingsWindowController()

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 200),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Claude Monitor Settings"
        window.center()
        window.contentView = NSHostingView(rootView: SettingsView())
        super.init(window: window)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show() {
        showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct SettingsView: View {
    @ObservedObject var settings = SettingsManager.shared

    private let intervals: [(String, TimeInterval)] = [
        ("1 minute", 60),
        ("2 minutes", 120),
        ("5 minutes", 300),
        ("10 minutes", 600),
        ("15 minutes", 900),
    ]

    var body: some View {
        Form {
            Picker("Refresh interval:", selection: $settings.pollingInterval) {
                ForEach(intervals, id: \.1) { label, value in
                    Text(label).tag(value)
                }
            }
        }
        .padding()
        .frame(width: 300)
    }
}
```

**Step 2: Add Settings button to PopoverView**

Add this to the `actionButtons` VStack in PopoverView, before the Sign Out button:

```swift
Button(action: { SettingsWindowController.shared.show() }) {
    Label("Settings...", systemImage: "gear")
}
.buttonStyle(.borderless)
```

**Step 3: Build**

Run: `swift build 2>&1`
Expected: Build succeeds

**Step 4: Commit**

```bash
git add Sources/
git commit -m "feat: add Settings window with polling interval picker"
```

---

### Task 9: Build .app Bundle + Info.plist

**Files:**
- Create: `scripts/build-app.sh`
- Create: `Sources/ClaudeLimitMonitor/Info.plist`

**Step 1: Create Info.plist**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>Claude Monitor</string>
    <key>CFBundleDisplayName</key>
    <string>Claude Monitor</string>
    <key>CFBundleIdentifier</key>
    <string>com.claudelimitmonitor.app</string>
    <key>CFBundleVersion</key>
    <string>1.0.0</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleExecutable</key>
    <string>ClaudeLimitMonitor</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsArbitraryLoads</key>
        <true/>
    </dict>
</dict>
</plist>
```

**Step 2: Create build script**

```bash
#!/bin/bash
set -e

echo "Building Claude Limit Monitor..."

# Build release binary
swift build -c release 2>&1

# Create .app bundle
APP_NAME="Claude Monitor.app"
APP_DIR="build/$APP_NAME"
rm -rf "build"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

# Copy binary
cp .build/release/ClaudeLimitMonitor "$APP_DIR/Contents/MacOS/"

# Copy Info.plist
cp Sources/ClaudeLimitMonitor/Info.plist "$APP_DIR/Contents/"

echo "Build complete: build/$APP_NAME"
echo ""
echo "To install: cp -r \"build/$APP_NAME\" /Applications/"
echo "To run: open \"build/$APP_NAME\""
```

**Step 3: Make script executable and test**

Run: `chmod +x scripts/build-app.sh && bash scripts/build-app.sh`
Expected: Build succeeds, `build/Claude Monitor.app` is created

Run: `open "build/Claude Monitor.app"` (test that it launches as menubar-only app)

**Step 4: Commit**

```bash
git add scripts/ Sources/ClaudeLimitMonitor/Info.plist
git commit -m "feat: add build script for .app bundle with LSUIElement"
```

---

### Task 10: API Endpoint Discovery + Parser Refinement

**Files:**
- Modify: `Sources/ClaudeLimitMonitor/Services/UsageService.swift`

**This is a research + implementation task.**

**Step 1: Manually test the API endpoints**

After logging in via the app, use the saved session cookie to test API responses.
Create a temporary test script:

```bash
# Get session cookie from Keychain (or copy from browser dev tools)
# Test organization endpoint:
curl -s -H "Cookie: sessionKey=YOUR_COOKIE" https://claude.ai/api/organizations | python3 -m json.tool

# Test usage endpoint (replace ORG_ID):
curl -s -H "Cookie: sessionKey=YOUR_COOKIE" https://claude.ai/api/organizations/ORG_ID/usage | python3 -m json.tool

# Also try these alternative endpoints:
curl -s -H "Cookie: sessionKey=YOUR_COOKIE" https://claude.ai/api/organizations/ORG_ID/settings | python3 -m json.tool
curl -s -H "Cookie: sessionKey=YOUR_COOKIE" https://claude.ai/api/organizations/ORG_ID/billing | python3 -m json.tool
```

**Step 2: Update parseUsageResponse based on actual API response**

Once we know the actual response structure, update the parser in `UsageService.swift` to match. The flexible parser in Task 5 is a starting point - refine it based on real data.

**Step 3: Build and test**

Run: `swift build 2>&1`
Expected: Build succeeds, app correctly parses and displays real usage data

**Step 4: Commit**

```bash
git add Sources/
git commit -m "fix: refine usage API parser based on actual endpoint response"
```

---

### Task 11: Final Polish + README

**Files:**
- Create: `README.md`
- Create: `.gitignore`

**Step 1: Create .gitignore**

```
.build/
build/
.swiftpm/
.DS_Store
```

**Step 2: Create README with build + install instructions**

```markdown
# Claude Limit Monitor

Native macOS menubar app that shows your Claude usage limits at a glance.

## Features

- Shows daily/rate limit as percentage in menubar
- Color-coded: green (>50%), yellow (20-50%), red (<20%)
- Click for detailed view with progress bars
- Auto-refreshes every 5 minutes (configurable)
- Secure login via embedded browser (all login methods supported)
- Session stored in macOS Keychain
- No Dock icon - menubar only

## Requirements

- macOS 13 (Ventura) or later
- Swift 5.9+ (comes with Xcode Command Line Tools)

## Build & Install

```bash
# Install Command Line Tools if needed
xcode-select --install

# Clone and build
git clone <repo-url>
cd ClaudeLimitMonitor
bash scripts/build-app.sh

# Install
cp -r "build/Claude Monitor.app" /Applications/

# Run
open "/Applications/Claude Monitor.app"
```

## Usage

1. Click the cloud icon in your menubar
2. Click "Sign In" to log into your Claude account
3. Usage data will appear automatically
4. Click the icon anytime to see detailed usage

## Uninstall

Delete the app from /Applications and remove saved data:
```bash
rm -rf "/Applications/Claude Monitor.app"
security delete-generic-password -s "com.claudelimitmonitor.session"
```
```

**Step 3: Commit**

```bash
git add .gitignore README.md
git commit -m "docs: add README with build instructions and .gitignore"
```

---

## Execution Order Summary

| Task | Description | Depends On |
|------|-------------|------------|
| 1 | Project scaffold + minimal menubar | - |
| 2 | Models + SettingsManager | 1 |
| 3 | KeychainManager | 1 |
| 4 | AuthManager + Login Window | 2, 3 |
| 5 | UsageService (API polling) | 2, 3, 4 |
| 6 | Full PopoverView UI | 2, 5 |
| 7 | Wire AppDelegate to services | 4, 5, 6 |
| 8 | Settings View | 2, 6 |
| 9 | Build .app bundle | 7, 8 |
| 10 | API endpoint discovery + parser fix | 9 |
| 11 | README + .gitignore | 10 |

**Parallelizable:** Tasks 2 + 3 can run in parallel. Tasks 6 + 8 partially overlap but 8 adds to 6.
