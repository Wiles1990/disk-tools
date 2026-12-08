MyApps for Linux - Drive Formatter, HDD Cloner, RoboCopy GUI
=============================================================

Works on Ubuntu, Debian, Mint, Pop!_OS, Fedora, Arch, Manjaro and openSUSE
(any desktop: KDE, GNOME, Cinnamon, XFCE...).

INSTALL
  1. Copy MyApps-Linux.tar.gz to the Linux computer and unpack it:
         tar xzf MyApps-Linux.tar.gz
  2. Run the installer (it asks for your password):
         sh MyApps-Linux/install.sh
  3. Open the apps from your app menu, or run drive-formatter, hdd-cloner or robocopy-gui.

  It installs the apps to /opt/myapps and the packages they need
  (Python 3, PyQt6, rsync, parted, dosfstools, exfatprogs, ntfs-3g, polkit).

RUN WITHOUT INSTALLING
  If Python 3 and PyQt6 are already there you can start ./drive-formatter,
  ./hdd-cloner or ./robocopy-gui straight from the unpacked folder.

REMOVE
  sudo sh /opt/myapps/uninstall.sh

THE APPS
  Drive Formatter  Wipe a whole drive (new GPT or MBR table + one partition) or
                   format a single partition: ext4, NTFS, exFAT, FAT32 (Btrfs/XFS
                   too if their tools are installed).
  HDD Cloner       Copy a whole drive sector by sector onto another drive, with
                   verify, bad-sector skipping, progress, speed and time left.
  RoboCopy GUI     Copy, mirror or move folders with rsync - locally, or to another
                   computer over SSH (user@host:/path; needs SSH key login).

SAFETY
  - Drives holding the running system (/, /boot, /home, /usr, /var) or swap in use
    are locked and can't be formatted or used as a clone target.
  - You must type ERASE before anything is erased.
  - Formatting and cloning run in a small helper that asks for your password and
    re-checks all of the above itself.
