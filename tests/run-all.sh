#!/bin/sh
# All end-to-end cases (root, phone unlocked, Lomiri Voice on). Restores the keyboard languages.
cd "$(dirname "$0")"
sh unlock.sh || exit 1
U="runuser -u phablet -- env XDG_RUNTIME_DIR=/run/user/32011 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/32011/bus"
since() { date "+%Y-%m-%d %H:%M:%S"; }
log() { $U journalctl --user -u maliit-server --since "$1" --no-pager -o cat | grep -E "lomiri-voice|Assert" ; }
PID0=$(pgrep -x maliit-server)
echo "== 1 English, virtual mic, after existing text"
sh e2e-test.sh en-punct.wav "late. See you" "Hi." | grep -E "field|PASS|FAIL"
echo "== 2 English, real microphone (speaker)"
REALMIC=1 WAIT=10 sh e2e-test.sh jfk.wav "your country" | grep -E "field|PASS|FAIL"
echo "== 3 Spanish"
OLD_LANGS=$($U gsettings get com.lomiri.keyboard.maliit enabled-languages)
OLD_ACTIVE=$($U gsettings get com.lomiri.keyboard.maliit active-language)
$U gsettings set com.lomiri.keyboard.maliit enabled-languages "['emoji', 'en', 'es', 'fr']"
$U gsettings set com.lomiri.keyboard.maliit active-language "es"
sleep 1
sh e2e-test.sh es-punct.wav "? Nos vemos" | grep -E "field|PASS|FAIL"
sh e2e-test.sh es.wav "cafetería de la plaza" | grep -E "field|PASS|FAIL"
# fr-punct.wav: made with Pico TTS ("Bonjour virgule ça va point d'interrogation").
if [ -f fr-punct.wav ]; then
    $U gsettings set com.lomiri.keyboard.maliit active-language "fr"; sleep 1
    sh e2e-test.sh fr-punct.wav "Bonjour, ça va?" | grep -E "field|PASS|FAIL"
fi
$U gsettings set com.lomiri.keyboard.maliit active-language "$OLD_ACTIVE"
$U gsettings set com.lomiri.keyboard.maliit enabled-languages "$OLD_LANGS"
echo "== 4 Cancel with the x after 3 s"
S=$(since); CANCEL=3 sh e2e-test.sh jfk.wav | grep -E "field|engines"; log "$S" | grep -E "finished|failed"
echo "== 5 Close the keyboard while dictating"
S=$(since); HIDE=3 sh e2e-test.sh jfk.wav | grep -E "field|engines"; log "$S" | grep -E "finished|failed"
echo "== 6 Password field: no microphone"
S=$(since); sh e2e-test.sh jfk.wav "" "#password" | grep -E "field|FAIL"
# Only what follows the password field's focus counts: an app left open behind
# the test window may have had the keyboard (with its microphone) just before.
AFTER=$(log "$S" | sed -n '/(hidden text)/,$p')
if [ -z "$AFTER" ]; then echo "FAIL: the password field wasn't recognised"
elif echo "$AFTER" | grep -q "microphone at\|listening"; then echo "FAIL: microphone shown or used in a password field"
else echo "PASS: no microphone in the password field"; fi
echo "== 7 Edit buttons"
sh edit-test.sh | grep -E "PASS|FAIL"
echo "== keyboard process: $( [ "$(pgrep -x maliit-server)" = "$PID0" ] && echo "same as at start (no crash)" || echo "RESTARTED (crash?)")"
