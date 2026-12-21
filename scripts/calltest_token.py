#!/usr/bin/env python3
"""Zugangsdienst fuer LiveKit, nur fuer die Anruf-Testumgebung.

Ersetzt in Tests den lk-jwt-service von Element auf dem aelteren Weg
(`livekit_service_url` mit OpenID-Token): prueft das OpenID-Token beim
Test-Homeserver und stellt ein LiveKit-Token aus. Nur an 127.0.0.1 gebunden.
Nicht fuer den Betrieb gedacht: keine Pruefung der Raum-Mitgliedschaft.
"""
import base64
import hashlib
import hmac
import json
import os
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HOMESERVER = os.environ.get("CALLTEST_HOMESERVER", "http://127.0.0.1:6168")
LIVEKIT_URL = os.environ.get("CALLTEST_LIVEKIT_URL", "ws://127.0.0.1:7880")
KEY = os.environ.get("CALLTEST_LIVEKIT_KEY", "messenger-test")
SECRET = os.environ.get(
    "CALLTEST_LIVEKIT_SECRET", "nur-ein-testwert-mit-mindestens-32-zeichen"
)
PORT = int(os.environ.get("CALLTEST_TOKEN_PORT", "6169"))


def b64(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def jwt(claims: dict) -> str:
    head = b64(json.dumps({"alg": "HS256", "typ": "JWT"}).encode())
    body = b64(json.dumps(claims).encode())
    signature = hmac.new(SECRET.encode(), f"{head}.{body}".encode(), hashlib.sha256)
    return f"{head}.{body}.{b64(signature.digest())}"


def user_of(openid_token: str) -> str:
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    url = f"{HOMESERVER}/_matrix/federation/v1/openid/userinfo?access_token={openid_token}"
    with opener.open(url, timeout=10) as response:
        return json.load(response)["sub"]


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass  # Keine Tokens im Log.

    def reply(self, status: int, body: dict):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        self.reply(200 if self.path == "/healthz" else 404, {})

    def do_POST(self):
        if self.path not in ("/get_token", "/sfu/get"):
            return self.reply(404, {"errcode": "M_NOT_FOUND"})
        try:
            request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            token = request["openid_token"]["access_token"]
            if self.path == "/sfu/get":
                room_id, device_id = request["room"], request["device_id"]
            else:
                room_id = request["room_id"]
                device_id = request["member"]["claimed_device_id"]
        except (KeyError, TypeError, ValueError):
            return self.reply(400, {"errcode": "M_BAD_JSON"})
        try:
            user_id = user_of(token)
        except Exception:
            return self.reply(401, {"errcode": "M_UNAUTHORIZED"})
        now = int(time.time())
        claims = {
            "iss": KEY,
            "sub": f"{user_id}:{device_id}",
            "nbf": now - 5,
            "exp": now + 3600,
            "video": {
                "room": hashlib.sha256(room_id.encode()).hexdigest(),
                "roomJoin": True,
                "canPublish": True,
                "canSubscribe": True,
            },
        }
        self.reply(200, {"url": LIVEKIT_URL, "jwt": jwt(claims)})


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
