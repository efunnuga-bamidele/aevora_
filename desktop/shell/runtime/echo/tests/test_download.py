"""Model download: resume, size and SHA-256 checks, cancel, host allow-list."""
import hashlib
import tempfile
import threading
import unittest
from dataclasses import replace
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from echo_core import download as dl
from echo_core.catalogue import ModelEntry

PAYLOAD = bytes(range(256)) * 9000  # about 2.3 MB, several chunks


class Server(ThreadingHTTPServer):
    payload = PAYLOAD
    honour_range = True
    ranges = []


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_GET(self):
        body = self.server.payload
        rng = self.headers.get("Range")
        self.server.ranges.append(rng)
        if rng and self.server.honour_range:
            start = int(rng.split("=")[1].rstrip("-"))
            self.send_response(206)
            self.send_header("Content-Range", f"bytes {start}-{len(body) - 1}/{len(body)}")
            body = body[start:]
        else:
            self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass


class DownloadTest(unittest.TestCase):
    def setUp(self):
        self.server = Server(("127.0.0.1", 0), Handler)
        self.server.ranges = []
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.models = Path(tmp.name, "models")
        self.staging = Path(tmp.name, "cache")
        self.entry = ModelEntry(
            id="m", name="Test model", role="General", description="", file="m.gguf",
            url=f"http://127.0.0.1:{self.server.server_port}/m.gguf", size=len(PAYLOAD),
            sha256=hashlib.sha256(PAYLOAD).hexdigest(), licence="Apache-2.0")

    def fetch(self, entry=None, **kw):
        return dl.download(entry or self.entry, self.models, self.staging,
                           allowed_hosts={"127.0.0.1"}, allowed_schemes=("http",), **kw)

    def part(self):
        return dl.staging_path(self.entry, self.staging)

    def test_full_download_lands_in_models_dir(self):
        seen = []
        path = self.fetch(progress=lambda done, total: seen.append((done, total)))
        self.assertEqual(path, self.models / "m.gguf")
        self.assertEqual(path.read_bytes(), PAYLOAD)
        self.assertEqual(seen[-1], (len(PAYLOAD), len(PAYLOAD)))
        self.assertFalse(self.part().exists())

    def test_resumes_from_a_partial_file(self):
        self.staging.mkdir(parents=True)
        self.part().write_bytes(PAYLOAD[:1000])
        path = self.fetch()
        self.assertEqual(self.server.ranges, ["bytes=1000-"])
        self.assertEqual(path.read_bytes(), PAYLOAD)

    def test_server_ignoring_the_range_starts_again(self):
        self.server.honour_range = False
        self.staging.mkdir(parents=True)
        self.part().write_bytes(b"x" * 1000)
        self.assertEqual(self.fetch().read_bytes(), PAYLOAD)

    def test_checksum_mismatch_deletes_the_file(self):
        bad = replace(self.entry, sha256="0" * 64)
        with self.assertRaises(dl.ChecksumError):
            self.fetch(bad)
        self.assertFalse((self.models / "m.gguf").exists())
        self.assertFalse(dl.staging_path(bad, self.staging).exists())

    def test_corrupted_partial_file_is_caught_after_resume(self):
        self.staging.mkdir(parents=True)
        self.part().write_bytes(b"\0" * 1000)  # wrong bytes in the part already on disk
        with self.assertRaises(dl.ChecksumError):
            self.fetch()
        self.assertFalse((self.models / "m.gguf").exists())
        self.assertFalse(self.part().exists())

    def test_larger_than_expected_is_refused(self):
        small = replace(self.entry, size=1000)
        with self.assertRaises(dl.ChecksumError):
            self.fetch(small)
        self.assertFalse((self.models / "m.gguf").exists())

    def test_cancel_keeps_the_partial_file_for_resume(self):
        with self.assertRaises(dl.DownloadCancelled):
            self.fetch(progress=lambda d, t: None, cancelled=lambda: self.part().exists()
                       and self.part().stat().st_size > 0)
        kept = self.part().stat().st_size
        self.assertGreater(kept, 0)
        self.assertLess(kept, len(PAYLOAD))
        self.assertEqual(self.fetch().read_bytes(), PAYLOAD)
        self.assertEqual(self.server.ranges[-1], f"bytes={kept}-")

    def test_host_not_on_the_allow_list_is_refused(self):
        with self.assertRaisesRegex(dl.DownloadError, "not an allowed download host"):
            dl.download(self.entry, self.models, self.staging)  # default: https huggingface.co only
        self.assertEqual(self.server.ranges, [])

    # --- E17: the picture add-on is fetched through the same checks ------------------------
    def library(self, sha256):
        from echo_core.catalogue import Catalogue, Projector
        from echo_core.library import ModelLibrary
        projector = Projector("Test add-on", "mmproj-m.gguf", self.entry.url, len(PAYLOAD), sha256)
        entry = replace(self.entry, projector=projector)
        return ModelLibrary(Catalogue((entry,), "m", "m", 6.0), self.models, self.staging, None)

    def test_projector_downloads_and_is_installed(self):
        lib = self.library(hashlib.sha256(PAYLOAD).hexdigest())
        self.assertFalse(lib.projector_installed("m"))
        path = lib.download_projector("m", allowed_hosts={"127.0.0.1"}, allowed_schemes=("http",))
        self.assertEqual(path, self.models / "mmproj-m.gguf")
        self.assertTrue(lib.projector_installed("m"))

    def test_projector_with_the_wrong_hash_is_deleted(self):
        lib = self.library("1" * 64)
        with self.assertRaises(dl.ChecksumError):
            lib.download_projector("m", allowed_hosts={"127.0.0.1"}, allowed_schemes=("http",))
        self.assertFalse((self.models / "mmproj-m.gguf").exists())
        self.assertFalse(lib.projector_installed("m"))

    def test_projector_host_is_checked_and_catalogue_rejects_a_bad_hash(self):
        import json
        from echo_core import catalogue
        lib = self.library(hashlib.sha256(PAYLOAD).hexdigest())
        with self.assertRaisesRegex(dl.DownloadError, "not an allowed download host"):
            lib.download_projector("m")
        raw = json.loads((Path(catalogue.__file__).parents[1] / "catalogue.json").read_text())
        raw["models"][0]["projector"]["sha256"] = "not-a-hash"
        bad = self.models.parent / "bad.json"
        bad.write_text(json.dumps(raw))
        with self.assertRaisesRegex(ValueError, "malformed projector"):
            catalogue.load(bad)

    # --- E26: a model whose licence needs accepting is not fetched before it is ---------------
    def test_download_refuses_until_the_licence_is_accepted(self):
        from echo_core.catalogue import Catalogue
        from echo_core.library import LicenceNotAccepted, ModelLibrary, Settings
        entry = replace(self.entry, licence="Llama 3.2 Community License", requires_acceptance=True,
                        licence_url="https://www.llama.com/llama3_2/license/",
                        acceptable_use_url="https://www.llama.com/llama3_2/use-policy/")
        settings = Settings(self.models.parent / "settings.json")
        lib = ModelLibrary(Catalogue((entry,), "m", "m", 6.0), self.models, self.staging, settings)
        local = {"allowed_hosts": {"127.0.0.1"}, "allowed_schemes": ("http",)}
        with self.assertRaisesRegex(LicenceNotAccepted, "Llama 3.2 Community License"):
            lib.download("m", **local)
        self.assertEqual(self.server.ranges, [])  # nothing was asked of the server
        self.assertFalse((self.models / "m.gguf").exists())
        self.assertFalse(self.part().exists())
        lib.accept_licence("m")
        self.assertEqual(lib.download("m", **local).read_bytes(), PAYLOAD)

    def test_projector_also_waits_for_the_licence(self):
        from echo_core.catalogue import Catalogue, Projector
        from echo_core.library import LicenceNotAccepted, ModelLibrary, Settings
        projector = Projector("Test add-on", "mmproj-m.gguf", self.entry.url, len(PAYLOAD),
                              hashlib.sha256(PAYLOAD).hexdigest())
        entry = replace(self.entry, projector=projector, licence="Gemma Terms of Use",
                        requires_acceptance=True, licence_url="https://ai.google.dev/gemma/terms",
                        acceptable_use_url="https://ai.google.dev/gemma/prohibited_use_policy")
        lib = ModelLibrary(Catalogue((entry,), "m", "m", 6.0), self.models, self.staging,
                           Settings(self.models.parent / "settings.json"))
        local = {"allowed_hosts": {"127.0.0.1"}, "allowed_schemes": ("http",)}
        with self.assertRaises(LicenceNotAccepted):
            lib.download_projector("m", **local)
        self.assertEqual(self.server.ranges, [])
        self.assertFalse(lib.projector_installed("m"))
        lib.accept_licence("m")
        self.assertEqual(lib.download_projector("m", **local), self.models / "mmproj-m.gguf")

    def test_already_installed_file_is_not_fetched_again(self):
        self.models.mkdir(parents=True)
        (self.models / "m.gguf").write_bytes(PAYLOAD)
        self.fetch()
        self.assertEqual(self.server.ranges, [])


if __name__ == "__main__":
    unittest.main()
