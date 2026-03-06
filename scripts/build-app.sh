#!/bin/bash
set -e

echo "Building Claude Limit Monitor..."

# Build release binary
swift build -c release 2>&1

# Create .app bundle
APP_NAME="Claude Monitor.app"
APP_DIR="build/$APP_NAME"
rm -rf "build"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

# Copy binary
cp .build/release/ClaudeLimitMonitor "$APP_DIR/Contents/MacOS/"

# Copy Info.plist
cp Sources/ClaudeLimitMonitor/Info.plist "$APP_DIR/Contents/"

echo ""
echo "Build complete: build/$APP_NAME"
echo ""
echo "To install: cp -r \"build/$APP_NAME\" /Applications/"
echo "To run: open \"build/$APP_NAME\""
