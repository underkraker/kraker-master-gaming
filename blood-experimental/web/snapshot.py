"""Root timer: publish ONLY the count, never account names or passwords."""
import json
import os
from pathlib import Path
import tempfile
import time

DB = Path("/etc/kraker/users.db")
OUT = Path("/var/lib/kraker-web-data")

def main():
    count = None
    if DB.is_file() and not DB.is_symlink():
        try:
            with DB.open(encoding="utf-8") as f:
                count = len({fields[0] for line in f for fields in [line.strip().split("|")]
                             if len(fields) >= 4 and fields[0]})
        except (OSError, UnicodeError):
            pass
    fd, name = tempfile.mkstemp(dir=OUT, prefix=".snapshot.")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump({"registered_users": count, "timestamp": int(time.time())}, f)
            os.fchmod(f.fileno(), 0o644)
        os.replace(name, OUT / "status.json")
    finally:
        if os.path.exists(name):
            os.unlink(name)

if __name__ == "__main__":
    main()
