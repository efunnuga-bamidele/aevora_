"""Cloud providers (E25): request shapes, parsing, review grants, cap, filters, NetGate.

No test reaches a real provider: a fake transport stands in for the network, and every key
here is made up.
"""
import json
import tempfile
import threading
import unittest
import unittest.mock
from pathlib import Path

from echo_core import cloud, netgate
from echo_core.guardian import AuditLog, Decision, GrantRefused, Guardian
from echo_core.keys import Keys
from echo_core.library import Settings

FAKE_KEY = "test-not-a-real-key-7Q2Z"  # made up; never sent anywhere
DEC_2026 = 1796000000.0                # 2026-12-29
JAN_2027 = 1798000000.0                # 2027-01-21

ANSWERS = {
    "openai": {"choices": [{"message": {"role": "assistant", "content": "Paris."}}],
               "usage": {"prompt_tokens": 12, "completion_tokens": 3}},
    "gemini": {"candidates": [{"content": {"role": "model", "parts": [{"text": "Paris."}]}}],
               "usageMetadata": {"promptTokenCount": 12, "candidatesTokenCount": 3,
                                 "thoughtsTokenCount": 5}},
    "anthropic": {"content": [{"type": "text", "text": "Paris."}],
                  "usage": {"input_tokens": 12, "output_tokens": 3}},
}


class FakeTransport:
    def __init__(self, status=200, body=None):
        self.calls, self.status, self.body = [], status, body
        self.raw = None  # bytes sent back as they are (an answer that is not JSON)

    def __call__(self, method, url, headers, body, timeout):
        self.calls.append({"method": method, "url": url, "headers": headers,
                           "body": json.loads(body), "timeout": timeout})
        provider = next(p.id for p in cloud.PROVIDERS if p.host in url)
        if self.raw is not None:
            return self.status, self.raw
        return self.status, json.dumps(self.body or ANSWERS[provider]).encode()


class CloudTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        self.now = DEC_2026
        self.audit = AuditLog(self.dir / "audit.db", clock=lambda: self.now)
        self.addCleanup(self.audit.close)
        self.guardian = Guardian(self.audit, clock=lambda: self.now)
        self.settings = Settings(self.dir / "settings.json")
        self.keys = cloud.MemoryKeyStore()
        self.ledger = cloud.SpendLedger(self.dir / "cloud-spend.sealed", Keys(b"k" * 32),
                                        clock=lambda: self.now)
        self.transport = FakeTransport()
        self.cloud = cloud.Cloud(self.settings, self.keys, self.ledger, self.guardian,
                                 transport=self.transport)

    def turn_on(self, provider="openai"):
        self.cloud.set_enabled(provider, True)
        self.cloud.save_key(provider, FAKE_KEY)

    def approved(self, provider, text):
        plan = self.cloud.plan(provider, text)
        verdict = self.guardian.evaluate(plan)
        self.assertIs(verdict.decision, Decision.ASK_FIRST)
        return plan, self.guardian.approve(plan, verdict)

    def ask(self, provider, text):
        return self.cloud.execute(*self.approved(provider, text))


