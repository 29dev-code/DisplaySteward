#!/bin/bash
# 构建 DisplaySteward.app（单一可执行文件：单窗口应用，带 --watchdog 参数时充当崩溃看门狗）。
#
# 产物放在 ~/Library/Caches/DisplaySteward，避免 Spotlight 把构建副本和
# /Applications 里安装的版本同时索引出来。可用 DISPLAYSTEWARD_BUILD_DIR 覆盖。
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="DisplaySteward"
BUNDLE_ID="cn.29dev.DisplaySteward"
VERSION="${DISPLAYSTEWARD_VERSION:-2.3.0}"
BUILD_NUMBER="${DISPLAYSTEWARD_BUILD_NUMBER:-1}"
BUILD_ROOT="${DISPLAYSTEWARD_BUILD_DIR:-$HOME/Library/Caches/DisplaySteward}"
APP="$BUILD_ROOT/$APP_NAME.app"

# SwiftUI 的宏实现（SwiftUIMacros）只随完整 Xcode 提供；只有 CommandLineTools 时无法编译界面。
if [[ -d /Applications/Xcode.app/Contents/Developer && -z "${DEVELOPER_DIR:-}" ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

echo "==> 编译（release）"
swift build -c release --disable-sandbox
BIN_DIR="$(swift build -c release --disable-sandbox --show-bin-path)"

echo "==> 组装 $APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/DisplaySteward" "$APP/Contents/MacOS/DisplaySteward"
chmod +x "$APP/Contents/MacOS/DisplaySteward"
if [[ -f Resources/AppIcon.icns ]]; then
    cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>DisplaySteward</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>DisplaySteward</string>
    <key>CFBundleDisplayName</key>
    <string>DisplaySteward</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMultipleInstancesProhibited</key>
    <true/>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 NeunTech. MIT License.</string>
</dict>
</plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null

echo "==> Ad-hoc 签名"
codesign --force --sign - --identifier "$BUNDLE_ID" "$APP" >/dev/null
codesign --verify --deep --strict "$APP" >/dev/null

echo
echo "已构建：$APP"
echo "运行：  open \"$APP\""
