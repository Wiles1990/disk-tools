#!/usr/bin/env python3
# RoboCopy GUI (Linux) - copy, mirror or move folders with rsync, locally or over SSH.
import os
import re
import shlex
import shutil
import sys

from myapps_qt import (QtCore, QtWidgets, Qt, append_log, button, header, label, log_box, make_app,
                       screenshot_after)

EXIT = {0: "Finished - everything was copied.", 1: "Syntax or usage error.", 2: "Protocol incompatibility.",
        3: "Some files or folders could not be selected (check the paths).", 5: "Could not start the transfer.",
        10: "Network error.", 11: "File read/write error (disk full or no permission?).", 12: "Data stream error.",
        13: "Program diagnostics error.", 14: "IPC error.", 20: "Stopped.", 21: "waitpid error.",
        22: "Out of memory.", 23: "Finished, but some files could not be copied (see the output).",
        24: "Finished - some source files vanished during the copy.", 25: "Stopped - too many deletes.",
        30: "Timed out - no data.", 35: "Timed out waiting for the remote side.",
        255: "SSH failed - check the host name and that key login works (ssh user@host)."}
RETRY = (10, 11, 12, 23, 30, 35, 255)
PROGRESS = re.compile(r"^\s*(\S+)\s+(\d+)%\s+(\S+/s)\s+(\d+:\d\d:\d\d)")


def is_remote(p):
    # user@host:/path or host:path, but not a local path that merely contains ':'.
    return bool(re.match(r"^[^/\s]+:", p)) and not os.path.exists(p)


