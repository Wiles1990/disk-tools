"""Pack the linux folder as MyApps-Linux.tar.gz with Unix permissions (scripts executable)."""
import os
import sys
import tarfile

src, out = sys.argv[1], sys.argv[2]
EXEC = {"install.sh", "uninstall.sh", "drive-formatter", "hdd-cloner", "robocopy-gui",
        "launch.sh", "myapps-diskhelper"}


def fix(ti):
    ti.uid = ti.gid = 0
    ti.uname = ti.gname = "root"
    ti.mode = 0o755 if ti.isdir() or os.path.basename(ti.name) in EXEC else 0o644
    return ti


with tarfile.open(out, "w:gz") as tar:
    tar.add(src, arcname="MyApps-Linux", filter=fix)
