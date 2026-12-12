#!/bin/zsh
# 独立本地构建，不安装，不终止原版进程，也不修改其签名。
set -euo pipefail
cd "$(dirname "$0")/.."
app="build/UU Companion 4K.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -swift-version 5 -O -D DESKTOP_4K -I Desktop4K \
  -target "$(uname -m)-apple-macosx14.0" \
  Sources/UUDisplay/{Config,Log,DisplayManager,PhysicalDisplays,UUConnectionState,UUMonitor,UUReader}.swift \
  Desktop4K/{ScreenPolicy,main}.swift -o "$app/Contents/MacOS/UUDisplay4K"
cp Assets/AppIcon/AppIcon.icns LICENSE "$app/Contents/Resources/"
cp Desktop4K/Info.plist "$app/Contents/"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict --deep "$app"
echo "Built: $app"
