#!/bin/bash
# Удаляет службу Lanes, снимает блокировку и возвращает DNS.
# Запуск: sudo "/Library/Application Support/Lanes/bin/uninstall.sh" (работает и без Lanes.app)
set -uo pipefail
[[ $EUID -eq 0 ]] || { echo "Запустите через sudo: sudo \"$0\""; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
# The script may live inside the folder it removes: keep a copy of the shared part in memory.
COMMON="$(cat "$HERE/restore-common.sh")"
launchctl bootout system/app.lanes.helper 2>/dev/null
eval "$COMMON"
launchctl bootout system/app.lanes.engine 2>/dev/null
rm -f /Library/LaunchDaemons/app.lanes.engine.plist /Library/LaunchDaemons/app.lanes.helper.plist
rm -rf "/Library/Application Support/Lanes" /Library/Logs/Lanes
echo "Служба Lanes удалена, блокировка снята, DNS возвращён."
echo "Осталось по желанию: удалить /Applications/Lanes.app и ваши настройки в ~/Library/Application Support/Lanes"
