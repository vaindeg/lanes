#!/bin/bash
# Ставит движок Lanes как системную службу. Запуск: sudo ./install.sh
# Installs the Lanes engine as a system service. Run: sudo ./install.sh
set -Eeuo pipefail
[[ $EUID -eq 0 ]] || { echo "Запустите через sudo / Run with sudo: sudo \"$0\""; exit 1; }
OWNER="${SUDO_USER:-$(stat -f %Su /dev/console)}"
[[ -n "$OWNER" && "$OWNER" != "root" ]] || { echo "Не удалось определить пользователя / Could not tell which user to install for"; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
# Inside Lanes.app: Resources/Daemon + Resources/bin. In the source tree: Daemon + build/bin.
BIN="$HERE/../bin"; [[ -d "$BIN" ]] || BIN="$HERE/../build/bin"
ROOT="/Library/Application Support/Lanes"
# sing-box runs as root in this group; pf lets the group out instead of every root process.
GROUP="_lanes"

# If anything below fails, don't leave the Mac with pf blocking and no helper to lift it.
restore_on_error() {
    set +e
    echo "Установка прервалась: снимаю блокировку, чтобы не остаться без сети."
    echo "Installation stopped: lifting the block so the Mac keeps its network."
    source "$HERE/restore-common.sh" || true
}
trap restore_on_error ERR

# Only one user controls the service. Moving it to another account must be explicit.
if [[ -d "$ROOT/inbox" && ! -L "$ROOT/inbox" ]]; then
    CURRENT="$(stat -f %Su "$ROOT/inbox")"
    if [[ "$CURRENT" != "$OWNER" && "${LANES_NEW_OWNER:-}" != "1" ]]; then
        trap - ERR
        echo "Службой сейчас управляет пользователь «$CURRENT» / The service is controlled by user \"$CURRENT\"."
        echo "Чтобы передать её «$OWNER» / To hand it to \"$OWNER\": sudo LANES_NEW_OWNER=1 \"$0\""
        exit 1
    fi
fi

for f in sing-box lanes-helper; do
    [[ -f "$BIN/$f" && ! -L "$BIN/$f" ]] || {
        echo "Не найден файл $f: скачайте Lanes заново и запустите установку из приложения."
        echo "Missing $f: download Lanes again and install the service from the app."
        exit 1
    }
done

# The engine's group. A free gid in 200–400 (system range, below the 501+ of user accounts).
group_gid() { dscl . -read "/Groups/$GROUP" PrimaryGroupID 2>/dev/null | awk '{print $2}' || true; }
if [[ -z "$(group_gid)" ]]; then
    USED=" $(dscl . -list /Groups PrimaryGroupID 2>/dev/null | awk '{print $2}' | tr '\n' ' ' || true) "
    NEW_GID=""
    for g in $(seq 200 400); do
        [[ "$USED" == *" $g "* ]] || { NEW_GID="$g"; break; }
    done
    if [[ -n "$NEW_GID" ]]; then
        dseditgroup -o create -i "$NEW_GID" -r "Lanes engine" "$GROUP" 2>/dev/null || true
    fi
fi
GID="$(group_gid)"
# Verify: the group must exist, with a gid in range and only one group with that gid.
if [[ "$GID" =~ ^[0-9]+$ ]] && (( GID >= 200 && GID <= 400 )) \
   && [[ "$(dscl . -search /Groups PrimaryGroupID "$GID" 2>/dev/null | grep -c PrimaryGroupID || true)" == "1" ]]; then
    ENGINE_GROUP_OK=1
else
    ENGINE_GROUP_OK=0
    echo "Группа $GROUP не создана: защита работает как раньше (выпускает весь root)."
    echo "Group $GROUP was not created: protection works as before (lets all of root out)."
fi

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
# launchd refuses a job whose group is missing: without the group the engine runs as plain root, as before.
# The helper then sees no GroupName and keeps the root rule in pf.
if [[ "$ENGINE_GROUP_OK" != "1" ]]; then
    /usr/libexec/PlistBuddy -c "Delete :GroupName" /Library/LaunchDaemons/app.lanes.engine.plist 2>/dev/null || true
fi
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
echo "Done: the Lanes service is installed. Turn it on and off from the app."
echo "Если macOS покажет «Добавлены фоновые объекты», не выключайте lanes-helper и sing-box"
echo "в «Системные настройки → Основные → Объекты входа»: без них защита не работает."
echo "If macOS says \"Background Items Added\", keep lanes-helper and sing-box on in"
echo "System Settings → General → Login Items: protection needs them."
echo "Аварийное выключение (работает и без приложения) / Emergency off (works without the app):"
echo "  sudo \"$ROOT/bin/emergency-off.sh\""
