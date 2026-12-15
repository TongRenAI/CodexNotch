"""Verify the optional snapshot format using an isolated directory and fake IDs."""
import hashlib
import json
from pathlib import Path
import sys
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Tools"))
import notch_snapshot as export

folder = Path(sys.argv[1])
assert folder.is_dir() and not any(folder.iterdir())
result = {
    "accountId": "example-account",
    "rateLimits": {"primary": {"windowDurationMins": 10080, "resetsAt": 1798100000, "usedPercent": 23}},
    "rateLimitResetCredits": {"availableCount": 1, "credits": [
        {"id": "example-credit", "status": "available", "expiresAt": 1799110800,
         "resetType": "codexRateLimits", "description": "omitted"}]},
    "privateField": "omitted",
}
file = folder / "notch-v1.json"
with patch("time.time", return_value=1797299990):
    export.publish(result, folder)
raw = file.read_text()
assert not any(item in raw for item in ["example-account", "example-credit", "privateField", "omitted"])
assert file.stat().st_mode & 0o777 == 0o600
data = json.loads(raw)
assert data["result"]["accountId"] == hashlib.sha256(b"example-account").hexdigest()
assert data["result"]["rateLimitResetCredits"]["credits"][0]["id"] == hashlib.sha256(b"example-credit").hexdigest()
assert data["checkedAt"] == 1797299990
print("PASS synthetic account snapshot, field allowlist and file permissions")
