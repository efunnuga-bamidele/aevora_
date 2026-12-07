"""Chat history in SQLite ($XDG_DATA_HOME/aevora/echo/chats.db).

Text columns are BLOBs written through a codec. PlainCodec stores UTF-8 as is; seal.SealedCodec
seals each one with AES-256-GCM (key from the Secret Service, ARCHITECTURE section 8). A plain
database opened with a sealing codec is sealed once, in place, and vacuumed so no plain text is
left in free pages; a sealed one is never turned back into plain text.

Schema 2 adds projects (a name and instructions, both through the codec), a project and a pin
for each conversation, and attachments (file name and extracted text, through the codec). The
schema is brought to 2 before any sealing, so the one-time seal covers the schema-2 columns too.
"""
import sqlite3
import time
from dataclasses import dataclass

SCHEMA_VERSION = 2
CHECK_TEXT = "aevora-echo chats"
# Every codec-written column, as (table, column): the one-time seal of a plain db walks this list.
SEALED_COLUMNS = (("conversations", "title"), ("messages", "body"), ("projects", "name"),
                  ("projects", "instructions"), ("attachments", "name"), ("attachments", "body"))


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
    project_id: int | None = None
    pinned: bool = False


@dataclass(frozen=True)
class Project:
    id: int
    name: str
    instructions: str


