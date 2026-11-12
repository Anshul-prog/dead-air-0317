"""In-memory sliding-window rate limiter (per process)."""
from __future__ import annotations

import math
import threading
import time
from collections import deque
from typing import Optional


class RateLimiter:
    def __init__(self) -> None:
        self._hits: dict[str, deque[float]] = {}
        self._lock = threading.Lock()

    def hit(
        self, key: str, limit: int, window: float = 60.0, now: Optional[float] = None
    ) -> tuple[bool, int]:
        """Record a request. Returns (allowed, retry_after_seconds)."""
        now = time.monotonic() if now is None else now
        with self._lock:
            q = self._hits.setdefault(key, deque())
            while q and q[0] <= now - window:
                q.popleft()
            if len(q) >= limit:
                retry = q[0] + window - now if q else window
                return False, max(1, math.ceil(retry))
            q.append(now)
            return True, 0

    def count(self, key: str, window: float = 60.0, now: Optional[float] = None) -> int:
        now = time.monotonic() if now is None else now
        with self._lock:
            q = self._hits.get(key)
            if not q:
                return 0
            while q and q[0] <= now - window:
                q.popleft()
            return len(q)

    def prune(self, window: float = 60.0, now: Optional[float] = None) -> None:
        """Drop idle keys so memory stays bounded."""
        now = time.monotonic() if now is None else now
        with self._lock:
            for key in [k for k, q in self._hits.items() if not q or q[-1] <= now - window]:
                del self._hits[key]

    def reset(self) -> None:
        with self._lock:
            self._hits.clear()
