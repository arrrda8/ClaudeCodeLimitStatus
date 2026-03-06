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
                    let properties: [HTTPCookiePropertyKey: Any] = [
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
