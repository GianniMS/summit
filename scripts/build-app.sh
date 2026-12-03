#!/bin/zsh
# Builds Summit.app into ./build (release, ad-hoc signed for this Mac).
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
# Regenerate the app icon when the logo changed.
if [ -f "summit logo.svg" ] && { [ ! -f Resources/AppIcon.icns ] || [ "summit logo.svg" -nt Resources/AppIcon.icns ]; }; then
  swift scripts/make-icon.swift "summit logo.svg" Resources/AppIcon.icns
fi
APP=build/Summit.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Summit" "$APP/Contents/MacOS/Summit"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Summit</string>
  <key>CFBundleDisplayName</key><string>Summit</string>
  <key>CFBundleIdentifier</key><string>local.summit.app</string>
  <key>CFBundleExecutable</key><string>Summit</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.finance</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
echo "Built $APP — open it with: open $APP"
