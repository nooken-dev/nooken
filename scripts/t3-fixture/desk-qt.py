"""A disposable stock Qt desk. The only event targets are its own widgets."""

import ctypes as ffi
from ctypes import wintypes as wt
import json
import os
from pathlib import Path
import re
import sys
import time


ROOT = Path(__file__).resolve().parent.parent
CHANNEL = ROOT / "channel"
TOKEN = os.environ.get("PUFFIN_QA_T3_TOKEN", "")
TITLE = "Puffin QA " + TOKEN
if (
    not re.fullmatch("[a-f0-9-]{36}", TOKEN)
    or Path(sys.executable) != ROOT / "runtime" / "pythonw.exe"
    or Path(os.environ["PUFFIN_QA_T3_EXE"]) != Path(sys.executable)
    or Path(os.environ["PUFFIN_QA_T3_DIR"]) != CHANNEL
):
    raise SystemExit(2)


def publish(data):
    pending = CHANNEL / "state.tmp"
    pending.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    pending.replace(CHANNEL / "state.json")


def request(previous):
    path = CHANNEL / "request.json"
    try:
        if path.is_symlink() or path.stat().st_size > 32768:
            return
        msg = json.loads(path.read_text(encoding="utf-8"))
        if not isinstance(msg, dict) or msg.get("token") != TOKEN:
            return
        number = msg.get("id")
        if type(number) is int and 0 < number < 2**53 and number != previous:
            return msg
    except (OSError, ValueError):
        pass  # A direct file write may still be in progress.


try:
    from PySide6.QtCore import QEvent, QPointF, Qt, QTimer, qVersion
    from PySide6.QtGui import QInputMethodEvent, QKeyEvent, QMouseEvent
    from PySide6.QtWidgets import (
        QApplication, QHBoxLayout, QLabel, QMainWindow, QPlainTextEdit,
        QPushButton, QVBoxLayout, QWidget,
    )
except Exception as error:
    publish({"fatal": type(error).__name__ + ": " + str(error)[:220]})
    raise SystemExit(2)


# All native calls target the HWND allocated by this instance. Qt uses logical
# widget coordinates while GetWindowRect gives physical screen coordinates.
user32 = ffi.WinDLL("user32", use_last_error=True)
user32.GetWindowThreadProcessId.argtypes = [wt.HWND, ffi.POINTER(wt.DWORD)]
user32.GetWindowRect.argtypes = [wt.HWND, ffi.POINTER(wt.RECT)]
user32.GetWindowTextW.argtypes = [wt.HWND, wt.LPWSTR, ffi.c_int]
user32.GetClassNameW.argtypes = [wt.HWND, wt.LPWSTR, ffi.c_int]
user32.GetWindowLongW.argtypes = [wt.HWND, ffi.c_int]
user32.GetWindow.argtypes = [wt.HWND, wt.UINT]
user32.GetWindow.restype = wt.HWND
user32.SetWindowPos.argtypes = [wt.HWND, wt.HWND, ffi.c_int, ffi.c_int, ffi.c_int, ffi.c_int, wt.UINT]
for method in ("IsWindowVisible", "IsWindowEnabled", "IsIconic", "IsZoomed"):
    getattr(user32, method).argtypes = [wt.HWND]


def check_owner(hwnd):
    pid = wt.DWORD()
    user32.GetWindowThreadProcessId(hwnd, ffi.byref(pid))
    if pid.value != os.getpid():
        raise RuntimeError("Unexpected Qt window owner")


def native_state(hwnd):
    check_owner(hwnd)
    rect = wt.RECT()
    title = ffi.create_unicode_buffer(180)
    name = ffi.create_unicode_buffer(160)
    if not user32.GetWindowRect(hwnd, ffi.byref(rect)):
        raise RuntimeError("Missing fixture bounds")
    user32.GetWindowTextW(hwnd, title, len(title))
    user32.GetClassNameW(hwnd, name, len(name))
    style = user32.GetWindowLongW(hwnd, -16)
    return {
        "hwnd": hwnd, "title": title.value, "className": name.value,
        "topLevel": not (style & 0x40000000) and not user32.GetWindow(hwnd, 4),
        "resizable": bool(style & 0x40000), "scale": 1,
        "bounds": {
            "x": rect.left, "y": rect.top,
            "width": rect.right - rect.left, "height": rect.bottom - rect.top,
        },
        "visible": bool(user32.IsWindowVisible(hwnd)),
        "enabled": bool(user32.IsWindowEnabled(hwnd)),
        "minimized": bool(user32.IsIconic(hwnd)),
        "maximized": bool(user32.IsZoomed(hwnd)),
    }


