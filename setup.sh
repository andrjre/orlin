#!/bin/bash
# One-time setup: generates the macOS runner, then lets the app read ~/Documents.
set -e
cd "$(dirname "$0")"
flutter --version | head -1

if [ ! -d macos ]; then
  flutter create --platforms=macos --project-name dashboard .
  rm -f test/widget_test.dart   # template test refers to the counter app
fi

# Personal desktop app: turn off the App Sandbox so it can read and write
# ~/Documents/dashboard (and later the liyals photo folders).
for f in macos/Runner/DebugProfile.entitlements macos/Runner/Release.entitlements; do
  /usr/libexec/PlistBuddy -c "Set :com.apple.security.app-sandbox false" "$f"
done

# App name shown in the Dock, menu bar and window title.
sed -i '' 's/^PRODUCT_NAME = .*/PRODUCT_NAME = Dashboard/' macos/Runner/Configs/AppInfo.xcconfig

# Open at a dashboard-friendly size instead of 800x600.
sed -i '' 's/let windowFrame = self.frame/let windowFrame = NSRect(x: 80, y: 80, width: 1440, height: 920)/' \
  macos/Runner/MainFlutterWindow.swift

flutter pub get
echo
echo "Setup done. Start it with:  flutter run -d macos"
