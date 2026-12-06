"""The thin PySide6 layer between the QML window and echo_core.

Long work (starting the engine, streaming an answer, downloads, the speed check) runs on
Python threads; results come back to the UI thread through queued Qt signals.
"""
import threading

from PySide6.QtCore import (Property, QAbstractListModel, QByteArray, QModelIndex, QObject, Qt,
                            QUrl, Signal, Slot)

from echo_core import download as dl
from echo_core import backup as memory_backup  # memory (E12)
from echo_core import memory as memory_core    # memory (E12)
from echo_core.engine import EngineError
from echo_core.sse import StreamError

HISTORY_TURNS = 20  # messages sent back to the model as context


def size_text(size):
    return f"{size / 1e9:.1f} GB" if size >= 1e9 else f"{size / 1e6:.0f} MB"


class MessageModel(QAbstractListModel):
    ROLE, TEXT, PENDING = range(Qt.UserRole + 1, Qt.UserRole + 4)

    def __init__(self, parent=None):
        super().__init__(parent)
        self._rows = []

    def roleNames(self):
        return {self.ROLE: QByteArray(b"role"), self.TEXT: QByteArray(b"text"),
                self.PENDING: QByteArray(b"pending")}

    def rowCount(self, parent=QModelIndex()):
        return 0 if parent.isValid() else len(self._rows)

    def data(self, index, role=Qt.DisplayRole):
        if not index.isValid():
            return None
        row = self._rows[index.row()]
        return {self.ROLE: row["role"], self.TEXT: row["text"], self.PENDING: row["pending"]}.get(role)

    def reset(self, rows):
        self.beginResetModel()
        self._rows = [{"role": r, "text": t, "pending": False} for r, t in rows]
        self.endResetModel()

    def append(self, role, text, pending=False):
        self.beginInsertRows(QModelIndex(), len(self._rows), len(self._rows))
        self._rows.append({"role": role, "text": text, "pending": pending})
        self.endInsertRows()

    def extend_last(self, text):
        self._rows[-1]["text"] += text
        index = self.index(len(self._rows) - 1)
        self.dataChanged.emit(index, index, [self.TEXT])

    def finish_last(self):
        if self._rows:
            self._rows[-1]["pending"] = False
            index = self.index(len(self._rows) - 1)
            self.dataChanged.emit(index, index, [self.PENDING])

    def last_text(self):
        return self._rows[-1]["text"] if self._rows else ""


