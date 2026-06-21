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
            Button("Sign In") { auth.startLogin() }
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

            if let session = data.dailyLimit {
                LimitBarView(
                    title: "Session (5h)",
                    percentage: session.percentage,
                    detail: "\(Int(session.used))% used",
                    resetsAt: session.resetsAt
                )
            }

            if let weekly = data.rateLimit {
                LimitBarView(
                    title: "Weekly (7d)",
                    percentage: weekly.percentage,
                    detail: "\(Int(weekly.used))% used",
                    resetsAt: weekly.resetsAt
                )
            }

            if let extra = data.extraUsage {
                LimitBarView(
                    title: "Extra Credits",
                    percentage: extra.percentage,
                    detail: "\(Int(extra.used))/\(Int(extra.total)) used",
                    resetsAt: extra.resetsAt
                )
            } else if let credits = data.creditsRemaining {
                HStack {
                    Text("Extra Credits:")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(String(format: "%.0f remaining", credits))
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
            Button("Sign In Again") { auth.startLogin() }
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

            Button(action: { SettingsWindowController.shared.show() }) {
                Label("Settings...", systemImage: "gear")
            }
            .buttonStyle(.borderless)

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
    var resetsAt: Date? = nil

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

            HStack(spacing: 6) {
                if let detail {
                    Text(detail)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                if let reset = resetsAt {
                    Spacer(minLength: 0)
                    Text("↻ \(ResetFormatter.shortRelative(reset)) · \(ResetFormatter.absolute(reset))")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    private func colorForPercentage(_ pct: Double) -> Color {
        if pct > 50 { return .green }
        if pct > 20 { return .yellow }
        return .red
    }
}

enum ResetFormatter {
    /// "2h 14m", "45m", "3d 4h", or "now"
    static func shortRelative(_ date: Date) -> String {
        let secs = Int(date.timeIntervalSinceNow)
        if secs <= 0 { return "now" }
        let mins = secs / 60
        if mins < 60 { return "\(mins)m" }
        let hours = mins / 60
        let remMin = mins % 60
        if hours < 24 { return remMin == 0 ? "\(hours)h" : "\(hours)h \(remMin)m" }
        let days = hours / 24
        let remHr = hours % 24
        return remHr == 0 ? "\(days)d" : "\(days)d \(remHr)h"
    }

    /// "14:32" same-day, "Mon 14:32" within 7 days, else "17.04. 14:32"
    static func absolute(_ date: Date) -> String {
        let cal = Calendar.current
        let now = Date()
        let df = DateFormatter()
        df.locale = Locale.current
        if cal.isDate(date, inSameDayAs: now) {
            df.dateFormat = "HH:mm"
        } else if let days = cal.dateComponents([.day], from: now, to: date).day, days < 7 {
            df.dateFormat = "EEE HH:mm"
        } else {
            df.dateFormat = "dd.MM. HH:mm"
        }
        return df.string(from: date)
    }
}
