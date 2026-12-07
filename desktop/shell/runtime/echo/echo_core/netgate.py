"""NetGate: the one way ECHO's cloud path reaches the internet (ARCHITECTURE section 10).

HTTPS only, to an allow-list: Hugging Face (models) and, only while the person has turned a
provider on, api.openai.com, generativelanguage.googleapis.com and api.anthropic.com. TLS is
always verified, redirects are never followed, and every request is one row in the audit log
(host, method and path; never the body or the headers, which carry the question and the key).

Model downloads (download.py) and the briefing's calendar (briefing.py) still open their own
connections; moving them here is a later item.
"""
import ssl
import urllib.error
import urllib.request
from urllib.parse import urlsplit

HF_HOSTS = frozenset({"huggingface.co", "cdn-lfs.huggingface.co", "cdn-lfs.hf.co"})
CLOUD_HOSTS = frozenset({"api.openai.com", "generativelanguage.googleapis.com",
                         "api.anthropic.com"})
TIMEOUT = 60
MAX_RESPONSE = 4 * 1024 * 1024


class NetRefused(Exception):
    """NetGate would not send this request (not https, or a host off the allow-list)."""


class NetError(Exception):
    """The request was sent but no answer came back (network, TLS, timeout)."""


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None  # a 3xx comes back as an HTTPError: never followed off the allow-list


def urllib_transport(method, url, headers, body, timeout):
    """(status, body bytes) over verified TLS; the default transport."""
    context = ssl.create_default_context()  # certificate and host name always checked
    opener = urllib.request.build_opener(urllib.request.HTTPSHandler(context=context),
                                         _NoRedirect)
    request = urllib.request.Request(url, data=body, headers=headers, method=method)
    try:
        with opener.open(request, timeout=timeout) as response:
            return response.status, response.read(MAX_RESPONSE + 1)
    except urllib.error.HTTPError as e:
        with e:
            return e.code, e.read(MAX_RESPONSE + 1)
    except (OSError, ValueError) as e:  # URLError, TLS failures, timeouts
        raise NetError(f"no answer from {urlsplit(url).hostname} ({type(e).__name__})") from None


class NetGate:
    def __init__(self, audit=None, transport=urllib_transport, cloud_hosts=frozenset):
        self.audit = audit              # guardian.AuditLog, or None
        self.transport = transport
        self.cloud_hosts = cloud_hosts  # () -> the cloud hosts turned on right now

    def allowed(self, url):
        parts = urlsplit(url)
        host = (parts.hostname or "").lower()
        if parts.scheme != "https" or parts.username or parts.password or parts.port not in (None, 443):
            return False
        return host in HF_HOSTS or (host in CLOUD_HOSTS and host in self.cloud_hosts())

    def request(self, method, url, headers, body=None, timeout=TIMEOUT):
        """Send one request; (status, body bytes). NetRefused before anything leaves."""
        parts = urlsplit(url)
        if not self.allowed(url):
            if self.audit is not None:
                self.audit.record("net_refused", "netgate", "SHARE", 3, reason="not on the allow-list",
                                  summary=f"{method} {parts.hostname}")
            raise NetRefused(f"{parts.hostname} is not a host ECHO may reach")
        if self.audit is not None:
            self.audit.record("net", "netgate", "SHARE", 3, reason=f"{method} https",
                              summary=f"{method} {parts.hostname}{parts.path}")
        status, data = self.transport(method, url, headers, body, timeout)
        if len(data) > MAX_RESPONSE:
            raise NetError("the answer was too large")
        return status, data
