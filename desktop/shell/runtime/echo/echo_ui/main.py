"""ECHO, native: the Kirigami window (app id org.aevora.echo, the dock's and Home's ECHO)."""
import os
import sys
from pathlib import Path

from PySide6.QtCore import QTimer, QUrl
from PySide6.QtGui import QIcon
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtQuickControls2 import QQuickStyle
from PySide6.QtWidgets import QApplication

from echo_core import catalogue, handoff, options, paths
from echo_core import keys, vault  # sealed chats and memory (E10, E12)
from echo_core.engine import Engine, physical_cores
from echo_core.guardian import open_default as open_guardian  # E11
from echo_core.library import ModelLibrary, Settings
from echo_core.tools import Toolbox  # E11
from echo_core.voice import Voice  # E16
from echo_ui.bridge import EchoBridge

QML = Path(__file__).resolve().parent / "qml" / "Main.qml"


def unlock(provider):
    """Ask the wallet once (one KWallet prompt) for everything sealed: a provider holding the
    master key, or one that is locked with the same reason, so chats and reminders agree."""
    try:
        return keys.StaticKeyProvider(provider.master_key())
    except keys.LockedError as e:
        return keys.LockedKeyProvider(str(e))


def build_bridge():
    cat = catalogue.load(os.environ.get("AEVORA_ECHO_CATALOGUE", catalogue.CATALOGUE_PATH))
    library = ModelLibrary(cat, paths.models_dir(), paths.cache_dir() / "downloads",
                           Settings(paths.config_dir() / "settings.json"))
    paths.state_dir().mkdir(parents=True, exist_ok=True)
    opts = options.load(library.settings)  # Settings page (E14): context size and threads
    engine = Engine(context=opts.context, threads=opts.threads or None,
                    log_path=paths.state_dir() / "engine.log")
    # Sealed chats and memory (E10, E12): a locked wallet pauses saving, never plain text.
    wallet = unlock(keys.SecretServiceKeyProvider())
    stores = vault.open_stores(paths.data_dir(), wallet)
    bridge = EchoBridge(library, engine, stores.history)
    bridge.attach_memory(stores.memory, stores.paused)
    guardian = open_guardian()  # E11 Guardian: audit.db, guardian.json, tools
    toolbox = Toolbox(guardian)
    bridge.attach_guardian(guardian, toolbox)
    # --- routines (E19): sealed routines.db; a locked wallet refuses reminders, never plain
    from echo_core import briefing, routines
    try:
        store = routines.RoutineStore(paths.data_dir() / "routines.db",
                                      keys.load(wallet))
        bridge.attach_routines(routines.Routines(guardian, toolbox, store))
        bridge.attach_briefing(briefing.Briefing(store))  # briefing (E20): same routines.db
    except (keys.LockedError, RuntimeError) as e:
        bridge.attach_routines(routines.Routines(guardian, toolbox, None, paused=str(e)))
        bridge.attach_briefing(briefing.Briefing(None, paused=str(e)))
    bridge.attach_voice(Voice(threads=physical_cores()))  # E16: push-to-talk, read aloud
    bridge.attach_vision()  # E17: photos and the webcam
    bridge.attach_phone(toolbox.phone)  # E23: the KDE Connect phone line in Settings
    bridge.attach_screen()  # E21: "Look at my screen", through KDE's screenshot portal
    from echo_core import notices  # digest (E22): opt-in, notifications in memory only
    bridge.attach_digest(notices.Monitor(), notices.own_names())
    bridge.attach_pet(library.settings.path)  # E24: the companion's settings, ECHO's mood to it
    # --- cloud (E25): off by default; keys in the wallet, spend sealed with its key
    from echo_core import cloud
    try:
        ledger, paused = cloud.SpendLedger(paths.data_dir() / "cloud-spend.sealed",
                                           keys.load(wallet)), ""
    except keys.LockedError as e:
        ledger, paused = None, str(e)
    bridge.attach_cloud(cloud.Cloud(library.settings, cloud.SecretServiceKeyStore(), ledger,
                                    guardian, paused=paused))
    return bridge


def main(argv=None):
    try:
        question = handoff.parse_args(sys.argv[1:] if argv is None else argv)
    except ValueError as e:
        print(f"aevora-echo-native: {e}", file=sys.stderr)
        return 2
    lock = handoff.claim(handoff.lock_path())
    if lock is None:  # ECHO is already open: it takes the question and comes forward
        return 0 if handoff.hand_over(handoff.socket_path(), question) else 1
    if not os.environ.get("QT_QUICK_CONTROLS_STYLE"):
        QQuickStyle.setStyle("org.kde.desktop")  # Plasma's own controls, Dawn/Dusk colours
    app = QApplication(sys.argv[:1])  # the question never reaches Qt's own option parsing
    app.setApplicationName("ECHO")
    app.setDesktopFileName("org.aevora.echo")
    app.setWindowIcon(QIcon.fromTheme("org.aevora.echo", QIcon.fromTheme("aevora")))
    bridge = build_bridge()
    app.aboutToQuit.connect(bridge.shutdown)
    listener = handoff.Listener(handoff.socket_path(), lambda q: bridge.asked.emit(q))
    app.aboutToQuit.connect(listener.close)
    idle = QTimer(interval=60_000)
    idle.timeout.connect(lambda: bridge.busy or bridge.engine.stop_if_idle())
    idle.start()
    engine = QQmlApplicationEngine()
    engine.rootContext().setContextProperty("echo", bridge)
    engine.load(QUrl.fromLocalFile(str(QML)))
    if not engine.rootObjects():
        return 1
    if question:
        bridge.ask(question)
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
