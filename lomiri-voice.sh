#!/bin/bash
# Lomiri Voice: private voice typing for the Ubuntu Touch keyboard. A microphone
# button in the suggestion bar turns speech into text, on the phone, with Vosk.
# No audio or text leaves the phone, and no audio is saved.
#
#   sudo ./lomiri-voice.sh install          install and keep it across reboots
#   sudo ./lomiri-voice.sh uninstall        remove everything, models included
#   sudo ./lomiri-voice.sh on | off         turn it on or off until the next reboot
#   sudo ./lomiri-voice.sh add <lang>       download a language (en es fr de it pt ca nl)
#   sudo ./lomiri-voice.sh remove <lang>    delete a language
#        ./lomiri-voice.sh status
#
# The read-only system is never changed. At each start the keyboard's own
# Keyboard.qml is copied to /run with one Loader added to its suggestion bar,
# and mounted over the original. If the keyboard's file has changed in a way
# this doesn't know, nothing is mounted and the stock keyboard stays.
# The microphone shows in text, search and address fields, never in password
# (hidden text), number or phone fields; the suggestion bar is shown for it even
# where word suggestions are off.
set -u

HERE=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
DIR=/userdata/lomiri-voice
BOOT_UNIT=/etc/systemd/system/lomiri-voice.service
TARGET=/usr/share/maliit/plugins/lomiri-keyboard/Keyboard.qml
RUN=/run/lomiri-voice
USER_NAME=phablet
UNIT=maliit-server.service
DROPIN_DIR=/run/systemd/user/$UNIT.d
DEFAULT_LANGS="en es"
VERSION=0.1.0
FILES="lomiri-voice.sh make-keyboard.py models.py models.json README.md NOTICE
       engine/voice_engine.py engine/libvosk.so engine/libatomic.so.1
       LomiriVoice/libLomiriVoice.so LomiriVoice/qmldir LomiriVoice/VoiceBar.qml"

uid() { id -u "$USER_NAME"; }
as_user() {
    runuser -u "$USER_NAME" -- env XDG_RUNTIME_DIR=/run/user/$(uid) \
        DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(uid)/bus "$@"
}
need_root() {
    if [ "$(id -u)" != 0 ]; then echo "Run it with sudo: sudo $0 ${1:-}" >&2; exit 1; fi
}
mounted() { mountpoint -q "$TARGET" && findmnt -n -o SOURCE "$TARGET" | grep -q lomiri-voice; }
session_up() { [ -d "/run/user/$(uid)" ] && as_user systemctl --user is-active --quiet "$UNIT"; }

restart_keyboard() {
    [ -d "/run/user/$(uid)" ] || return 0
    as_user systemctl --user daemon-reload
    as_user systemctl --user restart "$UNIT"
    sleep 2
}

# Errors the keyboard logged about our files since $1 (a date).
keyboard_errors() {
    as_user journalctl --user -u "$UNIT" --since "$1" --no-pager -o cat 2>/dev/null |
        grep -E "Keyboard\.qml|VoiceBar\.qml|LomiriVoice" | grep -iE "error|cannot|not (a type|installed)|failed" | head -5
}

do_mount() {
    if mounted; then echo "Already on."; return 0; fi
    [ -f "$DIR/qml/LomiriVoice/libLomiriVoice.so" ] || { echo "Not installed: run install first." >&2; return 1; }
    rm -rf "$RUN"; mkdir -p "$RUN"; chmod 755 "$RUN"
    if ! python3 -I "$DIR/make-keyboard.py" "$TARGET" "$RUN/Keyboard.qml"; then
        rm -rf "$RUN"; return 1
    fi
    chmod 644 "$RUN/Keyboard.qml"
    mount --bind "$RUN/Keyboard.qml" "$TARGET" || { rm -rf "$RUN"; return 1; }
    mount -o remount,bind,ro "$TARGET" 2>/dev/null
    mkdir -p "$DROPIN_DIR"
    printf '[Service]\nEnvironment=QML2_IMPORT_PATH=%s\n' "$DIR/qml" > "$DROPIN_DIR/lomiri-voice.conf"
    chmod 644 "$DROPIN_DIR/lomiri-voice.conf"
}

do_unmount() {
    if mounted; then umount "$TARGET" || umount -l "$TARGET"; fi
    rm -f "$DROPIN_DIR/lomiri-voice.conf"; rmdir "$DROPIN_DIR" 2>/dev/null
    rm -rf "$RUN"
    true
}

