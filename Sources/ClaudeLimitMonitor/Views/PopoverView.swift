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
                    detail: "\(Int(session.used))% used"
                )
            }

            if let weekly = data.rateLimit {
                LimitBarView(
                    title: "Weekly (7d)",
                    percentage: weekly.percentage,
                    detail: "\(Int(weekly.used))% used"
                )
            }

            if let credits = data.creditsRemaining {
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