class Desk(QMainWindow):
    def __init__(self):
        super().__init__()
        self.setAttribute(Qt.WidgetAttribute.WA_ShowWithoutActivating)
        self.setWindowTitle(TITLE)
        self.setMinimumSize(345, 240)
        self.closed = False
        self.clicks = 0
        self.shortcuts = 0
        self.setStyleSheet("""
            QWidget { background: #fffdf4; color: #193f3f; font: 15px "Segoe UI"; }
            QLabel#label { background: #15494a; color: #e9fbdb; padding: 13px 22px; font-weight: 700; }
            QLabel#title { font: 600 26px Georgia; }
            QPlainTextEdit { border: 2px solid #b5cfc4; border-radius: 10px;
                padding: 12px; background: white; font: 16px Consolas; }
            QPlainTextEdit:focus { border-color: #208470; }
            QPushButton { background: #186a61; color: white;
                font-weight: 600; padding: 9px 21px; border-radius: 12px; }
            QPushButton:pressed { background: #15504d; }
        """)
        body = QWidget()
        self.setCentralWidget(body)
        layout = QVBoxLayout(body)
        layout.setContentsMargins(0, 0, 0, 0)
        layout.setSpacing(0)
        heading = QLabel("Puffin QA    ·    Disposable Qt window")
        heading.setObjectName("label")
        layout.addWidget(heading)
        sheet = QVBoxLayout()
        sheet.setContentsMargins(19, 13, 19, 16)
        sheet.setSpacing(12)
        layout.addLayout(sheet, 1)
        label = QLabel("Harbour notes")
        label.setObjectName("title")
        sheet.addWidget(label)
        self.draft = QPlainTextEdit()
        self.draft.setAccessibleName("Test draft")
        self.draft.setPlaceholderText("Local test draft. Nothing is submitted.")
        self.draft.installEventFilter(self)
        sheet.addWidget(self.draft, 1)
        footer = QHBoxLayout()
        self.button = QPushButton("Count click")
        self.button.clicked.connect(self.press)
        footer.addWidget(self.button)
        footer.addStretch()
        self.status = QLabel()
        footer.addWidget(self.status)
        self.update_status()
        sheet.addLayout(footer)

    def place(self):
        edge = user32.GetSystemMetrics(76) + user32.GetSystemMetrics(78)
        x = max(edge + 768, 10800)
        compact = os.environ.get("PUFFIN_QA_COMPACT") == "1"
        self.setGeometry(x, 224, 746 if compact else 1092, 488 if compact else 682)
        self.hwnd = int(self.winId())
        check_owner(self.hwnd)
        self.show()
        # SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER
        if not user32.SetWindowPos(self.hwnd, None, x, 224, 0, 0, 0x215):
            raise RuntimeError("Failed to position the private window")

    def press(self):
        self.clicks += 1
        self.update_status()

    def update_status(self):
        self.status.setText(f"Clicks {self.clicks}   ·   Ctrl+B {self.shortcuts}")

    def eventFilter(self, obj, event):
        if (obj is self.draft and event.type() == QEvent.Type.KeyPress
                and event.key() == Qt.Key.Key_B
                and event.modifiers() == Qt.KeyboardModifier.ControlModifier):
            self.shortcuts += 1
            self.update_status()
            return True
        return super().eventFilter(obj, event)

    def closeEvent(self, event):
        self.closed = True
        super().closeEvent(event)

    def center(self, widget):
        point = widget.mapTo(self, widget.rect().center())
        return {"x": point.x(), "y": point.y()}

    def snapshot(self):
        data = {
            "ready": True, "pid": os.getpid(), "qt": qVersion(), "closed": self.closed,
            "clicks": self.clicks, "shortcuts": self.shortcuts,
            "text": self.draft.toPlainText(), "focused": self.isActiveWindow(),
            "draftFocused": not self.closed and self.focusWidget() is self.draft,
            "focusedElement": "" if self.closed else {self.draft: "draft", self.button: "counter"}.get(self.focusWidget(), ""),
            "clickPoint": self.center(self.button), "draftPoint": self.center(self.draft.viewport()),
            "client": {"width": self.width(), "height": self.height()},
            "pixelRatio": self.devicePixelRatioF(),
        }
        if self.closed:
            data.update(hwnd=0, title=TITLE, visible=False, enabled=False, focused=False,
                        minimized=False, maximized=False, bounds=None, scale=1)
        else:
            data.update(native_state(self.hwnd))
        data["active"] = data["focused"]
        return data

    def perform(self, msg):
        op = msg.get("op")
        if op in ("ping", "quit"):
            return ""
        if self.closed:
            return "Window has closed"
        if op == "type":
            text = msg.get("text")
            if not isinstance(text, str) or len(text) > 4096:
                return "Expected a short string"
            self.draft.setFocus()
            event = QInputMethodEvent()
            event.setCommitString(text)
            QApplication.sendEvent(self.draft, event)
        elif op == "click":
            self.button.setFocus()
            point = self.button.rect().center()
            local = QPointF(point)
            screen = QPointF(self.button.mapToGlobal(point))
            for down in (True, False):
                event = QMouseEvent(
                    QEvent.Type.MouseButtonPress if down else QEvent.Type.MouseButtonRelease,
                    local, screen, Qt.MouseButton.LeftButton,
                    Qt.MouseButton.LeftButton if down else Qt.MouseButton.NoButton,
                    Qt.KeyboardModifier.NoModifier,
                )
                QApplication.sendEvent(self.button, event)
        elif op == "shortcut":
            self.draft.setFocus()
            for kind in (QEvent.Type.KeyPress, QEvent.Type.KeyRelease):
                QApplication.sendEvent(self.draft, QKeyEvent(
                    kind, Qt.Key.Key_B, Qt.KeyboardModifier.ControlModifier,
                ))
        elif op == "close":
            self.close()
            # Closing a QWidget normally only hides its HWND. Release the
            # native window while retaining the state channel for final pings.
            self.destroy()
        else:
            return "Unknown Qt fixture action"
        return ""


