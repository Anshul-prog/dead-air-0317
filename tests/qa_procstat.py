"""QA helper: CPU time / memory of a process tree without psutil (ctypes on
Windows, /proc on Linux). Used by tests/run_tests.py when a case sets
"sample_server": True. The Godot *_console.exe wrapper spawns the real engine
as a child process, so callers should sample `descendants(pid)`.

    stat(pid) -> (cpu_seconds_total, rss_bytes) or None when the process is gone
"""
from __future__ import annotations

import os
import sys

if sys.platform == "win32":
    import ctypes
    from ctypes import wintypes

    _k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    _psapi = ctypes.WinDLL("psapi", use_last_error=True)

    class _PMC(ctypes.Structure):
        _fields_ = [("cb", wintypes.DWORD), ("PageFaultCount", wintypes.DWORD),
                    ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
                    ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
                    ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
                    ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t)]

    class _PE32(ctypes.Structure):
        _fields_ = [("dwSize", wintypes.DWORD), ("cntUsage", wintypes.DWORD), ("th32ProcessID", wintypes.DWORD),
                    ("th32DefaultHeapID", ctypes.c_size_t), ("th32ModuleID", wintypes.DWORD),
                    ("cntThreads", wintypes.DWORD), ("th32ParentProcessID", wintypes.DWORD),
                    ("pcPriClassBase", ctypes.c_long), ("dwFlags", wintypes.DWORD), ("szExeFile", ctypes.c_char * 260)]

    _k32.OpenProcess.restype = wintypes.HANDLE
    _k32.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
    _k32.CloseHandle.argtypes = [wintypes.HANDLE]
    _k32.GetProcessTimes.argtypes = [wintypes.HANDLE] + [ctypes.POINTER(wintypes.FILETIME)] * 4
    _k32.CreateToolhelp32Snapshot.restype = wintypes.HANDLE
    _k32.CreateToolhelp32Snapshot.argtypes = [wintypes.DWORD, wintypes.DWORD]
    _k32.Process32First.argtypes = [wintypes.HANDLE, ctypes.POINTER(_PE32)]
    _k32.Process32Next.argtypes = [wintypes.HANDLE, ctypes.POINTER(_PE32)]
    _psapi.GetProcessMemoryInfo.argtypes = [wintypes.HANDLE, ctypes.POINTER(_PMC), wintypes.DWORD]

    def _ft(ft: "wintypes.FILETIME") -> float:
        return ((ft.dwHighDateTime << 32) | ft.dwLowDateTime) / 1e7

    def stat(pid: int):
        h = _k32.OpenProcess(0x1000 | 0x0010, False, pid)
        if not h:
            h = _k32.OpenProcess(0x1000, False, pid)
        if not h:
            return None
        try:
            c, e, k, u = (wintypes.FILETIME() for _ in range(4))
            if not _k32.GetProcessTimes(h, ctypes.byref(c), ctypes.byref(e), ctypes.byref(k), ctypes.byref(u)):
                return None
            pmc = _PMC()
            pmc.cb = ctypes.sizeof(_PMC)
            rss = pmc.WorkingSetSize if _psapi.GetProcessMemoryInfo(h, ctypes.byref(pmc), pmc.cb) else 0
            return _ft(k) + _ft(u), int(rss)
        finally:
            _k32.CloseHandle(h)

    def descendants(pid: int) -> list[int]:
        snap = _k32.CreateToolhelp32Snapshot(0x2, 0)
        pe = _PE32()
        pe.dwSize = ctypes.sizeof(_PE32)
        parent: dict[int, int] = {}
        ok = _k32.Process32First(snap, ctypes.byref(pe))
        while ok:
            parent[pe.th32ProcessID] = pe.th32ParentProcessID
            ok = _k32.Process32Next(snap, ctypes.byref(pe))
        _k32.CloseHandle(snap)
        out, frontier = [], [pid]
        while frontier:
            cur = frontier.pop()
            for child, par in parent.items():
                if par == cur and child not in out and child != pid:
                    out.append(child)
                    frontier.append(child)
        return out
else:
    def stat(pid: int):
        try:
            with open(f"/proc/{pid}/stat") as f:
                parts = f.read().rsplit(")", 1)[1].split()
            tck = os.sysconf("SC_CLK_TCK")
            return (int(parts[11]) + int(parts[12])) / tck, int(parts[21]) * os.sysconf("SC_PAGE_SIZE")
        except OSError:
            return None

    def descendants(pid: int) -> list[int]:
        out = []
        for d in os.listdir("/proc"):
            if d.isdigit():
                try:
                    with open(f"/proc/{d}/stat") as f:
                        if int(f.read().rsplit(")", 1)[1].split()[1]) == pid:
                            out.append(int(d))
                            out += descendants(int(d))
                except OSError:
                    pass
        return out


def tree_stat(pid: int):
    """Sum of (cpu_seconds, rss_bytes) over pid and all its descendants."""
    cpu, rss, found = 0.0, 0, False
    for p in [pid] + descendants(pid):
        s = stat(p)
        if s:
            found = True
            cpu += s[0]
            rss += s[1]
    return (cpu, rss) if found else None
