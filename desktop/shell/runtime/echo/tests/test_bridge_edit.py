"""Editing one of the person's sent messages and sending it again (needs PySide6)."""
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
        self.gate = threading.Event()
        self.gate.set()

    def start(self, path):
        pass

    def stream_chat(self, messages, temperature=None):
        self.asked.append(messages)
        self.gate.wait(5)
        yield f"answer {len(self.asked)}"

    def cancel(self):
        pass


class FakeLibrary:
    def __init__(self, settings):
        self.settings = settings

    def active_id(self):
        return "m"

    def path(self, model_id):
        return "/models/m.gguf"


@unittest.skipIf(QCoreApplication is None, "PySide6 not installed")
class BridgeEditTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QCoreApplication.instance() or QCoreApplication([])

    def setUp(self):
        from echo_ui.bridge import EchoBridge
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.history = HistoryStore(":memory:")
        self.addCleanup(self.history.close)
        self.engine = FakeEngine()
        self.addCleanup(self.engine.gate.set)
        settings = Settings(Path(tmp.name) / "settings.json")
        self.bridge = EchoBridge(library=FakeLibrary(settings), engine=self.engine, history=self.history)

    def wait(self, condition):
        deadline = time.monotonic() + 5
        while not condition() and time.monotonic() < deadline:
            self.app.processEvents()
            time.sleep(0.01)
        self.assertTrue(condition())

    def ask(self, *questions):
        for question in questions:
            self.bridge.send(question)
            self.wait(lambda: not self.bridge.busy)
        return self.bridge.currentConversation

    def stored(self, chat):
        return [(m.role, m.text) for m in self.history.messages(chat)]

    def rows(self):
        model = self.bridge.messages
        return [(model.data(model.index(i), model.ROLE), model.data(model.index(i), model.TEXT))
                for i in range(model.rowCount())]

    def test_editing_the_second_question_drops_it_and_later_turns_and_sends_the_new_text(self):
        chat = self.ask("first?", "second?", "third?")
        self.assertTrue(self.bridge.editAndResend(2, "  second, changed?  "))
        self.wait(lambda: not self.bridge.busy)
        expected = [("user", "first?"), ("assistant", "answer 1"),
                    ("user", "second, changed?"), ("assistant", "answer 4")]
        self.assertEqual(self.stored(chat), expected)
        self.assertEqual(self.rows(), expected)
        self.assertEqual(self.bridge.currentConversation, chat)
        sent = self.engine.asked[-1]
        self.assertEqual(sent[-1], {"role": "user", "content": "second, changed?"})
        said = " ".join(m["content"] for m in sent)
        for gone in ("second?", "third?", "answer 2", "answer 3"):
            self.assertNotIn(gone, said)
        # The rows still map to the stored messages: editing the new question works too.
        self.assertTrue(self.bridge.editAndResend(2, "again?"))
        self.wait(lambda: not self.bridge.busy)
        self.assertEqual(self.stored(chat)[2:], [("user", "again?"), ("assistant", "answer 5")])

    def test_editing_while_echo_answers_is_refused(self):
        chat = self.ask("first?")
        self.engine.gate.clear()
        self.bridge.send("second?")
        self.assertTrue(self.bridge.busy)
        self.assertFalse(self.bridge.editAndResend(0, "changed?"))
        self.assertIn("Wait for ECHO", self.bridge.status)
        self.engine.gate.set()
        self.wait(lambda: not self.bridge.busy)
        self.assertEqual([t for _, t in self.stored(chat)],
                         ["first?", "answer 1", "second?", "answer 2"])
        self.assertEqual(len(self.engine.asked), 2)

    def test_an_answer_or_an_empty_edit_is_refused(self):
        chat = self.ask("first?")
        before = self.stored(chat)
        self.assertFalse(self.bridge.editAndResend(1, "not mine"))
        self.assertIn("Only your own messages", self.bridge.status)
        self.assertFalse(self.bridge.editAndResend(0, "   "))
        self.assertFalse(self.bridge.editAndResend(7, "no such row"))
        self.assertEqual(self.stored(chat), before)
        self.assertEqual(self.bridge.messages.rowCount(), 2)
        self.assertEqual(len(self.engine.asked), 1)


if __name__ == "__main__":
    unittest.main()
