"""ECHO's companion (E24), the Qt-free parts: state messages, activity, companions, settings,
autostart, "hold"."""
import os
import tempfile
import threading
import unittest
from pathlib import Path
from unittest import mock

from echo_core import pet
from echo_core.library import Settings

ART = Path(__file__).resolve().parents[1] / "companions"


class MessageTest(unittest.TestCase):
    def test_every_state_round_trips(self):
        for state in pet.STATES:
            self.assertEqual(pet.decode(pet.encode(state)), state)

    def test_only_known_states_can_be_sent(self):
        for state in ["", "sleeping", "what is the burner pressure?", "IDLE", None, 1]:
            with self.assertRaises(ValueError, msg=state):
                pet.encode(state)

    def test_anything_but_a_known_state_is_rejected(self):
        for data in [b"", b"\xff", b"[]", b'"idle"', b'{"state": "chat text here"}', b'{"state": 1}',
                     b'{"state": "idle", "text": "secret"}', b'{"ask": "idle"}', b'{"state": null}']:
            self.assertIsNone(pet.decode(data), data)

    def test_a_message_reaches_the_listener_and_text_does_not(self):
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "pet.sock"
            got, done = [], threading.Event()
            listener = pet.listen(lambda s: (got.append(s), done.set()), path)
            self.addCleanup(listener.close)
            self.assertEqual(os.stat(path).st_mode & 0o777, 0o600)
            self.assertTrue(pet.push("thinking", path))
            self.assertTrue(done.wait(2))
            self.assertEqual(got, ["thinking"])
            self.assertFalse(pet.push("quit", Path(d) / "nobody.sock"))  # not running: no error


class ActivityTest(unittest.TestCase):
    def test_idle_for_ten_minutes_is_asleep_and_any_mood_wakes_it(self):
        a = pet.Activity(0)
        self.assertEqual(a.current(pet.SLEEP_AFTER - 1), "idle")
        self.assertEqual(a.current(pet.SLEEP_AFTER), "sleeping")
        a.apply("listening", 700)
        self.assertEqual(a.current(5000), "listening")  # only idle falls asleep
        a.apply("idle", 5000)
        self.assertEqual(a.current(5000 + 60), "idle")

    def test_commands_are_not_moods(self):
        with self.assertRaises(ValueError):
            pet.Activity(0).apply("hold", 1)


class CompanionsTest(unittest.TestCase):
    def test_the_sixteen_characters_from_the_folder_without_the_pet_sheets(self):
        names = pet.companions(ART)
        self.assertEqual(len(names), 16)
        self.assertIn(pet.DEFAULT_COMPANION, names)
        self.assertTrue({"bolt", "clover", "rowan"} <= set(names))
        self.assertFalse(pet.SHEETS & set(names))
        self.assertEqual(names, sorted(names))

    def test_only_png_files_count_and_a_missing_folder_is_empty(self):
        with tempfile.TemporaryDirectory() as d:
            for name in ["a.png", "pet.png", "notes.txt"]:
                (Path(d) / name).write_bytes(b"x")
            (Path(d) / "dir.png").mkdir()
            self.assertEqual(pet.companions(d), ["a"])
            self.assertEqual(pet.companions(Path(d) / "missing"), [])


class SettingsTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.path = Path(tmp.name) / "settings.json"

    def test_off_by_default_with_echos_avatar(self):
        self.assertEqual(pet.load(self.path, ART), pet.PetSettings(False, "dele-aevora", False))

    def test_choices_are_kept_and_checked(self):
        pet.update(self.path, ART, enabled=True, companion="bolt")
        self.assertEqual(pet.load(self.path, ART), pet.PetSettings(True, "bolt", False))
        for bad in [{"companion": "../../etc/passwd"}, {"companion": "pet"}, {"colour": "red"}]:
            with self.assertRaises(ValueError, msg=bad):
                pet.update(self.path, ART, **bad)
        self.assertEqual(pet.load(self.path, ART).companion, "bolt")

    def test_a_saved_companion_that_is_gone_falls_back_to_the_avatar(self):
        Settings(self.path).set(pet={"enabled": "yes", "companion": "nobody", "held": 1})
        self.assertEqual(pet.load(self.path, ART), pet.PetSettings(False, "dele-aevora", False))

    def test_two_writers_on_different_keys_lose_nothing_and_never_raise(self):
        errors = []

        def writer(key):
            settings = Settings(self.path)
            try:
                for i in range(200):
                    settings.set(**{key: i})
            except Exception as e:  # noqa: BLE001 - the point is that nothing escapes
                errors.append(e)

        threads = [threading.Thread(target=writer, args=(k,)) for k in ("a", "b")]
        for t in threads:
            t.start()
        for t in threads:
            t.join()
        self.assertEqual(errors, [])
        final = Settings(self.path)
        self.assertEqual((final.get("a"), final.get("b")), (199, 199))
        self.assertEqual(sorted(p.name for p in self.path.parent.iterdir()),
                         ["settings.json", "settings.json.lock"])  # no temporary files left

    def test_echo_and_the_companion_do_not_overwrite_each_others_settings(self):
        echo = Settings(self.path)  # ECHO's copy, read at start
        echo.set(voice={"read_aloud": True})
        pet.update(self.path, ART, enabled=True, held=True)  # the companion's menu: Hold
        echo.set(engine={"context": 8192})  # ECHO saves something else later
        self.assertTrue(pet.load(self.path, ART).held)
        self.assertEqual(Settings(self.path).get("voice"), {"read_aloud": True})


class AutostartTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        patcher = mock.patch.dict(os.environ, {"HOME": str(self.home), "XDG_CONFIG_HOME": ""})
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_written_and_removed_in_the_persons_autostart_folder(self):
        path = pet.write_autostart()
        self.assertEqual(path, self.home / ".config" / "autostart" / "org.aevora.echo-pet.desktop")
        lines = path.read_text().splitlines()
        self.assertIn("Exec=aevora-echo-pet", lines)
        self.assertIn("Type=Application", lines)
        self.assertTrue(pet.remove_autostart())
        self.assertFalse(path.exists())
        self.assertFalse(pet.remove_autostart())  # nothing there: nothing to do

    def test_xdg_config_home_is_used_and_a_file_the_person_wrote_is_left_alone(self):
        with mock.patch.dict(os.environ, {"XDG_CONFIG_HOME": str(self.home / "cfg")}):
            path = pet.autostart_path()
            self.assertEqual(path, self.home / "cfg" / "autostart" / "org.aevora.echo-pet.desktop")
            path.parent.mkdir(parents=True)
            path.write_text("[Desktop Entry]\nExec=my-own-thing\n")
            self.assertFalse(pet.remove_autostart())
            self.assertTrue(path.exists())

    def test_started_in_its_own_scope_when_systemd_run_is_there(self):
        self.assertEqual(pet.launch_command(which=lambda _: "/usr/bin/systemd-run")[:3],
                         ["systemd-run", "--user", "--scope"])
        self.assertEqual(pet.launch_command(which=lambda _: None), ["aevora-echo-pet"])


class HoldTest(unittest.TestCase):
    def test_hold_typed_or_spoken(self):
        for text in ["hold", "Hold.", "pet hold", "Pet, hold!", "hide the pet", "Hide the companion",
                     "hold the pet please", "  HOLD  ", "companion hold"]:
            self.assertTrue(pet.is_hold_command(text), text)

    def test_ordinary_messages_are_not_hold(self):
        for text in ["hold on, what is 2+2", "hide", "how do I hold a pen", "hold my calls",
                     "hide the window", "threshold", ""]:
            self.assertFalse(pet.is_hold_command(text), text)


if __name__ == "__main__":
    unittest.main()
