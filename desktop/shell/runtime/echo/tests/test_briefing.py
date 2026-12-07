"""Morning briefing (E20): the Settings switch writes and removes a Persistent=true user timer
(temp XDG_CONFIG_HOME only), the calendar source is sealed, the briefing lands in a sealed chat
and a notification with "--" before the text, and a locked wallet fetches nothing."""
import os
import tempfile
import time
import unittest
import unittest.mock
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

from echo_core import briefing, routines
from echo_core.history import HistoryStore
from echo_core.keys import Keys, LockedKeyProvider, StaticKeyProvider
from echo_core.seal import SealedCodec

KEY = bytes(range(32))
NOW = datetime(2026, 12, 7, 8, 0, tzinfo=ZoneInfo("Europe/Berlin"))  # a Monday
FAKE = '#!/bin/sh\nprintf "%s\\n" "$(basename "$0") $*" >> "$FAKE_LOG"\n'
CALENDAR = """BEGIN:VCALENDAR
BEGIN:VEVENT
DTSTART;TZID=Europe/Berlin:20261207T093000
DTEND;TZID=Europe/Berlin:20261207T100000
SUMMARY:Quokka planning
LOCATION:Wombat room
END:VEVENT
END:VCALENDAR
"""
PRIVATE_WORDS = (b"Quokka", b"Wombat", b"marsupial", b"numbat")


class BriefingTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        bin_dir = self.tmp / "bin"
        bin_dir.mkdir()
        for name in ("systemctl", "notify-send"):
            (bin_dir / name).write_text(FAKE)
            (bin_dir / name).chmod(0o755)
        self.log = self.tmp / "calls.log"
        env = unittest.mock.patch.dict(os.environ, {
            "XDG_CONFIG_HOME": str(self.tmp / "config"), "XDG_DATA_HOME": str(self.tmp / "data"),
            "PATH": f"{bin_dir}:{os.environ.get('PATH', '')}", "FAKE_LOG": str(self.log)})
        env.start()
        self.addCleanup(env.stop)
        self.units = routines.unit_dir()
        self.assertTrue(str(self.units).startswith(str(self.tmp)))  # never the real ~/.config
        self.data = self.tmp / "data" / "aevora" / "echo"
        self.store = routines.RoutineStore(self.data / "routines.db", Keys(KEY))
        self.addCleanup(self.store.close)
        self.source = self.tmp / "marsupial-calendar.ics"
        self.source.write_text(CALENDAR)

    def calls(self):
        return self.log.read_text().splitlines() if self.log.exists() else []

    def timer(self):
        return self.units / "aevora-echo-briefing.timer"

    def test_off_by_default_at_eight(self):
        state = briefing.Briefing(self.store).state()
        self.assertEqual((state["available"], state["enabled"], state["time"], state["source"]),
                         (True, False, "08:00", ""))

    def test_switch_writes_and_removes_the_persistent_timer(self):
        box = briefing.Briefing(self.store)
        self.assertEqual(box.save(True, "07:45", str(self.source)), "")
        timer = self.timer().read_text()
        self.assertIn("\nOnCalendar=*-*-* 07:45:00\n", timer)
        self.assertIn("\nPersistent=true\n", timer)
        service = (self.units / "aevora-echo-briefing.service").read_text()
        self.assertIn("/usr/libexec/aevora/aevora-echo-daemon --briefing\n", service)
        self.assertNotIn("marsupial", timer + service)
        self.assertIn("systemctl --user enable aevora-echo-briefing.timer", self.calls())
        self.assertEqual(box.state()["source"], "marsupial-calendar.ics")
        self.assertEqual(box.save(False, "07:45", ""), "")
        self.assertEqual(sorted(self.units.glob("aevora-echo-*")), [])
        self.assertIn("systemctl --user disable --now aevora-echo-briefing.timer", self.calls())
        self.assertEqual(self.store.briefing()["source"], str(self.source))  # kept for next time

    def test_only_https_or_a_file(self):
        box = briefing.Briefing(self.store)
        for bad in ("http://example.org/cal.ics", "webcal://example.org/cal.ics", "cal.ics"):
            self.assertNotEqual(box.save(True, "08:00", bad), "", bad)
        self.assertNotEqual(box.save(True, "8 am", str(self.source)), "")
        self.assertFalse(self.timer().exists())
        with self.assertRaises(ValueError):
            briefing.read_source("file:///etc/hostname")

    def test_briefing_is_a_sealed_chat_and_a_notification(self):
        self.store.add("0123abcd", "routine", "Mon..Fri *-*-* 08:30:00", "every weekday at 08:30",
                       "feed the numbat")
        briefing.Briefing(self.store).save(True, "08:00", str(self.source))
        self.assertEqual(briefing.run_briefing(StaticKeyProvider(KEY), data_dir=self.data, now=NOW), 0)
        notes = [c for c in self.calls() if c.startswith("notify-send")]
        self.assertEqual(len(notes), 1)
        self.assertIn(" -- Morning briefing 1 event and 1 reminder today. First: 09:30 Quokka planning",
                      notes[0])
        history = HistoryStore(self.data / "chats.db", codec=SealedCodec(Keys(KEY)))
        self.addCleanup(history.close)
        [chat] = history.conversations()
        self.assertEqual(chat.title, "Morning briefing")
        [message] = history.messages(chat.id)
        self.assertEqual(message.role, "assistant")
        for line in ("Good morning. Here is Monday 7 December.",
                     "- 09:30–10:00 Quokka planning (Wombat room)", "- 08:30 feed the numbat"):
            self.assertIn(line, message.text)
        for db in ("chats.db", "routines.db"):
            raw = (self.data / db).read_bytes()
            for word in PRIVATE_WORDS:
                self.assertNotIn(word, raw, f"{word} in {db}")

    def test_an_https_source_is_fetched(self):
        url = "https://calendar.example.org/private-marsupial/basic.ics"
        briefing.Briefing(self.store).save(True, "08:00", url)
        fetched = []
        briefing.run_briefing(StaticKeyProvider(KEY), data_dir=self.data, now=NOW,
                              fetch=lambda s: fetched.append(s) or CALENDAR)
        self.assertEqual(fetched, [url])
        self.assertNotIn(b"marsupial", (self.data / "routines.db").read_bytes())

    def test_locked_wallet_is_generic_and_fetches_nothing(self):
        briefing.Briefing(self.store).save(True, "08:00", str(self.source))
        fetched = []
        briefing.run_briefing(LockedKeyProvider(), data_dir=self.data, now=NOW,
                              fetch=lambda s: fetched.append(s) or CALENDAR)
        self.assertEqual(fetched, [])
        notes = [c for c in self.calls() if c.startswith("notify-send")]
        self.assertEqual(notes, ["notify-send --app-name=ECHO --icon=org.aevora.echo -- "
                                 "Morning briefing " + briefing.LOCKED_TEXT])
        self.assertFalse((self.data / "chats.db").exists())

    def test_a_bad_calendar_date_never_stops_the_briefing(self):
        bad = CALENDAR.replace("END:VCALENDAR", """BEGIN:VEVENT
DTSTART;VALUE=DATE:99991231
SUMMARY:End of time
END:VEVENT
BEGIN:VEVENT
DTSTART:20261207T120000Z
RRULE:FREQ=WEEKLY;INTERVAL=999999999999
SUMMARY:Wide
END:VEVENT
BEGIN:VEVENT
DTSTART:19700101T070000Z
RRULE:FREQ=DAILY;COUNT=100000
SUMMARY:Since 1970
END:VEVENT
END:VCALENDAR""")
        briefing.Briefing(self.store).save(True, "08:00", str(self.source))
        started = time.monotonic()
        self.assertEqual(briefing.run_briefing(StaticKeyProvider(KEY), data_dir=self.data, now=NOW,
                                               fetch=lambda s: bad), 0)
        self.assertLess(time.monotonic() - started, 1.0)
        [note] = [c for c in self.calls() if c.startswith("notify-send")]
        self.assertIn("Quokka planning", note)

    def test_an_overflow_in_the_reader_is_a_calendar_note(self):
        briefing.Briefing(self.store).save(True, "08:00", str(self.source))
        with unittest.mock.patch.object(briefing.ics, "today_events", side_effect=OverflowError):
            briefing.run_briefing(StaticKeyProvider(KEY), data_dir=self.data, now=NOW)
        [note] = [c for c in self.calls() if c.startswith("notify-send")]
        self.assertIn("I could not read your calendar this morning.", note)

    def test_a_trickling_address_stops_after_15_s_in_all(self):
        class Trickle:
            def __enter__(self):
                return self

            def __exit__(self, *a):
                return False

            def read1(self, n):
                return b"B"
        opener = unittest.mock.Mock(open=lambda *a, **k: Trickle())
        clock = iter(range(0, 1000, 2))  # two seconds pass per read
        with unittest.mock.patch.object(briefing.urllib.request, "build_opener", return_value=opener), \
                unittest.mock.patch.object(briefing.time, "monotonic", lambda: next(clock)):
            with self.assertRaises(TimeoutError):
                briefing.read_source("https://calendar.example.org/basic.ics")

    def test_switched_off_does_nothing(self):
        briefing.Briefing(self.store).save(False, "08:00", str(self.source))
        briefing.run_briefing(StaticKeyProvider(KEY), data_dir=self.data, now=NOW)
        self.assertEqual([c for c in self.calls() if c.startswith("notify-send")], [])


if __name__ == "__main__":
    unittest.main()
