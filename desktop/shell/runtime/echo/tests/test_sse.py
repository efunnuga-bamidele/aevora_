"""Streaming parse of llama-server's OpenAI-compatible SSE."""
import json
import unittest

from echo_core.sse import StreamError, chunk_text, iter_chat_chunks, iter_sse_data


def ev(obj):
    return f"data: {json.dumps(obj)}\n"


class SseTest(unittest.TestCase):
    def test_events_split_on_blank_lines_with_comments_and_crlf(self):
        lines = [b": keep-alive\r\n", b"data: one\r\n", b"\r\n", b"event: x\n", b"data:two\n",
                 b"data:  three\n", b"\n"]
        self.assertEqual(list(iter_sse_data(lines)), ["one", "two\n three"])

    def test_last_event_without_blank_line_is_delivered(self):
        self.assertEqual(list(iter_sse_data(["data: tail"])), ["tail"])

    def test_chat_text_until_done(self):
        lines = [ev({"choices": [{"delta": {"role": "assistant", "content": None}}]}), "\n",
                 ev({"choices": [{"delta": {"content": "Olá"}}]}), "\n",
                 ev({"choices": [{"delta": {"content": " mundo"}}]}), "\n",
                 ev({"choices": [{"delta": {}, "finish_reason": "stop"}], "timings": {"predicted_per_second": 9.5}}), "\n",
                 "data: [DONE]\n", "\n",
                 ev({"choices": [{"delta": {"content": "after done"}}]}), "\n"]
        chunks = list(iter_chat_chunks(lines))
        self.assertEqual("".join(chunk_text(c) for c in chunks), "Olá mundo")
        self.assertEqual(chunks[-1]["timings"]["predicted_per_second"], 9.5)

    def test_utf8_bytes_are_decoded(self):
        lines = [ev({"choices": [{"delta": {"content": "café ☕"}}]}).encode("utf-8"), b"\n"]
        self.assertEqual(chunk_text(next(iter_chat_chunks(lines))), "café ☕")

    def test_error_event_raises(self):
        with self.assertRaisesRegex(StreamError, "context full"):
            list(iter_chat_chunks([ev({"error": {"message": "context full"}}), "\n"]))

    def test_chunk_without_choices_has_no_text(self):
        self.assertEqual(chunk_text({"choices": []}), "")
        self.assertEqual(chunk_text({}), "")


if __name__ == "__main__":
    unittest.main()
