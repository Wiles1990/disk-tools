#!/bin/sh
# Removes Drive Formatter, HDD Cloner and RoboCopy GUI (the packages they needed are left installed).
set -e
if [ "$(id -u)" -ne 0 ]; then exec sudo sh "$0" "$@"; fi
for a in drive-formatter hdd-cloner robocopy-gui; do
    rm -f "/usr/local/bin/$a" "/usr/share/applications/myapps-$a.desktop" "/usr/share/icons/hicolor/256x256/apps/myapps-$a.png"
done
rm -f /usr/share/polkit-1/actions/com.myapps.diskhelper.policy
[ -f /opt/myapps/.myapps ] && rm -rf /opt/myapps
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database -q /usr/share/applications || true
echo "Removed."