class EchoBridge(QObject):
    conversationsChanged = Signal()
    currentConversationChanged = Signal()
    busyChanged = Signal()
    statusChanged = Signal()
    modelsChanged = Signal()
    firstRunChanged = Signal()
    setupChanged = Signal()
    askRequested = Signal(str)  # put this in the composer ("" = just bring the window forward)
    asked = Signal(str)         # from the hand-over thread (a second start, Home, the browser)
    # From worker threads (queued to the UI thread).
    _piece = Signal(str)
    _loaded = Signal()
    _answered = Signal(str)
    _progress = Signal(str, float, float)
    _downloaded = Signal(str, str)
    _benchmarked = Signal(str, float, str)

    def __init__(self, library, engine, history, parent=None):
        super().__init__(parent)
        self.library, self.engine, self.history = library, engine, history
        self._messages = MessageModel(self)
        self._current = -1
        self._assistant_id = None
        self._busy = False
        self._status = ""
        self._setup = ""  # "", downloading, checking, fallback, error
        self._progress_by_id = {}
        self._cancel_by_id = {}
        self._piece.connect(self._messages.extend_last)
        self._loaded.connect(lambda: self._set_status(""))
        self._answered.connect(self._on_answered)
        self._progress.connect(self._on_progress)
        self._downloaded.connect(self._on_downloaded)
        self._benchmarked.connect(self._on_benchmarked)
        self.asked.connect(self.ask)
        chats = self.history.conversations()
        if chats:
            self.openChat(chats[0].id)

    # --- properties --------------------------------------------------------------------
    @Property("QVariantList", notify=conversationsChanged)
    def conversations(self):
        return [{"id": c.id, "title": c.title} for c in self.history.conversations()]

    @Property(int, notify=currentConversationChanged)
    def currentConversation(self):
        return self._current

    @Property(QObject, constant=True)
    def messages(self):
        return self._messages

    @Property(bool, notify=busyChanged)
    def busy(self):
        return self._busy

    @Property(str, notify=statusChanged)
    def status(self):
        return self._status

    @Property("QVariantList", notify=modelsChanged)
    def models(self):
        rows = []
        for row in self.library.entries():
            done, total = self._progress_by_id.get(row["id"], (row["partial"], row["size"]))
            row.update(sizeText=size_text(row["size"]), downloading=row["id"] in self._cancel_by_id,
                       progress=(done / total) if total else 0.0)
            rows.append(row)
        return rows

    @Property(bool, notify=firstRunChanged)
    def firstRun(self):
        return self.library.needs_first_run()

    @Property("QVariantMap", constant=True)
    def defaultModel(self):
        entry = self.library.catalogue.get(self.library.catalogue.default)
        fallback = self.library.catalogue.get(self.library.catalogue.fallback)
        return {"id": entry.id, "name": entry.name, "sizeText": size_text(entry.size),
                "description": entry.description, "licence": entry.licence,
                "fallbackName": fallback.name, "fallbackSizeText": size_text(fallback.size)}

    @Property(str, notify=setupChanged)
    def setupStage(self):
        return self._setup

    @Property(float, notify=modelsChanged)
    def setupProgress(self):
        ids = (self.library.catalogue.fallback if self._setup == "fallback"
               else self.library.catalogue.default)
        done, total = self._progress_by_id.get(ids, (0, 1))
        return done / total if total else 0.0

    def _set_status(self, text):
        self._status = text
        self.statusChanged.emit()

    def _set_busy(self, value):
        self._busy = value
        self.busyChanged.emit()

    def _set_setup(self, stage):
        self._setup = stage
        self.setupChanged.emit()

    # --- chats -------------------------------------------------------------------------
    @Slot()
    def newChat(self):
        if self._busy:
            return
        self._current = -1
        self._messages.reset([])
        self.currentConversationChanged.emit()

    @Slot(int)
    def openChat(self, conversation_id):
        if self._busy:
            return
        self._current = conversation_id
        self._messages.reset([(m.role, m.text) for m in self.history.messages(conversation_id)])
        self.currentConversationChanged.emit()

    @Slot(int)
    def deleteChat(self, conversation_id):
        if self._busy and conversation_id == self._current:
            return
        self.history.delete_conversation(conversation_id)
        if conversation_id == self._current:
            self.newChat()
        self.conversationsChanged.emit()

    @Slot(str)
    def ask(self, question):
        """A question from outside the window: a new chat with it in the composer, not sent."""
        if question:
            self.newChat()
        self.askRequested.emit(question)

    @Slot(str)
    def send(self, text):
        text = text.strip()
        if not text or self._busy:
            return
        model_id = self.library.active_id()
        if model_id is None:
            self._set_status("Download a model first: open Models.")
            return
        if self._current < 0:
            title = text if len(text) <= 48 else text[:47].rstrip() + "…"
            self._current = self.history.create_conversation(title)
            self.currentConversationChanged.emit()
        self.history.add_message(self._current, "user", text)
        context = [{"role": m.role, "content": m.text}
                   for m in self.history.messages(self._current)][-HISTORY_TURNS:]
        context = self._with_memory(text, context)  # memory (E12): relevant notes, cited
        self._assistant_id = self.history.add_message(self._current, "assistant", "")
        self.conversationsChanged.emit()
        self._messages.append("user", text)
        self._messages.append("assistant", "", pending=True)
        self._set_busy(True)
        self._set_status("" if self.engine.running else "Waking ECHO up…")
        path = self.library.path(model_id)
        threading.Thread(target=self._answer, args=(path, context), daemon=True).start()

    def _answer(self, path, context):
        error = ""
        try:
            self.engine.start(path)
            self._loaded.emit()
            for piece in self.engine.stream_chat(context):
                self._piece.emit(piece)
        except (EngineError, StreamError) as e:
            error = str(e)
        self._answered.emit(error)

    def _on_answered(self, error):
        if not error and self._sources:  # memory (E12): "Where this came from"
            self._messages.extend_last("\n\n" + self._sources)
        self._sources = ""
        self._messages.finish_last()
        self.history.update_message(self._assistant_id, self._messages.last_text())
        self._set_busy(False)
        self._set_status(error)

    @Slot()
    def stop(self):
        self.engine.cancel()

    # --- models ------------------------------------------------------------------------
    @Slot(str)
    def downloadModel(self, model_id):
        if model_id in self._cancel_by_id:
            return
        cancel = threading.Event()
        self._cancel_by_id[model_id] = cancel
        self.modelsChanged.emit()

        def work():
            error = ""
            try:
                self.library.download(model_id, cancelled=cancel.is_set,
                                      progress=lambda d, t: self._progress.emit(model_id, d, t))
            except dl.DownloadCancelled:
                error = "paused"
            except dl.DownloadError as e:
                error = str(e)
            except OSError as e:
                error = f"cannot save the model: {e.strerror or e}"
            self._downloaded.emit(model_id, error)

        threading.Thread(target=work, daemon=True).start()

    @Slot(str)
    def cancelDownload(self, model_id):
        if model_id in self._cancel_by_id:
            self._cancel_by_id[model_id].set()

    @Slot(str)
    def activateModel(self, model_id):
        if self._busy:
            return
        try:
            self.library.activate(model_id)
        except ValueError as e:
            self._set_status(str(e))
            return
        self.modelsChanged.emit()
        self.firstRunChanged.emit()

    def _on_progress(self, model_id, done, total):
        previous = self._progress_by_id.get(model_id, (0, total))[0]
        self._progress_by_id[model_id] = (done, total)
        if done - previous >= total / 500 or done == total:  # at most ~500 updates per file
            self.modelsChanged.emit()

    def _on_downloaded(self, model_id, error):
        self._cancel_by_id.pop(model_id, None)
        catalogue = self.library.catalogue
        if error and error != "paused":
            self._set_status(error)
        if self._setup == "downloading" and model_id == catalogue.default:
            if error:
                self._set_setup("error" if error != "paused" else "")
            else:
                self._run_benchmark()
        elif self._setup == "fallback" and model_id == catalogue.fallback:
            if error:
                self._set_setup("error" if error != "paused" else "")
            else:
                self.activateModel(model_id)
                self._set_setup("")
        elif not error and self.library.active_id() is None:
            self.activateModel(model_id)  # first model on disk becomes the active one
        self.modelsChanged.emit()

    # --- first run ---------------------------------------------------------------------
    @Slot()
    def startFirstRun(self):
        """Download the default model, speed-check it, fall back to the lighter one if slow."""
        self._set_status("")
        if self.library.is_installed(self.library.catalogue.default):
            self._run_benchmark()
        else:
            self._set_setup("downloading")
            self.downloadModel(self.library.catalogue.default)

    @Slot()
    def pauseFirstRun(self):
        self.cancelDownload(self.library.catalogue.default)
        self.cancelDownload(self.library.catalogue.fallback)

    def _run_benchmark(self):
        self._set_setup("checking")
        self._set_busy(True)

        def work():
            try:
                chosen, tps = self.library.benchmark_default(self.engine)
                self._benchmarked.emit(chosen, tps, "")
            except (EngineError, StreamError, OSError) as e:
                self._benchmarked.emit("", 0.0, str(e))

        threading.Thread(target=work, daemon=True).start()

    def _on_benchmarked(self, chosen, tps, error):
        self._set_busy(False)
        if error:
            self._set_setup("error")
            self._set_status(f"ECHO could not run the model: {error}")
            return
        if self.library.is_installed(chosen):
            self.activateModel(chosen)
            self._set_setup("")
            self._set_status(f"Ready. {tps:.1f} words per second on this computer.")
        else:
            self._set_setup("fallback")
            self._set_status(f"This computer managed {tps:.1f} words per second, so ECHO is "
                             "fetching the lighter model.")
            self.downloadModel(chosen)

    # --- memory (E12): notes, documents, search, forget, .echomem backup ------------------
    # Set by attach_memory() after construction; None while the wallet is locked.
    memory = None
    _memory_paused = ""
    _memory_query = ""
    _memory_status = ""
    _sources = ""
    memoryChanged = Signal()

    def attach_memory(self, store, paused=""):
        self.memory, self._memory_paused = store, paused
        self.memoryChanged.emit()

    def _with_memory(self, question, context):
        found = memory_core.context_for(self.memory, question)
        self._sources = found.sources_text()
        return ([{"role": "system", "content": found.prompt}] if found.prompt else []) + context

    def _memory_result(self, status):
        self._memory_status = status
        self.memoryChanged.emit()

    @Property(bool, notify=memoryChanged)
    def memoryAvailable(self):
        return self.memory is not None

    @Property(str, notify=memoryChanged)
    def memoryPaused(self):
        return self._memory_paused

    @Property(str, notify=memoryChanged)
    def memoryStatus(self):
        return self._memory_status

    @Property("QVariantList", notify=memoryChanged)
    def memoryItems(self):
        if self.memory is None:
            return []
        if self._memory_query.strip():
            return [{"id": h.item_id, "kind": h.kind, "title": h.title, "text": h.passage,
                     "neverLeaves": h.label == "NEVER_LEAVES"}
                    for h in self.memory.search(self._memory_query, limit=50)]
        return [{"id": i.id, "kind": i.kind, "title": i.title, "text": i.text,
                 "neverLeaves": i.label == "NEVER_LEAVES"} for i in self.memory.items()]

    @Slot(str)
    def searchMemory(self, query):
        self._memory_query = query
        self.memoryChanged.emit()

    @Slot(str, bool)
    def addNote(self, text, never_leaves):
        if self.memory is None:
            return
        try:
            self.memory.add_note(text, never_leaves)
            self._memory_result("Saved.")
        except memory_core.MemoryRefused as e:
            self._memory_result(str(e))

    @Slot(str, bool)
    def importDocument(self, url, never_leaves):
        if self.memory is None:
            return
        try:
            self.memory.add_document(QUrl(url).toLocalFile() or url, never_leaves)
            self._memory_result("Document added to memory.")
        except memory_core.MemoryRefused as e:
            self._memory_result(str(e))

    @Slot(int)
    def forgetMemory(self, item_id):
        if self.memory is not None and self.memory.forget(item_id):
            self._memory_result("Forgotten.")

    @Slot(str, result=str)
    def exportBackup(self, url):
        """Write a .echomem file; returns the recovery key to show once ("" on failure)."""
        if self.memory is None:
            return ""
        try:
            key = memory_backup.export(self.memory, QUrl(url).toLocalFile() or url)
        except (memory_backup.BackupError, OSError) as e:
            self._memory_result(str(e))
            return ""
        self._memory_result("Backup saved. Keep the recovery key separately from the backup.")
        return key

    @Slot(str, str)
    def importBackup(self, url, recovery_key):
        if self.memory is None:
            return
        try:
            added = memory_backup.restore(self.memory, QUrl(url).toLocalFile() or url, recovery_key)
            self._memory_result(f"Restored {added} item(s) from the backup.")
        except (memory_backup.BackupError, memory_core.MemoryRefused) as e:
            self._memory_result(str(e))
    # --- end memory (E12) ---------------------------------------------------------------

    def shutdown(self):
        for cancel in self._cancel_by_id.values():
            cancel.set()
        self.engine.stop()
        self.history.close()
        if self.memory is not None:  # memory (E12)
            self.memory.close()
