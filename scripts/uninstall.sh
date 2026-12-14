#!/bin/bash
# 卸载：退出小程序，删掉 App、本地通信登记。加 --purge 会连保存的设置一起删。
set -euo pipefail
pkill -x ChromeWindowManager 2>/dev/null || true
rm -rf "$HOME/Applications/ChromeWindowManager.app"
rm -f "$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts/com.cwm.host.json"
if [ "${1:-}" = "--purge" ]; then
  rm -rf "$HOME/Library/Application Support/ChromeWindowManager"
fi
echo "已卸载。各个 Chrome 资料里的插件请在 chrome://extensions 里手动移除。"
