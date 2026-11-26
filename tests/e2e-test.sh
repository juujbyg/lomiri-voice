#!/bin/sh
# End-to-end test on the phone, through the real keyboard. Run as root with the
# phone unlocked and Lomiri Voice on:
#   sh e2e-test.sh <wav> [expected words] [field seed text]
# Opens a text field as a real app window, taps the keyboard's microphone with a
# virtual finger, and plays the WAV (16 kHz mono) into a temporary virtual
# microphone, so the real microphone hears nothing and records nothing. Then it
# checks the field's text. The default microphone is restored afterwards.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
sh "$HERE/unlock.sh" || exit 1
WAV=$1; WANT=${2:-}; SEED=${3:-}
U=phablet; UID_=$(id -u $U)
T=$(mktemp -d /tmp/voice-e2e.XXXXXX)
as_user() { runuser -u $U -- env XDG_RUNTIME_DIR=/run/user/$UID_ DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$UID_/bus "$@"; }

cp "$HERE/field.qml" "$WAV" "$T/"
python3 -I -c 'import json,sys; open(sys.argv[1],"w").write("var text = %s\n" % json.dumps(sys.argv[2]))' "$T/seed.js" "$SEED"; : > "$T/out"
chown -R $U "$T"
# A window started straight from a shell gets no touches; launch it as an app.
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
OLD_SOURCE=$(as_user pactl get-default-source)
# REALMIC=1: play the WAV on the speaker and let the real microphone hear it.
if [ -n "${REALMIC:-}" ]; then MOD=; else
MOD=$(as_user pactl load-module module-null-sink sink_name=voicetest sink_properties=device.description=voicetest)
fi
cleanup() {
    as_user pactl set-default-source "$OLD_SOURCE"
    [ -n "$MOD" ] && as_user pactl unload-module "$MOD" 2>/dev/null
    pkill -9 -f "[q]mlscene $T/field.qml"
    rm -f "$DESKTOP"
    rm -rf "$T"
}
trap cleanup EXIT
[ -n "$MOD" ] && as_user pactl set-default-source voicetest.monitor

as_user timeout 15 lomiri-app-launch voicetest </dev/null >/dev/null 2>&1 &
# Tap the field (the window starts below the 75 px status bar), then wait for the keyboard.
for i in $(seq 1 20); do grep -q "READY" "$T/out" && break; sleep 0.5; done
sleep 1.5
python3 -I "$HERE/touch.py" tap 540 500
for i in $(seq 1 30); do grep -qE "^.*KB [0-9]+ [0-9]+ [0-9]+ [1-9]" "$T/out" && break; sleep 0.5; done
KB=$(grep -oE "KB [0-9]+ [0-9]+ [0-9]+ [1-9][0-9]*" "$T/out" | tail -1)
[ -n "$KB" ] || { echo "FAIL: the keyboard didn't show"; cat "$T/out"; exit 1; }
set -- $KB
KY=$3; KW=$4
sleep 1
# The microphone: right end of the suggestion bar (5 gu tall) at the top of the keyboard.
X=$((KW - 75)); Y=$((KY + 62 + 75))   # keyboard coordinates start below the 75 px status bar
echo "keyboard top $KY width $KW; tapping the microphone at $X,$Y"
python3 -I "$HERE/touch.py" tap $X $Y
sleep 1.5
[ -n "${SHOT:-}" ] && timeout 10 mirscreencast -m /run/user/$UID_/mir_socket_trusted -n 1 -f "$SHOT" >/dev/null 2>&1
if [ -n "$MOD" ]; then as_user paplay --device=voicetest "$T/$(basename "$WAV")" &
else as_user paplay "$T/$(basename "$WAV")" & fi
PLAY=$!
# CANCEL=<s>: tap the bar's x after that many seconds. HIDE=<s>: close the keyboard instead.
if [ -n "${CANCEL:-}" ]; then sleep "$CANCEL"; python3 -I "$HERE/touch.py" tap 75 $Y; fi
if [ -n "${HIDE:-}" ]; then sleep "$HIDE"; python3 -I "$HERE/touch.py" swipe 540 $Y 540 2100 300; fi
sleep 0.5
ENGINES=$(pgrep -fc "[v]oice_engine.py")
[ -n "${CANCEL:-}${HIDE:-}" ] && echo "engines running after cancel/hide: $ENGINES"
wait $PLAY
# The engine stops 3.5 s after the last words.
sleep ${WAIT:-6}
GOT=$(grep -oE "FIELD .*" "$T/out" | tail -1 | cut -c7-)
echo "field: $GOT"
if [ -n "$WANT" ]; then
    if echo "$GOT" | grep -qiF -- "$WANT"; then echo "PASS"; else echo "FAIL: expected \"$WANT\""; exit 1; fi
fi
