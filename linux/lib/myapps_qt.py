# Shared pieces for the Linux apps: Qt import, dark theme, the root helper runner,
# the "type ERASE" confirmation and small formatting helpers.
import json
import os
import shutil
import subprocess
import sys

try:
    from PyQt6 import QtCore, QtGui, QtWidgets
    from PyQt6.QtCore import pyqtSignal as Signal
    QT_API = "PyQt6"
except ImportError:
    from PySide6 import QtCore, QtGui, QtWidgets
    from PySide6.QtCore import Signal
    QT_API = "PySide6"

Qt = QtCore.Qt
HERE = os.path.dirname(os.path.abspath(__file__))
HELPER = os.path.join(HERE, "myapps-diskhelper")
ICONS = os.path.join(os.path.dirname(HERE), "icons")

BACK, PANEL, HEADER = "#181a1f", "#21242b", "#2a2e37"
TEXT, MUTED, LOCKED = "#e8eaf0", "#969caa", "#62677a"
ACCENT, DANGER = "#14a096", "#d64045"

STYLE = """
QWidget { background: %(BACK)s; color: %(TEXT)s; font-size: 10pt; }
QLabel#title { font-size: 20pt; font-weight: 600; }
QLabel#muted { color: %(MUTED)s; }
QLabel#section { font-size: 11pt; font-weight: 600; padding-top: 6px; }
QFrame#card { background: %(PANEL)s; border-radius: 8px; }
QFrame#card QWidget { background: %(PANEL)s; }
QTreeWidget, QPlainTextEdit, QLineEdit, QComboBox {
    background: %(PANEL)s; border: 1px solid %(HEADER)s; border-radius: 6px; padding: 3px; }
QSpinBox { background: %(PANEL)s; }
QCheckBox::indicator { width: 15px; height: 15px; border: 1px solid #5a606e; border-radius: 3px; background: %(PANEL)s; }
QCheckBox::indicator:checked { background: %(ACCENT)s; border-color: %(ACCENT)s; }
QCheckBox::indicator:disabled { border-color: %(HEADER)s; }
QCheckBox#danger::indicator:checked { background: %(DANGER)s; border-color: %(DANGER)s; }
QTreeWidget::item { padding: 4px 2px; }
QTreeWidget::item:selected { background: %(ACCENT)s; color: white; }
QHeaderView::section { background: %(HEADER)s; color: %(MUTED)s; border: none; padding: 6px; font-weight: 600; }
QPushButton { background: #343944; border: none; border-radius: 6px; padding: 8px 18px; font-weight: 600; color: white; }
QPushButton:hover { background: #404656; }
QPushButton:disabled { background: %(HEADER)s; color: %(LOCKED)s; }
QPushButton#danger { background: %(DANGER)s; }
QPushButton#danger:hover { background: #e2555a; }
QPushButton#danger:disabled { background: #4a2a2d; color: #8a6a6d; }
QPushButton#primary { background: %(ACCENT)s; }
QPushButton#primary:hover { background: #19b5a9; }
QPushButton#primary:disabled { background: #1d4a47; color: #6a8a88; }
QProgressBar { background: %(HEADER)s; border: none; border-radius: 5px; max-height: 12px; }
QProgressBar::chunk { background: %(ACCENT)s; border-radius: 5px; }
QComboBox QAbstractItemView { background: %(PANEL)s; selection-background-color: %(ACCENT)s; }
QCheckBox { spacing: 8px; }
QCheckBox#danger { color: #ff8a8e; }
""" % dict(BACK=BACK, PANEL=PANEL, HEADER=HEADER, TEXT=TEXT, MUTED=MUTED, LOCKED=LOCKED, ACCENT=ACCENT, DANGER=DANGER)


