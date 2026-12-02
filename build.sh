#!/bin/zsh
set -e
cd "$(dirname "$0")"
swift build -c release
APP=build/AuthBar.app
rm -rf $APP && mkdir -p $APP/Contents/MacOS
cp .build/release/AuthBar $APP/Contents/MacOS/
cat > $APP/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>AuthBar</string>
  <key>CFBundleIdentifier</key><string>local.authbar</string>
  <key>CFBundleExecutable</key><string>AuthBar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSCameraUsageDescription</key><string>AuthBar, hesap eklerken QR kodu okumak için kamerayı kullanır. Görüntü kaydedilmez.</string>
</dict></plist>
PLIST
# Ad-hoc by default. A certificate from an Apple developer team keeps the app's identity stable
# across builds, so macOS doesn't ask for Keychain and camera access again after each one.
codesign --force --timestamp=none -s "${AUTHBAR_SIGN_IDENTITY:--}" $APP
echo "Built $APP"
