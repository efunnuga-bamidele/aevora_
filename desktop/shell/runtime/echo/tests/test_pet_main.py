"""The companion process's own logic (E24, aevora-echo-pet): switched off means gone (PySide6)."""
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

try:
    from PySide6.QtWidgets import QApplication
except ImportError:  # the CI runner has no PySide6
    QApplication = None

from echo_core import pet as core

ART = Path(__file__).resolve().parents[1] / "companions"


@unittest.skipIf(QApplication is None, "PySide6 not installed")
class PetProcessTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
        cls.app = QApplication.instance() or QApplication([])

    def setUp(self):
        from echo_ui import pet_main
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.path = Path(tmp.name) / "settings.json"
        self.now = 0.0
        self.pet = pet_main.Pet(self.path, ART, clock=lambda: self.now)
        patcher = mock.patch.object(pet_main.QApplication, "quit")
        self.quit = patcher.start()
        self.addCleanup(patcher.stop)

    def test_a_refresh_or_show_after_it_was_switched_off_makes_it_quit(self):
        core.update(self.path, ART, enabled=True)
        self.pet._settings = core.load(self.path, ART)
        core.update(self.path, ART, enabled=False)  # ECHO switched it off; its "quit" was lost
        for state in ("refresh", "show", "hold"):
            self.quit.reset_mock()
            self.pet._on_state(state)
            self.quit.assert_called_once()

    def test_while_it_is_on_those_states_keep_it_running(self):
        core.update(self.path, ART, enabled=True)
        for state in ("refresh", "show"):
            self.pet._on_state(state)
        self.quit.assert_not_called()

    def test_checking_again_once_the_listener_is_bound(self):
        core.update(self.path, ART, enabled=True)
        self.pet.recheck_enabled()
        self.quit.assert_not_called()
        core.update(self.path, ART, enabled=False)
        self.pet.recheck_enabled()
        self.quit.assert_called_once()

    def test_a_tap_wakes_it_when_asleep_and_leaves_a_mood_alone(self):
        from echo_ui import pet_main
        with mock.patch.object(pet_main.QProcess, "startDetached"):
            self.pet._on_state("speaking")
            self.pet.tap()
            self.assertEqual(self.pet.activity, "speaking")
            self.pet._on_state("idle")
            self.now = core.SLEEP_AFTER + 1
            self.pet._refresh_activity()
            self.assertEqual(self.pet.activity, "sleeping")
            self.pet.tap()
            self.assertEqual(self.pet.activity, "idle")

    def test_it_strolls_only_while_idle_shown_and_left_alone(self):
        stroll = self.pet.stroll(1000, 500, 120, 128, 1920, 1080)
        self.assertTrue(core.EDGE <= stroll["x"] <= 1920 - 120 - core.EDGE and stroll["ms"] > 0)
        self.assertTrue(core.EDGE <= stroll["y"] <= 1080 - 128 - core.EDGE)
        for still in (lambda: self.pet.setMenuOpen(True), lambda: self.pet.setDragging(True),
                      lambda: self.pet._on_state("thinking")):
            still()
            self.assertEqual(self.pet.stroll(1000, 500, 120, 128, 1920, 1080), {})
            self.pet.setMenuOpen(False)
            self.pet.setDragging(False)
            self.pet._on_state("idle")
            self.assertTrue(self.pet.mayWalk)
        core.update(self.path, ART, enabled=True, walk=False)
        self.pet._on_state("refresh")  # ECHO's Settings: stay put
        self.assertEqual(self.pet.stroll(1000, 500, 120, 128, 1920, 1080), {})

    def test_a_dropped_spot_is_saved_and_where_it_starts_next_time(self):
        self.assertEqual(self.pet.home(120, 128, 1920, 1080), {"x": 1920 - 120 - 24, "y": 1080 - 128 - 24})
        self.pet.place(450, 100, 120, 128, 1920, 1080)
        self.pet.place(900, 476, 120, 128, 1920, 1080)  # moved again before it was saved
        self.pet.flush()
        saved = core.load(self.path, ART)
        self.assertEqual((saved.spot_x, saved.spot_y), (0.5, 0.5))
        from echo_ui import pet_main
        again = pet_main.Pet(self.path, ART, clock=lambda: self.now)
        self.assertEqual(again.home(120, 128, 1280, 800), {"x": 580, "y": 336})


if __name__ == "__main__":
    unittest.main()
