"""ECHO, native: the Kirigami window (app id org.aevora.echo-native)."""
import os
import sys
from pathlib import Path

from PySide6.QtCore import QTimer, QUrl
from PySide6.QtGui import QIcon
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtQuickControls2 import QQuickStyle
from PySide6.QtWidgets import QApplication

from echo_core import catalogue, paths
from echo_core.engine import Engine
from echo_core.history import HistoryStore
from echo_core.library import ModelLibrary, Settings
from echo_ui.bridge import EchoBridge

QML = Path(__file__).resolve().parent / "qml" / "Main.qml"


def build_bridge():
    cat = catalogue.load(os.environ.get("AEVORA_ECHO_CATALOGUE", catalogue.CATALOGUE_PATH))
    library = ModelLibrary(cat, paths.models_dir(), paths.cache_dir() / "downloads",
                           Settings(paths.config_dir() / "settings.json"))
    paths.state_dir().mkdir(parents=True, exist_ok=True)
    engine = Engine(log_path=paths.state_dir() / "engine.log")
    history = HistoryStore(paths.data_dir() / "chats.db")
    return EchoBridge(library, engine, history)


def main():
    if not os.environ.get("QT_QUICK_CONTROLS_STYLE"):
        QQuickStyle.setStyle("org.kde.desktop")  # Plasma's own controls, Dawn/Dusk colours
    app = QApplication(sys.argv)
    app.setApplicationName("ECHO")
    app.setDesktopFileName("org.aevora.echo-native")
    app.setWindowIcon(QIcon.fromTheme("aevora"))
    bridge = build_bridge()
    app.aboutToQuit.connect(bridge.shutdown)
    idle = QTimer(interval=60_000)
    idle.timeout.connect(lambda: bridge.busy or bridge.engine.stop_if_idle())
    idle.start()
    engine = QQmlApplicationEngine()
    engine.rootContext().setContextProperty("echo", bridge)
    engine.load(QUrl.fromLocalFile(str(QML)))
    if not engine.rootObjects():
        return 1
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
