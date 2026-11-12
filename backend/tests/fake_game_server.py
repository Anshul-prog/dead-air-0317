"""Stand-in for the Godot dedicated server, used by test_allocator.py.

Prints its arguments and which DEADAIR_* variables it received (never their
values), then idles until it is killed.
"""
import os
import sys
import time

print("args:", " ".join(sys.argv[1:]), flush=True)
for key in ("DEADAIR_TICKET_SECRET", "DEADAIR_SERVER_API_KEY", "DEADAIR_SESSION_ID"):
    print(f"{key} set: {bool(os.environ.get(key))}", flush=True)
print("session:", os.environ.get("DEADAIR_SESSION_ID"), flush=True)
if "--exit-now" in sys.argv:
    sys.exit(3)
time.sleep(120)
