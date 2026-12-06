"""One ECHO window: --ask parsing and the hand-over from a second start to the open window."""
import os
import queue
import socket
import stat
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from echo_core import handoff


class ParseArgsTest(unittest.TestCase):
    def test_no_arguments_opens_echo(self):
        self.assertIsNone(handoff.parse_args([]))

    def test_ask_takes_the_next_argument_whole_even_if_it_looks_like_an_option(self):
        for text in ["why does the burner trip?", "-n", "--help", "--ask", "-platform x",
                     "$(touch pwned); rm -rf ~", "line one\nline two"]:
            self.assertEqual(handoff.parse_args(["--ask", text]), text)

    def test_long_questions_are_cut(self):
        self.assertEqual(len(handoff.parse_args(["--ask", "x" * 5000])), handoff.QUESTION_LIMIT)

    def test_anything_else_is_refused(self):
        for argv in (["--ask"], ["question"], ["--ask", "a", "b"], ["-platform", "offscreen"]):
            with self.assertRaises(ValueError, msg=argv):
                handoff.parse_args(argv)


class MessageTest(unittest.TestCase):
    def test_round_trip(self):
        self.assertEqual(handoff.decode(handoff.encode("5 bar?")), "5 bar?")
        self.assertEqual(handoff.decode(handoff.encode(None)), "")

    def test_malformed_messages_are_ignored(self):
        for data in [b"", b"\xff", b"[]", b'{"ask": 1}', b'{"ask": "a", "run": "b"}', b'{"run": "x"}']:
            self.assertIsNone(handoff.decode(data), data)


class HandOverTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        patcher = mock.patch.dict(os.environ, {"XDG_RUNTIME_DIR": str(self.dir)})
        patcher.start()
        self.addCleanup(patcher.stop)

    def listen(self):
        got = queue.Queue()
        listener = handoff.Listener(handoff.socket_path(), got.put)
        self.addCleanup(listener.close)
        return got

    def test_only_the_first_start_holds_the_lock(self):
        first = handoff.claim(handoff.lock_path())
        self.assertIsNotNone(first)
        self.assertIsNone(handoff.claim(handoff.lock_path()))
        os.close(first)
        again = handoff.claim(handoff.lock_path())
        self.assertIsNotNone(again)
        os.close(again)

    def test_a_second_start_hands_its_question_to_the_open_window(self):
        got = self.listen()
        nasty = "$(touch pwned) `id`; it's 5 bar\n--help"
        self.assertTrue(handoff.hand_over(handoff.socket_path(), nasty, wait=2))
        self.assertEqual(got.get(timeout=2), nasty)
        self.assertTrue(handoff.hand_over(handoff.socket_path(), None, wait=2))
        self.assertEqual(got.get(timeout=2), "")  # just come forward

    def test_socket_and_folder_are_private(self):
        self.listen()
        folder = handoff.socket_path().parent
        self.assertEqual(stat.S_IMODE(folder.stat().st_mode), 0o700)
        self.assertEqual(stat.S_IMODE(handoff.socket_path().stat().st_mode) & 0o077, 0)

    def test_a_stale_socket_from_a_crashed_echo_is_replaced(self):
        stale = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        stale.bind(str(handoff.socket_path()))
        stale.close()  # the file stays, nobody listens
        got = self.listen()
        self.assertTrue(handoff.hand_over(handoff.socket_path(), "hello", wait=2))
        self.assertEqual(got.get(timeout=2), "hello")

    def test_garbage_on_the_socket_is_not_passed_on(self):
        got = self.listen()
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.connect(str(handoff.socket_path()))
            s.sendall(b'{"ask": "a", "exec": "rm"}\n')
            s.shutdown(socket.SHUT_WR)
            self.assertEqual(s.recv(16), b"")
        self.assertTrue(handoff.hand_over(handoff.socket_path(), "after", wait=2))
        self.assertEqual(got.get(timeout=2), "after")

    def test_no_window_open_gives_up(self):
        self.assertFalse(handoff.hand_over(handoff.socket_path(), "x", wait=0.3))


if __name__ == "__main__":
    unittest.main()
