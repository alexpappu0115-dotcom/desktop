#!/usr/bin/env python3
"""desktop drop box.

Two listeners, both meant to be bound to the droplet's WireGuard address only:

  public  (DROP_PUBLIC_PORT, default 52160)
      POST /v1/drop/<desktop-id>/<stamp>   body: one DDROP1 envelope (ciphertext only)
      GET  /healthz
      Anything else is 404. There is no way to read or list blobs here.

  pull    (DROP_PULL_PORT, default 52161), every request needs
          "Authorization: Bearer <token>"; only the token's sha256 is configured here.
      GET    /v1/pull              JSON list of waiting blobs
      GET    /v1/pull/<name>       one blob
      DELETE /v1/pull/<name>       remove a delivered blob

Blobs are encrypted to a key that only Georgetown-mini holds, so this service, its
disk and anyone who can reach it never see a password.
Only the Python standard library is used.
"""
import hashlib
import hmac
import json
import os
import re
import secrets
import sys
import threading
import time
from collections import defaultdict, deque
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

DATA_DIR = os.environ.get("DROP_DATA_DIR", "/data")
INBOX = os.path.join(DATA_DIR, "inbox")
BIND = os.environ.get("DROP_BIND", "0.0.0.0")
PUBLIC_PORT = int(os.environ.get("DROP_PUBLIC_PORT", "52160"))
PULL_PORT = int(os.environ.get("DROP_PULL_PORT", "52161"))
MAX_BODY = int(os.environ.get("DROP_MAX_BODY", "8192"))
MAX_FILES = int(os.environ.get("DROP_MAX_FILES", "2000"))
PER_IP_10MIN = int(os.environ.get("DROP_PER_IP_10MIN", "6"))
PER_IP_DAY = int(os.environ.get("DROP_PER_IP_DAY", "30"))
GLOBAL_HOUR = int(os.environ.get("DROP_GLOBAL_HOUR", "300"))
CLIENT_IP_HEADER = os.environ.get("DROP_CLIENT_IP_HEADER", "")  # e.g. CF-Connecting-IP behind the tunnel
PULL_TOKEN_SHA256 = os.environ.get("DROP_PULL_TOKEN_SHA256", "").strip().lower()

FORBIDDEN_PORTS = {8080, 52157, 50487, 21115, 21116, 21117, 21118, 21119}

ID_RE = re.compile(r"^[0-9]{6,12}$")
STAMP_RE = re.compile(r"^20[0-9]{2}-[01][0-9]-[0-3][0-9]-[0-2][0-9][0-5][0-9](-[0-5][0-9])?$")
NAME_RE = re.compile(r"^[0-9]{6,12}_20[0-9]{2}-[0-9]{2}-[0-9]{2}-[0-9]{4}(-[0-9]{2})?_[0-9]{8}T[0-9]{6}Z_[0-9a-f]{16}\.ddrop$")
B64_RE = re.compile(r"^[A-Za-z0-9+/]+={0,2}$")
HEX32_RE = re.compile(r"^[0-9a-f]{32}$")
HEX64_RE = re.compile(r"^[0-9a-f]{64}$")


def log(msg):
    sys.stdout.write(time.strftime("%Y-%m-%dT%H:%M:%SZ ", time.gmtime()) + msg + "\n")
    sys.stdout.flush()


def valid_envelope(body):
    """Shape check only. The service cannot (and must not) decrypt."""
    try:
        text = body.decode("ascii")
    except UnicodeDecodeError:
        return False
    lines = text.split("\n")
    if len(lines) != 6 or lines[5] != "" or lines[0] != "DDROP1":
        return False
    wrapped, iv, ct, mac = lines[1], lines[2], lines[3], lines[4]
    if not (B64_RE.match(wrapped) and B64_RE.match(ct)):
        return False
    # RSA-3072 or RSA-4096 wrapped key: 384 or 512 bytes -> 512 or 684 base64 chars
    if len(wrapped) not in (512, 684):
        return False
    if len(ct) < 24 or len(ct) % 4 != 0:
        return False
    return bool(HEX32_RE.match(iv) and HEX64_RE.match(mac))


class RateLimiter:
    def __init__(self):
        self.lock = threading.Lock()
        self.per_ip = defaultdict(deque)
        self.global_hits = deque()

    def allow(self, ip):
        now = time.time()
        with self.lock:
            q = self.per_ip[ip]
            while q and now - q[0] > 86400:
                q.popleft()
            recent = sum(1 for t in q if now - t <= 600)
            while self.global_hits and now - self.global_hits[0] > 3600:
                self.global_hits.popleft()
            if recent >= PER_IP_10MIN or len(q) >= PER_IP_DAY or len(self.global_hits) >= GLOBAL_HOUR:
                return False
            q.append(now)
            self.global_hits.append(now)
            if len(self.per_ip) > 50000:
                for k in [k for k, v in self.per_ip.items() if not v or now - v[-1] > 86400]:
                    del self.per_ip[k]
            return True


LIMITER = RateLimiter()
STORE_LOCK = threading.Lock()


