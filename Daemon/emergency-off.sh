#!/bin/bash
# Если сеть пропала и приложение не помогает: снимает блокировку, останавливает движок, возвращает DNS.
# If the network is gone and the app doesn't help: lifts the block, stops the engine, gives DNS back.
# Запуск / Run: sudo "/Library/Application Support/Lanes/bin/emergency-off.sh"
# (эта копия работает, даже если Lanes.app уже удалён; такая же лежит внутри приложения)
# (this copy works even after Lanes.app is deleted; the same one is inside the app)
[[ $EUID -eq 0 ]] || { echo "Запустите через sudo / Run with sudo: sudo \"$0\""; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="/Library/Application Support/Lanes"
REQ="$ROOT/inbox/request.json"
# A revision far above the app's counter: the app sees the helper is newer and adopts "off" instead of re-sending "on".
REV="$(date +%s)"
if [[ -f "$REQ" && ! -L "$REQ" ]]; then
    # Numeric uid: works even if the owner's account name can no longer be resolved.
    OWNER_UID="$(stat -f %u "$ROOT/inbox")"
    # Edited as the inbox owner: root never writes into the user's inbox.
    sudo -u "#$OWNER_UID" sed -i '' -E \
        -e 's/"killSwitch" *: *true/"killSwitch" : false/' \
        -e 's/"engine" *: *true/"engine" : false/' \
        -e "s/\"revision\" *: *[0-9]+/\"revision\" : $REV/" "$REQ"
fi
echo "{\"engine\":false,\"killSwitch\":false,\"revision\":$REV}" > "$ROOT/run/last-state.json" 2>/dev/null
source "$HERE/restore-common.sh"
# Let the helper record the new state right away (the app reads it from status.json).
launchctl kickstart system/app.lanes.helper 2>/dev/null
echo "Блокировка снята, движок остановлен, DNS возвращён. Сеть работает напрямую."
echo "Block lifted, engine stopped, DNS restored. The network works directly."
