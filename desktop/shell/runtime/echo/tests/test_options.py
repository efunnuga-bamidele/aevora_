"""Engine options in settings.json: defaults, round trip, out-of-range values."""
import json
import tempfile
import unittest
from pathlib import Path

from echo_core import options
from echo_core.library import Settings


class OptionsTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.path = Path(tmp.name, "aevora", "echo", "settings.json")

    def test_defaults_without_a_file(self):
        self.assertEqual(options.load(Settings(self.path)), options.EngineOptions(4096, 0, None))

    def test_round_trip_keeps_other_settings(self):
        Settings(self.path).set(active_model="gemma4-e2b")
        options.save(Settings(self.path), 8192, 4, 0.7)
        again = Settings(self.path)
        self.assertEqual(options.load(again), options.EngineOptions(8192, 4, 0.7))
        self.assertEqual(again.get("active_model"), "gemma4-e2b")
        self.assertEqual(json.loads(self.path.read_text())["engine"],
                         {"context": 8192, "threads": 4, "temperature": 0.7})

    def test_out_of_range_is_refused_on_save_and_ignored_on_load(self):
        s = Settings(self.path)
        for bad in ((100, 0, None), (4096, -1, None), (4096, 0, 3.5), (4096, True, None)):
            with self.assertRaises(ValueError):
                options.save(s, *bad)
        s.set(engine={"context": "big", "threads": 2, "temperature": 9})
        self.assertEqual(options.load(Settings(self.path)), options.EngineOptions(4096, 2, None))


if __name__ == "__main__":
    unittest.main()
