"""aevora-echo-pet: ECHO's companion on the desktop (E24). Its own process, so it never blocks
the chat window.

  aevora-echo-pet              show the companion (if it is switched on in ECHO's Settings)
  aevora-echo-pet --self-test  load the windows' QML and exit (0 when they load cleanly)

On Wayland it is a layer-shell surface (PetLayer.qml: top layer, no keyboard, no space reserved);
elsewhere a frameless always-on-top tool window (PetFloating.qml). Either way the window is only
the avatar's size, so clicks outside it reach whatever is underneath. It starts bottom-right or
where it was last put, strolls now and then, and can be dragged (echo_core/pet.py decides).
"""
import os
import random
import sys
import time
from dataclasses import replace
from pathlib import Path

from PySide6.QtCore import Property, QObject, QProcess, QTimer, QUrl, Signal, Slot
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtQuickControls2 import QQuickStyle
from PySide6.QtWidgets import QApplication

from echo_core import handoff, paths
from echo_core import pet as core

QML = Path(__file__).resolve().parent / "qml"
WINDOWS = {"wayland": "PetLayer.qml", "other": "PetFloating.qml"}
TICK_MS = 15_000  # how often "idle for ten minutes: asleep" is checked
SAVE_MS = 1_000   # a dropped spot is saved once it has stayed put this long


def native_command():
    """aevora-echo-native beside this program when it is there (the repository), else from PATH."""
    sibling = Path(sys.argv[0]).resolve().with_name("aevora-echo-native")
    return str(sibling) if sibling.is_file() else "aevora-echo-native"


class Pet(QObject):
    changed = Signal()
    _received = Signal(str)  # from the socket's thread

    def __init__(self, settings_path, directory=None, clock=time.monotonic, show=True, parent=None):
        super().__init__(parent)
        self.settings_path, self.directory, self.clock = settings_path, directory, clock
        self._show = show  # False for --self-test: load, never appear
        self._activity = core.Activity(clock())
        self._shown_activity = "idle"
        self._settings = core.load(settings_path, directory)
        self._received.connect(self._on_state)
        self._menu_open = self._dragging = False
        self._rng = random.Random()
        self._spot = None  # (spot_x, spot_y) dropped but not saved yet
        self._save = QTimer(self, singleShot=True, interval=SAVE_MS)
        self._save.timeout.connect(self.flush)
        self._tick = QTimer(self, interval=TICK_MS)
        self._tick.timeout.connect(self._refresh_activity)
        self._tick.start()

    # --- what QML reads --------------------------------------------------------------------
    @Property(str, notify=changed)
    def activity(self):
        return self._shown_activity

    @Property(bool, notify=changed)
    def shown(self):
        return self._show and not self._settings.held

    @Property(str, notify=changed)
    def companion(self):
        return self._settings.companion

    @Property(QUrl, notify=changed)
    def companionUrl(self):
        directory = Path(self.directory or core.companions_dir())
        return QUrl.fromLocalFile(str(directory / f"{self._settings.companion}.png"))

    @Property("QVariantList", constant=True)
    def companions(self):
        return [{"name": n, "label": core.label(n)} for n in core.companions(self.directory)]

    @Property(bool, notify=changed)
    def walk(self):
        return self._settings.walk

    @Property(int, notify=changed)
    def size(self):
        return self._settings.size

    @Property(bool, notify=changed)
    def mayWalk(self):
        return self.shown and core.may_walk(self._settings.walk, self._shown_activity,
                                            self._menu_open, self._dragging)

    # --- from ECHO, over pet.sock ----------------------------------------------------------
    def received(self, state):
        """Called on the listener's thread; handled on the UI thread."""
        self._received.emit(state)

    def _on_state(self, state):
        if state in core.MOODS:
            self._activity.apply(state, self.clock())
        elif state == "quit":
            QApplication.quit()
            return
        else:  # hold, show, refresh: ECHO wrote settings.json first
            self._settings = core.load(self.settings_path, self.directory)
            if not self._settings.enabled:  # switched off (a "quit" may have been lost): go
                QApplication.quit()
                return
            if state == "hold" and not self._settings.held:  # a hold that could not be saved
                self._settings = replace(self._settings, held=True)
        self._refresh_activity(force=True)

    def recheck_enabled(self):
        """Once the listener is bound: a "quit" sent before that was refused, so read again."""
        self._settings = core.load(self.settings_path, self.directory)
        if not self._settings.enabled:
            QApplication.quit()

    def _refresh_activity(self, force=False):
        now = self._activity.current(self.clock())
        if force or now != self._shown_activity:
            self._shown_activity = now
            self.changed.emit()

    # --- from the person -------------------------------------------------------------------
    @Slot()
    def tap(self):
        """Open ECHO (a second start brings the open window forward, handoff.py)."""
        now = self.clock()
        if self._activity.current(now) == "sleeping":  # wakes it; any other mood stays
            self._activity.apply("idle", now)
        self._refresh_activity()
        if self._show:
            QProcess.startDetached(native_command(), [])

    @Slot()
    def hold(self):
        """Hide until shown again from ECHO's Settings."""
        try:
            self._settings = core.update(self.settings_path, self.directory, held=True)
        except OSError:
            self._settings = replace(self._settings, held=True)
        self.changed.emit()

    @Slot(str)
    def choose(self, name):
        try:
            self._settings = core.update(self.settings_path, self.directory, companion=name)
        except (ValueError, OSError):
            return
        self.changed.emit()

    @Slot()
    def quit(self):
        QApplication.quit()

    # --- moving about (echo_core/pet.py decides; the QML animates) ---------------------------
    @Slot(bool)
    def setMenuOpen(self, on):
        if on != self._menu_open:
            self._menu_open = on
            self.changed.emit()

    @Slot(bool)
    def setDragging(self, on):
        if on != self._dragging:
            self._dragging = on
            self.changed.emit()

    @Slot(result=int)
    def pauseMs(self):
        return round(core.pause(self._rng) * 1000)

    @Slot(float, float, float, float, float, float, result="QVariantMap")
    def stroll(self, x, y, width, height, screen_width, screen_height):
        """{"x", "y": where to, "ms": how long}, or {} to stay put this time."""
        if not self.mayWalk:
            return {}
        step = core.stroll(x, y, width, height, screen_width, screen_height, self._rng)
        return {} if step is None else {"x": step[0], "y": step[1], "ms": round(step[2] * 1000)}

    @Slot(float, float, float, float, result="QVariantMap")
    def home(self, width, height, screen_width, screen_height):
        """Where it starts: where it was last put, or bottom-right."""
        x, y = core.home(self._settings.spot_x, self._settings.spot_y,
                         width, height, screen_width, screen_height)
        return {"x": x, "y": y}

    @Slot(float, float, float, float, float, float, result="QVariantMap")
    def clamp(self, x, y, width, height, screen_width, screen_height):
        return {"x": core.clamp(x, width, screen_width), "y": core.clamp(y, height, screen_height)}

    @Slot(float, float, float, float, float, float)
    def place(self, x, y, width, height, screen_width, screen_height):
        """It was dropped here: remember the spot once it has stayed there SAVE_MS."""
        self._spot = (core.to_fraction(x, width, screen_width), core.to_fraction(y, height, screen_height))
        self._settings = replace(self._settings, spot_x=self._spot[0], spot_y=self._spot[1])
        self._save.start()

    @Slot()
    def flush(self):
        """Save a dropped spot now (the timer does, and quitting)."""
        self._save.stop()
        if self._spot is None:
            return
        spot, self._spot = self._spot, None
        try:
            self._settings = core.update(self.settings_path, self.directory, spot_x=spot[0], spot_y=spot[1])
        except (OSError, ValueError):
            pass  # it stays put for now; the next drop tries again


