import Foundation
import AppKit

@MainActor
class AuthManager: ObservableObject {
    static let shared = AuthManager()

    @Published var isLoggedIn: Bool = false
    @Published var sessionCookie: String?

    init() {
        if let cookie = KeychainManager.loadSessionCookie() {
            self.sessionCookie = cookie
            self.isLoggedIn = true
        }
    }

    func startLogin() {
        // Open claude.ai in the real browser
        if let url = URL(string: "https://claude.ai") {
            NSWorkspace.shared.open(url)
        }

        // Show "waiting" dialog
        let alert = NSAlert()
        alert.messageText = "Bei claude.ai einloggen"
        alert.informativeText = "Logge dich im geoeffneten Browser bei claude.ai ein.\n\nKlicke danach auf \"Fertig\" - der Cookie wird automatisch aus Chrome ausgelesen."
        alert.addButton(withTitle: "Fertig")
        alert.addButton(withTitle: "Cookie manuell eingeben")
        alert.addButton(withTitle: "Abbrechen")

        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()

        if response == .alertFirstButtonReturn {
            // Try automatic extraction from Chrome
            if let cookie = BrowserCookieExtractor.extractSessionKey() {
                self.sessionCookie = cookie
                _ = KeychainManager.saveSessionCookie(cookie)
                isLoggedIn = true
            } else {
                // Auto-extraction failed, show manual input
                let failAlert = NSAlert()
                failAlert.messageText = "Cookie konnte nicht automatisch gelesen werden"
                failAlert.informativeText = "Nutzt du Chrome? Falls nicht, bitte Cookie manuell eingeben."
                failAlert.addButton(withTitle: "Cookie manuell eingeben")
                failAlert.addButton(withTitle: "Abbrechen")

                if failAlert.runModal() == .alertFirstButtonReturn {
                    showCookieInputDialog()
                }
            }
        } else if response == .alertSecondButtonReturn {
            showCookieInputDialog()
        }
    }

    private func showCookieInputDialog() {
        let alert = NSAlert()
        alert.messageText = "Session Cookie eingeben"
        alert.informativeText = "Im Browser bei claude.ai:\n1. F12 (Developer Tools)\n2. Application > Cookies > claude.ai\n3. Wert von \"sessionKey\" kopieren"
        alert.addButton(withTitle: "Login")
        alert.addButton(withTitle: "Abbrechen")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 24))
        input.placeholderString = "sessionKey Cookie hier einfuegen..."
        alert.accessoryView = input
        NSApp.activate(ignoringOtherApps: true)

        // NSAlert modal has no Edit menu, so Cmd+V/C/X/A don't work.
        // Add a local event monitor to handle standard text shortcuts.
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags == .command {
                switch event.charactersIgnoringModifiers {
                case "v":
                    NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
                    return nil
                case "c":
                    NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
                    return nil
                case "x":
                    NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil)
                    return nil
                case "a":
                    NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
                    return nil
                default:
                    break
                }
            }
            return event
        }

        alert.layout()
        alert.window.makeFirstResponder(input)

        let response = alert.runModal()
        NSEvent.removeMonitor(monitor!)

        if response == .alertFirstButtonReturn {
            let cookie = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cookie.isEmpty {
                self.sessionCookie = cookie
                _ = KeychainManager.saveSessionCookie(cookie)
                isLoggedIn = true
            }
        }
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
    }
}
