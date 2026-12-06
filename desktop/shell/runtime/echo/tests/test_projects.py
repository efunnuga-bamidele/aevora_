"""Projects, pins, attachments in history (schema 2) and the migration of a schema-1 chats.db."""
import sqlite3
import tempfile
import unittest
from pathlib import Path

from echo_core.history import Attachment, HistoryStore

SCHEMA_1 = """
    CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
    CREATE TABLE conversations (id INTEGER PRIMARY KEY, title BLOB NOT NULL,
        created REAL NOT NULL, updated REAL NOT NULL);
    CREATE TABLE messages (id INTEGER PRIMARY KEY,
        conversation_id INTEGER NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
        role TEXT NOT NULL CHECK (role IN ('system', 'user', 'assistant')),
        body BLOB NOT NULL, created REAL NOT NULL);
    CREATE INDEX messages_by_conversation ON messages(conversation_id, id);
    INSERT INTO meta VALUES ('codec', 'plain');
    INSERT INTO conversations VALUES (1, CAST('Old chat' AS BLOB), 1.0, 2.0);
    INSERT INTO messages VALUES (1, 1, 'user', CAST('still here?' AS BLOB), 1.0);
    PRAGMA user_version = 1;
"""


class ProjectsTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.path = Path(tmp.name, "chats.db")
        self.t = [100.0]
        self.store = HistoryStore(self.path, clock=lambda: self.t[0])
        self.addCleanup(self.store.close)

    def test_project_crud_and_instructions(self):
        work = self.store.create_project("Work", "Answer in British English.")
        home = self.store.create_project("boiler")
        self.assertEqual([p.name for p in self.store.projects()], ["boiler", "Work"])
        self.store.rename_project(home, "Home")
        self.store.set_project_instructions(home, "Short answers.")
        chat = self.store.create_conversation("Rota", project_id=work)
        loose = self.store.create_conversation("Loose")
        self.assertEqual(self.store.project_instructions(chat), "Answer in British English.")
        self.assertEqual(self.store.project_instructions(loose), "")
        self.assertEqual([c.id for c in self.store.conversations(project_id=work)], [chat])
        self.store.move_conversation(loose, home)
        self.assertEqual(self.store.project_instructions(loose), "Short answers.")
        self.store.move_conversation(loose, None)
        self.assertEqual(self.store.conversations(project_id=home), [])
        self.store.delete_project(work)  # the chat stays, outside any project
        self.assertEqual([p.name for p in self.store.projects()], ["Home"])
        self.assertIsNone({c.id: c for c in self.store.conversations()}[chat].project_id)

    def test_pinned_chats_come_first(self):
        a = self.store.create_conversation("a")
        self.t[0] += 1
        b = self.store.create_conversation("b")
        self.store.set_pinned(a, True)
        self.assertEqual([(c.id, c.pinned) for c in self.store.conversations()], [(a, True), (b, False)])

    def test_attachments_kept_with_their_message_and_deleted_with_it(self):
        chat = self.store.create_conversation()
        q = self.store.add_message(chat, "user", "summarise", attachments=[("notes.md", "# Notes")])
        a = self.store.add_message(chat, "assistant", "A heading.")
        self.assertEqual(self.store.attachments(chat), {q: [Attachment("notes.md", "# Notes")]})
        self.store.delete_message(a)
        self.assertEqual([m.id for m in self.store.messages(chat)], [q])
        self.store.clear()
        self.assertEqual(self.store.conversations(), [])
        self.assertEqual(self.store.db.execute("SELECT COUNT(*) FROM attachments").fetchone()[0], 0)

    def test_schema_1_database_is_migrated_in_place(self):
        old = self.path.with_name("old.db")
        db = sqlite3.connect(old)
        db.executescript(SCHEMA_1)
        db.close()
        store = HistoryStore(old)
        self.addCleanup(store.close)
        self.assertEqual(store.db.execute("PRAGMA user_version").fetchone()[0], 2)
        [chat] = store.conversations()
        self.assertEqual((chat.title, chat.project_id, chat.pinned), ("Old chat", None, False))
        self.assertEqual(store.messages(1)[0].text, "still here?")
        project = store.create_project("Kept")
        store.move_conversation(1, project)
        store.close()
        again = HistoryStore(old)  # opening a migrated database again changes nothing
        self.addCleanup(again.close)
        self.assertEqual(again.conversations()[0].project_id, project)


if __name__ == "__main__":
    unittest.main()
