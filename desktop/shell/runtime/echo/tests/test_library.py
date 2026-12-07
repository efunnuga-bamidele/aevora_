"""Catalogue, model library, activation and the E4B/E2B speed check."""
import datetime
import json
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
        for m in c.models:  # E26: Apache 2.0 or MIT, or a licence the person accepts first
            self.assertTrue(m.licence in cat.OPEN_LICENCES or m.requires_acceptance, m.id)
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

    # --- E26: Llama 3.2 3B and its licence terms ---------------------------------------------
    def test_llama_is_pinned_and_needs_its_licence_accepted(self):
        m = cat.load(SHIPPED).get("llama32-3b")
        self.assertEqual(m.url, "https://huggingface.co/bartowski/Llama-3.2-3B-Instruct-GGUF/resolve/"
                                "5ab33fa94d1d04e903623ae72c95d1696f09f9e8/Llama-3.2-3B-Instruct-Q4_K_M.gguf")
        self.assertEqual((m.size, m.sha256), (2019377696, "6c1a2b41161032677be168d354123594c0e6e67d2b9227c84f296ad037c728ff"))
        self.assertEqual(m.licence, "Llama 3.2 Community License")
        self.assertTrue(m.requires_acceptance)
        self.assertEqual(m.licence_url, "https://www.llama.com/llama3_2/license/")
        self.assertEqual(m.acceptable_use_url, "https://www.llama.com/llama3_2/use-policy/")
        self.assertIsNone(m.projector)
        self.assertFalse(cat.load(SHIPPED).get("gemma4-e4b").requires_acceptance)

    def load_with(self, model_id, **changes):
        raw = json.loads(SHIPPED.read_text())
        item = next(i for i in raw["models"] if i["id"] == model_id)
        for key, value in changes.items():
            if value is None:
                item.pop(key, None)
            else:
                item[key] = value
        with tempfile.NamedTemporaryFile("w", suffix=".json") as f:
            f.write(json.dumps(raw))
            f.flush()
            return cat.load(f.name)

    def test_licence_terms_are_checked(self):
        bad = [{"requires_acceptance": None},  # a custom licence with no prompt
               {"requires_acceptance": False},
               {"requires_acceptance": "yes"},
               {"licence_url": "http://www.llama.com/llama3_2/license/"},
               {"licence_url": None},
               {"acceptable_use_url": ""},
               {"licence_summary": None},  # the dialog would have nothing to say
               {"licence_summary": "  "}]
        for changes in bad:
            with self.subTest(changes), self.assertRaisesRegex(ValueError, "llama32-3b"):
                self.load_with("llama32-3b", **changes)
        with self.assertRaisesRegex(ValueError, "ministral3-3b"):
            self.load_with("ministral3-3b", licence="Some Other Licence")
        # an Apache-2.0 model may still ask first
        self.assertTrue(self.load_with("ministral3-3b", **{
            "requires_acceptance": True, "licence_url": "https://example.org/l",
            "acceptable_use_url": "https://example.org/u", "licence_summary": "Some terms."}
        ).get("ministral3-3b").requires_acceptance)

    # --- the Android ECHO models: every one pinned, and the custom licences ask first ----------
    ANDROID = {"qwen3-06b": "Apache-2.0", "deepseek-r1-15b": "MIT", "gemma3-1b": "Gemma Terms of Use",
               "qwen25-15b": "Apache-2.0", "smollm2-17b": "Apache-2.0",
               "lfm25-12b-thinking": "LFM Open License v1.0", "lfm3-17b": "LFM Open License v1.0",
               "phi4-mini": "MIT", "qwen3-17b": "Apache-2.0", "qwen25-coder-15b": "Apache-2.0",
               "qwen25-math-15b": "Apache-2.0", "qwen25-coder-3b": "Qwen Research License"}

    def test_android_models_are_pinned_with_their_licences(self):
        c = cat.load(SHIPPED)
        for model_id, licence in self.ANDROID.items():
            m = c.get(model_id)
            self.assertEqual(m.licence, licence, model_id)
            self.assertEqual(m.requires_acceptance, licence not in cat.OPEN_LICENCES, model_id)
            if m.requires_acceptance:
                self.assertTrue(m.licence_url.startswith("https://") and m.licence_summary, model_id)
        self.assertEqual(c.get("phi4-mini").role, "Technical")
        self.assertEqual(c.get("qwen25-math-15b").role, "Maths")
        self.assertIn("Prohibited Use", c.get("gemma3-1b").licence_summary)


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

    def test_licence_acceptance_is_kept_per_model_and_licence_address(self):
        self.assertTrue(self.lib.licence_accepted("gemma4-e4b"))  # Apache 2.0: nothing to accept
        self.assertFalse(self.lib.licence_accepted("llama32-3b"))
        rows = {r["id"]: r for r in self.lib.entries()}
        self.assertTrue(rows["llama32-3b"]["requiresAcceptance"])
        self.assertFalse(rows["llama32-3b"]["licenceAccepted"])
        self.assertEqual(rows["llama32-3b"]["licence"], "Llama 3.2 Community License")
        self.assertEqual(rows["llama32-3b"]["licenceUrl"], "https://www.llama.com/llama3_2/license/")
        self.assertIn("Built with Llama", rows["llama32-3b"]["licenceSummary"])  # the dialog's text
        when = datetime.datetime(2026, 12, 7, 9, 30, tzinfo=datetime.timezone.utc)
        self.lib.accept_licence("llama32-3b", now=when)
        stored = Settings(self.settings.path).get("accepted_licences")  # on disk, read afresh
        self.assertEqual(stored, {"llama32-3b": {
            "licence": "Llama 3.2 Community License",
            "licence_url": "https://www.llama.com/llama3_2/license/",
            "accepted_at": "2026-12-07T09:30:00+00:00"}})
        self.assertTrue(ModelLibrary(self.cat, self.lib.models_dir, self.lib.staging_dir,
                                     Settings(self.settings.path)).licence_accepted("llama32-3b"))
        # a new licence address asks again
        stored["llama32-3b"]["licence_url"] = "https://www.llama.com/llama3_1/license/"
        self.settings.set(accepted_licences=stored)
        self.assertFalse(self.lib.licence_accepted("llama32-3b"))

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
