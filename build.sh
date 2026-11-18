#!/bin/bash
set -e
cd "$(dirname "$0")"
flutter build macos --release
mkdir -p ~/Applications
rm -rf ~/Applications/Orlin.app
cp -r build/macos/Build/Products/Release/Orlin.app ~/Applications/Orlin.app
echo "✓ Orlin.app copied to ~/Applications"
