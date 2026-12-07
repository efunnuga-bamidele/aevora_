"""ECHO's companion (E24), the Qt-free parts: state messages, activity, companions, settings,
autostart, "hold"."""
import math
import os
import random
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

    def test_a_write_landing_before_the_lock_is_kept(self):
        # The other process saves the spot just before this one takes the lock to switch walking
        # off: the merge must start from that write, not from a read taken earlier.
        pet.update(self.path, ART, enabled=True)
        import fcntl as _fcntl
        original = _fcntl.flock
        def flock(fd, op):
            original(fd, op)
            if op == _fcntl.LOCK_EX and not getattr(flock, "done", False):
                flock.done = True
                saved = Settings(self.path).get("pet")
                self.path.write_text(__import__("json").dumps({"pet": saved | {"spot_x": 0.25, "spot_y": 0.75}}))
        with mock.patch("echo_core.library.fcntl.flock", flock):
            pet.update(self.path, ART, walk=False)
        got = pet.load(self.path, ART)
        self.assertEqual((got.walk, got.spot_x, got.spot_y, got.enabled), (False, 0.25, 0.75, True))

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

    def test_it_walks_at_full_size_until_told_otherwise(self):
        saved = pet.load(self.path, ART)
        self.assertEqual((saved.walk, saved.size, saved.spot_x, saved.spot_y), (True, 100, None, None))
        pet.update(self.path, ART, walk=False, size=150, spot_x=0.25, spot_y=1)
        saved = pet.load(self.path, ART)
        self.assertEqual((saved.walk, saved.size, saved.spot_x, saved.spot_y), (False, 150, 0.25, 1.0))
        for bad in [{"size": 90}, {"size": True}, {"spot_x": "left"}, {"spot_y": float("nan")}]:
            with self.assertRaises(ValueError, msg=bad):
                pet.update(self.path, ART, **bad)

    def test_a_saved_spot_out_of_range_is_pulled_onto_the_screen_and_nonsense_forgotten(self):
        Settings(self.path).set(pet={"spot_x": 7.5, "spot_y": -3, "size": 33, "walk": "no"})
        saved = pet.load(self.path, ART)
        self.assertEqual((saved.spot_x, saved.spot_y, saved.size, saved.walk), (1.0, 0.0, 100, True))
        for spot in [{"spot_x": 0.5}, {"spot_x": 0.5, "spot_y": "top"}, {"spot_x": True, "spot_y": 0.5},
                     {"spot_x": float("inf"), "spot_y": 0.5}]:
            Settings(self.path).set(pet=spot)
            saved = pet.load(self.path, ART)
            self.assertEqual((saved.spot_x, saved.spot_y), (None, None), spot)