class RequestShapeTest(CloudTest):
    def test_openai_chat_completions(self):
        self.turn_on("openai")
        answer, _ = self.ask("openai", "Capital of France?")
        call = self.transport.calls[0]
        self.assertEqual(call["url"], "https://api.openai.com/v1/chat/completions")
        self.assertEqual(call["headers"]["Authorization"], f"Bearer {FAKE_KEY}")
        self.assertEqual(call["body"], {"model": "gpt-6.1-terra", "max_completion_tokens": 1024,
                                        "messages": [{"role": "user", "content": "Capital of France?"}]})
        self.assertEqual(call["timeout"], 60)
        self.assertEqual((answer.text, answer.input_tokens, answer.output_tokens), ("Paris.", 12, 3))

    def test_gemini_generate_content(self):
        self.turn_on("gemini")
        answer, _ = self.ask("gemini", "Capital of France?")
        call = self.transport.calls[0]
        self.assertEqual(call["url"], "https://generativelanguage.googleapis.com/v1beta/models/"
                                      "gemini-4-hydrogen:generateContent")
        self.assertEqual(call["headers"]["x-goog-api-key"], FAKE_KEY)
        self.assertNotIn(FAKE_KEY, call["url"])
        self.assertEqual(call["body"], {"contents": [{"role": "user", "parts": [{"text": "Capital of France?"}]}],
                                        "generationConfig": {"maxOutputTokens": 1024}})
        self.assertEqual((answer.text, answer.output_tokens), ("Paris.", 8))  # thinking is output

    def test_anthropic_messages(self):
        self.turn_on("anthropic")
        answer, _ = self.ask("anthropic", "Capital of France?")
        call = self.transport.calls[0]
        self.assertEqual(call["url"], "https://api.anthropic.com/v1/messages")
        self.assertEqual(call["headers"]["x-api-key"], FAKE_KEY)
        self.assertEqual(call["headers"]["anthropic-version"], "2023-06-01")
        self.assertEqual(call["body"], {"model": "claude-haiku-5-5", "max_tokens": 1024,
                                        "messages": [{"role": "user", "content": "Capital of France?"}]})
        self.assertEqual(answer.text, "Paris.")

    def test_model_name_is_editable(self):
        self.turn_on("anthropic")
        self.cloud.set_model("anthropic", "claude-renamed-6")
        self.ask("anthropic", "Hi")
        self.assertEqual(self.transport.calls[0]["body"]["model"], "claude-renamed-6")
        with self.assertRaises(ValueError):
            self.cloud.set_model("anthropic", "../../etc")

    def test_bad_answers(self):
        with self.assertRaises(cloud.CloudError):
            cloud.parse_response("openai", {"error": {"message": "nope"}})
        with self.assertRaises(cloud.CloudError):
            cloud.parse_response("anthropic", {"content": [], "usage": {}})
        self.turn_on("openai")
        self.transport.status = 401
        self.transport.body = {"error": {"message": f"Incorrect API key provided: {FAKE_KEY[:6]}"}}
        with self.assertRaises(cloud.CloudError) as raised:
            self.ask("openai", "Hi")
        self.assertNotIn(FAKE_KEY[:6], str(raised.exception))
        self.assertEqual(self.ledger.total(), 0.0)


