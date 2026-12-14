#!/bin/bash
# 安装预编译版：不需要 Xcode。双击同文件夹里的 install.command 即可。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_SRC="$ROOT/ChromeWindowManager.app"
APP_DEST="$HOME/Applications/ChromeWindowManager.app"
pkill -x ChromeWindowManager 2>/dev/null || true
for _ in $(seq 1 20); do pgrep -x ChromeWindowManager >/dev/null || break; sleep 0.25; done
mkdir -p "$HOME/Applications"
rm -rf "$APP_DEST"
cp -R "$APP_SRC" "$APP_DEST"
xattr -dr com.apple.quarantine "$APP_DEST" 2>/dev/null || true
HOST_DIR="$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts"
mkdir -p "$HOST_DIR"
cat > "$HOST_DIR/com.cwm.host.json" <<JSON
{
  "name": "com.cwm.host",
  "description": "窗口管家 for Chrome：把插件消息转给本机菜单栏小程序",
  "path": "$APP_DEST/Contents/MacOS/cwm-host",
  "type": "stdio",
  "allowed_origins": ["chrome-extension://mokceildogloilhfpdihmfmmggmpfham/", "chrome-extension://pagebdbiijpkdldcijelmehiekapblii/"]
}
JSON
open "$APP_DEST" || true
echo "安装完成。菜单栏右上角会出现窗口图标。插件请从 Chrome 应用商店安装「窗口管家 for Chrome」，每个资料装一次。"
