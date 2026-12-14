#!/bin/bash
# 编译并打包成 build/ChromeWindowManager.app
# 需要 Xcode 或「命令行工具」（终端里运行 xcode-select --install 安装）。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

VERSION="$(tr -d '[:space:]' < "$ROOT/VERSION")"
EXT_VERSION="$(sed -n 's/.*"version": *"\([^"]*\)".*/\1/p' "$ROOT/extension/manifest.json" | head -1)"
if [ "$VERSION" != "$EXT_VERSION" ]; then
  echo "注意：VERSION 是 ${VERSION}，插件 manifest.json 里是 ${EXT_VERSION}，两边不一致。" >&2
fi
echo "==> 窗口管家 for Chrome v$VERSION"

echo "==> 编译（第一次会慢一点）"
swift build -c release
BIN="$(swift build -c release --show-bin-path)"

APP="$ROOT/build/ChromeWindowManager.app"
echo "==> 打包 $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/ChromeWindowManager" "$APP/Contents/MacOS/ChromeWindowManager"
cp "$BIN/CWMHost" "$APP/Contents/MacOS/cwm-host"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/MenuBarIcon.png" "$APP/Contents/Resources/MenuBarIcon.png"
# 应用图标：从 1024 像素的 PNG 生成 AppIcon.icns
ICONSET="$ROOT/build/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
for SIZE in 16 32 128 256 512; do
  sips -z $SIZE $SIZE "$ROOT/Resources/AppIcon-1024.png" --out "$ICONSET/icon_${SIZE}x${SIZE}.png" >/dev/null
  DOUBLE=$((SIZE * 2))
  sips -z $DOUBLE $DOUBLE "$ROOT/Resources/AppIcon-1024.png" --out "$ICONSET/icon_${SIZE}x${SIZE}@2x.png" >/dev/null
done
if ! iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"; then
  echo "注意：应用图标没生成成功，不影响使用。" >&2
fi
# 版本号以 VERSION 文件为准：1.4.1 → 显示版本 1.4.1，内部编号 141
BUILD_NUMBER="$(echo "$VERSION" | tr -d '.')"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP/Contents/Info.plist"

echo "==> 本机签名（只给自己这台 Mac 用）"
codesign --force --sign - "$APP/Contents/MacOS/cwm-host"
codesign --force --sign - "$APP"

echo "==> 完成：${APP}（v${VERSION}）"