turn_on() {
    do_mount || return 1
    local since; since=$(date "+%Y-%m-%d %H:%M:%S")
    restart_keyboard
    local errs; errs=$(keyboard_errors "$since")
    if [ -n "$errs" ]; then
        echo "The keyboard reported errors, so Lomiri Voice was turned off again:" >&2
        echo "$errs" >&2
        do_unmount; restart_keyboard
        return 1
    fi
    echo "On. Open any app with a text field: the microphone is at the right of the suggestion bar."
}

turn_off() {
    do_unmount
    restart_keyboard
    echo "Off: the stock keyboard is back."
}

install_files() {
    local f
    for f in $FILES; do
        [ -f "$HERE/$f" ] || { echo "Missing $HERE/$f" >&2; return 1; }
    done
    mkdir -p "$DIR/engine" "$DIR/qml/LomiriVoice" "$DIR/models"
    for f in lomiri-voice.sh make-keyboard.py models.py models.json README.md NOTICE; do
        install -m 644 "$HERE/$f" "$DIR/$f"
    done
    chmod 755 "$DIR/lomiri-voice.sh"
    install -m 644 "$HERE/engine/voice_engine.py" "$HERE/engine/libvosk.so" "$HERE/engine/libatomic.so.1" "$DIR/engine/"
    install -m 644 "$HERE/LomiriVoice/libLomiriVoice.so" "$HERE/LomiriVoice/qmldir" "$HERE/LomiriVoice/VoiceBar.qml" "$DIR/qml/LomiriVoice/"
    chown -R root:root "$DIR"; chmod 755 "$DIR" "$DIR/engine" "$DIR/qml" "$DIR/qml/LomiriVoice" "$DIR/models"
}

case "${1:-}" in
install)
    need_root install
    if [ "$HERE" != "$DIR" ]; then install_files || exit 1; fi
    for l in $DEFAULT_LANGS; do python3 -I "$DIR/models.py" add "$l" "$DIR/models" || exit 1; done
    cat > "$BOOT_UNIT" <<EOF
[Unit]
Description=Lomiri Voice (voice typing in the keyboard)
After=local-fs.target
Before=lightdm.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=$DIR/lomiri-voice.sh mount
ExecStop=$DIR/lomiri-voice.sh unmount

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable lomiri-voice.service >/dev/null 2>&1
    systemctl restart lomiri-voice.service   # restart: a unit left active would skip the mount
    if session_up; then
        local_since=$(date "+%Y-%m-%d %H:%M:%S")
        restart_keyboard
        errs=$(keyboard_errors "$local_since")
        if [ -n "$errs" ]; then
            echo "The keyboard reported errors; uninstalling the boot part:" >&2; echo "$errs" >&2
            systemctl disable --now lomiri-voice.service >/dev/null 2>&1; rm -f "$BOOT_UNIT"
            systemctl daemon-reload; restart_keyboard; exit 1
        fi
    fi
    echo "Installed in $DIR. The microphone is at the right of the keyboard's suggestion bar."
    echo "Undo: sudo $DIR/lomiri-voice.sh uninstall"
    ;;
uninstall)
    need_root uninstall
    systemctl disable --now lomiri-voice.service >/dev/null 2>&1
    rm -f "$BOOT_UNIT"; systemctl daemon-reload
    do_unmount
    session_up && restart_keyboard
    cd / && rm -rf "$DIR"
    echo "Uninstalled; the stock keyboard is back."
    ;;
mount)   need_root mount; do_mount ;;                 # at boot, before the keyboard starts
unmount) need_root unmount; do_unmount ;;
on)      need_root on; turn_on ;;
off)     need_root off; turn_off ;;
add)
    need_root add
    [ -n "${2:-}" ] || { echo "Which language? $0 add es" >&2; exit 2; }
    python3 -I "$DIR/models.py" add "$2" "$DIR/models" && echo "Ready: switch the keyboard to that language to dictate in it."
    ;;
remove)
    need_root remove
    [ -n "${2:-}" ] || { echo "Which language? $0 remove es" >&2; exit 2; }
    python3 -I "$DIR/models.py" remove "$2" "$DIR/models"
    ;;
status)
    echo "Lomiri Voice $VERSION"
    if [ -f "$BOOT_UNIT" ]; then echo "installed (starts at boot)"; else echo "not installed for boot"; fi
    if mounted; then echo "keyboard: on"; else echo "keyboard: off (stock)"; fi
    [ -f "$DIR/models.py" ] && { echo "languages:"; python3 -I "$DIR/models.py" list "$DIR/models"; }
    ;;
*)
    sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
    ;;
esac