class SafetyTest(CloudTest):
    def test_off_by_default(self):
        self.assertEqual(self.cloud.ready(), [])
        with self.assertRaises(cloud.CloudRefused):
            self.cloud.plan("openai", "Hi")
        self.cloud.set_enabled("openai", True)
        with self.assertRaises(cloud.CloudRefused):  # no key yet
            self.cloud.plan("openai", "Hi")
        self.assertEqual(self.transport.calls, [])

    def test_no_preset_sends_by_itself(self):
        self.guardian.settings = None
        self.guardian._preset = "autopilot"
        self.turn_on()
        verdict = self.guardian.evaluate(self.cloud.plan("openai", "Hi"))
        self.assertIs(verdict.decision, Decision.ASK_FIRST)

    def test_cap_blocks_before_the_network(self):
        self.turn_on()
        self.cloud.set_cap(0.05)
        self.ledger.add(0.05)
        with self.assertRaises(cloud.CloudRefused) as raised:
            self.cloud.plan("openai", "Hi")
        self.assertIn("cap", str(raised.exception))
        self.assertEqual(self.transport.calls, [])

    def test_cap_reached_after_approval_still_blocks(self):
        self.turn_on()
        self.cloud.set_cap(1.00)
        plan, grant = self.approved("openai", "Hi")
        self.ledger.add(1.00)  # another question spent the rest meanwhile
        with self.assertRaises(cloud.CloudRefused):
            self.cloud.execute(plan, grant)
        self.assertEqual(self.transport.calls, [])

    def test_question_that_could_pass_the_cap_is_refused(self):
        self.turn_on()
        self.cloud.set_cap(0.01)  # one answer of 1,024 tokens could cost more
        with self.assertRaises(cloud.CloudRefused):
            self.cloud.plan("openai", "Hi")
        self.assertEqual(self.transport.calls, [])

    def test_spending_adds_up_and_month_rolls_over(self):
        self.turn_on()
        _, usd = self.ask("openai", "Hi")
        self.assertAlmostEqual(usd, (12 * 2.50 + 3 * 15.00) / 1_000_000)
        self.assertAlmostEqual(self.ledger.total(), usd)
        self.assertNotIn(b"month", (self.dir / "cloud-spend.sealed").read_bytes())  # sealed
        self.now = JAN_2027
        self.assertEqual(self.ledger.total(), 0.0)
        self.ledger.add(0.25)
        self.assertAlmostEqual(self.ledger.total(), 0.25)

    def test_credential_filter_blocks(self):
        self.turn_on()
        for text in ("my key is sk-abcdefghijklmnopqrstuvwx please check it",
                     "card 4111 1111 1111 1111 expiry 12/29", "my password is hunter2"):
            with self.assertRaises(cloud.CloudRefused, msg=text) as raised:
                self.cloud.plan("openai", text)
            self.assertIn("password, key", str(raised.exception))
        self.assertEqual(self.transport.calls, [])

    def test_1600_character_cap(self):
        self.turn_on()
        self.cloud.set_cap(100)
        self.cloud.plan("openai", "a" * 1600)
        with self.assertRaises(cloud.CloudRefused):
            self.cloud.plan("openai", "a" * 1601)

    def test_grant_is_bound_to_provider_model_and_text(self):
        self.turn_on()
        plan_a, grant_a = self.approved("openai", "Question A")
        plan_b = self.cloud.plan("openai", "Question B")
        with self.assertRaises(GrantRefused):
            self.cloud.execute(plan_b, grant_a)
        self.assertEqual(self.transport.calls, [])
        self.turn_on("anthropic")
        other_provider = self.cloud.plan("anthropic", "Question A")
        with self.assertRaises(GrantRefused):
            self.cloud.execute(other_provider, grant_a)
        self.assertEqual(self.transport.calls, [])

    def test_grant_is_single_use(self):
        self.turn_on()
        plan, grant = self.approved("openai", "Hi")
        self.cloud.execute(plan, grant)
        with self.assertRaises(GrantRefused):
            self.cloud.execute(plan, grant)
        self.assertEqual(len(self.transport.calls), 1)

    def test_only_the_question_leaves(self):
        self.turn_on()
        self.ask("openai", "Just this")
        self.assertEqual(self.transport.calls[0]["body"]["messages"],
                         [{"role": "user", "content": "Just this"}])

    def test_key_never_in_settings_or_audit(self):
        self.turn_on()
        self.cloud.set_cap(3)
        self.ask("openai", "Secretless question")
        self.assertNotIn(FAKE_KEY, (self.dir / "settings.json").read_text())
        self.assertNotIn(FAKE_KEY[-4:] + '"', (self.dir / "settings.json").read_text())
        rows = json.dumps(self.audit.recent(100))
        self.assertNotIn(FAKE_KEY, rows)
        self.assertNotIn("Secretless question", rows)  # never the text either
        self.assertIn("cloud openai gpt-6.1-terra 19 chars", rows)
        self.assertIn("api.openai.com/v1/chat/completions", rows)  # NetGate's row
        self.assertEqual(self.cloud.state()["providers"][0]["key"], "••••" + FAKE_KEY[-4:])

    def test_locked_wallet_pauses(self):
        paused = cloud.Cloud(self.settings, self.keys, None, self.guardian,
                             transport=self.transport, paused="The wallet is locked.")
        paused.set_enabled("openai", True)
        self.assertFalse(paused.state()["available"])
        with self.assertRaises(cloud.CloudRefused):
            paused.plan("openai", "Hi")

    def test_suggestion_is_only_a_heuristic(self):
        self.assertTrue(cloud.worth_suggesting("Hi", local_absent=True))
        self.assertTrue(cloud.worth_suggesting("Hi", local_busy=True))
        self.assertTrue(cloud.worth_suggesting("x" * 700))
        self.assertFalse(cloud.worth_suggesting("What time is it?"))


