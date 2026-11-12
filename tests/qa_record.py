#!/usr/bin/env python3
"""QA helper: run `tests/run_tests.py <args>` and append the exact command, time and the
runner's output to TEST_RESULTS.md ("Raw run log" section) so no result is ever lost.

    python tests/qa_record.py qa_hostile
"""
import datetime
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
cmd = [sys.executable, "tests/run_tests.py"] + sys.argv[1:]
started = datetime.datetime.now()
p = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, errors="replace")
out = p.stdout + (("\n[stderr]\n" + p.stderr) if p.stderr.strip() else "")
print(out)
res = ROOT / "TEST_RESULTS.md"
if not res.exists():
    res.write_text("# DEAD AIR: 03:17 - TEST RESULTS (independent QA)\n\n## Raw run log\n\n", encoding="utf-8")
with open(res, "a", encoding="utf-8") as f:
    f.write("### %s  `python tests/run_tests.py %s`  (exit %d, %.0f s)\n\n```\n%s\n```\n\n" % (
        started.strftime("%Y-%m-%d %H:%M:%S"), " ".join(sys.argv[1:]), p.returncode,
        (datetime.datetime.now() - started).total_seconds(), out.strip()))
sys.exit(p.returncode)