def load_window(engine, name):
    """Load one window file; the warnings it raised (empty when it loaded cleanly)."""
    warnings = []
    engine.warnings.connect(lambda found: warnings.extend(w.toString() for w in found))
    engine.load(QUrl.fromLocalFile(str(QML / name)))
    if not engine.rootObjects():
        warnings.append(f"{name} did not load")
    return warnings


def self_test(pet):
    failed = []
    for name in WINDOWS.values():
        engine = QQmlApplicationEngine()
        engine.rootContext().setContextProperty("pet", pet)
        failed += load_window(engine, name)
    for line in failed:
        print(f"aevora-echo-pet: {line}", file=sys.stderr)
    return 1 if failed else 0


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    if argv not in ([], ["--self-test"]):
        print("usage: aevora-echo-pet [--self-test]", file=sys.stderr)
        return 2
    testing = argv == ["--self-test"]
    settings_path = paths.config_dir() / "settings.json"
    if not testing:
        if not core.load(settings_path).enabled:
            print("aevora-echo-pet: the companion is off (ECHO, Settings)", file=sys.stderr)
            return 0
        lock = handoff.claim(core.lock_path())
        if lock is None:
            return 0  # already on the desktop
    if not os.environ.get("QT_QUICK_CONTROLS_STYLE"):
        QQuickStyle.setStyle("org.kde.desktop")
    app = QApplication(sys.argv[:1])
    app.setApplicationName("ECHO companion")
    app.setQuitOnLastWindowClosed(False)  # Hold hides the only window; it is still running
    pet = Pet(settings_path, show=not testing)
    if testing:
        return self_test(pet)
    listener = core.listen(pet.received)
    app.aboutToQuit.connect(listener.close)
    app.aboutToQuit.connect(pet.flush)  # a spot dropped just before quitting
    QTimer.singleShot(0, pet.recheck_enabled)  # runs once the event loop is going
    engine = QQmlApplicationEngine()
    engine.rootContext().setContextProperty("pet", pet)
    name = WINDOWS["wayland" if app.platformName() == "wayland" else "other"]
    engine.load(QUrl.fromLocalFile(str(QML / name)))
    if not engine.rootObjects():
        return 1
    return app.exec()
