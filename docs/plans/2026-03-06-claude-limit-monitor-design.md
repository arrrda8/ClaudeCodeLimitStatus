# Claude Limit Monitor - Design Document

## Overview

Native macOS menubar app that displays Claude usage limits (Daily, Weekly, Credits) in real-time. User authenticates via embedded browser window, app polls internal claude.ai API endpoints for usage data.

## Tech Stack

- **Language:** Swift 5.9+
- **UI:** SwiftUI + AppKit (NSStatusItem for menubar)
- **Auth:** WKWebView for claude.ai login
- **Storage:** macOS Keychain (session cookies), UserDefaults (settings + cached data)
- **Target:** macOS 13+ (Ventura)

## Architecture

```
ClaudeLimitMonitor.app
├── App Entry (MenuBarApp.swift)
│   └── LSUIElement = true (no Dock icon)
├── Views
│   ├── MenuBarView - StatusItem with icon + percentage
│   ├── PopoverView - Usage details, progress bars, actions
│   ├── LoginView - WKWebView for claude.ai authentication
│   └── SettingsView - Polling interval, autostart, API key
├── Services
│   ├── AuthManager - WKWebView login, Keychain storage, session validation
│   ├── UsageService - API polling, data parsing, caching
│   └── SettingsManager - UserDefaults wrapper
└── Models
    └── UsageData - Daily limit, rate limit, credits
```

## Authentication Flow

1. App starts → checks Keychain for existing session cookie
2. If no cookie → menubar shows "☁ --", dropdown shows "Anmelden" button
3. "Anmelden" opens window with WKWebView loading `claude.ai/login`
4. User logs in (Google, Email, any method)
5. App detects redirect to `claude.ai` dashboard → extracts `sessionKey` cookie
6. Cookie stored in macOS Keychain
7. Window closes, polling starts

### Session Management
- Every API call checks for 401/403 → marks session as expired
- Expired session: menubar shows warning, dropdown shows re-login button
- "Abmelden" deletes Keychain entry and cached data

### Security
- Cookies stored only in Keychain, never in files or UserDefaults
- WKWebView uses isolated WKWebsiteDataStore
- No passwords stored

## Data Retrieval

### Claude.ai Web Usage (Primary)
- Fetch org ID: `GET https://claude.ai/api/organizations`
- Fetch usage: `GET https://claude.ai/api/organizations/{org_id}/usage` (to be verified)
- Headers: `Cookie: sessionKey=...`
- Parse: daily limit used/total, rate limit, credits remaining

### Anthropic API Usage (Optional, Phase 2)
- User provides API key in settings
- Endpoint TBD (console.anthropic.com or api.anthropic.com usage endpoint)

### Polling
- Default interval: 5 minutes
- Configurable: 1, 2, 5, 10, 15 minutes
- Manual refresh button
- Last known value cached in UserDefaults for offline display

## UI Design

### Menubar Status Item
```
☁ 72%    ← Lowest remaining percentage across all limits
```

Color coding (SF Symbol + text color):
- Green (#34C759): > 50% remaining
- Yellow (#FF9500): 20-50% remaining
- Red (#FF3B30): < 20% remaining
- Gray: offline / session expired

### Popover (click on menubar item)
```
┌──────────────────────────────┐
│  Claude Usage                │
│                              │
│  Daily Limit                 │
│  ████████████░░░░  72%       │
│  28 / 40 Messages            │
│                              │
│  Rate Limit                  │
│  ██████████████░░  85%       │
│                              │
│  Credits: $14.20 remaining   │
│                              │
│  Updated: 2 min ago          │
│                              │
│  [↻ Refresh Now]             │
│  ──────────────────────────  │
│  ⚙ Settings...              │
│  ↪ Sign Out                  │
│  ✕ Quit                      │
└──────────────────────────────┘
```

### Settings Window
- Polling interval (dropdown: 1/2/5/10/15 min)
- Launch at login (toggle)
- API key (optional text field for API usage tracking)

## Error Handling

| Scenario | Behavior |
|---|---|
| Network offline | Show cached values + "Offline" badge |
| Session expired (401/403) | Menubar: warning icon, dropdown: re-login button |
| API endpoint changed | Show "Data unavailable" + cached values |
| Unknown error | Log to Console, show last known value |
| First launch (no login) | Menubar: "☁ --", dropdown: "Sign In" button |

## App Behavior

- No Dock icon (Info.plist: LSUIElement = true)
- Only menubar entry visible
- Optional: Launch at Login via macOS Login Items (SMAppService)
- Minimal resource usage (~15MB RAM target)

## Risks

- Claude.ai internal API endpoints are undocumented and may change
- WKWebView cookie extraction requires careful handling of WebKit data stores
- Rate limiting on claude.ai API calls (mitigated by 5-min polling interval)

## Out of Scope

- Notifications
- Usage history/charts
- Multi-account support
- Windows/Linux
- Custom API token management
