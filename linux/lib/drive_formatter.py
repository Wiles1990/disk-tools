#!/usr/bin/env python3
# Drive Formatter (Linux) - wipe a whole drive, or format one partition.
import sys

from myapps_qt import (QtCore, QtGui, QtWidgets, Qt, HelperJob, append_log, button, confirm_erase, disk_tree,
                       fmt_size, grey, header, label, list_disks, log_box, make_app, screenshot_after)

FS_NAMES = {"ext4": "ext4 (Linux)", "ntfs": "NTFS (Windows)", "exfat": "exFAT (Windows, Mac, Linux)",
            "fat32": "FAT32 (everything, files up to 4 GB)", "btrfs": "Btrfs (Linux)", "xfs": "XFS (Linux)"}
COLS = ["Device", "Name / label", "Size", "File system", "Mounted at", "Status"]


class Main(QtWidgets.QWidget):
    def __init__(self):
        QtWidgets.QWidget.__init__(self)
        self.setWindowTitle("Drive Formatter")
        self.resize(940, 800)
        self.disks, self.fss, self.job = [], [], None
        v = QtWidgets.QVBoxLayout(self)
        v.setContentsMargins(22, 16, 22, 18)
        v.setSpacing(6)
        header(v, "Drive Formatter", "Wipe a whole drive, or format a single partition. Drives Linux is running from are locked.")

        v.addWidget(label("1   Pick a drive or a partition", "section"))
        self.tree = disk_tree(COLS)
        for i, w in enumerate((150, 250, 90, 110, 150)):
            self.tree.setColumnWidth(i, w)
        self.tree.setMinimumHeight(220)
        v.addWidget(self.tree, 3)

        v.addWidget(label("2   Choose what to make", "section"))
        card = QtWidgets.QFrame()
        card.setObjectName("card")
        g = QtWidgets.QGridLayout(card)
        g.setContentsMargins(16, 12, 16, 12)
        g.setHorizontalSpacing(14)
        self.what = label("Nothing selected.")
        self.what.setWordWrap(True)
        g.addWidget(self.what, 0, 0, 1, 4)
        self.tableLbl = label("Partition table")
        self.table = QtWidgets.QComboBox()
        self.table.addItems(["GPT (modern, recommended)", "MBR (old PCs, some TVs and cameras)"])
        self.fs = QtWidgets.QComboBox()
        self.name = QtWidgets.QLineEdit()
        self.name.setPlaceholderText("e.g. BACKUP")
        self.name.setMaxLength(32)
        g.addWidget(self.tableLbl, 1, 0)
        g.addWidget(self.table, 1, 1)
        g.addWidget(label("File system"), 2, 0)
        g.addWidget(self.fs, 2, 1)
        g.addWidget(label("Name (label)"), 3, 0)
        g.addWidget(self.name, 3, 1)
        g.setColumnStretch(2, 1)
        v.addWidget(card)

        row = QtWidgets.QHBoxLayout()
        self.refreshBtn = button("Refresh")
        self.goBtn = button("Wipe drive", "danger")
        self.goBtn.setMinimumWidth(170)
        row.addWidget(self.refreshBtn)
        row.addWidget(self.goBtn)
        row.addStretch(1)
        v.addSpacing(6)
        v.addLayout(row)

        self.bar = QtWidgets.QProgressBar()
        self.bar.setTextVisible(False)
        self.bar.setRange(0, 1)
        self.status = label("Ready.", "muted")
        v.addSpacing(4)
        v.addWidget(self.bar)
        v.addWidget(self.status)
        v.addWidget(label("Log", "section"))
        self.log = log_box()
        v.addWidget(self.log, 2)

        self.refreshBtn.clicked.connect(self.refresh)
        self.goBtn.clicked.connect(self.go)
        self.tree.itemSelectionChanged.connect(self.selection_changed)
        self.refresh()

    # ---------------------------------------------------------------- list

    def selected(self):
        items = self.tree.selectedItems()
        return items[0].data(0, Qt.ItemDataRole.UserRole) if items else None

    def refresh(self):
        keep = self.selected()
        keep_path = keep[1]["path"] if keep else None
        try:
            self.disks, self.fss = list_disks()
        except Exception as e:
            self.disks, self.fss = [], []
            append_log(self.log, "Could not list drives: %s" % e)
        cur = self.fs.currentData()
        self.fs.clear()
        for f in self.fss:
            self.fs.addItem(FS_NAMES.get(f, f), f)
        i = self.fs.findData(cur or "exfat")
        self.fs.setCurrentIndex(max(i, 0))

        self.tree.clear()
        pick = None
        for d in self.disks:
            status = ("Locked - " + d["locked"]) if d["locked"] else ("In use" if d["mounts"] else "Ready")
            it = QtWidgets.QTreeWidgetItem([d["path"], d["name"], fmt_size(d["size"]),
                                            (d["table"] or "No table") + ("  ·  " + d["tran"] if d["tran"] else ""),
                                            ", ".join(d["mounts"][:2]), status])
            it.setData(0, Qt.ItemDataRole.UserRole, ("disk", d))
            f = it.font(0)
            f.setBold(True)
            it.setFont(0, f)
            it.setFont(1, f)
            if d["locked"]:
                grey(it, len(COLS))
            self.tree.addTopLevelItem(it)
            for p in d["parts"]:
                ps = ("Locked - " + p["locked"]) if p["locked"] else ("Mounted" if p["mounts"] else "Ready")
                c = QtWidgets.QTreeWidgetItem([p["path"], p["label"] or "", fmt_size(p["size"]),
                                               p["fstype"] or "-", ", ".join(p["mounts"]), ps])
                c.setData(0, Qt.ItemDataRole.UserRole, ("part", p))
                if p["locked"]:
                    grey(c, len(COLS))
                it.addChild(c)
                if p["path"] == keep_path:
                    pick = c
            it.setExpanded(True)
            if d["path"] == keep_path:
                pick = it
            elif pick is None and not keep_path and not d["locked"] and (d["removable"] or d["tran"] == "USB"):
                pick = it
        if pick is not None:
            self.tree.setCurrentItem(pick)
        append_log(self.log, "Found %d drive(s)." % len(self.disks))
        self.selection_changed()

    def selection_changed(self):
        sel = self.selected()
        busy = self.job is not None
        self.table.setVisible(bool(sel and sel[0] == "disk"))
        self.tableLbl.setVisible(bool(sel and sel[0] == "disk"))
        if not sel:
            self.what.setText("Pick a drive to wipe it completely, or a partition to format just that partition.")
            self.goBtn.setText("Wipe drive")
            self.goBtn.setEnabled(False)
            return
        kind, x = sel
        if kind == "disk":
            self.goBtn.setText("Wipe whole drive")
            text = "Whole drive  %s  -  %s, %s.  Everything on it is erased and replaced by one partition." % (
                x["path"], x["name"], fmt_size(x["size"]))
        else:
            self.goBtn.setText("Format partition")
            text = "Partition  %s  (%s%s).  Only this partition is erased; the rest of the drive is untouched." % (
                x["path"], fmt_size(x["size"]), ", " + x["fstype"] if x["fstype"] else "")
            if x["label"]:
                self.name.setPlaceholderText(x["label"])
        if x["locked"]:
            text = "Locked: %s - Linux is using it, so it can't be formatted here." % x["locked"]
        self.what.setText(text)
        self.goBtn.setEnabled(not busy and not x["locked"] and self.fs.count() > 0)
        self.refreshBtn.setEnabled(not busy)
        self.tree.setEnabled(not busy)

    # ---------------------------------------------------------------- action

    def go(self):
        sel = self.selected()
        if not sel or sel[1]["locked"]:
            return
        kind, x = sel
        fs = self.fs.currentData()
        name = self.name.text().strip()
        mounted = x["mounts"]
        if kind == "disk":
            table = "gpt" if self.table.currentIndex() == 0 else "msdos"
            msg = ("Everything on this drive will be destroyed:\n\n    %s   %s   (%s)\n\nIt will get a new %s partition table "
                   "and one %s partition%s.%s\n\nThis cannot be undone.") % (
                x["path"], x["name"], fmt_size(x["size"]), "GPT" if table == "gpt" else "MBR",
                fs.upper(), (" named '%s'" % name) if name else "",
                ("\n\nMounted: %s - it will be unmounted first." % ", ".join(mounted)) if mounted else "")
            args = ["wipe", x["path"], "--table", table, "--fs", fs, "--label", name, "--expect-size", str(x["size"])]
            action = "Erase drive"
        else:
            msg = ("Everything in this partition will be destroyed:\n\n    %s   %s   (%s)\n\nIt will be formatted as %s%s.%s"
                   "\n\nThis cannot be undone.") % (
                x["path"], x["label"] or x["fstype"] or "", fmt_size(x["size"]), fs.upper(),
                (" named '%s'" % name) if name else "",
                ("\n\nMounted at %s - it will be unmounted first." % ", ".join(mounted)) if mounted else "")
            args = ["format", x["path"], "--fs", fs, "--label", name, "--expect-size", str(x["size"])]
            action = "Erase partition"
        if not confirm_erase(self, "Confirm", msg, action):
            return
        self.job = HelperJob(self)
        self.job.log.connect(lambda t: append_log(self.log, t))
        self.job.finished.connect(self.finished)
        self.bar.setRange(0, 0)
        self.status.setText("Working... (enter your password if asked)")
        append_log(self.log, "Starting: " + " ".join(args[:2]))
        self.selection_changed()
        if not self.job.start(args):
            return

    def finished(self, ok, msg):
        self.job = None
        self.bar.setRange(0, 1)
        self.bar.setValue(1 if ok else 0)
        self.status.setText(msg)
        append_log(self.log, msg)
        self.refresh()

    def closeEvent(self, e):
        if self.job is not None:
            QtWidgets.QMessageBox.warning(self, "Drive Formatter", "Please wait until formatting has finished.")
            e.ignore()
            return
        e.accept()


def main():
    app = make_app("Drive Formatter", "myapps-drive-formatter.png", "myapps-drive-formatter")
    w = Main()
    w.show()
    if len(sys.argv) == 3 and sys.argv[1] == "--screenshot":
        screenshot_after(w, sys.argv[2])
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
