#!/bin/sh
# Installs Drive Formatter, HDD Cloner and RoboCopy GUI for all users.
# Works on Debian/Ubuntu/Mint, Fedora, Arch/Manjaro and openSUSE.
#   sh install.sh            install the apps and the packages they need
#   sh install.sh --no-deps  install the apps only
set -e
if [ "$(id -u)" -ne 0 ]; then
    echo "Administrator rights are needed - you may be asked for your password."
    exec sudo sh "$0" "$@"
fi
SRC="$(cd "$(dirname "$0")" && pwd)"
DEST=/opt/myapps
APPS="drive-formatter hdd-cloner robocopy-gui"

try_each() {  # try_each <install command> <packages...>: install all, or one by one if that fails
    cmd="$1"; shift
    $cmd "$@" || for p in "$@"; do $cmd "$p" || echo "  (could not install $p - skipping)"; done
}

if [ "$1" != "--no-deps" ]; then
    echo "== Installing the packages the apps need"
    if command -v apt-get >/dev/null 2>&1; then
        apt-get update || true
        try_each "apt-get install -y" python3 python3-pyqt6 rsync parted dosfstools exfatprogs ntfs-3g util-linux
        apt-get install -y pkexec 2>/dev/null || apt-get install -y policykit-1 2>/dev/null || true
    elif command -v dnf >/dev/null 2>&1; then
        try_each "dnf install -y" python3 python3-pyqt6 rsync parted dosfstools exfatprogs ntfs-3g ntfsprogs polkit util-linux
    elif command -v pacman >/dev/null 2>&1; then
        try_each "pacman -S --needed --noconfirm" python python-pyqt6 rsync parted dosfstools exfatprogs ntfs-3g polkit util-linux
    elif command -v zypper >/dev/null 2>&1; then
        try_each "zypper --non-interactive install" python3 python3-PyQt6 rsync parted dosfstools exfatprogs ntfs-3g polkit util-linux
    else
        echo "Unknown package manager. Please install: Python 3, PyQt6 (or PySide6), rsync, parted,"
        echo "dosfstools, exfatprogs, ntfs-3g and polkit, then run: sh install.sh --no-deps"
    fi
fi

echo "== Copying the apps to $DEST"
if [ -d "$DEST" ]; then
    if [ -f "$DEST/.myapps" ]; then rm -rf "$DEST"; else echo "$DEST exists and isn't ours - stopping."; exit 1; fi
fi
mkdir -p "$DEST"
cp -r "$SRC/lib" "$SRC/icons" "$DEST/"
for a in $APPS; do cp "$SRC/$a" "$DEST/"; done
cp "$SRC/uninstall.sh" "$SRC/README.txt" "$DEST/" 2>/dev/null || true
touch "$DEST/.myapps"
rm -rf "$DEST/lib/__pycache__"
chown -R root:root "$DEST"
chmod -R u=rwX,go=rX "$DEST"
chmod 755 "$DEST/lib/myapps-diskhelper" "$DEST/lib/launch.sh" "$DEST/uninstall.sh"
for a in $APPS; do chmod 755 "$DEST/$a"; ln -sf "$DEST/$a" "/usr/local/bin/$a"; done

echo "== Allowing the disk helper to ask for your password (polkit)"
mkdir -p /usr/share/polkit-1/actions
cat > /usr/share/polkit-1/actions/com.myapps.diskhelper.policy <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE policyconfig PUBLIC "-//freedesktop//DTD PolicyKit Policy Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/PolicyKit/1/policyconfig.dtd">
<policyconfig>
  <vendor>MyApps</vendor>
  <action id="com.myapps.diskhelper">
    <description>Format or clone drives</description>
    <message>Authentication is required to format or clone drives</message>
    <icon_name>drive-harddisk</icon_name>
    <defaults>
      <allow_any>auth_admin</allow_any>
      <allow_inactive>auth_admin</allow_inactive>
      <allow_active>auth_admin_keep</allow_active>
    </defaults>
    <annotate key="org.freedesktop.policykit.exec.path">/opt/myapps/lib/myapps-diskhelper</annotate>
  </action>
</policyconfig>
EOF

echo "== Adding menu entries and icons"
mkdir -p /usr/share/applications /usr/share/icons/hicolor/256x256/apps
for a in $APPS; do cp "$SRC/icons/myapps-$a.png" /usr/share/icons/hicolor/256x256/apps/; done
write_desktop() {  # id name comment categories keywords
    cat > "/usr/share/applications/myapps-$1.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=$2
Comment=$3
Exec=$DEST/$1
Icon=myapps-$1
Terminal=false
Categories=$4
Keywords=$5
StartupWMClass=myapps-$1
EOF
}
write_desktop drive-formatter "Drive Formatter" "Wipe a whole drive or format single partitions" "System;Utility;" "format;partition;wipe;disk;usb;"
write_desktop hdd-cloner "HDD Cloner" "Copy a whole drive onto another drive" "System;Utility;" "clone;copy;disk;drive;ssd;backup;"
write_desktop robocopy-gui "RoboCopy GUI" "Copy, mirror or move folders with rsync" "Utility;FileTools;" "copy;sync;rsync;backup;mirror;"
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -q -t /usr/share/icons/hicolor || true
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database -q /usr/share/applications || true

echo
echo "Done. Find Drive Formatter, HDD Cloner and RoboCopy GUI in your app menu,"
echo "or run: drive-formatter, hdd-cloner, robocopy-gui"
echo "To remove them: sudo sh $DEST/uninstall.sh"