class BillingTest(CloudTest):
    """Review r11: a 200 is billed even when the answer is unusable; the cap holds under races."""

    def test_answer_without_usage_counts_the_worst_case(self):
        self.turn_on()
        self.transport.body = {"choices": [{"message": {"content": "Paris."}}]}  # no "usage"
        answer, usd = self.ask("openai", "Hi")
        self.assertEqual(answer.text, "Paris.")
        self.assertAlmostEqual(usd, cloud.estimate("openai", "Hi"))
        self.assertAlmostEqual(self.ledger.total(), usd)

    def test_unusable_200_is_still_counted_and_the_person_gets_a_cloud_error(self):
        self.turn_on()
        most = cloud.estimate("openai", "Hi")
        for n, raw in enumerate((b"<html>not json", b'{"choices": []}',
                                 b'{"choices": [{"message": {"content": ""}}]}', b"[" * 100000), 1):
            self.transport.raw = raw
            with self.assertRaises(cloud.CloudError, msg=raw[:20]):
                self.ask("openai", "Hi")
            self.assertAlmostEqual(self.ledger.total(), n * most, msg=raw[:20])

    def test_two_approvals_at_once_cannot_both_pass_the_cap(self):
        self.turn_on()
        most = cloud.estimate("openai", "Question A")
        self.cloud.set_cap(round(most * 1.5, 2))  # room for one question, not two
        both_in = threading.Event()
        entered = []
        transport = self.transport

        def slow(method, url, headers, body, timeout):
            entered.append(url)
            if len(entered) == 2:
                both_in.set()
            both_in.wait(2)  # without the hold, the second request arrives while this one waits
            return transport(method, url, headers, body, timeout)
        self.cloud.gate.transport = slow
        approved = [self.approved("openai", "Question A"), self.approved("openai", "Question B")]
        results = []

        def ask(plan, grant):
            try:
                results.append(self.cloud.execute(plan, grant)[1])
            except cloud.CloudRefused as e:
                results.append(e)
        threads = [threading.Thread(target=ask, args=pair) for pair in approved]
        for thread in threads:
            thread.start()
        for thread in threads:
            thread.join(10)
        self.assertEqual(len(transport.calls), 1)
        spent = [r for r in results if isinstance(r, float)]
        self.assertEqual(len(spent), 1)
        self.assertAlmostEqual(self.ledger.total(), sum(spent))

    def test_a_locked_wallet_is_asked_once_until_refresh(self):
        from echo_core.keys import LockedError
        asked = []

        class Locked(cloud.MemoryKeyStore):
            def get(self, provider_id):
                asked.append(provider_id)
                raise LockedError("The wallet is locked.")
        self.cloud.keystore = Locked()
        for _ in range(3):
            self.assertEqual(self.cloud.state()["providers"][0]["key"], "")
        self.assertEqual(asked.count("openai"), 1)
        self.cloud.refresh()
        self.cloud.state()
        self.assertEqual(asked.count("openai"), 2)

    def test_a_wallet_error_while_reading_the_secret_is_a_locked_wallet(self):
        import sys
        import types
        from echo_core.keys import LockedError

        class Item:
            def get_secret(self):
                raise RuntimeError("org.freedesktop.Secret.Error.IsLocked")

        class Collection:
            def is_locked(self):
                return False

            def search_items(self, attributes):
                return [Item()]
        fake = types.SimpleNamespace(dbus_init=lambda: None,
                                     get_default_collection=lambda bus: Collection())
        with unittest.mock.patch.dict(sys.modules, {"secretstorage": fake}):
            with self.assertRaises(LockedError):
                cloud.SecretServiceKeyStore().get("openai")


class NetGateTest(unittest.TestCase):
    def test_refuses_hosts_off_the_allow_list(self):
        sent = []
        gate = netgate.NetGate(transport=lambda *a: sent.append(a) or (200, b"{}"),
                               cloud_hosts=lambda: frozenset({"api.openai.com"}))
        for url in ("https://example.com/v1", "http://api.openai.com/v1/chat/completions",
                    "https://api.anthropic.com/v1/messages",  # not turned on
                    "https://user@api.openai.com/v1", "https://api.openai.com:8443/v1"):
            with self.assertRaises(netgate.NetRefused, msg=url):
                gate.request("POST", url, {}, b"{}")
        self.assertEqual(sent, [])
        gate.request("POST", "https://api.openai.com/v1/chat/completions", {}, b"{}")
        gate.request("GET", "https://huggingface.co/x", {}, None)
        self.assertEqual(len(sent), 2)


if __name__ == "__main__":
    unittest.main()
