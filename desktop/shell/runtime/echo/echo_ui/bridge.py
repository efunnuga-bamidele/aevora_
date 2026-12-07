"""The thin PySide6 layer between the QML window and echo_core.

Long work (starting the engine, streaming an answer, downloads, the speed check) runs on
Python threads; results come back to the UI thread through queued Qt signals.
"""
import os
import platform
import queue  # pet (E24): moods go out in order on one thread
import threading
import time
import uuid  # E11 Guardian: review card ids

from PySide6 import __version__ as PYSIDE_VERSION
from PySide6.QtCore import (Property, QAbstractListModel, QByteArray, QModelIndex, QObject, QProcess,
                            Qt, QUrl, Signal, Slot, qVersion)
from PySide6.QtGui import QGuiApplication

from echo_core import attachments as att
from echo_core import download as dl
from echo_core import backup as memory_backup  # memory (E12)
from echo_core import memory as memory_core    # memory (E12)
from echo_core import options, paths, prompt
from echo_core import pet as pet_core  # pet (E24)
from echo_core import voice as voice_core  # voice (E16)
from echo_core.engine import physical_cores
from echo_core.engine import EngineError
from echo_core.sse import StreamError

HISTORY_TURNS = 20  # messages sent back to the model as context
LLAMA_NOTE = "/usr/share/licenses/aevora/llama.cpp.txt"  # build.sh: "llama.cpp TAG (COMMIT), ..."


def size_text(size):
    return f"{size / 1e9:.1f} GB" if size >= 1e9 else f"{size / 1e6:.0f} MB"