@dataclass(frozen=True)
class Attachment:
    name: str
    text: str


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
        try:
            self._migrate()
        except BaseException:  # wrong key, newer file: do not leave the file open
            self.db.close()
            raise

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
        if version < 2:
            # One script in one transaction: a crash half way leaves schema 1 untouched.
            self.db.executescript("""
                BEGIN;
                CREATE TABLE projects (
                    id INTEGER PRIMARY KEY, name BLOB NOT NULL, instructions BLOB NOT NULL,
                    created REAL NOT NULL);
                ALTER TABLE conversations
                    ADD COLUMN project_id INTEGER REFERENCES projects(id) ON DELETE SET NULL;
                ALTER TABLE conversations ADD COLUMN pinned INTEGER NOT NULL DEFAULT 0;
                CREATE TABLE attachments (
                    id INTEGER PRIMARY KEY,
                    message_id INTEGER NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
                    name BLOB NOT NULL, body BLOB NOT NULL);
                CREATE INDEX attachments_by_message ON attachments(message_id, id);
                PRAGMA user_version = 2;
                COMMIT;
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
            for table, column in SEALED_COLUMNS:
                rows = self.db.execute(f"SELECT id, {column} FROM {table}").fetchall()
                self.db.executemany(f"UPDATE {table} SET {column} = ? WHERE id = ?",
                                    [(self.codec.seal(plain.open(v)), i) for i, v in rows])
            self.db.execute("UPDATE meta SET value = ? WHERE key = 'codec'", (self.codec.name,))
            self.db.execute("DELETE FROM meta WHERE key = 'check'")
        self.db.execute("VACUUM")

    def close(self):
        self.db.close()

    def create_conversation(self, title="New chat", project_id=None):
        now = self.clock()
        with self.db:
            cur = self.db.execute(
                "INSERT INTO conversations (title, created, updated, project_id) VALUES (?, ?, ?, ?)",
                (self.codec.seal(title), now, now, project_id))
        return cur.lastrowid

    def rename(self, conversation_id, title):
        with self.db:
            self.db.execute("UPDATE conversations SET title = ? WHERE id = ?",
                            (self.codec.seal(title), conversation_id))

    def delete_conversation(self, conversation_id):
        with self.db:
            self.db.execute("DELETE FROM conversations WHERE id = ?", (conversation_id,))

    def conversations(self, project_id=None):
        """Pinned chats first, then the most recently used. project_id=None: every chat."""
        sql = "SELECT id, title, updated, project_id, pinned FROM conversations"
        args = ()
        if project_id is not None:
            sql, args = sql + " WHERE project_id = ?", (project_id,)
        rows = self.db.execute(sql + " ORDER BY pinned DESC, updated DESC, id DESC", args)
        return [Conversation(i, self.codec.open(t), u, p, bool(pin)) for i, t, u, p, pin in rows]

    def add_message(self, conversation_id, role, text, attachments=()):
        """attachments: (file name, extracted text) pairs kept with this message."""
        now = self.clock()
        with self.db:
            cur = self.db.execute(
                "INSERT INTO messages (conversation_id, role, body, created) VALUES (?, ?, ?, ?)",
                (conversation_id, role, self.codec.seal(text), now))
            self.db.executemany(
                "INSERT INTO attachments (message_id, name, body) VALUES (?, ?, ?)",
                [(cur.lastrowid, self.codec.seal(name), self.codec.seal(body))
                 for name, body in attachments])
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

    def delete_message(self, message_id):
        with self.db:
            self.db.execute("DELETE FROM messages WHERE id = ?", (message_id,))

    def delete_from(self, conversation_id, message_id):
        """Delete message_id and every later message of its conversation, in one transaction
        (their attachments go with them)."""
        with self.db:
            self.db.execute("DELETE FROM messages WHERE conversation_id = ? AND id >= ?",
                            (conversation_id, message_id))

    def attachments(self, conversation_id):
        """{message id: [Attachment, ...]} for one conversation."""
        rows = self.db.execute(
            "SELECT a.message_id, a.name, a.body FROM attachments a JOIN messages m ON m.id = a.message_id"
            " WHERE m.conversation_id = ? ORDER BY a.id", (conversation_id,))
        found = {}
        for message_id, name, body in rows:
            found.setdefault(message_id, []).append(Attachment(self.codec.open(name), self.codec.open(body)))
        return found

    def set_pinned(self, conversation_id, pinned):
        with self.db:
            self.db.execute("UPDATE conversations SET pinned = ? WHERE id = ?", (int(bool(pinned)), conversation_id))

    def clear(self):
        """Delete every chat (messages and attachments go with them); projects stay."""
        with self.db:
            self.db.execute("DELETE FROM conversations")

    # --- projects ----------------------------------------------------------------------
    def create_project(self, name, instructions=""):
        with self.db:
            cur = self.db.execute("INSERT INTO projects (name, instructions, created) VALUES (?, ?, ?)",
                                  (self.codec.seal(name), self.codec.seal(instructions), self.clock()))
        return cur.lastrowid

    def rename_project(self, project_id, name):
        with self.db:
            self.db.execute("UPDATE projects SET name = ? WHERE id = ?", (self.codec.seal(name), project_id))

    def set_project_instructions(self, project_id, instructions):
        with self.db:
            self.db.execute("UPDATE projects SET instructions = ? WHERE id = ?",
                            (self.codec.seal(instructions), project_id))

    def delete_project(self, project_id):
        """The project goes; its chats stay, outside any project."""
        with self.db:
            self.db.execute("DELETE FROM projects WHERE id = ?", (project_id,))

    def projects(self):
        """By name (names are sealed, so sorted here rather than in SQL)."""
        rows = self.db.execute("SELECT id, name, instructions FROM projects")
        found = [Project(i, self.codec.open(n), self.codec.open(t)) for i, n, t in rows]
        return sorted(found, key=lambda p: (p.name.casefold(), p.id))

    def move_conversation(self, conversation_id, project_id):
        """project_id=None takes the chat out of its project."""
        with self.db:
            self.db.execute("UPDATE conversations SET project_id = ? WHERE id = ?", (project_id, conversation_id))

    def project_instructions(self, conversation_id):
        row = self.db.execute(
            "SELECT p.instructions FROM conversations c JOIN projects p ON p.id = c.project_id WHERE c.id = ?",
            (conversation_id,)).fetchone()
        return self.codec.open(row[0]) if row else ""