class MotionTest(unittest.TestCase):
    W, H = 120, 128  # the avatar at 100 %

    def test_strolls_stay_on_the_screen_and_clear_of_its_edges_on_both_axes(self):
        rng = random.Random(7)
        for screen_w, screen_h in ((1920, 1080), (1280, 720), (800, 600), (400, 400)):
            for x in (-500, 0, 300, screen_w - self.W, screen_w + 900):
                for y in (-500, 0, 200, screen_h - self.H, screen_h + 900):
                    for _ in range(50):
                        step = pet.stroll(x, y, self.W, self.H, screen_w, screen_h, rng)
                        if step is None:
                            continue
                        target_x, target_y, seconds = step
                        where = (screen_w, screen_h, x, y)
                        self.assertGreaterEqual(target_x, pet.EDGE, where)
                        self.assertLessEqual(target_x + self.W, screen_w - pet.EDGE, where)
                        self.assertGreaterEqual(target_y, pet.EDGE, where)
                        self.assertLessEqual(target_y + self.H, screen_h - pet.EDGE, where)
                        distance = math.hypot(target_x - pet.clamp(x, self.W, screen_w),
                                              target_y - pet.clamp(y, self.H, screen_h))
                        self.assertGreaterEqual(distance, pet.MIN_STROLL, where)
                        self.assertAlmostEqual(seconds, distance / pet.WALK_SPEED)
        self.assertTrue(0.6 <= pet.WALK_SPEED / 100 <= 1.2)  # 60 to 120 px/s

    def test_a_stroll_wanders_up_and_down_as_well_as_across(self):
        rng = random.Random(3)
        steps = [pet.stroll(900, 400, self.W, self.H, 1920, 1080, rng) for _ in range(40)]
        self.assertNotIn(None, steps)
        self.assertGreater(len({round(step[1]) for step in steps}), 10)
        self.assertGreater(len({round(step[0]) for step in steps}), 10)

    def test_a_screen_too_small_for_a_stroll_gives_none(self):
        for screen_w, screen_h in ((self.W, self.H), (self.W + 50, self.H + 20), (0, 0)):
            self.assertIsNone(pet.stroll(0, 0, self.W, self.H, screen_w, screen_h, random.Random(1)),
                              (screen_w, screen_h))

    def test_it_only_walks_when_idle_with_walking_on_and_nobody_holding_it(self):
        self.assertTrue(pet.may_walk(True, "idle"))
        self.assertFalse(pet.may_walk(False, "idle"))  # stay put
        for mood in ("listening", "thinking", "speaking", "sleeping"):
            self.assertFalse(pet.may_walk(True, mood), mood)
        self.assertFalse(pet.may_walk(True, "idle", menu_open=True))
        self.assertFalse(pet.may_walk(True, "idle", dragging=True))

    def test_pauses_between_strolls(self):
        rng = random.Random(3)
        for _ in range(100):
            self.assertTrue(pet.PAUSE[0] <= pet.pause(rng) <= pet.PAUSE[1])

    def test_clamping_keeps_it_wholly_on_the_screen(self):
        self.assertEqual(pet.clamp(-40, self.W, 1920), 0)
        self.assertEqual(pet.clamp(5000, self.W, 1920), 1920 - self.W)
        self.assertEqual(pet.clamp(600, self.W, 1920), 600)
        self.assertEqual(pet.clamp(10, self.W, 100), 0)  # a screen smaller than the avatar

    def test_a_spot_round_trips_through_fractions_and_survives_another_screen(self):
        for x, y in [(0, 0), (1800, 952), (640, 300), (900.5, 12.25)]:
            fx, fy = pet.to_fraction(x, self.W, 1920), pet.to_fraction(y, self.H, 1080)
            hx, hy = pet.home(fx, fy, self.W, self.H, 1920, 1080)
            self.assertAlmostEqual(hx, x)
            self.assertAlmostEqual(hy, y)
        fx, fy = pet.to_fraction(1920 - self.W, self.W, 1920), pet.to_fraction(1080 - self.H, self.H, 1080)
        self.assertEqual(pet.home(fx, fy, self.W, self.H, 1280, 800), (1280 - self.W, 800 - self.H))
        x, y = pet.home(fx, fy, 180, 192, 1280, 800)  # and at 150 %: still in the corner
        self.assertEqual((x, y), (1280 - 180, 800 - 192))

    def test_out_of_range_positions_and_fractions_are_pulled_in(self):
        self.assertEqual(pet.to_fraction(-50, self.W, 1920), 0.0)
        self.assertEqual(pet.to_fraction(9999, self.W, 1920), 1.0)
        self.assertEqual(pet.home(4.0, -2.0, self.W, self.H, 1920, 1080), (1920 - self.W, 0))
        self.assertEqual(pet.home(0.5, 0.5, self.W, self.H, 50, 50), (0, 0))

    def test_no_spot_starts_bottom_right_clear_of_the_edges(self):
        self.assertEqual(pet.home(None, None, self.W, self.H, 1920, 1080),
                         (1920 - self.W - pet.EDGE, 1080 - self.H - pet.EDGE))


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
