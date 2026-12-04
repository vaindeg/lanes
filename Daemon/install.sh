#!/bin/bash
# Ставит движок Lanes как системную службу. Запуск: sudo ./install.sh
set -Eeuo pipefail
[[ $EUID -eq 0 ]] || { echo "Запустите через sudo: sudo \"$0\""; exit 1; }
OWNER="${SUDO_USER:-$(stat -f %Su /dev/console)}"
[[ -n "$OWNER" && "$OWNER" != "root" ]] || { echo "Не удалось определить пользователя"; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
# Inside Lanes.app: Resources/Daemon + Resources/bin. In the source tree: Daemon + build/bin.
BIN="$HERE/../bin"; [[ -d "$BIN" ]] || BIN="$HERE/../build/bin"
ROOT="/Library/Application Support/Lanes"

# If anything below fails, don't leave the Mac with pf blocking and no helper to lift it.
restore_on_error() {
    set +e
    echo "Установка прервалась: снимаю блокировку, чтобы не остаться без сети."
    source "$HERE/restore-common.sh" || true
}
trap restore_on_error ERR

# Only one user controls the service. Moving it to another account must be explicit.
if [[ -d "$ROOT/inbox" && ! -L "$ROOT/inbox" ]]; then
    CURRENT="$(stat -f %Su "$ROOT/inbox")"
    if [[ "$CURRENT" != "$OWNER" && "${LANES_NEW_OWNER:-}" != "1" ]]; then
        trap - ERR
        echo "Службой сейчас управляет пользователь «$CURRENT»."
        echo "Чтобы передать её «$OWNER», запустите: sudo LANES_NEW_OWNER=1 \"$0\""
        exit 1
    fi
fi

for f in sing-box lanes-helper; do
    [[ -f "$BIN/$f" && ! -L "$BIN/$f" ]] || { echo "Нет $BIN/$f — сначала соберите проект (build.sh)"; exit 1; }
done

launchctl bootout system/app.lanes.helper 2>/dev/null || true
launchctl bootout system/app.lanes.engine 2>/dev/null || true

# Root-owned tree. Only inbox belongs to the user, and root never touches files inside it.
install -d -o root -g wheel -m 755 "$ROOT" "$ROOT/bin" "$ROOT/status" /Library/Logs/Lanes
install -d -o root -g wheel -m 700 "$ROOT/run"
# Logs stay root-owned but admins can read them without sudo (diagnostics from the app).
# The engine log is root-only and starts empty: versions before 0.7 logged every connection with its site.
: > /Library/Logs/Lanes/engine.log; chown root:wheel /Library/Logs/Lanes/engine.log; chmod 600 /Library/Logs/Lanes/engine.log
rm -f /Library/Logs/Lanes/engine.log.1
touch /Library/Logs/Lanes/helper.log; chown root:admin /Library/Logs/Lanes/helper.log; chmod 640 /Library/Logs/Lanes/helper.log
chown root:wheel "$ROOT/run" && chmod 700 "$ROOT/run"
if [[ -L "$ROOT/inbox" ]]; then rm -f "$ROOT/inbox"; fi
install -d -o "$OWNER" -g staff -m 700 "$ROOT/inbox"
install -o root -g wheel -m 755 "$BIN/sing-box" "$ROOT/bin/sing-box"
install -o root -g wheel -m 755 "$BIN/lanes-helper" "$ROOT/bin/lanes-helper"
# Recovery tools outside the app bundle: they still work if Lanes.app is deleted.
install -o root -g wheel -m 755 "$HERE/emergency-off.sh" "$ROOT/bin/emergency-off.sh"
install -o root -g wheel -m 755 "$HERE/uninstall.sh" "$ROOT/bin/uninstall.sh"
install -o root -g wheel -m 644 "$HERE/restore-common.sh" "$ROOT/bin/restore-common.sh"
install -o root -g wheel -m 644 "$HERE/app.lanes.engine.plist" /Library/LaunchDaemons/app.lanes.engine.plist
install -o root -g wheel -m 644 "$HERE/app.lanes.helper.plist" /Library/LaunchDaemons/app.lanes.helper.plist
echo "sing-box:     $(shasum -a 256 "$ROOT/bin/sing-box" | cut -c1-16)…"
echo "lanes-helper: $(shasum -a 256 "$ROOT/bin/lanes-helper" | cut -c1-16)…"

# Right after a bootout launchd sometimes answers "Input/output error": retry before giving up.
bootstrap() {
    for i in 1 2 3 4 5; do
        launchctl bootstrap system "$1" 2>/dev/null && return 0
        sleep 1
    done
    launchctl bootstrap system "$1"
}
bootstrap /Library/LaunchDaemons/app.lanes.engine.plist
bootstrap /Library/LaunchDaemons/app.lanes.helper.plist
trap - ERR
echo "Готово: служба Lanes установлена. Включать и выключать её можно из приложения."
echo "Если macOS покажет «Добавлены фоновые объекты» — не выключайте lanes-helper и sing-box в"
echo "«Системные настройки → Основные → Объекты входа»: без них защита не работает."
echo "Аварийное выключение (работает и без приложения):"
echo "  sudo \"$ROOT/bin/emergency-off.sh\""
