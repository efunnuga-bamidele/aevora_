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


if __name__ == "__main__":
    unittest.main()
