#!/usr/bin/env bash
# End-to-end check of the installed Linux app. Run under xvfb-run.
set -euo pipefail

file=$(mktemp)
printf 'one\r\ntwo\r\n' > "$file"
export XDG_CONFIG_HOME=$(mktemp -d)

teext "$file" &
pid=$!
trap 'kill $pid 2>/dev/null || true' EXIT

win=$(timeout 20 xdotool search --sync --onlyvisible --name 'Teext$' | head -1)
xdotool windowfocus --sync "$win"
sleep 1

expect() {
  sleep 1
  if ! printf "$1" | cmp -s - "$file"; then
    echo "FAIL: $2"; od -c "$file"; exit 1
  fi
  echo "ok: $2"
}

xdotool type X
xdotool key ctrl+s
expect 'Xone\r\ntwo\r\n' "type and save, keeping CRLF line endings"

xdotool key ctrl+z ctrl+s
expect 'one\r\ntwo\r\n' "undo"

xdotool key ctrl+shift+z ctrl+s
expect 'Xone\r\ntwo\r\n' "redo"

xdotool key ctrl+End
xdotool type '  a'
xdotool key Return
xdotool type b
xdotool key ctrl+s
expect 'Xone\r\ntwo\r\n  a\r\n  b' "Return keeps indentation"

xdotool key ctrl+h
xdotool type o
xdotool key Tab
xdotool type 0
xdotool key alt+a Escape ctrl+s
expect 'X0ne\r\ntw0\r\n  a\r\n  b' "replace all"

xdotool key ctrl+z ctrl+s
expect 'Xone\r\ntwo\r\n  a\r\n  b' "undo replace all in one step"

xdotool key ctrl+plus
sleep 1
grep -q '^font_size=12$' "$XDG_CONFIG_HOME/teext.ini"
echo "ok: font size is remembered"

xdotool key ctrl+q
timeout 10 tail --pid=$pid -f /dev/null
echo "ok: quit"
