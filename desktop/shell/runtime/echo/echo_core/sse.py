"""Server-sent events as llama-server streams them (OpenAI-compatible chat completions)."""
import json


class StreamError(Exception):
    """The server reported an error inside the stream."""


def iter_sse_data(lines):
    """Yield the data of each event from an iterable of lines (bytes or str).

    Follows the SSE rules that matter here: events end at a blank line, several data lines are
    joined with newlines, comment lines (":") and other fields are ignored, one space after the
    colon is dropped. A last event without a closing blank line is still delivered.
    """
    data = []
    for raw in lines:
        line = raw.decode("utf-8") if isinstance(raw, (bytes, bytearray)) else raw
        line = line.rstrip("\r\n")
        if not line:
            if data:
                yield "\n".join(data)
                data = []
            continue
        if line.startswith(":"):
            continue
        field, _, value = line.partition(":")
        if value.startswith(" "):
            value = value[1:]
        if field == "data":
            data.append(value)
    if data:
        yield "\n".join(data)


def iter_chat_chunks(lines):
    """Yield each chat-completion chunk as a dict until "[DONE]"; raise StreamError on an error event."""
    for data in iter_sse_data(lines):
        if data.strip() == "[DONE]":
            return
        chunk = json.loads(data)
        if "error" in chunk:
            error = chunk["error"]
            raise StreamError(error.get("message", str(error)) if isinstance(error, dict) else str(error))
        yield chunk


def chunk_text(chunk):
    """The answer text a chunk adds ("" when it only carries a role, timings or a finish reason)."""
    choices = chunk.get("choices") or []
    if not choices:
        return ""
    delta = choices[0].get("delta") or {}
    return delta.get("content") or ""
