#!/bin/sh
# The edit buttons in the empty suggestion bar, on the phone through the real
# keyboard (root, phone unlocked, Lomiri Voice on): sh edit-test.sh
# Seeds a field with "abc", then taps Select all, Copy, Paste, Paste (expects
# "abcabc"), Select all, Cut (expects ""), Paste (expects "abcabc") and Undo
# (expects ""). Uses the phone's clipboard, which it leaves holding "abcabc".
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
sh "$HERE/unlock.sh" || exit 1
U=phablet; UID_=$(id -u $U)
T=$(mktemp -d /tmp/voice-edit.XXXXXX)
as_user() { runuser -u $U -- env XDG_RUNTIME_DIR=/run/user/$UID_ DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$UID_/bus "$@"; }

cp "$HERE/field.qml" "$T/"
python3 -I -c 'import json,sys; open(sys.argv[1],"w").write("var text = %s\n" % json.dumps(sys.argv[2]))' "$T/seed.js" abc; : > "$T/out"
chown -R $U "$T"
APPS=/home/$U/.local/share/applications
DESKTOP=$APPS/voicetest.desktop
as_user mkdir -p "$APPS"
as_user sh -c "cat > $DESKTOP" <<EOF
[Desktop Entry]
Type=Application
Name=Voice typing test
Exec=sh -c "cd $T && exec qmlscene $T/field.qml > $T/out 2>&1"
Icon=input-keyboard-symbolic
Terminal=false
EOF
cleanup() { pkill -9 -f "[q]mlscene $T/field.qml"; rm -f "$DESKTOP"; rm -rf "$T"; }
trap cleanup EXIT

SINCE=$(date "+%Y-%m-%d %H:%M:%S")
as_user timeout 15 lomiri-app-launch voicetest </dev/null >/dev/null 2>&1 &
for i in $(seq 1 20); do grep -q "READY" "$T/out" && break; sleep 0.5; done
sleep 1.5
python3 -I "$HERE/touch.py" tap 540 500
LINE=
for i in $(seq 1 20); do
    LINE=$(as_user journalctl --user -u maliit-server --since "$SINCE" --no-pager -o cat | grep "edit buttons at" | tail -1)
    [ -n "$LINE" ] && break; sleep 0.5
done
[ -n "$LINE" ] || { echo "FAIL: no edit buttons shown"; exit 1; }
# "lomiri-voice: edit buttons at y Y x a,b,c,d,e" in keyboard coordinates, which start below the 75 px status bar.
Y=$(echo "$LINE" | sed 's/.* y \([0-9]*\) x .*/\1/'); Y=$((Y + 75))
XS=$(echo "$LINE" | sed 's/.* x //' | tr ',' ' ')
set -- $XS
SELALL=$1; CUT=$2; COPY=$3; PASTE=$4; UNDO=$5
echo "edit buttons at y $Y: select all $SELALL, cut $CUT, copy $COPY, paste $PASTE, undo $UNDO"
fails=0
tap() { python3 -I "$HERE/touch.py" tap "$1" $Y >/dev/null; sleep 1.6; }
field() { grep -oE "FIELD .*" "$T/out" | tail -1 | cut -c7-; }
expect() {
    got=$(field)
    if [ "$got" = "$1" ]; then echo "PASS $2: $got"; else echo "FAIL $2: got $got, want $1"; fails=$((fails + 1)); fi
}
expect '"abc"' "seed"
tap $SELALL; tap $COPY; tap $PASTE; tap $PASTE
expect '"abcabc"' "select all, copy, paste twice"
tap $SELALL; tap $CUT
expect '""' "select all, cut"
tap $PASTE
expect '"abcabc"' "paste"
tap $UNDO
expect '""' "undo"
exit $fails
