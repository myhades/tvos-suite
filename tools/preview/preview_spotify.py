"""Open the desktop launcher with the selected Spotify account's live music shelf."""
import argparse
import base64
import hashlib
import inspect
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import os
from pathlib import Path
import secrets
import subprocess
import sys
import time
from urllib.error import HTTPError
from urllib.parse import parse_qs, urlencode, urlsplit
from urllib.request import Request, urlopen
import webbrowser

from preview_paths import CACHE, ROOT, temporary_workspace
from preview_shelf_cache import cache_feed

sys.path.insert(0, str(ROOT / "app/shelf"))
from providers import http_json
from provider_spotify import SPOTIFY_SCOPES, spotify_shelf

APP = "spotify-beehive"
REDIRECT = "http://127.0.0.1:8765/spotify/callback"


def browser_grant(client_id):
    verifier = secrets.token_urlsafe(64)
    challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).decode().rstrip("=")
    state = secrets.token_urlsafe(32)
    result = {}

    class Callback(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass  # Callback URLs contain a one-time code.

        def do_GET(self):
            url = urlsplit(self.path)
            query = parse_qs(url.query)
            if url.path != urlsplit(REDIRECT).path or query.get("state") != [state]:
                self.send_error(400)
                return
            result["code"] = query.get("code", [""])[0]
            self.send_response(200)
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(b"You can close this tab and return to tvOS Suite.")

    query = urlencode(dict(client_id=client_id, redirect_uri=REDIRECT, response_type="code",
                           scope=SPOTIFY_SCOPES, show_dialog="true", state=state,
                           code_challenge=challenge, code_challenge_method="S256"))
    with HTTPServer(("127.0.0.1", 8765), Callback) as server:
        server.timeout = 1
        url = "https://accounts.spotify.com/authorize?" + query
        if not webbrowser.open(url):
            print("Open this authorization URL on this computer:", url, flush=True)
        deadline = time.monotonic() + 180
        while not result and time.monotonic() < deadline:
            server.handle_request()
    if not result.get("code"):
        raise ValueError("Spotify sign-in was declined or timed out.")
    body = urlencode(dict(grant_type="authorization_code", code=result["code"], client_id=client_id,
                          redirect_uri=REDIRECT, code_verifier=verifier)).encode()
    with urlopen(Request("https://accounts.spotify.com/api/token", data=body), timeout=15) as response:
        grant = json.load(response)
    if set(grant.get("scope", "").split()) != set(SPOTIFY_SCOPES.split()):
        raise ValueError("Unexpected Spotify permissions. No credentials were installed.")
    return grant


def home_assistant_shelf(host):
    # Run the adapter beside the existing HA authorization. Only normalized shelf items cross SSH.
    folder = ROOT / "app/shelf"
    source = "import sys\nfrom pathlib import Path\nfrom urllib.error import HTTPError\nfrom urllib.parse import urlparse\n"
    source += inspect.getsource(http_json) + "\n" + (folder / "provider_spotify.py").read_text("utf-8")
    query = """
entries = json.loads(Path('/config/.storage/core.config_entries').read_text())['data']['entries']
accounts = [e for e in entries if e['domain'] == 'spotify' and not e.get('disabled_by')]
if len(accounts) != 1:
    sys.exit('Expected one enabled Home Assistant Spotify account. Use --client-id to select an account.')
try:
    print(json.dumps(spotify_shelf(accounts[0]['data']['token']['access_token'], http_json)))
except HTTPError as exc:
    if exc.code == 401:
        sys.exit('The current Home Assistant access token expired. Retry after HA refreshes or use --client-id.')
    sys.exit('Spotify HTTP %d. Retry-After: %s' % (exc.code, exc.headers.get('Retry-After', '-')))
"""
    ssh = ["ssh", "-T", "-o", "BatchMode=yes", "-o", "ConnectTimeout=8"]
    if os.name == "nt":
        ssh += ["-m", "hmac-sha2-256-etm@openssh.com,hmac-sha2-512-etm@openssh.com"]
    raw = subprocess.check_output([*ssh, "--", host, "python3 -"], input=(source + query).encode(), timeout=35)
    return json.loads(raw)


def preview_document(feed):
    # Cache only the Spotify covers. Other providers already use the current snapshot's local files.
    for group in feed["sections"]:
        for item in group["items"]:
            item["displayAction"] = {"preview": True}
    name = (CACHE / "current.txt").read_text("ascii").strip()
    base = CACHE / "snapshots" / name / "shelf-content.json"
    doc = json.loads(base.read_text("utf-8")) if base.is_file() else {"version": 1, "apps": {}}
    directory = CACHE / "spotify"
    directory.mkdir(mode=0o700, exist_ok=True)
    with temporary_workspace("spotify") as temp:
        cache_feed({"version": 1, "apps": {APP: feed}}, Path(temp))
        doc["apps"][APP] = feed
        payload = json.dumps(doc, ensure_ascii=False).encode("utf-8")
        path = directory / (hashlib.sha256(payload).hexdigest()[:24] + ".json")
        staging = Path(temp) / "shelf-content.json"
        staging.write_bytes(payload)
        os.replace(staging, path)
        return path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--ha-ssh", metavar="HOST", help="Home Assistant SSH host with /config and python3")
    source.add_argument("--client-id", help="Spotify app client ID for browser sign-in using PKCE")
    parser.add_argument("--tv-ssh", metavar="HOST", help="Install the read-only PKCE grant on webOS instead of previewing")
    args = parser.parse_args()
    if args.tv_ssh:
        if not args.client_id:
            parser.error("--tv-ssh requires --client-id")
        grant = browser_grant(args.client_id)
        payload = dict(client_id=args.client_id, refresh_token=grant["refresh_token"])
        command = """cd /var/lib/tvos-suite && python3 -c 'import json,sys,provider_spotify as p,providers; p.spotify_session(providers.DATA,providers.http_json,providers.atomic_write,json.load(sys.stdin))'"""
        subprocess.run(["ssh", "-T", "-o", "BatchMode=yes", "--", args.tv_ssh, command],
                       input=json.dumps(payload).encode(), check=True, timeout=90)
        return 0
    feed = home_assistant_shelf(args.ha_ssh) if args.ha_ssh else spotify_shelf(browser_grant(args.client_id)["access_token"], http_json)
    print("Spotify:", ", ".join(s["titleKey"] + " " + str(len(s["items"])) for s in feed["sections"])
          or "no items", flush=True)
    path = preview_document(feed)
    return subprocess.call(["uv", "run", "--script", str(Path(__file__).with_name("preview.py")),
                            "--shelf-feed", str(path)], env=dict(os.environ, TVOS_SUITE_PREVIEW_FOCUS=APP))


if __name__ == "__main__":
    try:
        sys.exit(main())
    except HTTPError as exc:
        sys.exit(f"Spotify HTTP {exc.code}. Retry-After: {exc.headers.get('Retry-After', '-')}")
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as exc:
        sys.exit(str(exc))
