"""Chat history in SQLite ($XDG_DATA_HOME/aevora/echo/chats.db).

Text columns are BLOBs written through a codec. PlainCodec stores UTF-8 as is; seal.SealedCodec
seals each one with AES-256-GCM (key from the Secret Service, ARCHITECTURE section 8). A plain
database opened with a sealing codec is sealed once, in place, and vacuumed so no plain text is
left in free pages; a sealed one is never turned back into plain text.
"""
import sqlite3
import time
from dataclasses import dataclass

SCHEMA_VERSION = 1
CHECK_TEXT = "aevora-echo chats"


class PlainCodec:
    name = "plain"

    def seal(self, text):
        return text.encode("utf-8")

    def open(self, blob):
        return bytes(blob).decode("utf-8")


@dataclass(frozen=True)
class Conversation:
    id: int
    title: str
    updated: float


@dataclass(frozen=True)
class Message:
    id: int
    role: str
    text: str
    created: float


class HistoryStore:
    def __init__(self, path, codec=None, clock=time.time):
        self.codec = codec or PlainCodec()
        self.clock = clock
        if str(path) != ":memory:":
            path.parent.mkdir(parents=True, exist_ok=True)
        self.db = sqlite3.connect(str(path))
        self.db.execute("PRAGMA foreign_keys = ON")
        self.db.execute("PRAGMA secure_delete = ON")  # freed pages are zeroed, not left readable
        self._migrate()

    def _migrate(self):
        version = self.db.execute("PRAGMA user_version").fetchone()[0]
        if version > SCHEMA_VERSION:
            raise RuntimeError("chats.db was written by a newer ECHO")
        if version < 1:
            with self.db:
                self.db.executescript("""
                    CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
                    CREATE TABLE IF NOT EXISTS conversations (
                        id INTEGER PRIMARY KEY, title BLOB NOT NULL,
                        created REAL NOT NULL, updated REAL NOT NULL);
                    CREATE TABLE IF NOT EXISTS messages (
                        id INTEGER PRIMARY KEY,
                        conversation_id INTEGER NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
                        role TEXT NOT NULL CHECK (role IN ('system', 'user', 'assistant')),
                        body BLOB NOT NULL, created REAL NOT NULL);
                    CREATE INDEX IF NOT EXISTS messages_by_conversation ON messages(conversation_id, id);
                    PRAGMA user_version = 1;
                """)
        with self.db:
            self.db.execute("INSERT OR IGNORE INTO meta VALUES ('codec', ?)", (self.codec.name,))
        stored = self.db.execute("SELECT value FROM meta WHERE key = 'codec'").fetchone()[0]
        if stored == PlainCodec.name and self.codec.name != stored:
            self._seal_plain_rows()
        elif stored != self.codec.name:
            raise RuntimeError(f"chats.db uses the {stored} codec, not {self.codec.name}")
        # A known value written with the codec: a wrong key fails here, not halfway through a chat.
        check = self.db.execute("SELECT value FROM meta WHERE key = 'check'").fetchone()
        if check is None:
            with self.db:
                self.db.execute("INSERT INTO meta VALUES ('check', ?)", (self.codec.seal(CHECK_TEXT).hex(),))
        elif self.codec.open(bytes.fromhex(check[0])) != CHECK_TEXT:
            raise RuntimeError("chats.db does not open with this key")

    def _seal_plain_rows(self):
        """One-time move of a plain chats.db to the sealing codec (E10)."""
        plain = PlainCodec()
        with self.db:
            for table, column in (("conversations", "title"), ("messages", "body")):
                rows = self.db.execute(f"SELECT id, {column} FROM {table}").fetchall()
                self.db.executemany(f"UPDATE {table} SET {column} = ? WHERE id = ?",
                                    [(self.codec.seal(plain.open(v)), i) for i, v in rows])
            self.db.execute("UPDATE meta SET value = ? WHERE key = 'codec'", (self.codec.name,))
            self.db.execute("DELETE FROM meta WHERE key = 'check'")
        self.db.execute("VACUUM")

    def close(self):
        self.db.close()

    def create_conversation(self, title="New chat"):
        now = self.clock()
        with self.db:
            cur = self.db.execute("INSERT INTO conversations (title, created, updated) VALUES (?, ?, ?)",
                                  (self.codec.seal(title), now, now))
        return cur.lastrowid

    def rename(self, conversation_id, title):
        with self.db:
            self.db.execute("UPDATE conversations SET title = ? WHERE id = ?",
                            (self.codec.seal(title), conversation_id))

    def delete_conversation(self, conversation_id):
        with self.db:
            self.db.execute("DELETE FROM conversations WHERE id = ?", (conversation_id,))

    def conversations(self):
        rows = self.db.execute("SELECT id, title, updated FROM conversations ORDER BY updated DESC, id DESC")
        return [Conversation(i, self.codec.open(t), u) for i, t, u in rows]

    def add_message(self, conversation_id, role, text):
        now = self.clock()
        with self.db:
            cur = self.db.execute(
                "INSERT INTO messages (conversation_id, role, body, created) VALUES (?, ?, ?, ?)",
                (conversation_id, role, self.codec.seal(text), now))
            self.db.execute("UPDATE conversations SET updated = ? WHERE id = ?", (now, conversation_id))
        return cur.lastrowid

    def update_message(self, message_id, text):
        with self.db:
            self.db.execute("UPDATE messages SET body = ? WHERE id = ?", (self.codec.seal(text), message_id))

    def messages(self, conversation_id):
        rows = self.db.execute(
            "SELECT id, role, body, created FROM messages WHERE conversation_id = ? ORDER BY id",
            (conversation_id,))
        return [Message(i, r, self.codec.open(b), c) for i, r, b, c in rows]
