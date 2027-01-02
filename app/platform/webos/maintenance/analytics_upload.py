"""First opt-in delivery and standby uploads from closed journals."""
from contextlib import closing
from datetime import date, datetime, timedelta, timezone
from http.client import HTTPException
import json
from pathlib import Path
import re
import secrets
import sqlite3
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from maintenance import user_data

HOST = "tvos-suite-diagnostics.myhades-alaric.workers.dev"
BACKOFF = (900, 3600, 14400, 43200, 86400)


def sanitize(row, full):
    if not isinstance(row, dict):
        return
    import diagnostics
    result = diagnostics.clean(row, full)
    event = row.get("event")
    if result is None:
        result = {"event": event}
        fields = ()
        if event == "service":
            if row.get("service") not in ("audio","apps","maintenance","snoopy","home","shell"):
                return
            if row.get("state") not in ("inactive","failed","active"):
                return
            result.update(service=row["service"], state=row["state"])
            if row.get("reason") in ("recovered","signal","core-dump","timeout","exit-code","oom-kill","restart"):
                result["reason"] = row["reason"]
            if not full and row["state"] == "active" and result.get("reason") in (None,"recovered"):
                return
            fields = ("restarts",)
        elif event == "resourcePressure" and row.get("reason") in ("rssMiB","handles","threads"):
            result["reason"] = row["reason"]
        elif event == "airplayBuffer" and full:
            fields = ("underflows","dropped","queueDeviationMs","renderMs","videoDelayMs")
        elif event == "airplayBuffer" and row.get("reason") in ("drop","queueDeviation"):
            result["reason"] = row["reason"]
        elif event == "resources" and full:
            fields = ("rssMiB","cpuMs","handles","threads")
        elif event == "environment" and full:
            for field in ("modelName","sdkVersion","firmwareVersion"):
                if isinstance(row.get(field), str) and re.fullmatch(r"[a-zA-Z0-9._ -]{1,48}",row[field]):
                    result[field] = row[field]
        elif event != "rapidRestart":
            return
        if full:
            for field in fields + ("time",):
                n = row.get(field)
                if type(n) is int and (0 <= n or event == "airplayBuffer" and field != "time") and abs(n) < 2**53:
                    result[field] = n
    if isinstance(row.get("version"), str) and re.fullmatch(r"[0-9.]{1,24}",row["version"]):
        result["version"] = row["version"]
    if not full and isinstance(row.get("sdkMajor"), str) and re.fullmatch("[0-9]{1,3}",row["sdkMajor"]):
        result["sdkMajor"] = row["sdkMajor"]
    return result


def batch(path, mode, start, report_id):
    full = mode == "full"
    rows, groups = [], {}
    remaining = 128000
    with path.open("rb") as stream:
        stream.seek(start)
        while len(rows) < 1024:
            pos = stream.tell()
            line = stream.readline()
            if not line:
                break
            try:
                row = sanitize(json.loads(line), full)
            except (ValueError, RecursionError):
                continue
            if not row:
                continue
            key = json.dumps(row, sort_keys=True, separators=(",",":"))
            if not full and key in groups:
                groups[key]["occurrences"] += 1
                continue
            remaining -= len(key) + 32
            if remaining < 0:
                stream.seek(pos)
                break
            if not full:
                row["occurrences"] = 1
                groups[key] = row
            rows.append(row)
        end = stream.tell()
    body = dict(id=report_id, day=path.stem, mode=mode, rows=rows)
    return json.dumps(body, separators=(",",":")).encode() if rows else None, end


def post(body, current):
    from http.client import HTTPSConnection
    client = HTTPSConnection(HOST, timeout=10)
    try:
        client.connect()
        if not current():
            return 0
        client.request("POST", "/v1/reports", body, {"Content-Type":"application/json"})
        return client.getresponse().status
    finally:
        client.close()


def first_run(db, mode, version):
    """Claim a retry in the journal transaction. Never hold the DB during HTTPS."""
    row = db.execute("SELECT v FROM kv WHERE k='analyticsFirstRun'").fetchone()
    if not row or row[0] == "true":
        return
    state = json.loads(row[0])
    now = int(time.time())
    if now < state.get("retry", 0) <= now + 86400:
        return
    today = datetime.fromtimestamp(now, timezone.utc).date()
    day = state.setdefault("day", today.isoformat())
    if (today - date.fromisoformat(day)).days >= 8:
        db.execute("UPDATE kv SET v='true' WHERE k='analyticsFirstRun'")
        return
    if isinstance(version, str) and re.fullmatch(r"[0-9.]{1,24}", version):
        state.setdefault("version", version)
    attempt = state.get("attempt", 0)
    state.update(retry=now + BACKOFF[min(attempt, len(BACKOFF)-1)], attempt=attempt+1)
    saved = json.dumps(state)
    db.execute("UPDATE kv SET v=? WHERE k='analyticsFirstRun'", (saved,))
    event = {"event": "firstRun"}
    if "version" in state:
        event["version"] = state["version"]
    return saved, dict(id=state["id"], day=day, mode=mode, rows=[event])


