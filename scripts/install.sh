#!/bin/bash
# 一键安装：编译小程序、放进 ~/Applications、登记 Chrome 本地通信、启动小程序。
# 只写你自己用户目录下的文件，不需要管理员密码。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# 两个插件 ID 都会写进本地通信的白名单，所以自己加载的开发版和从商店装的版本都能连上小程序：
#   开发版：由 extension/manifest.json 里的 "key" 固定，所有资料里都一样。
#   商店版：Chrome 应用商店给的 ID（v1.0.1 起直接写在这里，不用再带参数）。
# 想换成别的 ID，可以按顺序传参数：./scripts/install.sh 开发版ID 商店版ID
DEV_EXT_ID_DEFAULT="mokceildogloilhfpdihmfmmggmpfham"
STORE_EXT_ID_DEFAULT="pagebdbiijpkdldcijelmehiekapblii"
EXT_ID="${1:-${DEV_EXT_ID_DEFAULT}}"
STORE_EXT_ID="${2:-${STORE_EXT_ID_DEFAULT}}"
ORIGINS="\"chrome-extension://${EXT_ID}/\""
if [ -n "${STORE_EXT_ID}" ] && [ "${STORE_EXT_ID}" != "${EXT_ID}" ]; then
  ORIGINS="${ORIGINS}, \"chrome-extension://${STORE_EXT_ID}/\""
fi

VERSION="$(tr -d '[:space:]' < "$ROOT/VERSION")"
"$ROOT/scripts/build.sh"

APP_DEST="$HOME/Applications/ChromeWindowManager.app"
echo "==> 安装到 $APP_DEST"
pkill -x ChromeWindowManager 2>/dev/null || true
# 等旧的小程序完全退出，否则马上再打开会报 -600
for _ in $(seq 1 20); do pgrep -x ChromeWindowManager >/dev/null || break; sleep 0.25; done
mkdir -p "$HOME/Applications"
rm -rf "$APP_DEST"
cp -R "$ROOT/build/ChromeWindowManager.app" "$APP_DEST"

HOST_DIR="$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts"
HOST_FILE="$HOST_DIR/com.cwm.host.json"
echo "==> 登记 Chrome 本地通信：$HOST_FILE"
mkdir -p "$HOST_DIR"
cat > "$HOST_FILE" <<JSON
{
  "name": "com.cwm.host",
  "description": "窗口管家 for Chrome：把插件消息转给本机菜单栏小程序",
  "path": "$APP_DEST/Contents/MacOS/cwm-host",
  "type": "stdio",
  "allowed_origins": [${ORIGINS}]
}
JSON

echo "==> 启动小程序"
# 刚装好的程序 macOS 有时要一两秒才认得，失败就再试几次
for i in 1 2 3 4 5; do
  if open "${APP_DEST}" 2>/dev/null; then break; fi
  if [ "$i" = 5 ]; then echo "启动失败，请手动运行：open \"${APP_DEST}\"" >&2; fi
  sleep 1
done

cat <<MSG

安装完成：窗口管家 for Chrome v$VERSION
（菜单栏图标的菜单第一行、插件弹出列表右下角、插件设置页都会显示这个版本号）

接下来，在每个 Chrome 资料里装上插件（二选一）：
  · 从 Chrome 应用商店安装「窗口管家 for Chrome」（插件 ID ${STORE_EXT_ID}）；
  · 或者自己加载：打开 chrome://extensions ，打开右上角「开发者模式」，
    点「加载已解压的扩展程序」，选这个文件夹：
      ${ROOT}/extension
    加载后插件 ID 应该是 ${EXT_ID}
以前装过的话，在每个资料的 chrome://extensions 里点插件的刷新按钮（商店版会自己更新）。
然后点插件图标就能看到所有账号的窗口，或者按 ⌃⌥Space 打开总览面板。
MSG
