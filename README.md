# Claude Limit Monitor

A lightweight native macOS menubar app that shows your Claude usage limits at a glance.

![macOS](https://img.shields.io/badge/macOS-13%2B-blue) ![Swift](https://img.shields.io/badge/Swift-5.9%2B-orange) ![License](https://img.shields.io/badge/license-MIT-green)

## What it does

Claude Limit Monitor sits in your menubar and displays how much of your Claude usage quota remains. It reads data directly from your claude.ai session — no API key needed.

**Menubar at a glance:**

| Icon | Meaning |
|------|---------|
| 🟢 72% | More than 50% remaining |
| 🟡 35% | Between 20–50% remaining |
| 🔴 8% | Less than 20% remaining |

**Click for details:**

- Session limit (5-hour window) with progress bar
- Weekly limit (7-day window) with progress bar
- Extra credits usage (if enabled on your plan)
- Last update timestamp
- Manual refresh, settings, sign out, quit

## Features

- Real-time session and weekly usage tracking
- Color-coded menubar indicator (green/yellow/red)
- Auto-refreshes every 5 minutes (configurable: 1–15 min)
- Session cookie stored securely in macOS Keychain
- No Dock icon — menubar only, minimal resources (~15 MB RAM)
- Works with all Claude plans (Pro, Max, Team)

## Requirements

- macOS 13 (Ventura) or later
- Xcode Command Line Tools (`xcode-select --install`)
- A Chrome browser (for automatic cookie extraction) — or manual cookie input as fallback

## Build & Install

```bash
# 1. Install Command Line Tools (skip if already installed)
xcode-select --install

# 2. Clone the repo
git clone https://github.com/erdalakkoc/ClaudeCodeLimitStatus.git
cd ClaudeCodeLimitStatus

# 3. Build the app (~45 seconds)
bash scripts/build-app.sh

# 4. Install to Applications
cp -r "build/Claude Monitor.app" /Applications/

# 5. Launch
open "/Applications/Claude Monitor.app"
```

## Sign In

1. Click the menubar icon → **Sign In**
2. claude.ai opens in your browser — log in normally (Google, email, etc.)
3. Click **"Fertig"** (Done) in the app dialog
4. The session cookie is automatically extracted from Chrome

> **Not using Chrome?** Click "Cookie manuell eingeben" instead:
> 1. Log in at claude.ai in any browser
> 2. Open Developer Tools (`F12` or `Cmd+Option+I`)
> 3. Go to `Application` → `Cookies` → `https://claude.ai`
> 4. Copy the value of `sessionKey`
> 5. Paste it into the dialog

## Settings

Click the menubar icon → gear icon:

- **Refresh interval:** 1, 2, 5, 10, or 15 minutes

## How it works

The app authenticates with your claude.ai session cookie and polls the internal usage API endpoint (`/api/organizations/{id}/usage`) to read:

- `five_hour.utilization` — session usage percentage
- `seven_day.utilization` — weekly usage percentage
- `extra_usage` — monthly credit usage (if your plan includes it)

All data stays local. No data is sent anywhere except to claude.ai itself.

## Uninstall

```bash
# Remove the app
rm -rf "/Applications/Claude Monitor.app"

# Remove saved session from Keychain
security delete-generic-password -s "com.claudelimitmonitor.session" 2>/dev/null

# Remove cached settings
defaults delete com.apple.ClaudeLimitMonitor 2>/dev/null
```

## Tech Stack

- Swift 5.9+ / SwiftUI / AppKit
- Swift Package Manager (no Xcode project needed)
- macOS Keychain (secure credential storage)
- CommonCrypto (Chrome cookie decryption)

## License

MIT
