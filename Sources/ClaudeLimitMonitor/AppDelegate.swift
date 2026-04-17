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
    private var lastStatus: UsageStatus = .notLoggedIn
    private var tickTimer: Timer?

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

        // Re-render menubar every 60s so the reset countdown stays fresh
        // without waiting for the next poll.
        tickTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.updateMenuBarDisplay(self.lastStatus)
            }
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
        lastStatus = status
        guard let button = statusItem.button else { return }

        let symbolName: String
        let tint: NSColor?
        let title: String
        var tooltip: String?

        switch status {
        case .notLoggedIn:
            symbolName = "cloud"
            tint = .secondaryLabelColor
            title = " --"

        case .loading:
            symbolName = "cloud"
            tint = .secondaryLabelColor
            title = " …"

        case .loaded(let data):
            let pct = data.lowestPercentage ?? 0
            symbolName = "gauge.with.needle.fill"
            tint = tintForPercentage(pct)
            title = " \(Int(pct))%\(resetSuffix(data.nextRelevantReset))"
            tooltip = tooltipFor(data)

        case .offline(let data):
            let pct = data.lowestPercentage ?? 0
            symbolName = "gauge.with.needle"
            tint = tintForPercentage(pct).withAlphaComponent(0.6)
            title = " \(Int(pct))%?\(resetSuffix(data.nextRelevantReset))"
            tooltip = tooltipFor(data)

        case .sessionExpired:
            symbolName = "exclamationmark.triangle.fill"
            tint = .systemOrange
            title = ""

        case .error:
            symbolName = "xmark.circle.fill"
            tint = .systemRed
            title = ""
        }

        let sizeConfig = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        var image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Claude Usage")?
            .withSymbolConfiguration(sizeConfig)
        if let tint, let sized = image {
            // Bake the color into the symbol instead of relying on contentTintColor,
            // which is unreliable on NSStatusItem buttons.
            let paletteConfig = NSImage.SymbolConfiguration(paletteColors: [tint])
            image = sized.withSymbolConfiguration(paletteConfig)
        }
        image?.isTemplate = (tint == nil)
        button.image = image
        button.imagePosition = .imageLeading
        button.contentTintColor = nil
        button.title = title
        button.toolTip = tooltip
    }

    private func tintForPercentage(_ pct: Double) -> NSColor {
        if pct > 50 { return .systemGreen }
        if pct > 20 { return .systemYellow }
        return .systemRed
    }

    private func resetSuffix(_ reset: Date?) -> String {
        guard let reset else { return "" }
        return " · ↻\(ResetFormatter.shortRelative(reset))"
    }

    private func tooltipFor(_ data: UsageData) -> String {
        var lines: [String] = []
        if let s = data.dailyLimit {
            let reset = s.resetsAt.map { " · resets \(ResetFormatter.shortRelative($0)) (\(ResetFormatter.absolute($0)))" } ?? ""
            lines.append("Session (5h): \(Int(s.used))% used\(reset)")
        }
        if let w = data.rateLimit {
            let reset = w.resetsAt.map { " · resets \(ResetFormatter.shortRelative($0)) (\(ResetFormatter.absolute($0)))" } ?? ""
            lines.append("Weekly (7d): \(Int(w.used))% used\(reset)")
        }
        if let e = data.extraUsage {
            let reset = e.resetsAt.map { " · resets \(ResetFormatter.shortRelative($0)) (\(ResetFormatter.absolute($0)))" } ?? ""
            lines.append("Extra: \(Int(e.used))/\(Int(e.total))\(reset)")
        }
        return lines.joined(separator: "\n")
    }
}
