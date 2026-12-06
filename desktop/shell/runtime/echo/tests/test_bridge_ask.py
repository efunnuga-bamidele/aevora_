"""The window's side of --ask: a new chat with the question in the composer (needs PySide6)."""
import contextlib
import io
import unittest

try:
    from PySide6.QtCore import QCoreApplication
except ImportError:  # the CI runner has no PySide6; the image build imports the bridge
    QCoreApplication = None

from echo_core.history import HistoryStore


@unittest.skipIf(QCoreApplication is None, "PySide6 not installed")
class BridgeAskTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QCoreApplication.instance() or QCoreApplication([])

    def setUp(self):
        from echo_ui.bridge import EchoBridge
        self.history = HistoryStore(":memory:")
        self.addCleanup(self.history.close)
        chat = self.history.create_conversation("Earlier")
        self.history.add_message(chat, "user", "old question")
        self.bridge = EchoBridge(library=None, engine=None, history=self.history)
        self.seen = []
        self.bridge.askRequested.connect(self.seen.append)

    def test_a_question_opens_a_new_chat_with_it_in_the_composer(self):
        self.assertNotEqual(self.bridge.currentConversation, -1)  # the latest chat was open
        self.bridge.ask("why does the burner trip?")
        self.assertEqual(self.seen, ["why does the burner trip?"])
        self.assertEqual(self.bridge.currentConversation, -1)
        self.assertEqual(self.bridge.messages.rowCount(), 0)
        self.assertEqual(len(self.history.conversations()), 1)  # nothing sent or saved

    def test_opening_again_without_a_question_keeps_the_chat(self):
        before = self.bridge.currentConversation
        self.bridge.ask("")
        self.assertEqual(self.seen, [""])
        self.assertEqual(self.bridge.currentConversation, before)

    def test_bad_arguments_stop_before_any_window(self):
        from echo_ui import main
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            self.assertEqual(main.main(["--platform", "offscreen"]), 2)
        self.assertIn("--ask TEXT", err.getvalue())


if __name__ == "__main__":
    unittest.main()
