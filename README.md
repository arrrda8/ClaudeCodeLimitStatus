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

## Settings

- **Refresh interval:** 1, 2, 5, 10, or 15 minutes
- Access via the gear icon in the dropdown

## Uninstall

Delete the app from /Applications and remove saved data:

```bash
rm -rf "/Applications/Claude Monitor.app"
security delete-generic-password -s "com.claudelimitmonitor.session" 2>/dev/null
```