def make_app(name, icon_name, desktop_id):
    app = QtWidgets.QApplication(sys.argv)
    app.setApplicationName(name)
    app.setDesktopFileName(desktop_id)
    app.setStyle("Fusion")
    pal = QtGui.QPalette()
    for role, color in ((QtGui.QPalette.ColorRole.Window, BACK), (QtGui.QPalette.ColorRole.Base, PANEL),
                        (QtGui.QPalette.ColorRole.AlternateBase, HEADER), (QtGui.QPalette.ColorRole.Button, "#343944"),
                        (QtGui.QPalette.ColorRole.Text, TEXT), (QtGui.QPalette.ColorRole.WindowText, TEXT),
                        (QtGui.QPalette.ColorRole.ButtonText, TEXT), (QtGui.QPalette.ColorRole.Highlight, ACCENT),
                        (QtGui.QPalette.ColorRole.HighlightedText, "#ffffff"),
                        (QtGui.QPalette.ColorRole.PlaceholderText, LOCKED)):
        pal.setColor(role, QtGui.QColor(color))
    app.setPalette(pal)
    check = os.path.join(ICONS, "check.svg").replace("\\", "/")
    app.setStyleSheet(STYLE + "\nQCheckBox::indicator:checked { image: url(%s); }\n" % check)
    icon = os.path.join(ICONS, icon_name)
    if os.path.exists(icon):
        app.setWindowIcon(QtGui.QIcon(icon))
    return app


def label(text, name=None):
    l = QtWidgets.QLabel(text)
    if name:
        l.setObjectName(name)
    return l


def button(text, name=None):
    b = QtWidgets.QPushButton(text)
    if name:
        b.setObjectName(name)
    b.setCursor(Qt.CursorShape.PointingHandCursor)
    return b


def header(layout, title, subtitle):
    layout.addWidget(label(title, "title"))
    layout.addWidget(label(subtitle, "muted"))


def fmt_size(b):
    b = float(b)
    if b >= 1e12:
        return "%.2f TB" % (b / 1e12)
    if b >= 1e9:
        return "%.1f GB" % (b / 1e9)
    if b >= 1e6:
        return "%.0f MB" % (b / 1e6)
    return "%d bytes" % b


