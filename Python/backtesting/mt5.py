"""Utilidades comunes para lanzar MetaTrader 5 (MetaEditor y terminal) desde la línea de comandos.

MT5 debe estar cerrado: el terminal se lanza con /config:<ini> y ShutdownTerminal=1.
"""
from __future__ import annotations

import hashlib
import os
import subprocess
import time
from pathlib import Path

TERMINAL_ID = "D0E8209F77C8CF37AD8BF550E51FF075"
APPDATA = Path(os.environ.get("APPDATA", ""))
DATA = APPDATA / "MetaQuotes" / "Terminal" / TERMINAL_ID
COMMON = APPDATA / "MetaQuotes" / "Terminal" / "Common" / "Files" / "SmartMoneyEA"
AGENT_LOGS = APPDATA / "MetaQuotes" / "Tester" / TERMINAL_ID / "Agent-127.0.0.1-3000" / "logs"
TESTER_LOGS = DATA / "Tester" / "logs"
TERMINAL_LOGS = DATA / "MQL5" / "Logs"
TERMINAL = Path(r"C:\Program Files\MetaTrader 5\terminal64.exe")
EDITOR = Path(r"C:\Program Files\MetaTrader 5\MetaEditor64.exe")
SERVER = "PepperstoneBS-MT5-Live01"
HISTORY = DATA / "bases" / SERVER / "history" / "XAUUSD"
TICKS = DATA / "bases" / SERVER / "ticks" / "XAUUSD"


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def free_memory_gb() -> float:
    """Memoria física disponible (GB), vía GlobalMemoryStatusEx. -1 si no se puede leer."""
    import ctypes

    class MemStatus(ctypes.Structure):
        _fields_ = [("dwLength", ctypes.c_ulong), ("dwMemoryLoad", ctypes.c_ulong),
                    ("ullTotalPhys", ctypes.c_ulonglong), ("ullAvailPhys", ctypes.c_ulonglong),
                    ("ullTotalPageFile", ctypes.c_ulonglong), ("ullAvailPageFile", ctypes.c_ulonglong),
                    ("ullTotalVirtual", ctypes.c_ulonglong), ("ullAvailVirtual", ctypes.c_ulonglong),
                    ("ullAvailExtendedVirtual", ctypes.c_ulonglong)]
    try:
        st = MemStatus()
        st.dwLength = ctypes.sizeof(MemStatus)
        if not ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(st)):
            return -1.0
        return st.ullAvailPhys / 2 ** 30
    except (AttributeError, OSError):
        return -1.0


def wait_for_memory(min_gb: float, timeout: float = 1800, poll: float = 30) -> bool:
    """Espera a que haya al menos min_gb de memoria física libre. False si no llega a tiempo.
    Las validaciones de D usan decenas de GB: no se lanza nada pesado sin margen (incidente 2026-12-07)."""
    t0 = time.time()
    while True:
        free = free_memory_gb()
        if free < 0 or free >= min_gb:
            return True
        if time.time() - t0 > timeout:
            return False
        time.sleep(poll)


def terminal_running() -> bool:
    out = subprocess.run(["tasklist", "/FI", "IMAGENAME eq terminal64.exe"], capture_output=True).stdout.decode("latin-1")
    return "terminal64.exe" in out


def compile_mq5(src: Path, log: Path) -> str:
    """Compila con MetaEditor; devuelve la línea 'Result: ...'."""
    subprocess.run([str(EDITOR), f"/compile:{src}", f"/log:{log}"], capture_output=True)
    text = log.read_bytes().decode("utf-16", errors="replace")
    res = [ln for ln in text.splitlines() if "Result:" in ln]
    return res[-1].strip() if res else "Result: ?"


def write_ini(path: Path, sections: dict):
    lines = []
    for sec, kv in sections.items():
        lines.append(f"[{sec}]")
        lines += [f"{k}={v}" for k, v in kv.items()]
        lines.append("")
    path.write_text("\r\n".join(lines), encoding="utf-16")


def wait_closed(timeout: int = 6 * 3600, poll: float = 3.0) -> bool:
    t0 = time.time()
    while terminal_running():
        if time.time() - t0 > timeout:
            return False
        time.sleep(poll)
    return True


def run_terminal(ini: Path, timeout: int = 6 * 3600) -> int:
    """Lanza el terminal y espera a que el proceso termine de verdad: terminal64.exe puede devolver el
    control antes de que acabe el tester (ShutdownTerminal=1 lo cierra al final)."""
    rc = subprocess.run([str(TERMINAL), f"/config:{ini}"], timeout=timeout).returncode
    time.sleep(5)
    if not wait_closed(timeout):
        raise TimeoutError("el terminal no se cerró a tiempo")
    time.sleep(2)
    return rc


class LogTail:
    """Lee lo que se añade a un log UTF-16 de MT5 durante una ejecución."""

    def __init__(self, folder: Path):
        self.folder = folder
        self.sizes = {p: p.stat().st_size for p in folder.glob("*.log")} if folder.exists() else {}

    def new_text(self) -> str:
        out = []
        if not self.folder.exists():
            return ""
        for p in sorted(self.folder.glob("*.log"), key=lambda x: x.stat().st_mtime):
            raw = p.read_bytes()
            raw = raw[self.sizes.get(p, 0):]
            if raw[:2] == b"\xff\xfe":
                raw = raw[2:]
            out.append(raw.decode("utf-16-le", errors="replace"))
        return "".join(out)