def run():
    app = QApplication(["Puffin QA"])
    app.setApplicationName("Puffin QA")
    app.setQuitOnLastWindowClosed(False)
    win = Desk()
    win.place()
    serial = 0
    problem = ""
    stopping = False
    previous = None
    lease = CHANNEL / "lease"
    timer = QTimer(win)

    def tick():
        nonlocal serial, problem, stopping, previous
        try:
            if not lease.exists() or time.time() - lease.stat().st_mtime > 105:
                app.quit()
                return
            msg = request(serial)
            if msg and not stopping:
                serial = msg["id"]
                try:
                    problem = win.perform(msg)
                except Exception as error:
                    problem = type(error).__name__ + ": " + str(error)[:180]
                stopping = msg.get("op") == "quit"
            state = win.snapshot()
            state.update(id=serial, ok=not problem, error=problem)
            if state != previous:
                publish(state)
                previous = state
            if stopping:
                timer.stop()
                QTimer.singleShot(80, app.quit)
        except PermissionError:
            # Another reader may still have the file open on Windows. Retry
            # publishing on the next tick without repeating the command.
            pass
        except Exception as error:
            publish({"fatal": type(error).__name__ + ": " + str(error)[:220]})
            app.quit()

    timer.timeout.connect(tick)
    timer.start(65)
    return app.exec()


if __name__ == "__main__":
    try:
        status = run()
    except Exception as error:
        publish({"fatal": type(error).__name__ + ": " + str(error)[:220]})
        status = 2
    raise SystemExit(status)