class Base(BaseHTTPRequestHandler):
    server_version = "drop"
    sys_version = ""
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):  # request lines only; bodies are never logged
        log("%s %s" % (self.client_ip(), fmt % args))

    def client_ip(self):
        if CLIENT_IP_HEADER:
            v = self.headers.get(CLIENT_IP_HEADER, "").strip()
            if v and len(v) <= 64:
                return v
        return self.client_address[0]

    def reply(self, code, obj=None, raw=None, ctype="application/json"):
        body = raw if raw is not None else (json.dumps(obj).encode() if obj is not None else b"")
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "close")
        self.end_headers()
        if body and self.command != "HEAD":
            self.wfile.write(body)
        self.close_connection = True

    def not_found(self):
        self.reply(404, {"error": "not found"})

    do_PUT = do_PATCH = do_OPTIONS = do_HEAD = lambda self: self.not_found()


class PublicHandler(Base):
    def do_GET(self):
        if self.path == "/healthz":
            return self.reply(200, raw=b"ok\n", ctype="text/plain")
        return self.not_found()

    do_DELETE = do_GET

    def do_POST(self):
        parts = self.path.split("?", 1)[0].strip("/").split("/")
        if len(parts) != 4 or parts[0] != "v1" or parts[1] != "drop":
            return self.not_found()
        dev_id, stamp = parts[2], parts[3]
        if not ID_RE.match(dev_id) or not STAMP_RE.match(stamp):
            return self.reply(400, {"error": "bad desktop id or stamp"})
        try:
            length = int(self.headers.get("Content-Length", "-1"))
        except ValueError:
            length = -1
        if length < 0:
            return self.reply(411, {"error": "length required"})
        if length > MAX_BODY:
            return self.reply(413, {"error": "too large"})
        if not LIMITER.allow(self.client_ip()):
            return self.reply(429, {"error": "slow down"})
        body = self.rfile.read(length)
        if len(body) != length or not valid_envelope(body):
            return self.reply(400, {"error": "not a drop envelope"})
        digest = hashlib.sha256(body).hexdigest()[:16]
        with STORE_LOCK:
            existing = os.listdir(INBOX)
            if any(n.startswith(dev_id + "_" + stamp + "_") and n.endswith("_" + digest + ".ddrop") for n in existing):
                return self.reply(200, {"ok": True, "duplicate": True})
            if len(existing) >= MAX_FILES:
                return self.reply(507, {"error": "drop box full"})
            name = "%s_%s_%s_%s.ddrop" % (dev_id, stamp, time.strftime("%Y%m%dT%H%M%SZ", time.gmtime()), digest)
            tmp = os.path.join(INBOX, "." + name + "." + secrets.token_hex(4) + ".tmp")
            with open(tmp, "xb") as f:
                f.write(body)
                f.flush()
                os.fsync(f.fileno())
            os.chmod(tmp, 0o600)
            os.rename(tmp, os.path.join(INBOX, name))
        return self.reply(201, {"ok": True})


class PullHandler(Base):
    def authorized(self):
        if not PULL_TOKEN_SHA256:
            return False
        auth = self.headers.get("Authorization", "")
        if not auth.startswith("Bearer "):
            return False
        got = hashlib.sha256(auth[7:].strip().encode()).hexdigest()
        return hmac.compare_digest(got, PULL_TOKEN_SHA256)

    def route(self):
        if not self.authorized():
            self.reply(401, {"error": "unauthorized"})
            return None
        parts = self.path.split("?", 1)[0].strip("/").split("/")
        if parts[:2] != ["v1", "pull"] or len(parts) > 3:
            self.not_found()
            return None
        return parts[2] if len(parts) == 3 else ""

    def do_GET(self):
        name = self.route()
        if name is None:
            return
        if name == "":
            items = []
            for n in sorted(os.listdir(INBOX)):
                if NAME_RE.match(n):
                    st = os.stat(os.path.join(INBOX, n))
                    items.append({"name": n, "size": st.st_size})
            return self.reply(200, {"blobs": items})
        if not NAME_RE.match(name) or not os.path.isfile(os.path.join(INBOX, name)):
            return self.not_found()
        with open(os.path.join(INBOX, name), "rb") as f:
            return self.reply(200, raw=f.read(), ctype="text/plain")

    def do_DELETE(self):
        name = self.route()
        if name is None:
            return
        if not NAME_RE.match(name):
            return self.not_found()
        try:
            os.remove(os.path.join(INBOX, name))
        except FileNotFoundError:
            return self.not_found()
        return self.reply(204)

    def do_POST(self):
        self.not_found()


def main():
    for p in (PUBLIC_PORT, PULL_PORT):
        if p in FORBIDDEN_PORTS:
            sys.exit("refusing forbidden port %d" % p)
    if not re.match(r"^[0-9a-f]{64}$", PULL_TOKEN_SHA256):
        log("warning: DROP_PULL_TOKEN_SHA256 is not set; the pull API will refuse every request")
    os.makedirs(INBOX, mode=0o700, exist_ok=True)
    servers = [ThreadingHTTPServer((BIND, PUBLIC_PORT), PublicHandler),
               ThreadingHTTPServer((BIND, PULL_PORT), PullHandler)]
    for s in servers:
        s.daemon_threads = True
        threading.Thread(target=s.serve_forever, daemon=True).start()
    log("desktop drop listening on %s:%d (public) and %s:%d (pull)" % (BIND, PUBLIC_PORT, BIND, PULL_PORT))
    try:
        while True:
            time.sleep(3600)
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
