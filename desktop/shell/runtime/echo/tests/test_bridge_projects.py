"""The window's projects, attachments, regenerate and rename (needs PySide6)."""
import os
import tempfile
import threading
import time
import unittest
from pathlib import Path

try:
    from PySide6.QtCore import QCoreApplication
except ImportError:  # the CI runner has no PySide6; the image build imports the bridge
    QCoreApplication = None

from echo_core.history import HistoryStore
from echo_core.library import Settings


class FakeEngine:
    running, context, threads = True, 4096, 4

    def __init__(self):
        self.asked = []
        self.answers = iter(["first answer", "second answer"])

    def start(self, path):
        pass

    def stream_chat(self, messages, temperature=None):
        self.asked.append((messages, temperature))
        yield next(self.answers)

    def stop(self):
        pass


class FakeLibrary:
    def __init__(self, settings):
        self.settings = settings

    def active_id(self):
        return "m"

    def path(self, model_id):
        return "/models/m.gguf"


@unittest.skipIf(QCoreApplication is None, "PySide6 not installed")
class BridgeProjectsTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QCoreApplication.instance() or QCoreApplication([])

    def setUp(self):
        from echo_ui.bridge import EchoBridge
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        self.history = HistoryStore(":memory:")
        self.addCleanup(self.history.close)
        self.engine = FakeEngine()
        settings = Settings(self.dir / "settings.json")
        settings.set(engine={"context": 4096, "threads": 0, "temperature": 0.3})
        self.bridge = EchoBridge(library=FakeLibrary(settings), engine=self.engine, history=self.history)

    def wait(self, condition):
        deadline = time.monotonic() + 5
        while not condition() and time.monotonic() < deadline:
            self.app.processEvents()
            time.sleep(0.01)
        self.assertTrue(condition())

    def test_project_instructions_and_attachment_reach_the_model(self):
        project = self.bridge.createProject("Home")
        self.bridge.setProjectInstructions(project, "Answer in British English.")
        notes = self.dir / "notes.md"
        notes.write_text("# Boiler\nService due in May.")
        self.bridge.attach(notes.as_uri())
        self.wait(lambda: self.bridge.pendingAttachments)
        self.bridge.send("When is the service?")
        self.wait(lambda: not self.bridge.busy)
        messages, temperature = self.engine.asked[0]
        self.assertEqual(temperature, 0.3)
        self.assertTrue(messages[0]["content"].startswith("Answer in British English."))
        self.assertIn('<<DATA source="notes.md">>\n# Boiler', messages[1]["content"])
        self.assertTrue(messages[1]["content"].endswith("When is the service?"))
        [chat] = self.bridge.conversations
        self.assertEqual(chat["projectId"], project)
        self.assertEqual(self.bridge.pendingAttachments, [])
        model = self.bridge.messages
        self.assertEqual(model.data(model.index(0), model.ATTACHMENTS), ["notes.md"])

    def test_refused_attachment_shows_why(self):
        photo = self.dir / "cat.jpg"  # without attach_vision (E17) photos are still refused
        photo.write_bytes(b"\xff\xd8\xff\xe0")
        self.bridge.attach(str(photo))
        self.wait(lambda: "later ECHO update" in self.bridge.status)
        self.assertEqual(self.bridge.pendingAttachments, [])

    def test_regenerate_replaces_the_last_answer_and_rename_sticks(self):
        self.bridge.send("Why does the burner trip?")
        self.wait(lambda: not self.bridge.busy)
        self.bridge.regenerate()
        self.wait(lambda: not self.bridge.busy)
        chat = self.bridge.currentConversation
        self.assertEqual([(m.role, m.text) for m in self.history.messages(chat)],
                         [("user", "Why does the burner trip?"), ("assistant", "second answer")])
        self.assertEqual(self.bridge.messages.rowCount(), 2)
        self.assertEqual(self.engine.asked[1][0][-1]["role"], "user")  # the old answer was not sent
        self.bridge.renameChat(chat, "Burner")
        self.bridge.pinChat(chat, True)
        self.assertEqual(self.bridge.conversations[0]["title"], "Burner")
        self.assertTrue(self.bridge.conversations[0]["pinned"])


    def test_memory_instructions_and_attachment_all_reach_the_model_and_regenerate_keeps_memory(self):
        from echo_core import keys as keyring, memory
        store = memory.MemoryStore(self.dir / "memory.db", keyring.load(keyring.StaticKeyProvider(bytes(32))))
        self.addCleanup(store.close)
        store.add_note("Zephyrine services the boiler every May")
        self.bridge.attach_memory(store)
        project = self.bridge.createProject("Home")
        self.bridge.setProjectInstructions(project, "Answer in British English.")
        notes = self.dir / "notes.md"
        notes.write_text("# Boiler\nPressure 1.5 bar.")
        self.bridge.attach(notes.as_uri())
        self.wait(lambda: self.bridge.pendingAttachments)
        self.bridge.send("When is the boiler serviced?")
        self.wait(lambda: not self.bridge.busy)
        self.bridge.regenerate()
        self.wait(lambda: not self.bridge.busy)
        for messages, _ in self.engine.asked:  # the first answer and the regenerated one
            system = messages[0]
            self.assertEqual(system["role"], "system")
            self.assertTrue(system["content"].startswith("Answer in British English."))
            self.assertIn("<<<DATA\n[1] (note:", system["content"])
            self.assertIn("Zephyrine services the boiler every May", system["content"])
            self.assertEqual([m["role"] for m in messages].count("system"), 1)
            self.assertIn('<<DATA source="notes.md">>\n# Boiler', messages[1]["content"])
        answer = self.history.messages(self.bridge.currentConversation)[-1]
        self.assertEqual(answer.text.split("\n\n")[0], "second answer")
        self.assertIn("Where this came from:\n[1] Note:", answer.text)


    # --- E11 Guardian in the merged send flow ------------------------------------------
    def attach_guardian(self):
        from echo_core.guardian import AuditLog, Guardian
        from echo_core.tools import Toolbox

        def no_commands(*args, **kwargs):
            raise AssertionError("the calculator runs no command")
        self.guardian = Guardian(AuditLog(":memory:"))
        self.bridge.attach_guardian(self.guardian, Toolbox(self.guardian, run=no_commands, dirs=[]))

    def test_tool_request_in_a_project_is_answered_by_the_tool_and_questions_still_reach_the_model(self):
        from echo_core import keys as keyring, memory
        store = memory.MemoryStore(self.dir / "memory.db", keyring.load(keyring.StaticKeyProvider(bytes(32))))
        self.addCleanup(store.close)
        store.add_note("Zephyrine services the boiler every May")
        self.bridge.attach_memory(store)
        self.attach_guardian()
        project = self.bridge.createProject("Home")
        self.bridge.setProjectInstructions(project, "Answer in British English.")
        self.bridge.send("What is 2+2?")
        chat = self.bridge.currentConversation
        self.wait(lambda: len(self.history.messages(chat)) == 2)
        self.assertEqual([(m.role, m.text) for m in self.history.messages(chat)],
                         [("user", "What is 2+2?"), ("assistant", "2+2 = 4")])
        self.assertEqual(self.engine.asked, [])  # the tool answered, not the model
        self.assertEqual(self.bridge.conversations[0]["projectId"], project)
        self.bridge.send("When is the boiler serviced?")
        self.wait(lambda: not self.bridge.busy and self.engine.asked)
        [(messages, _)] = self.engine.asked
        self.assertEqual([m["role"] for m in messages].count("system"), 1)
        self.assertTrue(messages[0]["content"].startswith("Answer in British English."))
        self.assertIn("Zephyrine services the boiler every May", messages[0]["content"])
        self.assertEqual(messages[-1], {"role": "user", "content": "When is the boiler serviced?"})
        self.assertEqual(self.bridge.currentConversation, chat)

    def test_regenerating_a_tool_answer_needs_a_fresh_grant_and_skips_the_model(self):
        self.attach_guardian()
        self.bridge.send("What is 2+2?")
        chat = self.bridge.currentConversation
        self.wait(lambda: len(self.history.messages(chat)) == 2)
        self.bridge.regenerate()
        self.wait(lambda: len(self.history.messages(chat)) == 2
                  and self.history.messages(chat)[-1].role == "assistant")
        self.assertEqual([(m.role, m.text) for m in self.history.messages(chat)],
                         [("user", "What is 2+2?"), ("assistant", "2+2 = 4")])
        self.assertEqual(self.engine.asked, [])
        self.assertEqual([r["event"] for r in self.guardian.recent(10)].count("allow"), 2)


    # --- vision (E17) ---------------------------------------------------------------------
    def test_photo_is_scaled_sent_as_a_data_uri_with_the_add_on_and_not_saved(self):
        import base64
        from PySide6.QtGui import QImage
        from echo_core import attachments as att
        addon = self.dir / "mmproj-m.gguf"
        self.bridge.library.projector_installed = lambda m: addon.exists()
        self.bridge.library.projector_path = lambda m: addon
        self.bridge.library.catalogue = type("C", (), {"get": lambda _, m: type(
            "E", (), {"projector": type("P", (), {"size": 559874848})()})()})()
        self.bridge.attach_vision(camera=False)
        self.engine.start = lambda path, mmproj=None: self.engine.started.append(mmproj)
        self.engine.started = []
        big = QImage(3000, 1500, QImage.Format_RGB32)
        big.fill(0x336699)
        photo = self.dir / "wall.jpg"
        big.save(str(photo), "JPEG")
        self.bridge.attach(str(photo))
        self.wait(lambda: self.bridge.pendingAttachments)
        self.assertEqual(self.bridge.visionOffer, "ECHO needs the picture add-on, 560 MB — download?")
        self.bridge.send("What colour is the wall?")
        self.assertIn("picture add-on first", self.bridge.status)
        self.assertEqual(self.engine.asked, [])
        self.assertEqual(self.history.conversations(), [])  # no empty chat left behind
        addon.write_bytes(b"x")
        self.bridge.send("What colour is the wall?")
        self.wait(lambda: not self.bridge.busy)
        self.assertEqual(self.engine.started, [addon])
        text, image = self.engine.asked[0][0][-1]["content"]
        self.assertEqual(text, {"type": "text", "text": "What colour is the wall?"})
        url = image["image_url"]["url"]
        self.assertTrue(url.startswith("data:image/jpeg;base64,"))
        sent = QImage.fromData(base64.b64decode(url.split(",", 1)[1]))
        self.assertEqual((sent.width(), sent.height()), (1024, 512))
        [stored] = self.history.attachments(self.bridge.currentConversation).values()
        self.assertEqual([(a.name, a.text) for a in stored], [("wall.jpg", "")])  # name only
        big_file = self.dir / "huge.png"
        big_file.write_bytes(b"\x89PNG\r\n\x1a\n" + b"\0" * att.PICTURE_LIMIT)
        self.bridge.attach(str(big_file))
        self.wait(lambda: "larger than 8 MB" in self.bridge.status)

    def test_camera_shot_becomes_a_photo_attachment_and_the_file_is_deleted(self):
        from PySide6.QtGui import QImage
        self.bridge.library.projector_installed = lambda m: True
        from unittest import mock
        env = mock.patch.dict(os.environ, {"XDG_RUNTIME_DIR": str(self.dir)})
        env.start()
        self.addCleanup(env.stop)
        self.bridge.attach_vision(camera=True)
        self.assertTrue(self.bridge.cameraAvailable)
        small = QImage(40, 30, QImage.Format_RGB32)
        small.fill(0x336699)
        other = self.dir / "not-the-camera.jpg"
        small.save(str(other), "JPEG")
        self.bridge.attachCameraShot(str(other))  # any other file: refused, left alone
        self.assertTrue(other.exists())
        self.assertEqual(self.bridge.pendingAttachments, [])
        shot = Path(self.bridge.cameraShotPath)
        small.save(str(shot), "JPEG")
        self.bridge.attachCameraShot(str(shot))
        self.wait(lambda: self.bridge.pendingAttachments)
        self.assertEqual([(a["name"], a["picture"]) for a in self.bridge.pendingAttachments],
                         [("Camera photo.jpg", True)])
        self.wait(lambda: not shot.exists())

    def test_picture_add_on_download_shows_progress(self):
        self.bridge.attach_vision(camera=False)
        self.bridge.library.projector_installed = lambda m: False
        self.bridge.library.catalogue = type("C", (), {"get": lambda _, m: type(
            "E", (), {"projector": type("P", (), {"size": 1000})()})()})()
        seen = []
        self.bridge.visionChanged.connect(
            lambda: seen.append((self.bridge.visionDownloading, self.bridge.visionProgress)))
        release = threading.Event()

        def fake_download(model_id, cancelled=None, progress=None):
            progress(250, 1000)
            release.wait(5)

        self.bridge.library.download_projector = fake_download
        self.bridge.downloadPictureAddon()
        self.assertTrue(self.bridge.visionDownloading)
        self.wait(lambda: (True, 0.25) in seen)
        release.set()
        self.wait(lambda: not self.bridge.visionDownloading)
        self.assertEqual(self.bridge.visionProgress, 0.0)  # reset when it is done


if __name__ == "__main__":
    unittest.main()
