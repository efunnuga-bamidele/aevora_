"""Review r11: the cloud card never stays "running", and phone plans never freeze the window
(needs PySide6)."""
import time
import unittest

try:
    from PySide6.QtCore import QCoreApplication
except ImportError:  # the CI runner has no PySide6; the image build imports the bridge
    QCoreApplication = None

from tests import test_bridge_projects as base

FAKE_KEY = "test-not-a-real-key-7Q2Z"  # made up; never sent anywhere


@unittest.skipIf(QCoreApplication is None, "PySide6 not installed")
class BridgePhoneCloudTest(unittest.TestCase):
    setUpClass = base.BridgeProjectsTest.__dict__["setUpClass"]
    setUp = base.BridgeProjectsTest.setUp
    wait = base.BridgeProjectsTest.wait
    attach_guardian = base.BridgeProjectsTest.attach_guardian

    def card(self):
        model = self.bridge.messages
        cards = [model.data(model.index(i), model.CARD) for i in range(model.rowCount())]
        return [c for c in cards if c][-1]

    def test_cloud_card_fails_when_recording_the_spend_fails(self):
        from echo_core import cloud
        from echo_core.keys import Keys
        from tests.test_cloud import FakeTransport

        class BrokenLedger(cloud.SpendLedger):
            def add(self, usd):
                raise OSError(28, "No space left on device")
        self.attach_guardian()
        ledger = BrokenLedger(self.dir / "cloud-spend.sealed", Keys(b"k" * 32))
        service = cloud.Cloud(self.bridge.library.settings, cloud.MemoryKeyStore(), ledger,
                              self.guardian, transport=FakeTransport())
        service.set_enabled("openai", True)
        service.save_key("openai", FAKE_KEY)
        self.bridge.attach_cloud(service)
        self.assertEqual(self.bridge.askCloud("Capital of France?"), "")
        self.bridge.approveAction(self.card()["id"])
        self.wait(lambda: self.card()["state"] != "running")
        self.assertEqual(self.card()["state"], "failed")
        self.assertNotIn(FAKE_KEY, self.card()["result"])

    def test_phone_plan_does_not_block_the_window(self):
        from echo_core import phone
        self.attach_guardian()

        class SlowPhone(phone.Phone):
            def devices(self):
                time.sleep(1.5)  # kdeconnect-cli waiting for a phone that does not answer
                return [phone.Device("abc", "Pixel 7")]
        self.bridge._toolbox.phone = SlowPhone()
        started = time.monotonic()
        self.bridge.send("text 07700 900123 on my way")
        self.assertLess(time.monotonic() - started, 0.5)
        self.wait(lambda: self.bridge.messages.rowCount() == 2)
        self.assertEqual(self.card()["tool"], "phone.sms")
        self.assertEqual(self.card()["state"], "pending")


if __name__ == "__main__":
    unittest.main()
