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
