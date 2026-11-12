#!/usr/bin/env bash
# Create the venv, install dependencies and run the backend on 127.0.0.1:8317.
set -euo pipefail
cd "$(dirname "$0")"

find_py() {
  if [ -x .venv/Scripts/python.exe ]; then echo .venv/Scripts/python.exe   # Windows (Git Bash)
  elif [ -x .venv/bin/python ]; then echo .venv/bin/python
  fi
}

PY="$(find_py)"
if [ -z "$PY" ]; then
  if command -v python3 >/dev/null 2>&1; then python3 -m venv .venv; else python -m venv .venv; fi
  PY="$(find_py)"
fi

"$PY" -m pip install --quiet --disable-pip-version-check -r requirements.txt
exec "$PY" -m uvicorn app.main:app --host 127.0.0.1 --port 8317 --workers 1 "$@"
