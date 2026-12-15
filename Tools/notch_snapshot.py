"""Optional one-way handoff from the existing threshold monitor to CodexNotch.

No new network calls, timers, or notification channels. Export only a projection
of the last successful reading. Account and card identifiers never leave as-is.
"""
import hashlib
import json
import os
import tempfile
import time
from pathlib import Path


def _digest(value):
    if not isinstance(value, str) or not value:
        raise ValueError("no account or card identity")
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def project(result, checked):
    bucket = ((result.get("rateLimitsByLimitId") or {}).get("codex")
              or result["rateLimits"])
    if (bucket.get("limitId") or "codex") != "codex":
        raise ValueError("unexpected allowance")
    week = next(w for w in (bucket.get("primary"), bucket.get("secondary"))
                if w and w.get("windowDurationMins") == 10080)
    primary = {"windowDurationMins": 10080, "usedPercent": float(week["usedPercent"]),
               "resetsAt": float(week["resetsAt"])}
    bank = result.get("rateLimitResetCredits")
    inventory = None
    if bank is not None:
        cards = [{"id": _digest(c["id"]), "expiresAt": c.get("expiresAt"),
                  "status": "available", "resetType": "codexRateLimits"}
                 for c in bank["credits"] if c.get("status") == "available"
                 and c.get("resetType") == "codexRateLimits"]
        if len(cards) != bank["availableCount"]:
            raise ValueError("incomplete inventory")
        inventory = {"availableCount": len(cards), "credits": cards}
    return {"version": 1, "checkedAt": checked, "result": {
        "accountId": _digest(result["accountId"]),
        "rateLimits": {"limitId": "codex", "primary": primary},
        "rateLimitResetCredits": inventory}}


def publish(result, folder):
    payload = json.dumps(project(result, time.time()), separators=(",", ":"), allow_nan=False)
    out = Path(folder) / "notch-v1.json"
    # Replace whole files so the app cannot observe half a write. mkstemp uses 0600.
    fd, path = tempfile.mkstemp(dir=folder, prefix=".notch-")
    try:
        with os.fdopen(fd, "w") as stream:
            stream.write(payload)
        os.replace(path, out)
    finally:
        Path(path).unlink(missing_ok=True)
