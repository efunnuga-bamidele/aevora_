"""Engine lifecycle against a fake llama-server (tests/fake_llama_server.py)."""
import json
import os
import stat
import tempfile
import threading
import time
import unittest
from pathlib import Path
from unittest import mock

from echo_core.engine import Engine, EngineError

FAKE = str(Path(__file__).with_name("fake_llama_server.py"))


class EngineTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.argv_file = os.path.join(self.tmp.name, "argv.json")
        env = {"XDG_RUNTIME_DIR": self.tmp.name, "FAKE_LLAMA_ARGV": self.argv_file,
               "FAKE_LLAMA_MODE": "normal", "FAKE_LLAMA_LOAD_SECONDS": "0.3"}
        patcher = mock.patch.dict(os.environ, env)
        patcher.start()
        self.addCleanup(patcher.stop)
        self.engine = Engine(server_bin=FAKE, threads=2, health_timeout=10, stop_grace=0.5)
        self.addCleanup(self.engine.stop)

    def test_start_waits_for_health_binds_localhost_and_keeps_key_off_argv(self):
        started = time.monotonic()
        self.engine.start("/models/m.gguf")
        self.assertGreaterEqual(time.monotonic() - started, 0.25)  # waited out the 503s
        self.assertTrue(self.engine.running)
        argv = json.loads(Path(self.argv_file).read_text())
        self.assertEqual(argv[argv.index("--host") + 1], "127.0.0.1")
        self.assertEqual(argv[argv.index("-m") + 1], "/models/m.gguf")
        self.assertIn("--no-webui", argv)
        key_file = Path(argv[argv.index("--api-key-file") + 1])
        self.assertEqual(stat.S_IMODE(key_file.stat().st_mode), 0o600)
        self.assertNotIn(key_file.read_text().strip(), " ".join(argv))
        self.assertNotIn("--api-key", argv)

    def test_streams_the_answer(self):
        self.engine.start("/models/m.gguf")
        text = "".join(self.engine.stream_chat([{"role": "user", "content": "What is 2+2?"}]))
        self.assertEqual(text, "Hello, Dele! 2 + 2 = 4.")

    def test_wrong_key_is_refused(self):
        self.engine.start("/models/m.gguf")
        self.engine._token = "not-the-key"
        with self.assertRaisesRegex(EngineError, "HTTP 401"):
            list(self.engine.stream_chat([{"role": "user", "content": "hi"}]))

    def test_stop_ends_the_process_and_removes_the_key(self):
        self.engine.start("/models/m.gguf")
        proc = self.engine._proc
        key_file = self.engine._key_file
        self.engine.stop()
        self.assertIsNotNone(proc.poll())
        self.assertFalse(self.engine.running)
        self.assertFalse(key_file.exists())

    def test_same_model_is_not_restarted_another_is(self):
        self.engine.start("/models/a.gguf")
        first = self.engine._proc
        self.engine.start("/models/a.gguf")
        self.assertIs(self.engine._proc, first)
        self.engine.start("/models/b.gguf")
        self.assertIsNot(self.engine._proc, first)
        self.assertIsNotNone(first.poll())

    def test_crash_while_loading_raises_and_cleans_up(self):
        os.environ["FAKE_LLAMA_MODE"] = "crash"
        with self.assertRaisesRegex(EngineError, "exit code 3"):
            self.engine.start("/models/m.gguf")
        self.assertFalse(self.engine.running)
        self.assertEqual(list(Path(self.tmp.name, "aevora-echo").glob("*.key")), [])

    def test_missing_binary_raises(self):
        engine = Engine(server_bin=os.path.join(self.tmp.name, "nope"), threads=1)
        with self.assertRaises(EngineError):
            engine.start("/models/m.gguf")

    def test_cancel_stops_a_long_answer_quickly(self):
        os.environ["FAKE_LLAMA_MODE"] = "slow"
        self.engine.start("/models/m.gguf")
        received = []
        threading.Timer(0.5, self.engine.cancel).start()
        started = time.monotonic()
        for piece in self.engine.stream_chat([{"role": "user", "content": "long"}]):
            received.append(piece)
        self.assertLess(time.monotonic() - started, 1.5)
        self.assertLess(len(received), 10)

    # --- E18: Stop frees the engine within 3 s -------------------------------------------
    def test_stop_restarts_a_server_still_generating_after_three_seconds(self):
        os.environ["FAKE_LLAMA_MODE"] = "hang"
        self.engine.start("/models/m.gguf")
        first = self.engine._proc
        threading.Timer(0.5, self.engine.cancel).start()
        started = time.monotonic()
        received = list(self.engine.stream_chat([{"role": "user", "content": "long"}]))
        self.assertLess(time.monotonic() - started, 1.5)  # output halts within 1 s of Stop
        self.assertLess(len(received), 10)
        while self.engine._proc is first and time.monotonic() - started < 6:
            time.sleep(0.05)
        freed = time.monotonic() - started - 0.5
        self.assertIsNot(self.engine._proc, first)  # the stuck server was replaced
        # stop() lets go of the process before it has finished exiting, so wait for it here
        # rather than catching it mid-exit (the old poll() failed now and then on a busy host).
        self.assertIsNotNone(first.wait(timeout=5))
        self.assertLess(freed, 3.0 + 2.0)  # 3 s wait, then at most a fast restart
        with self.engine._lock:  # the restart has finished: same model, ready and idle
            self.assertTrue(self.engine.running)
            self.assertEqual(self.engine.model_path, "/models/m.gguf")
            self.assertFalse(self.engine._busy())

    def test_stop_leaves_a_server_that_stopped_generating_alone(self):
        os.environ["FAKE_LLAMA_MODE"] = "slow"
        engine = Engine(server_bin=FAKE, threads=2, health_timeout=10, stop_grace=0.5, free_after=1.0)
        self.addCleanup(engine.stop)
        engine.start("/models/m.gguf")
        first = engine._proc
        threading.Timer(0.5, engine.cancel).start()
        list(engine.stream_chat([{"role": "user", "content": "long"}]))
        time.sleep(1.5)
        self.assertIs(engine._proc, first)
        self.assertTrue(engine.running)

    def test_a_question_asked_right_after_stop_is_not_killed_by_its_restart(self):
        os.environ["FAKE_LLAMA_MODE"] = "hang"  # the stopped answer keeps the server busy
        engine = Engine(server_bin=FAKE, threads=2, health_timeout=10, stop_grace=0.5, free_after=1.0)
        self.addCleanup(engine.stop)
        engine.start("/models/m.gguf")
        first = engine._proc
        threading.Timer(0.5, engine.cancel).start()
        list(engine.stream_chat([{"role": "user", "content": "long"}]))
        engine.start("/models/m.gguf")  # the person sends again before the 1 s check: no-op
        started = time.monotonic()
        again = list(engine.stream_chat([{"role": "user", "content": "again"}], max_tokens=10))
        self.assertGreater(time.monotonic() - started, 1.0)  # it ran past the check
        self.assertEqual(again, ["word "] * 10)  # the whole new answer
        self.assertIs(engine._proc, first)  # no restart
        self.assertTrue(engine.running)

    # --- E17: the picture add-on is passed to llama-server ---------------------------------
    def test_mmproj_is_passed_and_changing_it_restarts(self):
        self.engine.start("/models/m.gguf")
        first = self.engine._proc
        self.assertNotIn("--mmproj", json.loads(Path(self.argv_file).read_text()))
        self.engine.start("/models/m.gguf", "/models/mmproj-m.gguf")
        self.assertIsNot(self.engine._proc, first)
        argv = json.loads(Path(self.argv_file).read_text())
        self.assertEqual(argv[argv.index("--mmproj") + 1], "/models/mmproj-m.gguf")
        second = self.engine._proc
        self.engine.start("/models/m.gguf", "/models/mmproj-m.gguf")
        self.assertIs(self.engine._proc, second)

    def test_stubborn_server_is_killed_after_the_grace_period(self):
        os.environ["FAKE_LLAMA_MODE"] = "stubborn"
        self.engine.start("/models/m.gguf")
        proc = self.engine._proc
        started = time.monotonic()
        self.engine.stop()
        self.assertIsNotNone(proc.poll())
        self.assertLess(time.monotonic() - started, 2.0)

    def test_stops_after_idling(self):
        now = [1000.0]
        engine = Engine(server_bin=FAKE, threads=1, idle_seconds=600, clock=lambda: now[0])
        self.addCleanup(engine.stop)
        engine.start("/models/m.gguf")
        now[0] += 599
        self.assertFalse(engine.stop_if_idle())
        now[0] += 2
        self.assertTrue(engine.stop_if_idle())
        self.assertFalse(engine.running)


if __name__ == "__main__":
    unittest.main()
