"""Read-only firmware probes. Called once by the local API, never from a key handler."""
from concurrent.futures import ThreadPoolExecutor
import logging
from pathlib import Path


def has_home(call):
    profiles = call("com.webos.service.systemprofile/getProfiles",
                    {"names": ["defaultApps", "idleApp"]})["profiles"]
    record = call("com.webos.settingsservice/getSystemSettings",
                  {"category": "general", "keys": ["defaultApps"]})["settings"]
    return (isinstance(record.get("defaultApps"), dict)
            and bool(profiles["defaultApps"]["categories"]["home"])
            and isinstance(profiles["idleApp"], dict))


def has_remote():
    from shell import remote
    # Compare capabilities before showing the tutorial. Never acquire the grab here.
    with open(remote.device(remote.SOURCE), "rb", buffering=0) as source, \
            open(remote.device(remote.OUTPUT), "r+b", buffering=0) as output:
        return remote.supports_remote(source, output)


def has_privacy():
    import device_privacy
    return device_privacy.supported()


def home_profile():
    from shell.app_frames import call
    return has_home(call)


def has_airplay():
    return Path("/usr/lib64/ld-linux-aarch64.so.1").is_file()


CHECKS = {"privacy": has_privacy, "home": home_profile, "remote": has_remote, "airplay": has_airplay}


def available(key):
    try:
        return bool(CHECKS[key]())
    except Exception:
        logging.warning("Unavailable webOS feature: %s", key, exc_info=True)
        return False


def probe(result):
    # Publish each result as it arrives. A slow Luna call must not suppress
    # unrelated pages. Workers live only for this launch-time probe.
    with ThreadPoolExecutor(max_workers=2) as pool:
        def detect(key):
            result[key] = available(key)
        list(pool.map(detect, CHECKS))
