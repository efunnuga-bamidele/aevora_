"""build_bridge asks the wallet once: chats, memory and reminders share that one answer (needs
PySide6, which echo_ui.main imports)."""
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

try:
    from PySide6.QtCore import QCoreApplication
except ImportError:  # the CI runner has no PySide6; the image build imports the window
    QCoreApplication = None

from echo_core.keys import LockedError

KEY = bytes(range(32))
CATALOGUE = Path(__file__).resolve().parents[1] / "catalogue.json"


@unittest.skipIf(QCoreApplication is None, "PySide6 not installed")
class OneWalletPromptTest(unittest.TestCase):
    def build(self, answer):
        """build_bridge with a counting wallet; (times asked, the bridge's attach calls)."""
        from echo_ui import main
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        env = {f"XDG_{name}_HOME": os.path.join(tmp.name, name.lower())
               for name in ("DATA", "CONFIG", "CACHE", "STATE")}
        env["AEVORA_ECHO_CATALOGUE"] = str(CATALOGUE)
        asked = []

        class CountingWallet:
            def __init__(self, unlock=True):
                pass

            def master_key(self):
                asked.append(1)
                return answer()

        with mock.patch.dict(os.environ, env), \
                mock.patch.object(main.keys, "SecretServiceKeyProvider", CountingWallet), \
                mock.patch.object(main, "EchoBridge") as bridge_class, \
                mock.patch.object(main, "Voice"):
            main.build_bridge()
        bridge = bridge_class.return_value
        routines = bridge.attach_routines.call_args.args[0]
        return len(asked), bridge.attach_memory.call_args.args, routines

    def test_an_open_wallet_is_asked_once(self):
        asked, (memory, paused), routines = self.build(lambda: KEY)
        self.assertEqual(asked, 1)
        self.assertIsNotNone(memory)
        self.assertEqual(paused, "")
        self.assertIsNotNone(routines.store)
        routines.store.close()
        memory.close()

    def test_a_locked_wallet_is_asked_once_and_pauses_both(self):
        def locked():
            raise LockedError("The wallet is locked.")
        asked, (memory, paused), routines = self.build(locked)
        self.assertEqual(asked, 1)
        self.assertIsNone(memory)
        self.assertIn("The wallet is locked.", paused)
        self.assertIsNone(routines.store)
        self.assertIn("The wallet is locked.", routines.paused)


if __name__ == "__main__":
    unittest.main()
