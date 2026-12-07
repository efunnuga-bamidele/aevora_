"""Chat history store (SQLite, codec seam for sealing later)."""
import sqlite3
import tempfile
import unittest
from pathlib import Path

from echo_core.history import HistoryStore, PlainCodec


class Rot13Codec(PlainCodec):
    name = "rot13"

    def seal(self, text):
        import codecs
        return codecs.encode(text, "rot13").encode()

    def open(self, blob):
        import codecs
        return codecs.decode(bytes(blob).decode(), "rot13")


class HistoryTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.path = Path(tmp.name, "echo", "chats.db")
        self.t = [100.0]
        self.store = HistoryStore(self.path, clock=lambda: self.t[0])
        self.addCleanup(self.store.close)

    def tick(self):
        self.t[0] += 1
        return self.t[0]

    def test_conversations_newest_first_and_messages_in_order(self):
        a = self.store.create_conversation("Boiler question")
        self.tick()
        b = self.store.create_conversation()
        self.tick()
        self.store.add_message(a, "user", "Why does the burner trip?")
        mid = self.store.add_message(a, "assistant", "")
        self.store.update_message(mid, "Check the flame sensor.")
        self.assertEqual([c.id for c in self.store.conversations()], [a, b])
        self.assertEqual([(m.role, m.text) for m in self.store.messages(a)],
                         [("user", "Why does the burner trip?"), ("assistant", "Check the flame sensor.")])
        self.assertEqual(self.store.conversations()[1].title, "New chat")

    def test_persists_across_reopen_and_rename(self):
        a = self.store.create_conversation("x")
        self.store.add_message(a, "user", "olá")
        self.store.rename(a, "Greeting")
        self.store.close()
        again = HistoryStore(self.path)
        self.addCleanup(again.close)
        self.assertEqual(again.conversations()[0].title, "Greeting")
        self.assertEqual(again.messages(a)[0].text, "olá")

    def test_delete_removes_messages(self):
        a = self.store.create_conversation()
        self.store.add_message(a, "user", "bye")
        self.store.delete_conversation(a)
        self.assertEqual(self.store.conversations(), [])
        self.assertEqual(self.store.db.execute("SELECT COUNT(*) FROM messages").fetchone()[0], 0)

    def test_delete_from_drops_that_message_and_later_ones_of_its_chat_only(self):
        a = self.store.create_conversation()
        b = self.store.create_conversation()
        self.store.add_message(a, "user", "first")
        self.store.add_message(a, "assistant", "one")
        second = self.store.add_message(a, "user", "second", attachments=[("notes.md", "x")])
        other = self.store.add_message(b, "user", "elsewhere")  # a later id, in another chat
        self.store.add_message(a, "assistant", "two")
        self.store.delete_from(a, second)
        self.assertEqual([m.text for m in self.store.messages(a)], ["first", "one"])
        self.assertEqual([m.id for m in self.store.messages(b)], [other])
        self.assertEqual(self.store.attachments(a), {})
        self.assertEqual(self.store.db.execute("SELECT COUNT(*) FROM attachments").fetchone()[0], 0)

    def test_unknown_role_is_refused(self):
        a = self.store.create_conversation()
        with self.assertRaises(sqlite3.IntegrityError):
            self.store.add_message(a, "tool", "x")

    def test_codec_is_used_for_every_text_and_cannot_be_mixed(self):
        path = self.path.with_name("sealed.db")
        sealed = HistoryStore(path, codec=Rot13Codec())
        a = sealed.create_conversation("Secret title")
        sealed.add_message(a, "user", "hidden words")
        raw = path.read_bytes()
        sealed.close()
        self.assertNotIn(b"hidden words", raw)
        self.assertNotIn(b"Secret title", raw)
        with self.assertRaisesRegex(RuntimeError, "rot13"):
            HistoryStore(path)  # plain codec on a sealed database
        reopened = HistoryStore(path, codec=Rot13Codec())
        self.addCleanup(reopened.close)
        self.assertEqual(reopened.messages(a)[0].text, "hidden words")


if __name__ == "__main__":
    unittest.main()
