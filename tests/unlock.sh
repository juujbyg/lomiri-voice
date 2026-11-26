#!/bin/sh
# Wakes the screen and hides the lock screen (phones without a passcode), so a
# test window can take focus: without focus the keyboard refuses to show
# ("Application attempted to activate itself without focus"). Root.
# Waking needs a power key press; /root/powerkey.py does that on the test phone.
U=phablet; UID_=$(id -u $U)
as_user() { runuser -u $U -- env XDG_RUNTIME_DIR=/run/user/$UID_ DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$UID_/bus "$@"; }
B=$(cat /sys/class/backlight/*/brightness 2>/dev/null | head -1)
if [ "${B:-1}" = 0 ]; then
    if [ -f /root/powerkey.py ]; then python3 -I /root/powerkey.py >/dev/null; sleep 1
    else echo "The screen is off: turn it on and run again." >&2; exit 1; fi
fi
G="--session --dest com.lomiri.LomiriGreeter --object-path /com/lomiri/LomiriGreeter"
for i in 1 2 3 4 5 6; do
    as_user gdbus call $G --method org.freedesktop.DBus.Properties.Get com.lomiri.LomiriGreeter IsActive 2>/dev/null | grep -q true || exit 0
    as_user gdbus call $G --method com.lomiri.LomiriGreeter.HideGreeter >/dev/null 2>&1
    sleep 1
done
echo "The lock screen didn't go away (a passcode?): unlock the phone and run again." >&2
exit 1