def fmt_time(s):
    if s is None or s < 0 or s != s or s == float("inf"):
        return "--"
    s = int(s)
    if s >= 3600:
        return "%d h %d min" % (s // 3600, s % 3600 // 60)
    if s >= 60:
        return "%d min %d s" % (s // 60, s % 60)
    return "%d s" % s


def list_disks():
    """Returns (disks, filesystems) using the helper as the normal user."""
    args = [sys.executable, HELPER, "list"]
    if os.environ.get("MYAPPS_SHOW_LOOP"):
        args.append("--loops")
    r = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, universal_newlines=True, timeout=30)
    try:
        data = json.loads(r.stdout)
    except ValueError:
        raise RuntimeError((r.stderr or "could not list drives").strip())
    if "error" in data:
        raise RuntimeError(data["error"])
    return data["disks"], data["filesystems"]


class HelperJob(QtCore.QObject):
    """Runs the helper as root (through pkexec) and turns its output into signals."""
    log = Signal(str)
    progress = Signal(str, float, float, int)
    finished = Signal(bool, str)

    def __init__(self, parent=None):
        QtCore.QObject.__init__(self, parent)
        self.proc = None
        self.buf = b""
        self.err = b""
        self.result = None

    def start(self, args):
        if os.geteuid() == 0:
            prog, argv = sys.executable, [HELPER]
        else:
            pk = shutil.which("pkexec")
            if not pk:
                self.finished.emit(False, "pkexec was not found. Install polkit, or start this app with sudo.")
                return False
            if not os.access(HELPER, os.X_OK):
                self.finished.emit(False, "The helper is not executable. Run install.sh again.")
                return False
            prog, argv = pk, [HELPER]
        argv += ["--watch-stdin"] + args
        self.proc = QtCore.QProcess(self)
        self.proc.readyReadStandardOutput.connect(self._out)
        self.proc.readyReadStandardError.connect(self._errout)
        self.proc.finished.connect(self._done)
        self.proc.errorOccurred.connect(self._failed)
        self.proc.start(prog, argv)
        return True

    def cancel(self):
        if self.proc is not None and self.proc.state() != QtCore.QProcess.ProcessState.NotRunning:
            self.proc.write(b"cancel\n")

    def _out(self):
        self.buf += bytes(self.proc.readAllStandardOutput())
        while b"\n" in self.buf:
            line, self.buf = self.buf.split(b"\n", 1)
            try:
                m = json.loads(line.decode("utf-8", "replace"))
            except ValueError:
                continue
            if "log" in m:
                self.log.emit(m["log"])
            elif "progress" in m:
                self.progress.emit(m.get("phase", ""), float(m["progress"]), float(m["total"]), int(m.get("bad", 0)))
            elif m.get("done"):
                self.result = (bool(m.get("ok")), m.get("msg", ""))

    def _errout(self):
        self.err += bytes(self.proc.readAllStandardError())

    def _failed(self, error):
        if error == QtCore.QProcess.ProcessError.FailedToStart:
            self.finished.emit(False, "Could not start the helper.")

    def _done(self, code, status):
        self._out()
        if self.result is not None:
            self.finished.emit(*self.result)
        elif code in (126, 127):
            self.finished.emit(False, "Not authorised - the password prompt was cancelled or failed.")
        else:
            tail = self.err.decode("utf-8", "replace").strip().splitlines()
            self.finished.emit(False, "The helper stopped unexpectedly" + (": " + tail[-1] if tail else "."))


class ConfirmDialog(QtWidgets.QDialog):
    def __init__(self, parent, title, message, action):
        QtWidgets.QDialog.__init__(self, parent)
        self.setWindowTitle(title)
        self.setMinimumWidth(520)
        v = QtWidgets.QVBoxLayout(self)
        v.setContentsMargins(20, 18, 20, 18)
        msg = label(message)
        msg.setWordWrap(True)
        v.addWidget(msg)
        v.addSpacing(8)
        v.addWidget(label("Type ERASE to continue:", "muted"))
        self.box = QtWidgets.QLineEdit()
        self.box.setMaximumWidth(220)
        v.addWidget(self.box)
        row = QtWidgets.QHBoxLayout()
        row.addStretch(1)
        self.ok = button(action, "danger")
        self.ok.setEnabled(False)
        cancel = button("Cancel")
        row.addWidget(self.ok)
        row.addWidget(cancel)
        v.addSpacing(8)
        v.addLayout(row)
        self.box.textChanged.connect(lambda t: self.ok.setEnabled(t.strip().upper() == "ERASE"))
        self.ok.clicked.connect(self.accept)
        cancel.clicked.connect(self.reject)


def confirm_erase(parent, title, message, action):
    return ConfirmDialog(parent, title, message, action).exec() == QtWidgets.QDialog.DialogCode.Accepted


def log_box():
    box = QtWidgets.QPlainTextEdit()
    box.setReadOnly(True)
    f = QtGui.QFontDatabase.systemFont(QtGui.QFontDatabase.SystemFont.FixedFont)
    box.setFont(f)
    return box


def append_log(box, text):
    box.appendPlainText(QtCore.QTime.currentTime().toString("HH:mm:ss") + "  " + text)


def disk_tree(columns):
    t = QtWidgets.QTreeWidget()
    t.setColumnCount(len(columns))
    t.setHeaderLabels(columns)
    t.setUniformRowHeights(True)
    t.setAlternatingRowColors(False)
    t.header().setStretchLastSection(True)
    t.setSelectionMode(QtWidgets.QAbstractItemView.SelectionMode.SingleSelection)
    return t


def grey(item, columns):
    for c in range(columns):
        item.setForeground(c, QtGui.QBrush(QtGui.QColor(LOCKED)))


def screenshot_after(window, path, ms=900):
    """Used by --screenshot: saves the window to a PNG and quits."""
    def shot():
        window.grab().save(path)
        QtWidgets.QApplication.instance().quit()
    QtCore.QTimer.singleShot(ms, shot)
