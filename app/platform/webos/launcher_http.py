"""Shared HTTP transport for the loopback UI and the companion listener."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import socket
import sys
from urllib.parse import urlsplit

UI_PORT = 47991
MAX_BODY = 6 * 1024 * 1024


class BridgeServer(ThreadingHTTPServer):
    def handle_error(self, request, client_address):
        if not isinstance(sys.exc_info()[1], OSError):
            super().handle_error(request, client_address)


def handler(bridge, local):

    class Handler(BaseHTTPRequestHandler):
        def setup(self):
            self.request.settimeout(8)
            # SSDP clients can fetch only the public UPnP description in plaintext.
            self.description_only = False
            if not local:
                first = self.request.recv(1, socket.MSG_PEEK)
                if not first:
                    raise ConnectionResetError
                if first == b"\x16":
                    self.request = bridge.tls.wrap_socket(self.request, server_side=True)
                else:
                    self.description_only = True
            super().setup()

        def log_message(self, *_):
            pass

        def do_GET(self):
            self.dispatch()

        def do_POST(self):
            self.dispatch()

        def dispatch(self):
            path = urlsplit(self.path).path
            if self.description_only and (self.command != "GET" or path != "/upnp.xml"):
                self.reply(403, {"error": "https_required"})
                return
            if local:
                host = self.headers.get("Host", "")
                if host != f"127.0.0.1:{self.server.server_port}" or self.headers.get("Origin"):
                    self.reply(403, {"error": "local_only"})
                    return
            try:
                data = {}
                auth = self.headers.get("Authorization", "")
                public = {"/v1/info", "/upnp.xml", "/v1/pair", "/v1/pair/confirm", "/v1/pair/cancel"}
                if not local and path not in public and not bridge.authorized(auth, path, self.command):
                    self.reply(401, {"error": "not_paired"})
                    return
                if self.command == "POST":
                    length = int(self.headers.get("Content-Length", "0"))
                    if not 0 <= length <= MAX_BODY:
                        self.reply(413, {"error": "size"})
                        return
                    data = json.loads(self.rfile.read(length)) if length else {}
                    if not isinstance(data, dict):
                        raise ValueError("not an object")
                if local:
                    status, result = bridge.dispatch(self.command, path, data)
                else:
                    status, result = bridge.route(False, self.command, path, data, auth, self.server)
                self.reply(status, result)
            except (ValueError, TypeError, KeyError):
                self.reply(400, {"error": "invalid_payload"})
            except (BrokenPipeError, ConnectionResetError, TimeoutError):
                pass

        def reply(self, status, data):
            if isinstance(data, bytes):
                body = data
                mime = ("text/xml" if data.startswith(b"<") else
                        "image/png" if data.startswith(b"\x89PNG") else "image/jpeg")
            else:
                body = json.dumps(data, ensure_ascii=False).encode("utf-8")
                mime = "application/json"
            self.send_response(status)
            self.send_header("Content-Type", mime)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)

    return Handler