class MessageModel(QAbstractListModel):
    ROLE, TEXT, PENDING, ATTACHMENTS = range(Qt.UserRole + 1, Qt.UserRole + 5)
    CARD = Qt.UserRole + 20  # E11 Guardian: a review card's state (role "review" rows)

    def __init__(self, parent=None):
        super().__init__(parent)
        self._rows = []

    def roleNames(self):
        return {self.ROLE: QByteArray(b"role"), self.TEXT: QByteArray(b"text"),
                self.PENDING: QByteArray(b"pending"), self.ATTACHMENTS: QByteArray(b"attachments"),
                self.CARD: QByteArray(b"card")}  # E11 Guardian

    def rowCount(self, parent=QModelIndex()):
        return 0 if parent.isValid() else len(self._rows)

    def data(self, index, role=Qt.DisplayRole):
        if not index.isValid():
            return None
        row = self._rows[index.row()]
        return {self.ROLE: row["role"], self.TEXT: row["text"], self.PENDING: row["pending"],
                self.ATTACHMENTS: row["attachments"],
                self.CARD: row.get("card", {})}.get(role)  # E11 Guardian

    def reset(self, rows):
        """rows: (role, text, attachment names, stored message id)."""
        self.beginResetModel()
        self._rows = [{"role": r, "text": t, "pending": False, "attachments": list(a), "id": i}
                      for r, t, a, i in rows]
        self.endResetModel()

    def append(self, role, text, pending=False, attachments=(), message_id=None):
        """message_id: the stored message shown (None: not stored, or not needed)."""
        self.beginInsertRows(QModelIndex(), len(self._rows), len(self._rows))
        self._rows.append({"role": role, "text": text, "pending": pending,
                           "attachments": list(attachments), "id": message_id})
        self.endInsertRows()

    def message_id(self, row, role):
        """The stored id of row when it is a role row (review cards sit between rows), else None."""
        if 0 <= row < len(self._rows) and self._rows[row]["role"] == role:
            return self._rows[row].get("id")
        return None

    def truncate(self, row):
        """Remove row and every row after it."""
        if 0 <= row < len(self._rows):
            self.beginRemoveRows(QModelIndex(), row, len(self._rows) - 1)
            del self._rows[row:]
            self.endRemoveRows()

    def remove_last(self):
        if self._rows:
            self.beginRemoveRows(QModelIndex(), len(self._rows) - 1, len(self._rows) - 1)
            self._rows.pop()
            self.endRemoveRows()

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

    # --- E11 Guardian: review cards inline in the chat ---------------------------------
    def append_card(self, card):
        self.beginInsertRows(QModelIndex(), len(self._rows), len(self._rows))
        self._rows.append({"role": "review", "text": card["summary"], "pending": False,
                           "attachments": [], "card": dict(card)})
        self.endInsertRows()

    def update_card(self, card_id, **changes):
        for i, row in enumerate(self._rows):
            if row.get("card", {}).get("id") == card_id:
                row["card"] = dict(row["card"], **changes)
                index = self.index(i)
                self.dataChanged.emit(index, index, [self.CARD])
                return

    def open_card_ids(self, start=0):
        return [r["card"]["id"] for r in self._rows[start:]
                if r.get("card", {}).get("state") in ("pending", "running")]
    # --- end E11 -----------------------------------------------------------------------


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
    # --- projects, attachments, settings (E13, E14) ---
    projectsChanged = Signal()
    currentProjectChanged = Signal()
    pendingAttachmentsChanged = Signal()
    engineOptionsChanged = Signal()
    _attached = Signal(str, str, str, bool)  # name, text, error, truncated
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
        # --- projects, attachments (E13) ---
        self._current_project = -1  # -1: every chat
        self._pending = []          # att.Extracted for the next question
        self._attached.connect(self._on_attached)
        chats = self.history.conversations()
        if chats:
            self.openChat(chats[0].id)

    # --- properties --------------------------------------------------------------------
    @Property("QVariantList", notify=conversationsChanged)
    def conversations(self):
        """The chats of the project shown (all of them when none is)."""
        project = self._current_project if self._current_project >= 0 else None
        return [{"id": c.id, "title": c.title, "pinned": c.pinned,
                 "projectId": -1 if c.project_id is None else c.project_id}
                for c in self.history.conversations(project_id=project)]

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
        self._digest_question = None  # digest (E22)
        self._messages.reset([])
        self.currentConversationChanged.emit()

    @Slot(int)
    def openChat(self, conversation_id):
        if self._busy:
            return
        self._current = conversation_id
        self._digest_question = None  # digest (E22)
        names = {i: [a.name for a in found] for i, found in self.history.attachments(conversation_id).items()}
        self._messages.reset([(m.role, m.text, names.get(m.id, ()), m.id)
                              for m in self.history.messages(conversation_id)])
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
        pending = list(self._pending)
        if (not text and not pending) or self._busy:
            return
        if not pending and self._screen_turn(text):  # E21: "what's on my screen"
            return
        if not pending and self._pet_hold_turn(text):  # pet (E24): "hold" hides the companion
            return
        if not pending and self._digest_turn(text):  # digest (E22): "what did I miss"
            return
        self._digest_question = None  # digest (E22): a normal turn ends the transient one
        # E11 Guardian: a tool request, not a question (files attached are for the model)
        if not pending and self._guardian_tool_turn(text):
            return
        model_id = self.library.active_id()
        if model_id is None:
            self._set_status("Download a model first: open Models.")
            return
        if self._vision_blocks_send(pending):  # E17: photos need the picture add-on first
            return
        self._ensure_chat(text or pending[0].name)
        message_id = self.history.add_message(  # E17: a photo keeps only its name
            self._current, "user", text, attachments=[(a.name, getattr(a, "text", "")) for a in pending])
        self._vision_keep(message_id, pending)
        self._pending = []
        self.pendingAttachmentsChanged.emit()
        self._messages.append("user", text, attachments=[a.name for a in pending],
                              message_id=message_id)
        self._start_answer(model_id)

    def _ensure_chat(self, title):
        """Open a new chat (in the project shown) for the first message, if none is open."""
        if self._current < 0:
            title = title if len(title) <= 48 else title[:47].rstrip() + "…"
            project = self._current_project if self._current_project >= 0 else None
            self._current = self.history.create_conversation(title, project_id=project)
            self.currentConversationChanged.emit()

    def _start_answer(self, model_id):
        """Send the open chat (its last message is the person's) and stream the answer in."""
        opts = options.load(self.library.settings)
        stored = self.history.messages(self._current)
        found = self._vision_attachments(self.history.attachments(self._current))  # E17
        context = prompt.build_messages(
            stored, found,
            self.history.project_instructions(self._current), turns=HISTORY_TURNS,
            budget=opts.context * 2,  # about half the context (4 characters a token)
            memory=self._memory_prompt(stored[-1].text))  # memory (E12): relevant notes, cited
        self._assistant_id = self.history.add_message(self._current, "assistant", "")
        self.conversationsChanged.emit()
        self._messages.append("assistant", "", pending=True)
        self._set_busy(True)
        self._set_status("" if self.engine.running else "Waking ECHO up…")
        path = self.library.path(model_id)
        mmproj = self._vision_mmproj(model_id, found)  # E17
        threading.Thread(target=self._answer, args=(path, context, opts.temperature, mmproj),
                         daemon=True).start()

    def _answer(self, path, context, temperature=None, mmproj=None):
        error = ""
        try:
            self.engine.start(path, mmproj) if mmproj else self.engine.start(path)
            self._loaded.emit()
            for piece in self.engine.stream_chat(context, temperature=temperature):
                self._piece.emit(piece)
        except (EngineError, StreamError) as e:
            error = str(e)
        self._answered.emit(error)

    def _on_answered(self, error):
        if not error and self._sources:  # memory (E12): "Where this came from"
            self._messages.extend_last("\n\n" + self._sources)
        self._sources = ""
        self._messages.finish_last()
        if self._assistant_id is not None:  # digest (E22): its answer is never saved
            self.history.update_message(self._assistant_id, self._messages.last_text())
        self._set_busy(False)
        self._set_status(error)
        if not error:
            self._voice_answered(self._messages.last_text())  # E16: "Read answers aloud"

    @Slot()
    def stop(self):
        self.engine.cancel()
        self.guardianStop()  # E11 Guardian: Stop and Esc are the kill switch
        self.voiceStop()  # E16: stop listening and reading aloud
        self.screenStop()  # E21: a screenshot request still waiting is withdrawn

    # --- conversation niceties (E13): regenerate, rename, pin, copy -------------------------
    @Slot()
    def regenerate(self):
        """Answer the last question again, in place of the last answer."""
        if self._busy:
            return
        if self._digest_question is not None:  # digest (E22): in memory only, answered again
            model_id = self.library.active_id()
            if model_id is None and self._digest_needs_model():
                self._set_status("Download a model first: open Models.")
                return
            self._messages.remove_last()
            self._digest_reply(model_id)
            return
        if self._current < 0:
            return
        stored = self.history.messages(self._current)
        if not stored or stored[-1].role != "assistant":
            return
        tool = self._regenerate_tool(stored)  # E11 Guardian
        model_id = self.library.active_id()
        if tool is None and model_id is None:
            self._set_status("Download a model first: open Models.")
            return
        self.history.delete_message(stored[-1].id)
        self._messages.remove_last()
        if tool is not None:
            self._guardian_start(tool)  # judged again: a fresh grant or a new review card
        else:
            self._start_answer(model_id)

    @Slot(int, str, result=bool)
    def editAndResend(self, row, text):
        """The person's message at row, changed to text: it and everything after it in this chat
        are deleted, then text is sent as a new message. False (and why, in status) if refused."""
        text = text.strip()
        if self._busy:
            self._set_status("Wait for ECHO to finish, or stop it, before editing a message.")
            return False
        if self._digest_question is not None:  # digest (E22): never stored, so nothing to edit
            self._set_status("The notification digest cannot be edited: ask again instead.")
            return False
        if not text:
            self._set_status("Type the changed message first, or cancel the edit.")
            return False
        message_id = self._messages.message_id(row, "user")
        stored = self.history.messages(self._current) if self._current >= 0 else []
        at = next((i for i, m in enumerate(stored) if m.id == message_id and m.role == "user"), None)
        if message_id is None or at is None:
            self._set_status("Only your own messages in this chat can be edited.")
            return False
        if self._messages.open_card_ids(row):  # E11 Guardian: an action still waits on the person
            self._set_status("Approve or reject the action below that message first.")
            return False
        if self.library.active_id() is None and self._guardian_intent(text) is None:
            self._set_status("Download a model first: open Models.")
            return False
        self.history.delete_from(self._current, message_id)
        for gone in stored[at:]:  # E17: this session's photos of deleted messages go too
            getattr(self, "_kept_pictures", {}).pop(gone.id, None)
        self._messages.truncate(row)
        self.conversationsChanged.emit()
        self.send(text)
        return True

    @Slot(int, str)
    def renameChat(self, conversation_id, title):
        title = title.strip()
        if title:
            self.history.rename(conversation_id, title)
            self.conversationsChanged.emit()

    @Slot(int, bool)
    def pinChat(self, conversation_id, pinned):
        self.history.set_pinned(conversation_id, pinned)
        self.conversationsChanged.emit()

    @Slot(str)
    def copyText(self, text):
        QGuiApplication.clipboard().setText(text)

    # --- projects (E13) ----------------------------------------------------------------
    @Property("QVariantList", notify=projectsChanged)
    def projects(self):
        return [{"id": p.id, "name": p.name, "instructions": p.instructions} for p in self.history.projects()]

    @Property(int, notify=currentProjectChanged)
    def currentProject(self):
        return self._current_project

    @Slot(int)
    def showProject(self, project_id):
        """Show one project's chats (-1: all chats); new chats start in it."""
        self._current_project = project_id
        self.currentProjectChanged.emit()
        self.conversationsChanged.emit()

    @Slot(str, result=int)
    def createProject(self, name):
        name = name.strip()
        if not name:
            return -1
        project_id = self.history.create_project(name)
        self.projectsChanged.emit()
        self.showProject(project_id)
        return project_id

    @Slot(int, str)
    def renameProject(self, project_id, name):
        if name.strip():
            self.history.rename_project(project_id, name.strip())
            self.projectsChanged.emit()

    @Slot(int, str)
    def setProjectInstructions(self, project_id, instructions):
        self.history.set_project_instructions(project_id, instructions.strip())
        self.projectsChanged.emit()

    @Slot(int)
    def deleteProject(self, project_id):
        self.history.delete_project(project_id)
        self.projectsChanged.emit()
        if self._current_project == project_id:
            self.showProject(-1)
        else:
            self.conversationsChanged.emit()

    @Slot(int, int)
    def moveChat(self, conversation_id, project_id):
        """project_id -1 takes the chat out of its project."""
        self.history.move_conversation(conversation_id, None if project_id < 0 else project_id)
        self.conversationsChanged.emit()

    # --- attachments (E13) -------------------------------------------------------------
    @Property("QVariantList", notify=pendingAttachmentsChanged)
    def pendingAttachments(self):
        return [{"name": a.name, "truncated": getattr(a, "truncated", False),
                 "picture": isinstance(a, att.Picture)} for a in self._pending]  # E17

    @Slot(str)
    def attach(self, url):
        """Read a file chosen in the file dialog (a file:// URL or a path) on a worker thread."""
        path = QUrl(url).toLocalFile() if url.startswith("file:") else url
        self._set_status("Reading the file…")

        def work():
            try:
                got = att.extract(path)
                if isinstance(got, att.Picture):  # E17
                    self._vision_picture(got)
                    return
                self._attached.emit(got.name, got.text, "", got.truncated)
            except (att.AttachmentError, OSError) as e:
                self._attached.emit("", "", str(e), False)

        threading.Thread(target=work, daemon=True).start()

    def _on_attached(self, name, text, error, truncated):
        if error:
            self._set_status(error)
            return
        self._pending.append(att.Extracted(name, text, truncated))
        self.pendingAttachmentsChanged.emit()
        self._set_status(f"Only the first {att.TEXT_LIMIT // 1000} KB of {name}'s text is kept."
                         if truncated else "")

    @Slot(int)
    def removeAttachment(self, index):
        if 0 <= index < len(self._pending):
            del self._pending[index]
            self.pendingAttachmentsChanged.emit()

    # --- settings (E14) ----------------------------------------------------------------
    @Property("QVariantMap", notify=engineOptionsChanged)
    def engineOptions(self):
        opts = options.load(self.library.settings)
        return {"context": opts.context, "threads": opts.threads, "autoThreads": physical_cores(),
                "temperature": -1.0 if opts.temperature is None else opts.temperature}

    @Slot(int, int, float, result=str)
    def saveEngineOptions(self, context, threads, temperature):
        """temperature < 0: the model's default. Returns "" or what was wrong."""
        try:
            opts = options.save(self.library.settings, context, threads,
                                None if temperature < 0 else round(temperature, 2))
        except ValueError as e:
            return str(e)
        self.engine.context = opts.context
        self.engine.threads = opts.threads or physical_cores()
        if not self._busy:
            self.engine.stop()  # the next question starts it with the new options
        self.engineOptionsChanged.emit()
        return ""

    @Slot()
    def clearHistory(self):
        if self._busy:
            return
        self.history.clear()
        self.newChat()
        self.conversationsChanged.emit()

    @Property(str, constant=True)
    def dataFolder(self):
        return QUrl.fromLocalFile(str(paths.data_dir())).toString()

    @Property("QVariantMap", constant=True)
    def versions(self):
        try:
            with open(LLAMA_NOTE, encoding="utf-8") as f:
                engine = f.readline().split(":")[0].strip()
        except OSError:
            engine = "not installed"
        return {"engine": engine, "qt": qVersion(), "pyside": PYSIDE_VERSION,
                "python": platform.python_version()}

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
        if model_id.endswith(":mmproj"):  # the picture add-on (E17), not a catalogue model
            self._vision_progress_update(done, total)
            return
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

    def _memory_prompt(self, question):
        """The memory DATA block for prompt.build_messages; keeps its citations for the answer."""
        found = memory_core.context_for(self.memory, question)
        self._sources = found.sources_text()
        return found.prompt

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

    # --- E11 Guardian and tools (docs/echo-native/ARCHITECTURE.md section 9) -------------
    guardianChanged = Signal()
    _toolDone = Signal(str, int, bool, str)  # card id ("" = no card), chat id, ok, text
    _planned = Signal(object, str, int)  # plan (None if it cannot be done), error, chat id
    _SLOW_PLANS = ("sms", "call")  # phone (E23): kdeconnect-cli can take up to 10 s

    _guardian = None
    _toolbox = None

    def attach_guardian(self, guardian, toolbox):
        """Turn on tools (main.py does; without it every message goes to the model)."""
        self._guardian, self._toolbox = guardian, toolbox
        self._cards = {}  # card id -> (plan, verdict, chat id)
        self._toolDone.connect(self._on_tool_done)
        self._planned.connect(self._on_planned)
        self.guardianChanged.emit()

    def _guardian_intent(self, text):
        """The tool intent text asks for, else None (no Guardian, or a question for the model)."""
        if self._guardian is None:
            return None
        from echo_core import intents
        return intents.parse(text)

    def _guardian_plan(self, intent):
        """(plan, error): plan None if it cannot be done."""
        from echo_core.tools import ToolError
        try:
            return self._toolbox.plan(intent), ""
        except ToolError as e:
            return None, str(e)

    def _guardian_start(self, intent):
        """Plan and judge intent; a phone plan asks kdeconnect-cli, so it is made off the UI thread
        and judged when it comes back."""
        if intent.tool not in self._SLOW_PLANS:
            self._guardian_act(*self._guardian_plan(intent))
            return
        chat = self._current
        threading.Thread(target=lambda: self._planned.emit(*self._guardian_plan(intent), chat),
                         daemon=True).start()

    def _on_planned(self, plan, error, chat):
        if chat != self._current:  # the person opened another chat meanwhile: no card there
            self._tool_reply("Not done: this chat was left before the phone answered. Ask again.",
                             chat)
            return
        self._guardian_act(plan, error)

    def _guardian_tool_turn(self, text):
        intent = self._guardian_intent(text)
        if intent is None:
            return False
        self._ensure_chat(text)
        message_id = self.history.add_message(self._current, "user", text)
        self._messages.append("user", text, message_id=message_id)
        self.conversationsChanged.emit()
        self._guardian_start(intent)
        return True

    def _regenerate_tool(self, stored):
        """The intent when the last question was a tool request answered by a tool, else None."""
        question = next((m for m in reversed(stored) if m.role == "user"), None)
        if question is None or self.history.attachments(self._current).get(question.id):
            return None  # files attached: that question went to the model
        return self._guardian_intent(question.text)

    def _guardian_act(self, plan, error):
        """Guardian judges the plan afresh: blocked, allowed with a new grant, or a review card."""
        from echo_core.guardian import Decision
        if plan is None:
            self._tool_reply(error)
            return
        verdict = self._guardian.evaluate(plan)
        self.guardianChanged.emit()
        if verdict.decision is Decision.BLOCK:
            self._tool_reply(f"Guardian blocked this: {verdict.reason}")
        elif verdict.decision is Decision.ALLOW:
            self._run_tool("", self._current, plan, self._guardian.allow(plan, verdict))
        else:
            card_id = uuid.uuid4().hex
            self._cards[card_id] = (plan, verdict, self._current)
            self._messages.append_card({"id": card_id, "summary": plan.summary, "tier": plan.tier,
                                        "tool": plan.tool, "state": "pending", "result": ""})

    def _tool_reply(self, text, chat=None):
        chat = self._current if chat is None else chat
        self.history.add_message(chat, "assistant", text)
        if chat == self._current:
            self._messages.append("assistant", text)

    def _run_tool(self, card_id, chat, plan, grant):
        from echo_core.guardian import GrantRefused
        if plan.tool == "cloud.ask":  # cloud (E25): an approved question for a provider
            return self._cloud_run(card_id, chat, plan, grant)

        def work():
            try:
                result = self._toolbox.execute(plan, grant)
                self._toolDone.emit(card_id, chat, result.ok, result.text)
            except GrantRefused as e:
                self._toolDone.emit(card_id, chat, False, f"Guardian refused: {e}")

        threading.Thread(target=work, daemon=True).start()

    def _on_tool_done(self, card_id, chat, ok, text):
        if card_id:
            self._messages.update_card(card_id, state="done" if ok else "failed", result=text)
            self.history.add_message(chat, "assistant", text)
        else:
            self._tool_reply(text, chat)
        self.guardianChanged.emit()

    @Slot(str)
    def approveAction(self, card_id):
        from echo_core.guardian import GrantRefused
        plan, verdict, chat = self._cards.pop(card_id, (None, None, None))
        if plan is None:
            return
        try:
            grant = self._guardian.approve(plan, verdict)
        except GrantRefused as e:
            self._messages.update_card(card_id, state="failed", result=str(e))
            self.guardianChanged.emit()
            return
        self._messages.update_card(card_id, state="running")
        self._run_tool(card_id, chat, plan, grant)

    @Slot(str)
    def rejectAction(self, card_id):
        plan, _, chat = self._cards.pop(card_id, (None, None, None))
        if plan is None:
            return
        self._guardian.reject(plan)
        self._messages.update_card(card_id, state="rejected", result="Not done.")
        self.history.add_message(chat, "assistant", f"Not done: {plan.summary}.")
        self.guardianChanged.emit()

    @Slot()
    def guardianStop(self):
        """Kill switch: void every grant and open card (the answer stream is cancelled by stop)."""
        if self._guardian is None:
            return
        self._guardian.stop()
        for card_id in self._messages.open_card_ids():
            self._messages.update_card(card_id, state="cancelled", result="Stopped.")
        self._cards.clear()
        self.guardianChanged.emit()

    @Property(str, notify=guardianChanged)
    def guardianPreset(self):
        return self._guardian.preset if self._guardian else ""

    @Property("QVariantList", notify=guardianChanged)
    def guardianPresets(self):
        from echo_core.guardian import PRESETS
        if self._guardian is None:
            return []
        return [{"id": p.id, "name": p.name, "description": p.description,
                 "available": self._guardian.preset_available(p.id)} for p in PRESETS]

    @Property("QVariantList", notify=guardianChanged)
    def guardianActivity(self):
        import time as _time
        if self._guardian is None:
            return []
        return [dict(r, when=_time.strftime("%d %b %H:%M", _time.localtime(r["at"])))
                for r in self._guardian.recent(100)]

    @Slot(str)
    def setGuardianPreset(self, preset_id):
        from echo_core.guardian import PresetLocked
        try:
            self._guardian.set_preset(preset_id)
        except (PresetLocked, ValueError) as e:
            self._set_status(str(e))
        self.guardianChanged.emit()
    # --- end E11 -----------------------------------------------------------------------

    # --- voice (E16): push-to-talk (pw-record, whisper-cli), read aloud (spd-say) ----------
    voiceChanged = Signal()
    transcribed = Signal(str)  # for the composer, to review; never sent by itself
    _heard = Signal(str, str)  # transcript, error (from the listening thread)
    _voiceProgress = Signal(float)
    _voiceDownloaded = Signal(str)

    _voice = None
    _voice_state = ""  # "", listening, transcribing
    _voice_stop = None
    _voice_download = None
    _voice_progress = 0.0
    _voice_discard = False

    def attach_voice(self, voice):
        """Turn on push-to-talk and read aloud (main.py does)."""
        self._voice = voice
        self._heard.connect(self._on_heard)
        self._voiceProgress.connect(self._on_voice_progress)
        self._voiceDownloaded.connect(self._on_voice_downloaded)
        self.voiceChanged.emit()

    def _speech_entry(self):
        return self.library.catalogue.speech

    def _speech_path(self):
        return self.library.models_dir / self._speech_entry().file

    def _set_voice_state(self, state):
        self._voice_state = state
        self.voiceChanged.emit()

    @Property(bool, notify=voiceChanged)
    def voiceAvailable(self):
        return self._voice is not None and self._speech_entry() is not None and not self._voice.available()

    @Property(str, notify=voiceChanged)
    def voiceState(self):
        return self._voice_state

    @Property(bool, notify=voiceChanged)
    def listening(self):
        return self._voice_state == "listening"

    @Property("QVariantMap", notify=voiceChanged)
    def speechModel(self):
        entry = self._speech_entry()
        if entry is None:
            return {}
        path = self._speech_path()
        return {"name": entry.name, "sizeText": size_text(entry.size), "licence": entry.licence,
                "installed": path.is_file() and path.stat().st_size == entry.size,
                "downloading": self._voice_download is not None, "progress": self._voice_progress}

    @Property(bool, notify=voiceChanged)
    def readAnswersAloud(self):
        return bool((self.library.settings.get("voice") or {}).get("read_aloud", False))

    @Slot(bool)
    def setReadAnswersAloud(self, on):
        self.library.settings.set(voice={"read_aloud": bool(on)})
        self.voiceChanged.emit()

    @Slot()
    def downloadSpeechModel(self):
        if self._voice_download is not None or self._speech_entry() is None:
            return
        self._voice_download = threading.Event()
        cancel = self._voice_download
        self.voiceChanged.emit()

        def work():
            error = ""
            try:
                dl.download(self._speech_entry(), self.library.models_dir, self.library.staging_dir,
                            cancelled=cancel.is_set,
                            progress=lambda d, t: self._voiceProgress.emit(d / t if t else 0.0))
            except dl.DownloadError as e:
                error = str(e)
            except OSError as e:
                error = f"cannot save the speech model: {e.strerror or e}"
            self._voiceDownloaded.emit(error)

        threading.Thread(target=work, daemon=True).start()

    def _on_voice_progress(self, fraction):
        if fraction - self._voice_progress >= 0.01 or fraction >= 1.0:
            self._voice_progress = fraction
            self.voiceChanged.emit()

    def _on_voice_downloaded(self, error):
        self._voice_download = None
        self._voice_progress = 0.0
        self._set_status(error)
        self.voiceChanged.emit()

    @Slot()
    def startListening(self):
        if self._voice is None or self._voice_state:
            return
        missing = self._voice.available()
        if missing:
            self._set_status(missing)
            return
        if not self.speechModel.get("installed"):
            self._set_status("Download the speech model first.")
            return
        self._voice.stop_speaking()
        self._voice_stop = threading.Event()
        stop, model = self._voice_stop, self._speech_path()
        self._set_voice_state("listening")

        def work():
            try:
                self._heard.emit(self._voice.listen(model, stop), "")
            except (voice_core.VoiceError, OSError) as e:
                self._heard.emit("", str(e))

        threading.Thread(target=work, daemon=True).start()

    @Slot()
    def stopListening(self):
        """Stop recording and transcribe what was said."""
        if self._voice_state == "listening":
            self._voice_stop.set()
            self._set_voice_state("transcribing")

    def _on_heard(self, text, error):
        if self._voice_discard:
            self._voice_discard = False
            return
        self._set_voice_state("")
        if error:
            self._set_status(error)
        elif voice_core.is_stop_command(text):
            self.stop()  # spoken "stop ECHO": the Stop button, not a message
        elif text and self._pet_hold_turn(text):  # pet (E24): spoken "hold", not a message
            return
        elif text:
            self.transcribed.emit(text)
        else:
            self._set_status("ECHO did not hear anything.")

    @Slot(str)
    def readAloud(self, text):
        if self._voice is None:
            return
        try:
            self._voice.say(text)
        except voice_core.VoiceError as e:
            self._set_status(str(e))

    def _voice_answered(self, text):
        if self._voice is not None and self.readAnswersAloud:
            self.readAloud(text)

    @Slot()
    def voiceStop(self):
        if self._voice is None:
            return
        if self._voice_state:  # Stop while listening: what was said is thrown away
            self._voice_discard = True
            self._voice_stop.set()
            self._set_voice_state("")
            self._voice.abort()  # a transcription under way ends now, not up to 120 s later
        self._voice.stop_speaking()
    # --- end voice (E16) ---------------------------------------------------------------

    # --- vision (E17): photos and the webcam through the model's picture add-on -------------
    visionChanged = Signal()
    _pictured = Signal(object, str)  # att.Picture or None, error
    _addon_done = Signal(str)        # error ("" when installed)
    PICTURE_SIDE = 1024              # long side, in pixels, a photo is scaled down to
    KEPT_PICTURES = 8                # photos kept in memory for the chat's later turns

    _vision = False
    _vision_offer = ""
    _vision_downloading = False
    _vision_cancel = None
    _vision_progress = 0.0
    _camera = False

    def attach_vision(self, camera=None):
        """Turn on photos (main.py does; without it photos are refused as before)."""
        if camera is None:
            try:
                import PySide6.QtMultimedia  # noqa: F401  the webcam button needs it
                camera = True
            except ImportError:
                camera = False
        # The camera saves its shot in memory only: no XDG_RUNTIME_DIR, no camera.
        self._vision, self._camera = True, camera and paths.session_runtime_dir() is not None
        self._kept_pictures = {}  # message id -> [att.Picture], this session only, never saved
        self._pictured.connect(self._on_pictured)
        self._addon_done.connect(self._on_addon_done)
        self.visionChanged.emit()

    @Property(bool, notify=visionChanged)
    def visionAvailable(self):
        return self._vision

    @Property(bool, notify=visionChanged)
    def cameraAvailable(self):
        return self._camera

    @Property(str, notify=visionChanged)
    def visionOffer(self):
        """ "ECHO needs the picture add-on, 0.6 GB — download?" while it is missing ("" otherwise)."""
        return self._vision_offer

    @Property(bool, notify=visionChanged)
    def visionDownloading(self):
        return self._vision_downloading

    @Property(float, notify=visionChanged)
    def visionProgress(self):
        """0..1 of the picture add-on download."""
        return self._vision_progress

    def _vision_progress_update(self, done, total):
        fraction = (done / total) if total else 0.0
        if fraction - self._vision_progress >= 0.002 or done == total:  # ~500 updates per file
            self._vision_progress = fraction
            self.visionChanged.emit()

    @Property(str, constant=True)
    def cameraShotPath(self):
        """Where the camera saves a shot: the private runtime folder (memory, not disk)."""
        directory = paths.session_runtime_dir()
        if not self._camera or directory is None:
            return ""
        directory.mkdir(parents=True, exist_ok=True, mode=0o700)
        os.chmod(directory, 0o700)
        return str(directory / "camera-shot.jpg")

    @Slot()
    def cameraClosed(self):
        """The camera panel closed: a shot it saved and nobody attached is deleted."""
        directory = paths.session_runtime_dir()
        if directory is not None:
            (directory / "camera-shot.jpg").unlink(missing_ok=True)

    def _vision_picture(self, picture):
        """Worker thread: refuse without vision, else scale to PICTURE_SIDE and hand over."""
        if not self._vision:
            self._attached.emit("", "", f"{picture.name}: photos come in a later ECHO update. "
                                        f"{att.READS}", False)
            return
        try:
            self._pictured.emit(self._scaled(picture), "")
        except att.AttachmentError as e:
            self._pictured.emit(None, str(e))

    def _scaled(self, picture):
        from PySide6.QtCore import QBuffer, QIODevice
        from PySide6.QtGui import QImage
        image = QImage.fromData(picture.data)
        if image.isNull():
            raise att.AttachmentError(f"{picture.name} cannot be opened as a photo.")
        if max(image.width(), image.height()) <= self.PICTURE_SIDE:
            return picture
        image = image.scaled(self.PICTURE_SIDE, self.PICTURE_SIDE, Qt.KeepAspectRatio,
                             Qt.SmoothTransformation)
        buffer = QBuffer()
        buffer.open(QIODevice.WriteOnly)
        fmt = "PNG" if picture.mime == "image/png" else "JPEG"
        image.save(buffer, fmt, 90)
        return att.picture(picture.name, bytes(buffer.data()))

    def _on_pictured(self, picture, error):
        if error:
            self._set_status(error)
            return
        self._pending.append(picture)
        self.pendingAttachmentsChanged.emit()
        self._set_status("")
        self._vision_check_addon()

    def _vision_check_addon(self):
        model_id = self.library.active_id()
        if model_id is None or self.library.projector_installed(model_id):
            self._vision_offer = ""
        else:
            projector = self.library.catalogue.get(model_id).projector
            self._vision_offer = (
                "This model cannot look at photos: choose Gemma 4 in Models." if projector is None
                else f"ECHO needs the picture add-on, {size_text(projector.size)} — download?")
        self.visionChanged.emit()

    @Slot(str)
    def attachCameraShot(self, file_name):
        """The webcam's shot: read and deleted at once (before the panel closes), then the same
        path as a chosen photo."""
        path = QUrl(file_name).toLocalFile() if file_name.startswith("file:") else file_name
        expected = self.cameraShotPath
        if not expected or os.path.realpath(path) != os.path.realpath(expected):
            self._set_status("ECHO only takes the camera's own photo from there.")
            return  # never read or delete any other file QML hands over
        try:
            with open(path, "rb") as f:
                data = f.read(att.PICTURE_LIMIT + 1)
        except OSError as e:
            self._set_status(f"cannot read the camera photo: {e.strerror or e}")
            return
        finally:
            try:
                os.unlink(path)
            except OSError:
                pass

        def work():
            try:
                self._vision_picture(att.picture("Camera photo.jpg", data))
            except att.AttachmentError as e:
                self._pictured.emit(None, str(e))

        threading.Thread(target=work, daemon=True).start()

    @Slot()
    def downloadPictureAddon(self):
        model_id = self.library.active_id()
        if model_id is None or self._vision_downloading:
            return
        self._vision_downloading = True
        self._vision_progress = 0.0
        self._vision_cancel = threading.Event()
        self.visionChanged.emit()

        def work():
            error = ""
            try:
                self.library.download_projector(
                    model_id, cancelled=self._vision_cancel.is_set,
                    progress=lambda d, t: self._progress.emit(f"{model_id}:mmproj", d, t))
            except dl.DownloadCancelled:
                error = "paused"
            except (dl.DownloadError, ValueError) as e:
                error = str(e)
            except OSError as e:
                error = f"cannot save the picture add-on: {e.strerror or e}"
            self._addon_done.emit(error)

        threading.Thread(target=work, daemon=True).start()

    @Slot()
    def cancelPictureAddon(self):
        if self._vision_cancel is not None:
            self._vision_cancel.set()

    def _on_addon_done(self, error):
        self._vision_downloading = False
        self._vision_progress = 0.0
        self._set_status("" if error in ("", "paused") else error)
        self._vision_check_addon()

    def _vision_blocks_send(self, pending):
        if not any(isinstance(a, att.Picture) for a in pending):
            return False
        model_id = self.library.active_id()
        if model_id is not None and self.library.projector_installed(model_id):
            return False
        self._vision_check_addon()
        self._set_status("Download the picture add-on first, or remove the photo.")
        return True

    def _vision_keep(self, message_id, pending):
        pictures = [a for a in pending if isinstance(a, att.Picture)]
        if not pictures:
            return
        self._kept_pictures[message_id] = pictures
        # At most KEPT_PICTURES in memory: the oldest messages' go (the chat then notes them as
        # not kept); the message just sent keeps all of its own.
        while (len(self._kept_pictures) > 1
               and sum(map(len, self._kept_pictures.values())) > self.KEPT_PICTURES):
            del self._kept_pictures[next(iter(self._kept_pictures))]

    def _vision_attachments(self, found):
        """Stored attachments with this session's photos put back in place of their empty rows."""
        for message_id, pictures in getattr(self, "_kept_pictures", {}).items():
            if message_id in found:
                rest = [a for a in found[message_id] if a.text]
                found[message_id] = pictures + rest
        return found

    def _vision_mmproj(self, model_id, found):
        """The add-on path when the chat sent has photos (the engine restarts with it), else None."""
        if any(isinstance(a, att.Picture) for rows in found.values() for a in rows):
            return self.library.projector_path(model_id)
        return None
    # --- end vision (E17) ----------------------------------------------------------------

    # --- routines (E19): persistent reminders wrap the toolbox (echo_core/routines.py) ----
    def attach_routines(self, routines):
        """After attach_guardian: reminder intents go to routines, the rest to the toolbox."""
        self._toolbox = routines
    # --- end routines (E19) -------------------------------------------------------------

    # --- briefing (E20): Settings switch, time and calendar (echo_core/briefing.py) -------
    briefingChanged = Signal()
    _briefing = None

    def attach_briefing(self, briefing):
        self._briefing = briefing
        self.briefingChanged.emit()

    @Property("QVariantMap", notify=briefingChanged)
    def briefing(self):
        if self._briefing is None:
            return {"available": False, "paused": "", "enabled": False, "time": "08:00", "source": ""}
        return self._briefing.state()

    @Slot(bool, str, str, result=str)
    def saveBriefing(self, enabled, at, source):
        """source "": keep the saved calendar. Returns "" or what was wrong."""
        if self._briefing is None:
            return "The briefing is not available."
        error = self._briefing.save(enabled, at, source)
        self.briefingChanged.emit()
        return error
    # --- end briefing (E20) -------------------------------------------------------------

    # --- phone (E23): Settings shows the KDE Connect phone (echo_core/phone.py) -------------
    phoneChanged = Signal()
    _phoneStatus = Signal(str)  # from the refresh thread
    _phone = None
    _phone_status = ""

    def attach_phone(self, phone):
        """Texts and dialling run as Guardian tools (Toolbox); this is only the Settings line."""
        self._phone = phone
        self._phoneStatus.connect(self._on_phone_status)

    def _on_phone_status(self, text):
        self._phone_status = text
        self.phoneChanged.emit()

    @Property(str, notify=phoneChanged)
    def phoneStatus(self):
        return self._phone_status

    @Slot()
    def refreshPhone(self):
        """Ask kdeconnect-cli which phone is connected, off the UI thread (up to 10 s)."""
        if self._phone is None:
            return
        threading.Thread(target=lambda: self._phoneStatus.emit(self._phone.status()),
                         daemon=True).start()
    # --- end phone (E23) ----------------------------------------------------------------
    # --- screen (E21): a question about one window, through KDE's screenshot portal ---------
    screenHelpChanged = Signal()
    _screened = Signal(object, str, object)  # att.Picture/att.Extracted (None on error), error,
    #                                          and the request it answers: (cancel, conversation)
    _screen = None
    _screen_cancel = None
    _screen_question = ""

    def attach_screen(self, capture=None, window_text=None):
        """Turn on "Look at my screen" (main.py does). capture and window_text: echo_core.screen's,
        replaced in tests."""
        from echo_core import screen
        self._screen = (capture or screen.capture, window_text or screen.window_text)
        self._screened.connect(self._on_screened)
        self.screenHelpChanged.emit()

    @Property(str, notify=screenHelpChanged)
    def screenHelp(self):
        """ "off" (not available), "ready", or "looking" while KDE's dialog is open."""
        if self._screen is None:
            return "off"
        return "looking" if self._screen_cancel is not None else "ready"

    def _screen_turn(self, text):
        from echo_core import intents
        intent = intents.parse(text)
        if intent is None or intent.tool != "screen":
            return False
        if self._screen is None:
            self._set_status("Screen help is not available here.")
        else:
            self.askAboutScreen(text)
        return True

    @Slot(str)
    def askAboutScreen(self, question):
        """KDE asks the person to allow a screenshot (every time); the picture then goes with
        question (or with the next one when question is empty), like a photo."""
        if self._screen is None:
            return
        if self._screen_cancel is not None:
            self._set_status("Already waiting for your screenshot permission.")
            return
        model_id = self.library.active_id()
        see = (self._vision and model_id is not None
               and self.library.projector_installed(model_id))
        self._screen_question = question.strip()
        self._screen_cancel = cancel = threading.Event()
        request = (cancel, self._current)
        self.screenHelpChanged.emit()
        self._set_status("Waiting for you to allow the screenshot…")
        capture, window_text = self._screen

        def work():
            from echo_core import screen
            got, error = None, "Screen help did not work."
            try:
                shot = capture(cancelled=cancel.is_set)
                if see:
                    picture = self._scaled(att.Picture("Screen.png", att.picture_mime(shot.data)
                                                       or "image/png", shot.data))
                    got = att.picture("Screen.png", picture.data)
                elif shot.window is None:  # not exactly one window AT-SPI reads: no text
                    error = "ECHO needs the picture add-on to look at this screen."
                elif text := window_text(shot.window):
                    got = att.Extracted(f"Screen text: {shot.window.title or shot.window.app}",
                                        text)
                else:
                    error = "ECHO needs the picture add-on to look at this screen."
            except (screen.ScreenError, att.AttachmentError) as e:
                error = str(e)
            except Exception:  # noqa: BLE001  never leave screen help stuck on "looking"
                pass
            finally:
                self._screened.emit(got, "" if got is not None else error, request)

        threading.Thread(target=work, daemon=True).start()

    def _on_screened(self, got, error, request):
        self._screen_cancel = None
        self.screenHelpChanged.emit()
        question, self._screen_question = self._screen_question, ""
        cancel, conversation = request
        if got is not None and cancel.is_set():  # Stop after KDE's dialog: nothing goes
            self._set_status("Screen help cancelled: the screenshot was not used.")
            return
        if got is not None and conversation != self._current:  # New chat or another chat
            self._set_status("The screenshot was not used: the chat changed while it was taken.")
            return
        if got is None:
            self._set_status(error)
            if self._vision:
                self._vision_check_addon()  # offers the picture add-on when it is missing
            return
        self._pending.append(got)
        self.pendingAttachmentsChanged.emit()
        self._set_status("")
        if question and self._busy:
            self.askRequested.emit(question)  # kept in the composer, with the picture
        elif question:
            self.send(question)

    @Slot()
    def screenStop(self):
        if self._screen_cancel is not None:
            self._screen_cancel.set()
    # --- end screen (E21) ---------------------------------------------------------------
    # --- digest (E22): opt-in notification digest, in memory only (echo_core/notices.py) ----
    digestChanged = Signal()
    _noticesChanged = Signal()  # from the watcher's thread
    _notices = None
    _digest_names = ()
    _digest_question = None  # the digest question shown now (never saved); regenerate asks again

    def attach_digest(self, monitor, names=()):
        """monitor: notices.Monitor; it starts here when the Settings switch is on."""
        self._notices, self._digest_names = monitor, tuple(names)
        monitor.on_change = self._noticesChanged.emit
        self._noticesChanged.connect(self.digestChanged)
        if self.library.settings.get("notification_digest") is True:
            monitor.start()
        self.digestChanged.emit()

    @Property("QVariantMap", notify=digestChanged)
    def digest(self):
        import time
        from echo_core import notices
        counts, items = dict.fromkeys(notices.CLASSES, 0), []
        found = [] if self._notices is None else self._notices.notices()
        for n in reversed(found):  # newest first
            kind = notices.rule_classify(n, self._digest_names)
            counts[kind] += 1
            items.append({"app": n.app, "summary": n.summary, "body": "" if n.hidden else n.body,
                          "class": kind, "hidden": n.hidden,
                          "time": time.strftime("%H:%M", time.localtime(n.time))})
        return {"available": self._notices is not None,
                "enabled": self.library is not None and self.library.settings.get("notification_digest") is True,
                "running": self._notices is not None and self._notices.running,
                "error": "" if self._notices is None else self._notices.error,
                "counts": counts, "items": items}

    @Slot(bool)
    def setDigestEnabled(self, on):
        """The Settings switch: saved as a boolean only; off stops watching and forgets all."""
        if self._notices is None:
            return
        self.library.settings.set(notification_digest=bool(on))
        if on:
            self._notices.start()
        else:
            self._notices.stop()
        self.digestChanged.emit()

    @Slot()
    def clearNotices(self):
        if self._notices is not None:
            self._notices.clear()

    @Slot()
    def summariseNotices(self):
        """The Digest page's button: a new chat that asks for the digest."""
        if self._busy:
            return
        self.newChat()
        self.send("Summarise my notifications")

    def _digest_turn(self, text):
        """True when text asked for the digest and was answered here (send())."""
        from echo_core import intents
        if self._notices is None or not intents.digest_request(text):
            return False
        model_id = self.library.active_id()
        if model_id is None and self._digest_needs_model():
            self._set_status("Download a model first: open Models.")
            return True
        self._digest_question = text  # shown in the chat, never written to the history: the
        self._messages.append("user", text)  # answer holds notification text
        self._digest_reply(model_id)
        return True

    def _digest_needs_model(self):
        return self._notices.running and any(not n.hidden for n in self._notices.notices())

    def _digest_reply(self, model_id):
        """The answer: a note without the model, or the model's digest of the visible notices.
        Neither the question nor the answer is saved: the notices never reach the history."""
        from echo_core import notices
        found = self._notices.notices()
        if not self._notices.running:
            self._messages.append("assistant", "The notification digest is off. Turn it on in Settings › "
                                  "Notification digest; ECHO then keeps new notifications in memory only.")
        elif not self._digest_needs_model():
            hidden = len(found)
            self._messages.append("assistant", "Nothing new since ECHO started watching." if not hidden else
                                  f"Only {hidden} notification(s) with a code or password, hidden.")
        else:
            opts = options.load(self.library.settings)
            context = notices.digest_messages(found, self._digest_names)
            self._sources = ""
            self._assistant_id = None
            self._messages.append("assistant", "", pending=True)
            self._set_busy(True)
            self._set_status("" if self.engine.running else "Waking ECHO up…")
            threading.Thread(target=self._answer, daemon=True,
                             args=(self.library.path(model_id), context, opts.temperature)).start()
    # --- end digest (E22) ---------------------------------------------------------------
    # --- pet (E24): the companion on the desktop (echo_core/pet.py, aevora-echo-pet) ---------
    # ECHO's mood goes to the companion over pet.sock (state names only, never text), from one
    # worker thread, in order, so a companion slow to answer never holds up the window. The kill
    # switch (stop) leaves the companion alone: only "hold", Settings and quitting change it.
    petChanged = Signal()
    _petLaunch = Signal()  # from the worker: "show" found no companion running

    _pet_path = None   # settings.json; None until attach_pet
    _pet_saved = None  # pet_core.PetSettings, as last read or written
    _pet_mood = None   # the last mood sent (None: send the next one, whatever it is)
    _pet_queue = None

    def attach_pet(self, settings_path, directory=None, autostart=None, push=pet_core.push, start=None):
        """Turn on the companion's settings and mood mirroring (main.py does). autostart: the
        login entry's path (None: the person's own); push and start are replaced in tests."""
        self._pet_path, self._pet_dir, self._pet_autostart = settings_path, directory, autostart
        self._pet_push, self._pet_start = push, start or self._pet_start_process
        self._pet_saved = pet_core.load(settings_path, directory)
        self._pet_names = pet_core.companions(directory)
        self._petLaunch.connect(self._pet_relaunch)
        self.busyChanged.connect(self._pet_mood_changed)
        self.voiceChanged.connect(self._pet_mood_changed)
        self._piece.connect(self._pet_mood_changed)  # after extend_last: the answer has begun
        self.petChanged.emit()

    @Property("QVariantMap", notify=petChanged)
    def pet(self):
        if self._pet_saved is None:
            return {"available": False, "enabled": False, "held": False, "companion": "", "companions": [],
                    "walk": True, "size": 100, "sizes": list(pet_core.SIZES)}
        directory = self._pet_dir or pet_core.companions_dir()
        return {"available": True, "enabled": self._pet_saved.enabled, "held": self._pet_saved.held,
                "companion": self._pet_saved.companion, "walk": self._pet_saved.walk,
                "size": self._pet_saved.size, "sizes": list(pet_core.SIZES),
                "companions": [{"name": n, "label": pet_core.label(n),
                                "url": QUrl.fromLocalFile(str(directory / f"{n}.png")).toString()}
                               for n in self._pet_names]}

    def _pet_update(self, **changes):
        """Save the changes; False (the reason in the status line) when they cannot be."""
        try:
            self._pet_saved = pet_core.update(self._pet_path, self._pet_dir, **changes)
        except (OSError, ValueError) as e:
            self._set_status(f"Cannot save the companion setting: {e}")
            return False
        finally:
            self.petChanged.emit()
        return True

    def _pet_start_process(self):
        command = pet_core.launch_command()
        QProcess.startDetached(command[0], command[1:])

    def _pet_relaunch(self):
        """"show" found no companion: start one, and tell it the mood once it is up."""
        self._pet_mood = None
        self._pet_start()
        self._pet_send("show", retry=True)  # a held one that was in fact running shows too
        self._pet_mood_changed()

    def _pet_send(self, state, launch_if_missing=False, retry=False):
        """Send STATE to the companion from the worker thread, after anything sent before.
        RETRY: it was only just started, so keep trying for a few seconds until it listens."""
        if self._pet_queue is None:
            self._pet_queue = queue.Queue()
            threading.Thread(target=self._pet_worker, daemon=True).start()
        self._pet_queue.put((state, launch_if_missing, retry))

    _pet_closing = False
    _PET_RETRIES, _PET_RETRY_PAUSE = 10, 0.3

    def _pet_worker(self):
        while True:
            state, launch_if_missing, retry = self._pet_queue.get()
            try:
                sent = self._pet_push(state)
                for _ in range(self._PET_RETRIES if retry else 0):
                    if sent or self._pet_closing or not self._pet_saved.enabled:
                        break
                    time.sleep(self._PET_RETRY_PAUSE)
                    sent = self._pet_push(state)
                if not sent and launch_if_missing:
                    self._petLaunch.emit()  # started on the UI thread
            finally:
                self._pet_queue.task_done()

    def _pet_drain(self, seconds):
        """Wait for what is queued to go out, for at most SECONDS."""
        deadline = time.monotonic() + seconds
        while self._pet_queue.unfinished_tasks and time.monotonic() < deadline:
            time.sleep(0.01)

    def _pet_current_mood(self):
        if self._voice_state in ("listening", "transcribing"):
            return "listening"
        if self._busy:
            return "speaking" if self._messages.last_text() else "thinking"
        return "idle"

    def _pet_mood_changed(self, *_):
        if self._pet_saved is None or not self._pet_saved.enabled:
            return
        mood = self._pet_current_mood()
        if mood != self._pet_mood:
            self._pet_mood = mood
            self._pet_send(mood)

    def _pet_hold_turn(self, text):
        """True when TEXT is "hold" (typed or spoken) and the companion is on: it hides."""
        if self._pet_saved is None or not self._pet_saved.enabled or not pet_core.is_hold_command(text):
            return False
        self.holdPet()
        if self._pet_saved.held:
            self._set_status("Your companion is hidden. Show it again in Settings.")
        return True

    @Slot(bool)
    def setPetEnabled(self, on):
        if self._pet_saved is None:
            return
        if on:
            if not self._pet_update(enabled=True, held=False):
                return
            try:
                pet_core.write_autostart(self._pet_autostart)
            except OSError as e:
                self._set_status(f"The companion will not start at login: {e}")
            self._pet_mood = None
            self._pet_start()
            self._pet_send("show", retry=True)  # one already running (held) shows again
        else:
            self._pet_update(enabled=False)
            try:
                pet_core.remove_autostart(self._pet_autostart)
            except OSError as e:
                self._set_status(f"Cannot take the companion out of login: {e}")
            self._pet_send("quit")

    @Slot(str)
    def choosePetCompanion(self, name):
        if self._pet_saved is not None and self._pet_update(companion=name) and self._pet_saved.enabled:
            self._pet_send("refresh")

    @Slot(bool)
    def setPetWalk(self, on):
        """Walk around (on) or stay put."""
        if self._pet_saved is not None and self._pet_update(walk=on) and self._pet_saved.enabled:
            self._pet_send("refresh")

    @Slot(int)
    def setPetSize(self, percent):
        if self._pet_saved is not None and self._pet_update(size=percent) and self._pet_saved.enabled:
            self._pet_send("refresh")

    @Slot()
    def showPet(self):
        if self._pet_saved is not None and self._pet_saved.enabled:
            self._pet_update(held=False)
            self._pet_send("show", launch_if_missing=True)

    @Slot()
    def holdPet(self):
        if self._pet_saved is not None and self._pet_saved.enabled:
            self._pet_update(held=True)
            self._pet_send("hold")  # even when it could not be saved: it hides for now

    @Slot()
    def refreshPet(self):
        """Read the settings again (the companion saves Hold and its own choice there too)."""
        if self._pet_saved is not None:
            self._pet_saved = pet_core.load(self._pet_path, self._pet_dir)
            self.petChanged.emit()
    # --- end pet (E24) ------------------------------------------------------------------

    # --- cloud (E25): providers, the review card, Settings (echo_core/cloud.py) -----------
    cloudChanged = Signal()
    _cloudDone = Signal(str, int, bool, str)  # card id, chat id, ok, text
    _cloud = None

    def attach_cloud(self, cloud):
        """After attach_guardian: cards and grants are Guardian's."""
        self._cloud = cloud
        self._cloudDone.connect(self._on_cloud_done)
        self.cloudChanged.emit()

    @Property("QVariantMap", notify=cloudChanged)
    def cloud(self):
        if self._cloud is None:
            return {"available": False, "paused": "", "cap": 0, "spent": 0, "ready": [],
                    "providers": []}
        return self._cloud.state()

    def _cloud_setting(self, change):
        from echo_core.keys import LockedError
        try:
            change()
        except ValueError as e:
            return str(e)
        except LockedError as e:
            return f"The wallet refused, nothing was saved: {e}"
        finally:
            self.cloudChanged.emit()
        return ""

    @Slot(str, bool, result=str)
    def setCloudEnabled(self, provider_id, on):
        return self._cloud_setting(lambda: self._cloud.set_enabled(provider_id, on))

    @Slot(str, str, result=str)
    def setCloudModel(self, provider_id, model):
        return self._cloud_setting(lambda: self._cloud.set_model(provider_id, model))

    @Slot(str, str, result=str)
    def saveCloudKey(self, provider_id, key):
        return self._cloud_setting(lambda: self._cloud.save_key(provider_id, key))

    @Slot(str, result=str)
    def forgetCloudKey(self, provider_id):
        return self._cloud_setting(lambda: self._cloud.forget_key(provider_id))

    @Slot(float, result=str)
    def setCloudCap(self, usd):
        return self._cloud_setting(lambda: self._cloud.set_cap(usd))

    @Slot(str, bool, result=str)
    def cloudSuggestion(self, text, busy):
        """The provider name for "Ask <provider> instead?", or "": an offer, never a send."""
        from echo_core import cloud as cloud_core
        if self._cloud is None or self._guardian is None:
            return ""
        ready = self._cloud.ready()
        absent = self.library.active_id() is None
        if not ready or not cloud_core.worth_suggesting(text, busy, absent):
            return ""
        return cloud_core.BY_ID[ready[0]].name

    @Slot(str, result=str)
    def askCloud(self, text):
        """A review card for sending text to the first ready provider; "" or what was wrong."""
        from echo_core import cloud as cloud_core
        from echo_core.guardian import Decision
        text = text.strip()
        if self._cloud is None or self._guardian is None or not self._cloud.ready():
            return "Turn on a cloud provider and save its key in Settings first."
        provider_id = self._cloud.ready()[0]
        try:
            plan = self._cloud.plan(provider_id, text)
        except cloud_core.CloudRefused as e:
            return str(e)
        verdict = self._guardian.evaluate(plan)
        self.guardianChanged.emit()
        if verdict.decision is Decision.BLOCK:
            return f"Guardian blocked this: {verdict.reason}"
        self._ensure_chat(text)
        message_id = self.history.add_message(self._current, "user", text)
        self._messages.append("user", text, message_id=message_id)
        self.conversationsChanged.emit()
        card_id = uuid.uuid4().hex
        self._cards[card_id] = (plan, verdict, self._current)  # Approve/Reject as any card
        most = cloud_core.estimate(provider_id, text)
        self._messages.append_card({
            "id": card_id, "summary": plan.summary, "tier": plan.tier, "tool": plan.tool,
            "state": "pending", "result": "",
            "cloud": {"provider": cloud_core.BY_ID[provider_id].name, "model": plan.args["model"],
                      "text": text, "estimate": f"${most:.4f}"}})
        return ""

    def _cloud_run(self, card_id, chat, plan, grant):
        from echo_core import cloud as cloud_core
        from echo_core.guardian import GrantRefused
        name = cloud_core.BY_ID[plan.args["provider"]].name

        def work():
            try:
                answer, usd = self._cloud.execute(plan, grant)
                self._cloudDone.emit(card_id, chat, True, f"{answer.text}\n\n— answered by {name} "
                                     f"({plan.args['model']}), about ${usd:.4f}")
            except GrantRefused as e:
                self._cloudDone.emit(card_id, chat, False, f"Guardian refused: {e}")
            except cloud_core.CloudRefused as e:
                self._cloudDone.emit(card_id, chat, False, f"Not sent to {name}: {e}")
            except cloud_core.CloudError as e:
                self._cloudDone.emit(card_id, chat, False, f"{name} did not answer: {e}")
            except Exception:  # never the exception's text: it could hold part of the key
                self._cloudDone.emit(card_id, chat, False, f"Something went wrong on this computer "
                                     f"while asking {name}. Check this month's spending in "
                                     "Settings before asking again.")

        threading.Thread(target=work, daemon=True).start()

    def _on_cloud_done(self, card_id, chat, ok, text):
        self._messages.update_card(card_id, state="done" if ok else "failed",
                                   result="Sent." if ok else text)
        self.history.add_message(chat, "assistant", text)
        if ok and chat == self._current:  # a refusal is already on the card
            self._messages.append("assistant", text)
        self.conversationsChanged.emit()
        self.guardianChanged.emit()
        self.cloudChanged.emit()  # this month's spend
    # --- end cloud (E25) ----------------------------------------------------------------

    # --- model licences (E26): a licence accepted once before the first download ------------
    # LibraryPage shows the licence dialog for a row with requiresAcceptance and not
    # licenceAccepted; ModelLibrary.download refuses until acceptLicence has recorded it.
    @Slot(str)
    def acceptLicence(self, model_id):
        try:
            self.library.accept_licence(model_id)
        except (KeyError, OSError) as e:
            self._set_status(f"cannot save the licence acceptance: {e}")
            return
        self.modelsChanged.emit()
    # --- end model licences (E26) -------------------------------------------------------


    def shutdown(self):
        for cancel in self._cancel_by_id.values():
            cancel.set()
        if self._voice is not None:  # voice (E16)
            if self._voice_stop is not None:
                self._voice_stop.set()
            if self._voice_download is not None:
                self._voice_download.set()
            self._voice.abort()  # the mic and a transcription stop now, the recording is deleted
            self._voice.stop_speaking()
        if self._vision_cancel is not None:  # vision (E17): the picture add-on download
            self._vision_cancel.set()
        if self._screen_cancel is not None:  # screen (E21): withdraw a waiting request
            self._screen_cancel.set()
        if self._notices is not None:  # digest (E22): stop watching, forget every notice
            self._notices.stop()
        self.engine.stop()
        self.history.close()
        if self.memory is not None:  # memory (E12)
            self.memory.close()
        if self._pet_saved is not None and self._pet_saved.enabled:  # pet (E24): ECHO is gone
            self._pet_closing = True  # no more retries; older moods go out, then "idle"
            self._pet_send("idle")
            self._pet_drain(1.0)