def deliver_first_run(path, saved, report, send=post):
    try:
        with closing(sqlite3.connect(path.as_uri()+"?mode=rw", uri=True, timeout=1)) as db:
            def current():
                return db.execute("SELECT v FROM kv WHERE k='analyticsFirstRun'").fetchone() == (saved,) and (
                    db.execute("SELECT v FROM kv WHERE k='analyticsMode'").fetchone() == (json.dumps(report["mode"]),))
            if current() and send(json.dumps(report).encode(), current) == 204:
                with db:
                    db.execute("UPDATE kv SET v='true' WHERE k='analyticsFirstRun' AND v=?", (saved,))
    except (OSError, sqlite3.Error, HTTPException, ImportError):
        pass  # The next regular journal probe retries with the same report ID.


def pending(db, today, now):
    folder = user_data.analytics_directory(db)
    if not folder.is_dir():
        return
    prefs = dict(db.execute("SELECT k,v FROM kv WHERE k IN ('analyticsMode','analyticsEpoch','analyticsUpload')"))
    mode = json.loads(prefs.get("analyticsMode",'"off"'))
    if mode not in ("limited","full"):
        return
    state = json.loads(prefs.get("analyticsUpload","{}"))
    if now < state.get("retry",0) <= now + 86400:
        return
    days = state.get("days",{})
    for age in range(1,8):
        day = (today - timedelta(days=age)).isoformat()
        path = folder / (day + ".jsonl")
        if not days.get(day,{}).get("done") and path.is_file() and not path.is_symlink() and not folder.is_symlink():
            return path, mode, int(prefs.get("analyticsEpoch",0)), state


def ready():
    if not user_data.DB.is_file():
        return False
    try:
        folder = user_data.DB.parent.parent / "Analytics"
        if not folder.is_dir() or folder.is_symlink() or not any(folder.glob("*.jsonl")):
            return False
        with closing(sqlite3.connect(user_data.DB.as_uri()+"?mode=ro", uri=True, timeout=0.1)) as db:
            return bool(pending(db, date.today(), time.time()))
    except (OSError, sqlite3.Error, ValueError, TypeError, AttributeError):
        return False


def upload(db, send=post):
    import diagnostics
    now, today = int(time.time()), date.today()
    with db:
        db.execute("BEGIN IMMEDIATE")
        job = pending(db,today,now)
        if not job:
            return
        path, mode, epoch, state = job
        days = state["days"] = {k:v for k,v in state.get("days",{}).items()
                                if (today-timedelta(days=7)).isoformat() <= k < today.isoformat()}
        cursor = days.setdefault(path.stem,{})
        report_id = cursor.setdefault("id", secrets.token_hex(16))
        # Persist before dispatch so a lost response or process restart is safe.
        state["retry"] = now + 900
        saved = json.dumps(state)
        db.execute("INSERT OR REPLACE INTO kv VALUES('analyticsUpload',?)",(saved,))
    stat = path.stat()

    def current():
        return (diagnostics.allowed(db,mode,epoch) and path.is_file() and not path.is_symlink()
                and path.stat().st_mtime_ns == stat.st_mtime_ns
                and db.execute("SELECT v FROM kv WHERE k='analyticsUpload'").fetchone() == (saved,))

    body, end = batch(path,mode,cursor.get("offset",0),report_id)
    if not current():
        return
    try:
        status = send(body,current) if body else 204
    except (OSError, HTTPException, ImportError):
        status = 0
    with db:
        db.execute("BEGIN IMMEDIATE")
        if not current():
            return
        if status in (204,400,413,415,422):
            days[path.stem] = {"done":True} if end >= stat.st_size else {"offset":end}
            state.pop("attempt",None)
            state.pop("retry",None)
        else:
            attempt = min(state.get("attempt",0),len(BACKOFF)-1)
            state.update(attempt=attempt+1,retry=now+BACKOFF[attempt])
        db.execute("UPDATE kv SET v=? WHERE k='analyticsUpload'",(json.dumps(state),))


if __name__ == "__main__":
    with closing(sqlite3.connect(user_data.DB.as_uri()+"?mode=rw", uri=True, timeout=1)) as db:
        upload(db)
