#!/usr/bin/env python3
"""App Store icons for tvos-suite (Settings > Apps > Icon Sources > App Store). For each app on the TV, find its App Store
app and download its Apple TV tile (the flat render of its tvOS icon, 500x300) into /var/lib/tvos-suite/storeicons.
Apps without an Apple TV version keep their own LG icon (no iPhone icon is used). Nothing is bundled: this runs on the TV (started by
inventory/start.sh) and only talks to itunes.apple.com, apps.apple.com and Apple's image server.

Run with --refetch <webOS app id> to download one app's icon again, or --refetch '*' for every app that has one.

Which App Store app: /media/internal/tvos_suite/config/store_ids.json first ({"<webOS app id>": <App Store id>, or null to leave
that app's LG icon}), then a built-in list for popular apps, then a search by the app's name that only accepts a
close match. Hits are refreshed monthly; misses are retried after a week.

The App Store of the TV's country is asked first (some apps are only listed there, like Airtel Xstream Play in India),
then the US one."""
import glob
import zlib
import hashlib, json, os, re, subprocess, sys, time, urllib.error, urllib.parse, urllib.request

DATA = '/var/lib/tvos-suite'
OUT = os.path.join(DATA, 'storeicons')
INDEX = os.path.join(OUT, 'index.json')
UA = {'User-Agent': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15 (KHTML, like Gecko) '
                    'Version/17.0 Safari/605.1.15'}
HIT_DAYS, MISS_DAYS = 30, 7
# Bump when the way icons are found changes: an index from an older version is discarded and every app refetched.
INDEX_VERSION = 5

# webOS app id -> App Store id, for apps whose LG names don't search well or have look-alikes.
BUILTIN = {
    'netflix': 363590051, 'amazon': 545519333, 'com.disney.disneyplus-prod': 1446075923, 'hulu': 376510438,
    'com.apple.appletv': 1174078549, 'youtube.leanback.v4': 544007664, 'com.wbd.stream': 1666653815,
    'com.peacock.tv': 1508186374, 'com.apple.applemusic': 1108187390, 'com.microsoft.xbox': 736179781,
    'com.sonyliv2.tvapp': 587794258, 'com.domain.xstreamplay': 1000556753,
}
# LG system apps with no App Store counterpart: never searched.
SKIP = re.compile(r'^(com\.webos\.|com\.palm\.|com\.lge\.|airplay$|org\.webosbrew\.|com\.myhades\.tvossuite$)')


def tv_country():
    """The TV's service country as a lowercase 2-letter App Store code, or 'us'."""
    try:
        out = subprocess.run(['timeout', '10', 'luna-send', '-n', '1', 'luna://com.webos.settingsservice/getSystemSettings',
                              '{"category":"option","keys":["smartServiceCountryCode2"]}'],
                             capture_output=True, text=True, timeout=15).stdout
        m = re.search(r'"smartServiceCountryCode2"\s*:\s*"([A-Za-z]{2})"', out)
        return m.group(1).lower() if m else 'us'
    except Exception:
        return 'us'


COUNTRY = 'us'


def stores():
    return [COUNTRY] + (['us'] if COUNTRY != 'us' else [])


def get(url, binary=False):
    data = urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=20).read()
    return data if binary else data.decode('utf-8', 'replace')


def norm(s):
    return re.sub(r'[^a-z0-9]', '', (s or '').lower())


def search(title):
    """The App Store id for an app name, only if a result's name starts with it (or is it)."""
    want = norm(title)
    if len(want) < 3:
        return None
    for country in stores():
        q = urllib.parse.urlencode({'term': title, 'entity': 'software', 'country': country, 'limit': 8})
        for r in json.loads(get('https://itunes.apple.com/search?' + q)).get('results', []):
            name = norm(r.get('trackName'))
            if name == want or name.startswith(want):
                return r['trackId']
    return None


ICON = re.compile(r'"icon":\{"\$kind":"Artwork","crop":"[^"]*","template":"([^"]+?\.lsr)/\{w\}x\{h\}\{c\}\.\{f\}",'
                  r'"width":(\d+),"height":(\d+)')


def own_tv_icon(page, store_id):
    """The app's own Apple TV icon (a 5:3 .lsr template) from the page's embedded data: the icon inside the entry that
    carries its adamId, searching only up to the next app's entry (the page also lists other apps' icons)."""
    for m in re.finditer(r'"adamId":"%s"' % store_id, page):
        nxt = re.compile(r'"adamId":"(?!%s")' % store_id).search(page, m.end())
        t = ICON.search(page[m.end():nxt.start() if nxt else m.end() + 6000])
        if t and abs(int(t.group(2)) / int(t.group(3)) - 5 / 3) < 0.02:
            return t.group(1)
    return None


def fetch(store_id, app_id, directory=None):
    """Download the Apple TV tile. Returns {'tile': path}, or {} when the app has no Apple TV version."""
    tv = None
    for country in stores():
        try:
            tv = own_tv_icon(get(f'https://apps.apple.com/{country}/app/id{store_id}?platform=tv'), store_id)
        except urllib.error.HTTPError as e:
            if e.code != 404:
                raise
            continue   # not sold in this country's store
        if tv:
            break
    return {'tile': save(tv + '/500x300bb.png', app_id, 'tile', directory)} if tv else {}


def valid_png(data):
    # A truncated CDN response can still have a valid signature and IHDR.
    if not data.startswith(b"\x89PNG\r\n\x1a\n") or data[12:16] != b"IHDR":
        return False
    offset, pixels = 8, False
    while offset + 12 <= len(data):
        size = int.from_bytes(data[offset:offset+4], "big")
        end = offset + size + 8
        if end + 4 > len(data) or zlib.crc32(data[offset+4:end]) != int.from_bytes(data[end:end+4], "big"):
            return False
        kind = data[offset+4:offset+8]
        if kind == b"IEND":
            return pixels and size == 0
        pixels |= kind == b"IDAT" and size > 0
        offset = end + 4
    return False


