# Disk Tools

**Three small, no-fuss apps for Windows and Linux: format drives, clone a whole drive and copy folders.**

| | App | What it does |
|---|---|---|
| <img src="linux/icons/myapps-drive-formatter.png" width="48"> | **Drive Formatter** | Wipe a whole drive (new GPT or MBR partition table and one partition) or format a single partition. |
| <img src="linux/icons/myapps-hdd-cloner.png" width="48"> | **HDD Cloner** | Copy a whole hard drive or SSD onto another drive, sector by sector, with verify. |
| <img src="linux/icons/myapps-robocopy-gui.png" width="48"> | **RoboCopy GUI** | Copy, mirror or move folders: a friendly front-end for `robocopy` (Windows) and `rsync` (Linux), including network copies. |

> ⚠️ **Drive Formatter and HDD Cloner erase data.** Read the screen carefully and double-check which drive you picked. Back up anything you need first. These tools come with no warranty (see [LICENSE](LICENSE)).

---

## Download

Get the files from the [latest release](../../releases/latest):

- **Windows:** `Drive Formatter.exe`, `HDD Cloner.exe`, `RoboCopy GUI.exe`. Each is a single file: no install needed.
- **Linux:** `MyApps-Linux.tar.gz` (all three apps).

## Windows

Requirements: Windows 10 or 11. Nothing else to install: the apps use Windows PowerShell and .NET Framework 4, which are built in.

1. Download the exe and double-click it.
2. Windows SmartScreen may say *"Windows protected your PC"* because the apps aren't code-signed. Click **More info → Run anyway**.
3. Drive Formatter and HDD Cloner ask for administrator rights (needed to write to drives). RoboCopy GUI runs as you.

Each exe unpacks its script to `%LOCALAPPDATA%` the first time it runs and starts it from there.

### Drive Formatter
- Lists every drive and partition with its size, file system and label.
- **Wipe a whole drive**: new GPT or MBR table and one partition, formatted NTFS, exFAT or FAT32 with your label; Windows gives it a drive letter automatically.
- **Format a partition**: reformat just one partition and leave the rest alone.

### HDD Cloner
- Copies the source drive onto a target drive of the same size or bigger, sector by sector, so every partition, boot record and file comes across.
- Shows progress, speed and time left; **verify after copying** is on by default.
- Can skip unreadable (bad) sectors instead of stopping, and can take the source offline while copying so nothing writes to it.

### RoboCopy GUI
- Pick a source and destination folder (local drives or `\\server\share` network paths).
- Options for subfolders, **mirror** (deletes extra files in the destination) and **move** (deletes from the source after copying), shown in red so you don't tick them by accident.
- **Network mode** switches to network-friendly speed and retry settings. It turns on automatically when you enter a `\\network` path.
- Shows the exact `robocopy` command before it runs, live output, and an optional log file.

## Linux

Works on Ubuntu, Debian, Mint, Pop!_OS, Fedora, Arch, Manjaro and openSUSE, on any desktop (KDE, GNOME, Cinnamon, XFCE…).

```sh
tar xzf MyApps-Linux.tar.gz
sh MyApps-Linux/install.sh
```

The installer asks for your password, installs the apps to `/opt/myapps`, adds them to your app menu, and installs what they need (Python 3, PyQt6, rsync, parted, dosfstools, exfatprogs, ntfs-3g, polkit). Then open them from the app menu, or run `drive-formatter`, `hdd-cloner` or `robocopy-gui`.

- **Drive Formatter**: ext4, NTFS, exFAT and FAT32 (Btrfs and XFS too if their tools are installed).
- **HDD Cloner**: sector-by-sector copy with verify, bad-sector skipping, progress, speed and time left.
- **RoboCopy GUI**: copy, mirror or move with `rsync`, locally or to another computer over SSH (`user@host:/path`; needs SSH key login).

To run without installing (if Python 3 and PyQt6 are already there): `./drive-formatter`, `./hdd-cloner` or `./robocopy-gui` from the unpacked folder.

To remove: `sudo sh /opt/myapps/uninstall.sh`

## Safety

Both versions protect you from the worst mistakes:

- The drive Windows or Linux is running from is **locked**. On Windows that includes the EFI/system, reserved and recovery partitions and the drive with the page file. On Linux it covers drives holding `/`, `/boot`, `/home`, `/usr`, `/var` or active swap. Locked drives can't be formatted or used as a clone target.
- You must **type `ERASE`** before anything is erased.
- On Linux, formatting and cloning run in a small helper (`myapps-diskhelper`) that asks for your password through polkit and re-checks all of the above itself.

## Build from source

Windows only for the build; nothing to install beyond Python 3 (used for the Linux package):

```powershell
.\build.ps1
```

It compiles each `Launcher.cs` with the C# compiler that ships with .NET Framework 4, embedding the app's script and icon, and writes everything to `dist\`.

```
windows/
  drive-formatter/   DriveFormatter.ps1 (WPF app), Launcher.cs, icon, manifest
  hdd-cloner/        HddCloner.cs (WinForms app, run via HddCloner.ps1), Launcher.cs, icon, manifest
  robocopy-gui/      RoboCopy-GUI.ps1 (WinForms app), Launcher.cs, icon, manifest
linux/               PyQt6 apps, polkit disk helper, installer
```

On Windows you can also run a script straight from source, e.g. `powershell -ExecutionPolicy Bypass -File windows\robocopy-gui\RoboCopy-GUI.ps1`.

## Licence

MIT. See [LICENSE](LICENSE).
