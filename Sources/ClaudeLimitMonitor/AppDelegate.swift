import AppKit
import SwiftUI
import Combine

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var auth: AuthManager!
    private var usageService: UsageService!
    private var cancellables = Set<AnyCancellable>()

    nonisolated override init() {
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        auth = AuthManager.shared
        usageService = UsageService()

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
