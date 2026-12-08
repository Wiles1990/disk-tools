#!/usr/bin/env python3
# HDD Cloner (Linux) - copy a whole drive, sector by sector, onto another drive.
import sys
import time

from myapps_qt import (QtCore, QtWidgets, Qt, HelperJob, append_log, button, confirm_erase, disk_tree, fmt_size,
                       fmt_time, grey, header, label, list_disks, log_box, make_app, screenshot_after)

COLS = ["Device", "Name", "Size", "Type", "Table", "Mounted", "Status"]


class Main(QtWidgets.QWidget):
    def __init__(self):
        QtWidgets.QWidget.__init__(self)
        self.setWindowTitle("HDD Cloner")
        self.resize(940, 820)
        self.disks, self.job = [], None
        self.phase, self.phaseStart = "", 0.0
        v = QtWidgets.QVBoxLayout(self)
        v.setContentsMargins(22, 16, 22, 18)
        v.setSpacing(6)
        header(v, "HDD Cloner", "Makes an exact copy of one drive onto another - every partition, boot area and file.")

        v.addWidget(label("1   Copy FROM   (source - only read)", "section"))
        self.src = self.make_tree()
        v.addWidget(self.src, 2)
        v.addWidget(label("2   Copy TO   (target - everything on it will be overwritten)", "section"))
        self.dst = self.make_tree()
        v.addWidget(self.dst, 2)

        opts = QtWidgets.QHBoxLayout()
        self.chkVerify = QtWidgets.QCheckBox("Verify after copying")
        self.chkVerify.setChecked(True)
        self.chkSkip = QtWidgets.QCheckBox("Skip unreadable sectors (fill with zeros)")
        self.chkUnmount = QtWidgets.QCheckBox("Unmount source while copying")
        self.chkUnmount.setChecked(True)
        for c in (self.chkVerify, self.chkSkip, self.chkUnmount):
            opts.addWidget(c)
            opts.addSpacing(18)
        opts.addStretch(1)
        v.addSpacing(4)
        v.addLayout(opts)

        row = QtWidgets.QHBoxLayout()
        self.refreshBtn = button("Refresh")
        self.cloneBtn = button("Clone", "danger")
        self.cloneBtn.setMinimumWidth(140)
        self.cancelBtn = button("Cancel")
        for b in (self.refreshBtn, self.cloneBtn, self.cancelBtn):
            row.addWidget(b)
        row.addStretch(1)
        v.addSpacing(4)
        v.addLayout(row)

        self.bar = QtWidgets.QProgressBar()
        self.bar.setTextVisible(False)
        self.bar.setRange(0, 1000)
        self.status = label("Ready.", "muted")
        v.addSpacing(4)
        v.addWidget(self.bar)
        v.addWidget(self.status)
        v.addWidget(label("Log", "section"))
        self.log = log_box()
        v.addWidget(self.log, 2)

        self.refreshBtn.clicked.connect(self.refresh)
        self.cloneBtn.clicked.connect(self.clone)
        self.cancelBtn.clicked.connect(self.cancel)
        self.src.itemSelectionChanged.connect(self.update_buttons)
        self.dst.itemSelectionChanged.connect(self.update_buttons)
        self.refresh()

    def make_tree(self):
        t = disk_tree(COLS)
        t.setRootIsDecorated(False)
        for i, w in enumerate((130, 250, 90, 70, 70, 130)):
            t.setColumnWidth(i, w)
        t.setMinimumHeight(140)
        return t

    @staticmethod
    def sel(tree):
        items = tree.selectedItems()
        return items[0].data(0, Qt.ItemDataRole.UserRole) if items else None

    def fill(self, tree, as_target, keep):
        tree.clear()
        for d in self.disks:
            if as_target and d["locked"]:
                status = "Locked - " + d["locked"]
            elif d["locked"]:
                status = "Running system" if d["locked"].startswith(("System", "Swap")) else d["locked"]
            else:
                status = "In use" if d["mounts"] else "Ready"
            it = QtWidgets.QTreeWidgetItem([d["path"], d["name"], fmt_size(d["size"]), d["tran"] or "-",
                                            d["table"] or "-", ", ".join(d["mounts"][:2]), status])
            it.setData(0, Qt.ItemDataRole.UserRole, d)
            if as_target and d["locked"]:
                grey(it, len(COLS))
            tree.addTopLevelItem(it)
            if d["path"] == keep:
                it.setSelected(True)

    def refresh(self):
        s, t = self.sel(self.src), self.sel(self.dst)
        try:
            self.disks, _ = list_disks()
        except Exception as e:
            self.disks = []
            append_log(self.log, "Could not list drives: %s" % e)
        self.fill(self.src, False, s["path"] if s else None)
        self.fill(self.dst, True, t["path"] if t else None)
        append_log(self.log, "Found %d drive(s)." % len(self.disks))
        self.update_buttons()

    def update_buttons(self):
        busy = self.job is not None
        self.cloneBtn.setEnabled(not busy and self.sel(self.src) is not None and self.sel(self.dst) is not None)
        self.refreshBtn.setEnabled(not busy)
        self.cancelBtn.setEnabled(busy)
        for w in (self.src, self.dst, self.chkVerify, self.chkSkip, self.chkUnmount):
            w.setEnabled(not busy)

    @staticmethod
    def check(s, t):
        if s is None or t is None:
            return "Pick a drive to copy from and a drive to copy to."
        if s["path"] == t["path"]:
            return "The source and target must be different drives."
        if t["locked"]:
            return "%s can't be a target (%s)." % (t["path"], t["locked"])
        if s["size"] <= 0:
            return "%s has no readable media." % s["path"]
        if t["size"] < s["size"]:
            return ("The target is smaller than the source.\n\nSource: %s (%s bytes)\nTarget: %s (%s bytes)\n\n"
                    "Pick a target that is the same size or bigger.") % (
                fmt_size(s["size"]), format(s["size"], ","), fmt_size(t["size"]), format(t["size"], ","))
        if s["sector"] != t["sector"]:
            return "The drives use different sector sizes (%d vs %d bytes), so a raw copy would not be usable." % (
                s["sector"], t["sector"])
        return None

    def clone(self):
        s, t = self.sel(self.src), self.sel(self.dst)
        err = self.check(s, t)
        if err:
            QtWidgets.QMessageBox.warning(self, "HDD Cloner", err)
            return
        if s["locked"]:
            r = QtWidgets.QMessageBox.warning(
                self, "HDD Cloner",
                "You are copying the drive Linux is running from (%s).\n\nIt can't be unmounted, so files that change "
                "during the copy may not match. For a perfect copy, start the computer from a live USB and clone from there."
                "\n\nContinue anyway?" % s["locked"],
                QtWidgets.QMessageBox.StandardButton.Yes | QtWidgets.QMessageBox.StandardButton.No)
            if r != QtWidgets.QMessageBox.StandardButton.Yes:
                return
        msg = "Everything on the TARGET will be destroyed:\n    %s   %s   (%s)%s\n\nIt will become an exact copy of:\n    %s   %s   (%s)" % (
            t["path"], t["name"], fmt_size(t["size"]), ("\n    mounted: " + ", ".join(t["mounts"])) if t["mounts"] else "",
            s["path"], s["name"], fmt_size(s["size"]))
        if t["size"] > s["size"]:
            msg += "\n\nThe extra %s on the target will be unallocated space." % fmt_size(t["size"] - s["size"])
        msg += "\n\nThis cannot be undone."
        if not confirm_erase(self, "Confirm clone", msg, "Erase and clone"):
            return
        args = ["clone", s["path"], t["path"], "--expect-source", str(s["size"]), "--expect-target", str(t["size"])]
        if self.chkVerify.isChecked():
            args.append("--verify")
        if self.chkSkip.isChecked():
            args.append("--skip-bad")
        if self.chkUnmount.isChecked():
            args.append("--unmount-source")
        self.job = HelperJob(self)
        self.job.log.connect(lambda x: append_log(self.log, x))
        self.job.progress.connect(self.progress)
        self.job.finished.connect(self.finished)
        self.phase = ""
        self.bar.setValue(0)
        self.status.setText("Starting... (enter your password if asked)")
        self.update_buttons()
        self.job.start(args)

    def progress(self, phase, done, total, bad):
        now = time.monotonic()
        if phase != self.phase:
            self.phase, self.phaseStart = phase, now
        secs = now - self.phaseStart
        rate = done / secs if secs > 0.5 else 0
        text = "%s   %.1f of %.1f GB" % (phase, done / 1e9, total / 1e9)
        text += ("   ·   %.0f MB/s   ·   %s left" % (rate / 1e6, fmt_time((total - done) / rate))) if rate else "   ·   starting..."
        if bad:
            text += "   ·   %d unreadable sector(s)" % bad
        self.status.setText(text)
        self.bar.setValue(int(1000 * done / total) if total else 0)

    def cancel(self):
        if self.job is not None:
            self.job.cancel()
            self.cancelBtn.setEnabled(False)
            append_log(self.log, "Cancelling...")

    def finished(self, ok, msg):
        self.job = None
        self.status.setText(msg)
        append_log(self.log, msg)
        if ok:
            self.bar.setValue(1000)
        self.refresh()
        if getattr(self, "closeWhenDone", False):
            self.close()

    def closeEvent(self, e):
        if self.job is None:
            e.accept()
            return
        r = QtWidgets.QMessageBox.warning(self, "HDD Cloner", "A clone is running. Stop it?\n\nThe target will be left only partly copied.",
                                          QtWidgets.QMessageBox.StandardButton.Yes | QtWidgets.QMessageBox.StandardButton.No)
        if r == QtWidgets.QMessageBox.StandardButton.Yes:
            self.closeWhenDone = True
            self.cancel()
        e.ignore()

    def select_for_demo(self):
        for i in range(self.src.topLevelItemCount()):
            if self.src.topLevelItem(i).data(0, Qt.ItemDataRole.UserRole)["locked"]:
                self.src.topLevelItem(i).setSelected(True)
                break
        for i in range(self.dst.topLevelItemCount()):
            if not self.dst.topLevelItem(i).data(0, Qt.ItemDataRole.UserRole)["locked"]:
                self.dst.topLevelItem(i).setSelected(True)
                break


def main():
    app = make_app("HDD Cloner", "myapps-hdd-cloner.png", "myapps-hdd-cloner")
    w = Main()
    w.show()
    if len(sys.argv) == 3 and sys.argv[1] == "--screenshot":
        w.select_for_demo()
        screenshot_after(w, sys.argv[2])
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
