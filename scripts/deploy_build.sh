#!/bin/bash

# Exit on error
set -e

# Change directory to project root
cd "$(dirname "$0")/.."

# Get version from pubspec.yaml
VERSION=$(grep 'version: ' pubspec.yaml | sed 's/version: //')
# Clean up version string (remove any trailing carriage return/whitespace)
VERSION=$(echo "$VERSION" | tr -d '\r' | tr -d ' ')

# Format version for filename (replace + with _)
FILE_VERSION=$(echo "$VERSION" | sed 's/\+/_/')

echo "=== Mira Sync Lite Build & Deploy System ==="
echo "Detected App Version: $VERSION"
echo "Deploying as version suffix: $FILE_VERSION"
echo "============================================"

# Build Android APKs
echo "Building Android APKs..."
flutter build apk --release --split-per-abi

# Build macOS app
echo "Building macOS app..."
flutter build macos --release

# Define Desktop Path
DESKTOP="/Users/macbookpro/Desktop"

# Copy Android APKs to Desktop
echo "Copying APKs to Desktop..."
cp "build/app/outputs/flutter-apk/app-arm64-v8a-release.apk" "$DESKTOP/MiraSyncLite_${FILE_VERSION}_arm64.apk"
cp "build/app/outputs/flutter-apk/app-release.apk" "$DESKTOP/MiraSyncLite_${FILE_VERSION}_universal.apk" 2>/dev/null || true

# Copy macOS App to Desktop
echo "Copying macOS app to Desktop..."
# Remove existing versioned app on Desktop if exists
rm -rf "$DESKTOP/MiraSyncLite_${FILE_VERSION}.app"
cp -R "build/macos/Build/Products/Release/Mira Sync.app" "$DESKTOP/MiraSyncLite_${FILE_VERSION}.app"

echo "============================================"
echo "SUCCESS! Builds copied to Desktop:"
echo "📱 Android (arm64): $DESKTOP/MiraSyncLite_${FILE_VERSION}_arm64.apk"
echo "💻 macOS App:       $DESKTOP/MiraSyncLite_${FILE_VERSION}.app"
echo "============================================"