class Main(QtWidgets.QWidget):
    def __init__(self):
        QtWidgets.QWidget.__init__(self)
        self.setWindowTitle("RoboCopy GUI")
        self.resize(940, 860)
        self.proc, self.attempt, self.stopping = None, 0, False
        self.settings = QtCore.QSettings("MyApps", "RoboCopyGUI")
        self.partial = ""

        v = QtWidgets.QVBoxLayout(self)
        v.setContentsMargins(22, 16, 22, 18)
        v.setSpacing(6)
        header(v, "RoboCopy GUI", "Copy, mirror or move folders with rsync - on this computer, or to another one over SSH.")

        paths = QtWidgets.QGridLayout()
        paths.setHorizontalSpacing(10)
        self.src = QtWidgets.QLineEdit()
        self.dst = QtWidgets.QLineEdit()
        self.src.setPlaceholderText("/home/me/Photos   or   user@nas:/volume1/photos")
        self.dst.setPlaceholderText("/media/me/BACKUP/Photos   or   user@nas:/backup/photos")
        bs, bd = button("Browse..."), button("Browse...")
        paths.addWidget(label("Source"), 0, 0)
        paths.addWidget(self.src, 0, 1)
        paths.addWidget(bs, 0, 2)
        paths.addWidget(label("Destination"), 1, 0)
        paths.addWidget(self.dst, 1, 1)
        paths.addWidget(bd, 1, 2)
        v.addLayout(paths)
        bs.clicked.connect(lambda: self.pick(self.src))
        bd.clicked.connect(lambda: self.pick(self.dst))

        cols = QtWidgets.QHBoxLayout()
        left = QtWidgets.QVBoxLayout()
        left.addWidget(label("Options", "section"))
        self.chk = {}
        for key, text, on, danger in (
                ("keep", "Keep dates, permissions and links (-a)", True, False),
                ("itself", "Copy the source folder itself, not just what's inside it", False, False),
                ("update", "Don't overwrite newer files in destination (--update)", False, False),
                ("dry", "Test run only - list what would happen, copy nothing (--dry-run)", False, False),
                ("mirror", "MIRROR - DELETES files in destination not in source (--delete)", False, True),
                ("move", "MOVE - deletes files from source after copying (--remove-source-files)", False, True),
                ("net", "Network mode - compress, and resume big files if the connection drops", False, False),
                ("names", "Show each file name in the output (-v)", True, False)):
            c = QtWidgets.QCheckBox(text)
            c.setChecked(on)
            if danger:
                c.setObjectName("danger")
            self.chk[key] = c
            left.addWidget(c)
        nums = QtWidgets.QHBoxLayout()
        self.retries = QtWidgets.QSpinBox()
        self.retries.setRange(0, 20)
        self.retries.setValue(2)
        self.wait = QtWidgets.QSpinBox()
        self.wait.setRange(1, 600)
        self.wait.setValue(10)
        self.wait.setSuffix(" s")
        self.bw = QtWidgets.QSpinBox()
        self.bw.setRange(0, 10000000)
        self.bw.setSpecialValueText("unlimited")
        self.bw.setSuffix(" KB/s")
        for t, w in (("Retries", self.retries), ("Wait", self.wait), ("Speed limit", self.bw)):
            nums.addWidget(label(t))
            nums.addWidget(w)
            nums.addSpacing(10)
        nums.addStretch(1)
        left.addSpacing(4)
        left.addLayout(nums)
        cols.addLayout(left, 3)

        right = QtWidgets.QVBoxLayout()
        right.addWidget(label("Skip folders (one per line)", "section"))
        self.xd = QtWidgets.QPlainTextEdit()
        self.xd.setPlaceholderText("node_modules\n.cache")
        self.xd.setMaximumHeight(90)
        right.addWidget(self.xd)
        right.addWidget(label("Skip files (separate with ;)", "section"))
        self.xf = QtWidgets.QLineEdit()
        self.xf.setPlaceholderText("*.tmp; Thumbs.db; .DS_Store")
        right.addWidget(self.xf)
        logrow = QtWidgets.QHBoxLayout()
        self.chkLog = QtWidgets.QCheckBox("Save a log file")
        self.logPath = QtWidgets.QLineEdit(os.path.expanduser("~/robocopy-gui.log"))
        logrow.addWidget(self.chkLog)
        logrow.addWidget(self.logPath, 1)
        right.addSpacing(6)
        right.addLayout(logrow)
        right.addStretch(1)
        cols.addLayout(right, 2)
        v.addLayout(cols)

        v.addWidget(label("Command", "section"))
        self.cmd = QtWidgets.QLineEdit()
        self.cmd.setReadOnly(True)
        v.addWidget(self.cmd)

        row = QtWidgets.QHBoxLayout()
        self.startBtn = button("Start", "primary")
        self.startBtn.setMinimumWidth(140)
        self.stopBtn = button("Stop")
        self.stopBtn.setEnabled(False)
        row.addWidget(self.startBtn)
        row.addWidget(self.stopBtn)
        row.addStretch(1)
        v.addSpacing(4)
        v.addLayout(row)
        self.bar = QtWidgets.QProgressBar()
        self.bar.setTextVisible(False)
        self.bar.setRange(0, 100)
        self.status = label("Ready.", "muted")
        v.addWidget(self.bar)
        v.addWidget(self.status)
        v.addWidget(label("Output", "section"))
        self.out = log_box()
        v.addWidget(self.out, 1)

        self.load()
        for w in [self.src, self.dst, self.xf, self.logPath]:
            w.textChanged.connect(self.preview)
        self.xd.textChanged.connect(self.preview)
        for w in list(self.chk.values()) + [self.chkLog]:
            w.toggled.connect(self.preview)
        for w in (self.retries, self.wait, self.bw):
            w.valueChanged.connect(self.preview)
        self.startBtn.clicked.connect(self.start)
        self.stopBtn.clicked.connect(self.stop)
        self.preview()
        if not shutil.which("rsync"):
            append_log(self.out, "rsync is not installed - run install.sh, or install the 'rsync' package.")

    # ---------------------------------------------------------------- settings

    def load(self):
        s = self.settings
        self.src.setText(s.value("src", "", str))
        self.dst.setText(s.value("dst", "", str))
        self.xd.setPlainText(s.value("xd", "", str))
        self.xf.setText(s.value("xf", "", str))
        for k, c in self.chk.items():
            if k not in ("mirror", "move", "dry"):  # dangerous ones always start off
                c.setChecked(s.value("chk_" + k, c.isChecked(), bool))

    def save(self):
        s = self.settings
        s.setValue("src", self.src.text())
        s.setValue("dst", self.dst.text())
        s.setValue("xd", self.xd.toPlainText())
        s.setValue("xf", self.xf.text())
        for k, c in self.chk.items():
            s.setValue("chk_" + k, c.isChecked())

    # ---------------------------------------------------------------- command

    def pick(self, box):
        start = box.text() if os.path.isdir(box.text()) else os.path.expanduser("~")
        d = QtWidgets.QFileDialog.getExistingDirectory(self, "Choose a folder", start)
        if d:
            box.setText(d)

    def build(self):
        c = self.chk
        a = ["rsync", "-a" if c["keep"].isChecked() else "-r"]
        if c["update"].isChecked():
            a.append("--update")
        if c["dry"].isChecked():
            a.append("--dry-run")
        if c["mirror"].isChecked():
            a.append("--delete")
        if c["move"].isChecked():
            a.append("--remove-source-files")
        if c["net"].isChecked():
            a += ["-z", "--partial", "--timeout=120"]
        if c["names"].isChecked():
            a.append("-v")
        a += ["--info=progress2", "--no-inc-recursive", "-h"]
        if self.bw.value():
            a.append("--bwlimit=%d" % self.bw.value())
        for d in self.xd.toPlainText().splitlines():
            d = d.strip().rstrip("/")
            if d:
                a.append("--exclude=" + d + "/")
        for f in re.split(r"[;,\n]", self.xf.text()):
            if f.strip():
                a.append("--exclude=" + f.strip())
        if self.chkLog.isChecked() and self.logPath.text().strip():
            a.append("--log-file=" + os.path.expanduser(self.logPath.text().strip()))
        src, dst = self.src.text().strip(), self.dst.text().strip()
        if is_remote(src) or is_remote(dst):
            a += ["-e", "ssh -o BatchMode=yes"]
        if src and not c["itself"].isChecked() and not src.endswith("/"):
            src += "/"
        if c["itself"].isChecked():
            src = src.rstrip("/") or src
        a += [os.path.expanduser(src), os.path.expanduser(dst)]
        return a

    def preview(self):
        self.cmd.setText(" ".join(shlex.quote(x) for x in self.build()))

    # ---------------------------------------------------------------- run

    def start(self):
        src, dst = self.src.text().strip(), self.dst.text().strip()
        if not src or not dst:
            QtWidgets.QMessageBox.warning(self, "RoboCopy GUI", "Fill in both the source and the destination.")
            return
        if not is_remote(src) and not os.path.isdir(os.path.expanduser(src)):
            QtWidgets.QMessageBox.warning(self, "RoboCopy GUI", "The source folder doesn't exist:\n\n" + src)
            return
        if os.path.expanduser(src).rstrip("/") == os.path.expanduser(dst).rstrip("/"):
            QtWidgets.QMessageBox.warning(self, "RoboCopy GUI", "The source and destination are the same folder.")
            return
        if not shutil.which("rsync"):
            QtWidgets.QMessageBox.warning(self, "RoboCopy GUI", "rsync is not installed.")
            return
        danger = []
        if self.chk["mirror"].isChecked():
            danger.append("MIRROR: files in the destination that are not in the source will be DELETED.")
        if self.chk["move"].isChecked():
            danger.append("MOVE: files will be DELETED from the source after they are copied.")
        if danger and not self.chk["dry"].isChecked():
            r = QtWidgets.QMessageBox.warning(self, "RoboCopy GUI", "\n\n".join(danger) + "\n\nContinue?",
                                              QtWidgets.QMessageBox.StandardButton.Yes | QtWidgets.QMessageBox.StandardButton.No)
            if r != QtWidgets.QMessageBox.StandardButton.Yes:
                return
        self.save()
        self.attempt = 0
        self.stopping = False
        self.out.clear()
        self.run_once()

    def run_once(self):
        args = self.build()
        self.attempt += 1
        append_log(self.out, ("Starting: " if self.attempt == 1 else "Retry %d: " % (self.attempt - 1)) +
                   " ".join(shlex.quote(x) for x in args))
        self.partial = ""
        self.proc = QtCore.QProcess(self)
        self.proc.setProcessChannelMode(QtCore.QProcess.ProcessChannelMode.MergedChannels)
        self.proc.readyReadStandardOutput.connect(self.read)
        self.proc.finished.connect(self.done)
        self.proc.start(args[0], args[1:])
        self.bar.setValue(0)
        self.status.setText("Working...")
        self.set_busy(True)

    def read(self):
        text = self.partial + bytes(self.proc.readAllStandardOutput()).decode("utf-8", "replace")
        parts = re.split(r"[\r\n]", text)
        self.partial = parts.pop()
        for p in parts:
            m = PROGRESS.match(p)
            if m:
                self.bar.setValue(int(m.group(2)))
                self.status.setText("%s%%   \u00B7   %s copied   \u00B7   %s   \u00B7   %s" % (
                    m.group(2), m.group(1), m.group(3), m.group(4)))
            elif p.strip():
                self.out.appendPlainText(p)

    def done(self, code, status):
        if self.partial.strip() and not PROGRESS.match(self.partial):
            self.out.appendPlainText(self.partial)
        if self.stopping:
            code = 20
        msg = EXIT.get(code, "rsync exit code %d." % code)
        if code in RETRY and not self.stopping and self.attempt <= self.retries.value():
            append_log(self.out, msg + " Retrying in %d s..." % self.wait.value())
            self.status.setText(msg + " Retrying...")
            QtCore.QTimer.singleShot(self.wait.value() * 1000, lambda: (not self.stopping) and self.run_once())
            return
        if code in (0, 24):
            self.bar.setValue(100)
        append_log(self.out, msg)
        self.status.setText(msg)
        self.proc = None
        self.set_busy(False)

    def stop(self):
        self.stopping = True
        if self.proc is not None:
            self.proc.terminate()
        else:
            self.set_busy(False)
            self.status.setText("Stopped.")

    def set_busy(self, busy):
        self.startBtn.setEnabled(not busy)
        self.stopBtn.setEnabled(busy)

    def closeEvent(self, e):
        self.save()
        if self.proc is not None:
            r = QtWidgets.QMessageBox.question(self, "RoboCopy GUI", "A copy is running. Stop it and close?")
            if r != QtWidgets.QMessageBox.StandardButton.Yes:
                e.ignore()
                return
            self.stopping = True
            self.proc.terminate()
            self.proc.waitForFinished(5000)
        e.accept()


def main():
    app = make_app("RoboCopy GUI", "myapps-robocopy-gui.png", "myapps-robocopy-gui")
    w = Main()
    w.show()
    if len(sys.argv) == 3 and sys.argv[1] == "--screenshot":
        screenshot_after(w, sys.argv[2])
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