def cached_tile(app_id, entry):
    # Recover an intact previous generation even if the index was lost.
    pattern = os.path.join(OUT, glob.escape(app_id) + "-tile-*.png")
    paths = []
    for path in glob.iglob(pattern):
        try:
            preferred = os.path.relpath(path, DATA) == entry.get("tile")
            paths.append((preferred, os.path.getmtime(path), path))
        except OSError:
            continue
    for _, _, path in sorted(paths, reverse=True):
        try:
            with open(path, "rb") as stream:
                if valid_png(stream.read()):
                    return os.path.relpath(path, DATA)
        except OSError:
            continue
    return None


def save(url, app_id, kind, directory=None):
    """Save as <app id>-<kind>-<content hash>.png, removing that app's older picture of this kind: a changed picture
    gets a new name (tvos-suite caches images by name, so reusing it would keep showing the old one)."""
    data = get(url, binary=True)
    if not valid_png(data):
        raise ValueError('not a PNG')
    name = f'{app_id}-{kind}-{hashlib.sha1(data).hexdigest()[:10]}.png'
    path = os.path.join(directory or OUT, name)
    with open(path + '.tmp', 'wb') as f:
        f.write(data)
    os.replace(path + '.tmp', path)
    return name if directory else os.path.relpath(path, DATA)


def read_overrides(path):
    try:
        with open(path, encoding="utf-8") as stream:
            overrides = json.load(stream)
        if isinstance(overrides, dict):
            return {key: value for key, value in overrides.items()
                    if value is None or str(value).isdigit()}
    except (OSError, ValueError):
        pass
    return {}


def main():
    global COUNTRY
    os.makedirs(OUT, exist_ok=True)
    COUNTRY = tv_country()
    try:
        apps = json.load(open(os.path.join(DATA, 'apps.json')))['apps']
    except (OSError, ValueError, KeyError):
        return 1
    overrides = read_overrides('/media/internal/tvos_suite/config/store_ids.json')
    try:
        index = json.load(open(INDEX))
    except Exception:
        index = {}
    if not isinstance(index, dict):
        index = {}
    if index.get('_version') != INDEX_VERSION or index.get('_country', 'us') != COUNTRY:
        # Look up fresh matches, retaining usable art if a replacement cannot be fetched.
        index = {k: dict(e, ts=0) for k, e in index.items()
                 if isinstance(e, dict) and e.get('tile')}
        index.update(_version=INDEX_VERSION, _country=COUNTRY)
    # --refetch <app id> downloads one app's icon again. Update Icon Resources uses '*' for all
    # cached App Store icons; apps without one keep their weekly retry.
    manual = len(sys.argv) > 2 and sys.argv[1] == '--refetch'
    if manual:
        if sys.argv[2] == '*':
            for app_id, e in index.items():
                if isinstance(e, dict) and (e.get('tile') or e.get('error')):
                    e['ts'] = 0
        elif isinstance(index.get(sys.argv[2]), dict):
            index[sys.argv[2]]['ts'] = 0
    now, changed, failed = time.time(), False, False
    for a in apps:
        app_id = a.get('id', '')
        if not a.get('visible') or a.get('systemApp') or SKIP.match(app_id):
            continue
        if app_id in overrides and overrides[app_id] is None:
            if index.pop(app_id, None) is not None:
                changed = True
            continue
        wanted = overrides.get(app_id) or BUILTIN.get(app_id)
        old = index.get(app_id)
        if not isinstance(old, dict):
            old = {}
        cached = cached_tile(app_id, old)
        if cached != old.get('tile'):
            old = {'tile': cached, 'ts': 0} if cached else {}
        age_days = (now - old.get('ts', 0)) / 86400
        if old and old.get('override') == overrides.get(app_id) and (wanted is None or old.get('storeId') == wanted) and \
                age_days < (HIT_DAYS if old.get('tile') else MISS_DAYS):
            continue
        entry = {'ts': now, 'storeId': None, 'override': overrides.get(app_id)}
        try:
            store_id = wanted or search(a.get('title') or app_id)
            entry['storeId'] = store_id
            if store_id:
                entry.update(fetch(store_id, app_id))
            if old.get('tile') and not entry.get('tile'):
                raise ValueError('No replacement artwork available')
        except Exception as e:
            failed = True
            entry['error'] = str(e)[:120]
            # The App Store couldn't be reached: keep the icon the app has, and try again in a week.
            if old.get('tile'):
                entry = dict(old, ts=now - (HIT_DAYS - MISS_DAYS) * 86400, error=entry['error'])
        index[app_id] = entry
        changed = True
        time.sleep(1)
    if changed:
        with open(INDEX + '.tmp', 'w') as f:
            json.dump(index, f, indent=1)
        os.replace(INDEX + '.tmp', INDEX)
    # The published inventory may still point to the previous tile until apps-watch rewrites it.
    used = {os.path.basename(e['tile']) for e in index.values() if isinstance(e, dict) and e.get('tile')}
    used.update(os.path.basename(a['storeTile']) for a in apps if a.get('storeTile'))
    for f in os.listdir(OUT):
        if not failed and f.endswith('.png') and f not in used:
            os.remove(os.path.join(OUT, f))
    if manual and failed:
        return 4  # Publish any successful updates and report the partial failure to Settings.
    return 3 if changed else 0


if __name__ == '__main__':
    sys.exit(main())
