#!/bin/sh
# Shared launcher: checks for Python 3 + Qt, then starts the app named in $1.
here="$(dirname "$(readlink -f "$0")")"
app="$1"
shift
if ! command -v python3 >/dev/null 2>&1 || ! python3 -c "
try:
    import PyQt6.QtWidgets
except ImportError:
    import PySide6.QtWidgets" >/dev/null 2>&1; then
    msg="This app needs Python 3 with PyQt6 (or PySide6). Run install.sh from the MyApps Linux folder to install it."
    if command -v kdialog >/dev/null 2>&1; then kdialog --error "$msg"
    elif command -v zenity >/dev/null 2>&1; then zenity --error --text="$msg"
    elif command -v notify-send >/dev/null 2>&1; then notify-send "MyApps" "$msg"
    fi
    echo "$msg" >&2
    exit 1
fi
exec python3 "$here/$app" "$@"
