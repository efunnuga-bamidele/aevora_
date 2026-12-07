"""Catalogue, model library, activation and the E4B/E2B speed check."""
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from echo_core import catalogue as cat
from echo_core.engine import Engine
from echo_core.library import ModelLibrary, Settings, choose_model, measure_tokens_per_second

SHIPPED = Path(__file__).resolve().parents[1] / "catalogue.json"
FAKE = str(Path(__file__).with_name("fake_llama_server.py"))


class CatalogueTest(unittest.TestCase):
    def test_shipped_catalogue(self):
        c = cat.load(SHIPPED)
        self.assertEqual(c.default, "gemma4-e4b")
        self.assertEqual(c.fallback, "gemma4-e2b")
        self.assertEqual(c.fallback_below_tps, 6.0)
        self.assertEqual({m.licence for m in c.models}, {"Apache-2.0"})
        for m in c.models:
            self.assertTrue(m.url.startswith("https://huggingface.co/"), m.id)
            self.assertRegex(m.url, r"/resolve/[0-9a-f]{40}/", m.id)
            self.assertTrue(m.url.endswith("/" + m.file), m.id)

    def test_reasoning_model_and_its_picture_add_on(self):
        c = cat.load(SHIPPED)
        m = c.get("qwen35-4b")
        self.assertEqual((m.name, m.role, m.licence), ("Qwen3.5 4B", "Reasoning", "Apache-2.0"))
        self.assertTrue(m.url.startswith("https://huggingface.co/unsloth/Qwen3.5-4B-GGUF/resolve/"))
        self.assertIsNotNone(m.projector)
        self.assertRegex(m.projector.url, r"/resolve/[0-9a-f]{40}/mmproj-F16\.gguf$")
        # Every file lands in one models folder: a generic upstream name such as
        # mmproj-F16.gguf must not let one model's add-on replace another's.
        files = [f for e in c.models for f in (e.file, e.projector and e.projector.file) if f]
        self.assertEqual(len(files), len(set(files)))

    def test_malformed_entry_is_rejected(self):
        raw = SHIPPED.read_text().replace('"a555b9', '"Z555b9')
        with tempfile.NamedTemporaryFile("w", suffix=".json") as f:
            f.write(raw)
            f.flush()
            with self.assertRaisesRegex(ValueError, "gemma4-e4b"):
                cat.load(f.name)


class FakeEngine:
    def __init__(self, pieces, timings=None):
        self.pieces, self.timings, self.started = pieces, timings, None
        self.last_timings = None

    def start(self, path):
        self.started = path

    def stream_chat(self, messages, max_tokens=None, temperature=None):
        self.max_tokens = max_tokens
        yield from self.pieces
        self.last_timings = self.timings


class LibraryTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.cat = cat.load(SHIPPED)
        self.settings = Settings(self.tmp / "config" / "settings.json")
        self.lib = ModelLibrary(self.cat, self.tmp / "models", self.tmp / "cache", self.settings)

    def install(self, model_id, size=None):
        p = self.lib.path(model_id)
        p.parent.mkdir(parents=True, exist_ok=True)
        with open(p, "wb") as f:
            f.truncate(size if size is not None else self.cat.get(model_id).size)  # sparse

    def test_first_run_until_a_model_is_active(self):
        self.assertTrue(self.lib.needs_first_run())
        with self.assertRaises(ValueError):
            self.lib.activate("gemma4-e4b")
        self.install("gemma4-e4b")
        self.lib.activate("gemma4-e4b")
        self.assertFalse(self.lib.needs_first_run())
        self.assertEqual(Settings(self.settings.path).get("active_model"), "gemma4-e4b")

    def test_truncated_file_is_not_installed(self):
        self.install("gemma4-e2b", size=10)
        self.assertFalse(self.lib.is_installed("gemma4-e2b"))

    def test_entries_report_state(self):
        self.install("qwen35-08b")
        self.lib.activate("qwen35-08b")
        rows = {r["id"]: r for r in self.lib.entries()}
        self.assertTrue(rows["qwen35-08b"]["active"] and rows["qwen35-08b"]["installed"])
        self.assertTrue(rows["gemma4-e4b"]["isDefault"])
        self.assertFalse(rows["gemma4-e4b"]["installed"])

    def test_choose_model_threshold(self):
        self.assertEqual(choose_model(self.cat, 6.0), "gemma4-e4b")
        self.assertEqual(choose_model(self.cat, 12.3), "gemma4-e4b")
        self.assertEqual(choose_model(self.cat, 5.99), "gemma4-e2b")
        self.assertEqual(choose_model(self.cat, 0.0), "gemma4-e2b")

    def test_speed_uses_server_timings(self):
        engine = FakeEngine(["a", "b"], timings={"predicted_per_second": 7.25})
        self.assertEqual(measure_tokens_per_second(engine, "/m.gguf"), 7.25)
        self.assertEqual(engine.max_tokens, 48)

    def test_speed_counts_pieces_without_timings(self):
        ticks = iter([10.0, 12.0])  # first piece at 10 s, end at 12 s
        engine = FakeEngine(["x"] * 9)
        self.assertEqual(measure_tokens_per_second(engine, "/m.gguf", clock=lambda: next(ticks)), 4.0)

    def test_slow_computer_falls_back_to_e2b(self):
        self.install("gemma4-e4b")
        self.install("gemma4-e2b")
        chosen, tps = self.lib.benchmark_default(FakeEngine(["a"], {"predicted_per_second": 3.0}))
        self.assertEqual((chosen, tps), ("gemma4-e2b", 3.0))
        self.assertEqual(self.lib.active_id(), "gemma4-e2b")
        self.assertEqual(self.settings.get("benchmark")["chosen"], "gemma4-e2b")

    def test_fast_computer_keeps_e4b(self):
        self.install("gemma4-e4b")
        chosen, _ = self.lib.benchmark_default(FakeEngine(["a"], {"predicted_per_second": 9.0}))
        self.assertEqual(chosen, "gemma4-e4b")
        self.assertEqual(self.lib.active_id(), "gemma4-e4b")

    def test_fallback_not_on_disk_is_left_for_the_caller_to_fetch(self):
        self.install("gemma4-e4b")
        chosen, _ = self.lib.benchmark_default(FakeEngine(["a"], {"predicted_per_second": 2.0}))
        self.assertEqual(chosen, "gemma4-e2b")
        self.assertIsNone(self.lib.active_id())

    def test_benchmark_against_the_fake_server(self):
        self.install("gemma4-e4b")
        with mock.patch.dict(os.environ, {"XDG_RUNTIME_DIR": str(self.tmp), "FAKE_LLAMA_TPS": "4.5",
                                          "FAKE_LLAMA_LOAD_SECONDS": "0.1"}):
            engine = Engine(server_bin=FAKE, threads=1, health_timeout=10)
            self.addCleanup(engine.stop)
            chosen, tps = self.lib.benchmark_default(engine)
        self.assertEqual((chosen, tps), ("gemma4-e2b", 4.5))


if __name__ == "__main__":
    unittest.main()
