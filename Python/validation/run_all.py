"""
Capa 1 de Research & Validation: ejecuta los 7 oráculos sobre UNA ejecución y escribe validation.json.

Es lo único que recalcula reglas (§1–§14). La capa 2 (Python/research) se niega a analizar una
ejecución cuyo validation.json no tenga status == "OK".

Comprobaciones:
  - oráculos: liquidity, sweep, choch, displacement, fvg, confirmation y entry (incluye funnel,
    candidatos y operaciones virtuales);
  - conciliación: balance final - inicial == suma de profit + commission + swap de _trades.csv y, si
    existe el informe del tester (report.htm), su "Total Net Profit";
  - una sola exportación (prefijo) en la carpeta.

status de validation.json:
  - RUNNING: escrito al empezar; si el proceso muere, nunca queda un resultado anterior como vigente;
  - OK: todos los oráculos y la conciliación coinciden;
  - FAIL: discrepancia real (un oráculo o la conciliación no coinciden con el EA);
  - ERROR: validación incompleta por infraestructura (MemoryError, tiempo agotado o memoria libre
    insuficiente antes de lanzar un oráculo). No dice nada de las reglas: hay que repetirla.

Uso:
    python -I run_all.py <carpeta_de_exportación> [--report <informe.htm>] [--out <validation.json>]
                         [--timeout <s por oráculo>] [--min-free-gb <GB>]
"""
from __future__ import annotations

import argparse
import csv
import datetime as dt
import hashlib
import json
import re
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ORACLES = ["liquidity", "sweep", "choch", "displacement", "fvg", "confirmation", "entry"]
# Archivos que solo lee el oráculo de Entry (§10–§14). Los otros 6 oráculos leen solo exportaciones de §1–§9.
ENTRY_FILES = {"entry_meta", "entry_sweeps", "setups", "setup_candidates", "signals", "trades", "shadow", "m1_market"}
SCHEMA = "validation/1"
INFRA_MARKERS = ("MemoryError", "Unable to allocate", "ArrayMemoryError")


def free_memory_gb() -> float:
    """Memoria física disponible (GB). -1 si no se puede leer (entonces no se bloquea)."""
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


def wait_for_memory(min_gb: float, timeout: float = 1800, poll: float = 30) -> float:
    """Espera hasta tener min_gb libres; devuelve la memoria libre final (puede seguir por debajo)."""
    t0 = time.time()
    free = free_memory_gb()
    while 0 <= free < min_gb and time.time() - t0 < timeout:
        time.sleep(poll)
        free = free_memory_gb()
    return free


def report_net_profit(path: Path):
    """Total Net Profit del informe HTML del tester (UTF-16 o UTF-8)."""
    raw = path.read_bytes()
    text = raw.decode("utf-16") if raw[:2] in (b"\xff\xfe", b"\xfe\xff") else raw.decode("utf-8", "replace")
    text = re.sub(r"<[^>]+>", " ", text).replace("\xa0", " ")
    m = re.search(r"(Total Net Profit|Beneficio neto total)\s*:?\s*(-?[\d\s]+[.,]\d+)", text)
    if not m:
        return None
    return float(m.group(2).replace(" ", "").replace(",", "."))


def reconcile(folder: Path, base: str, report: Path | None):
    meta = {r["key"]: r["value"] for r in csv.DictReader(open(folder / f"{base}_entry_meta.csv", encoding="latin-1"))}
    trades = list(csv.DictReader(open(folder / f"{base}_trades.csv", encoding="latin-1")))
    net = sum(float(t["profit"]) + float(t["commission"]) + float(t["swap"]) for t in trades)
    bal = float(meta["final_balance"]) - float(meta["initial_balance"])
    out = {"trades_net": round(net, 2), "balance_change": round(bal, 2), "ok": abs(net - bal) < 0.015}
    if report is not None and report.exists():
        rp = report_net_profit(report)
        out["report_net_profit"] = rp
        out["ok"] = out["ok"] and rp is not None and abs(rp - bal) < 0.015
    else:
        out["report_net_profit"] = None
    return out


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def inputs_key(folder: Path, base: str) -> str:
    """Huella de las exportaciones de §1–§9 (nombre sin prefijo + SHA-256 de su contenido)."""
    h = hashlib.sha256()
    for p in sorted(folder.glob(f"{base}_*.csv")):
        name = p.name[len(base) + 1: -4]
        if name not in ENTRY_FILES:
            h.update(f"{name}:{sha256(p)};".encode())
    return h.hexdigest()


def run(folder: Path, report: Path | None, out: Path, cache: Path | None = None,
        timeout: float = 4 * 3600, min_free_gb: float = 12.0) -> bool:
    metas = sorted(folder.glob("*_entry_meta.csv"))
    res = {"schema": SCHEMA, "folder": str(folder), "created_utc": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"),
           "oracles": {}, "status": "RUNNING"}
    out.write_text(json.dumps(res, indent=2, ensure_ascii=False), encoding="utf-8")
    res["status"] = "FAIL"
    if len(metas) != 1:
        res["error"] = f"se esperaba una exportación, hay {len(metas)}"
        out.write_text(json.dumps(res, indent=2, ensure_ascii=False), encoding="utf-8")
        print(res["error"])
        return False
    base = metas[0].name[: -len("_entry_meta.csv")]
    res["prefix"] = base
    res["entry_meta_sha256"] = sha256(metas[0])
    ok = True
    infra = []
    key = inputs_key(folder, base)
    res["inputs_key_s1_s9"] = key
    store = json.loads(cache.read_text(encoding="utf-8")) if cache and cache.exists() else {}
    hit = store.get(key, {})
    for name in ORACLES:
        t0 = time.time()
        if name != "entry" and hit.get(name, {}).get("ok"):
            # entradas idénticas byte a byte a una ejecución ya validada: el oráculo es determinista
            res["oracles"][name] = dict(hit[name], reused_from=hit[name].get("source", "?"), seconds=0.0)
            print(f"{name:13s} OK  (reutilizado de {hit[name].get('source')}: entradas idénticas)", flush=True)
            continue
        # memoria libre antes de lanzarlo: con otra validación en paralelo, el oráculo muere con MemoryError
        free = wait_for_memory(min_free_gb)
        if 0 <= free < min_free_gb:
            res["oracles"][name] = {"ok": False, "infra": f"memoria libre {free:.1f} GB < {min_free_gb} GB", "seconds": 0.0,
                                    "output": []}
            print(f"{name:13s} ERROR  (memoria libre {free:.1f} GB < {min_free_gb} GB: no se lanza)", flush=True)
            infra.append(name)
            ok = False
            break
        # un proceso por oráculo: la memoria de cada uno se libera al terminar (exportaciones de varios GB)
        try:
            r = subprocess.run([sys.executable, "-X", "utf8", "-I", str(HERE / f"{name}_oracle.py"), str(folder)],
                               capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=timeout)
            good = r.returncode == 0
            lines = (r.stdout + (chr(10) + r.stderr if r.stderr.strip() else "")).splitlines()
            why = next((m for m in INFRA_MARKERS if any(m in ln for ln in lines)), None) if not good else None
        except subprocess.TimeoutExpired:
            good, lines, why = False, [], f"tiempo agotado ({timeout:.0f} s)"
        res["oracles"][name] = {"ok": good, "seconds": round(time.time() - t0, 1), "output": lines[-12:]}
        if why:
            res["oracles"][name]["infra"] = why
            infra.append(name)
        label = "OK" if good else ("ERROR" if why else "FALLO")
        print(f"{name:13s} {label}  ({res['oracles'][name]['seconds']} s){'  ' + why if why else ''}", flush=True)
        ok &= good
        if why:                                    # sin memoria, los siguientes también fallarían: se para
            break
    if cache is not None:
        fresh = {n: dict(v, source=folder.parent.name) for n, v in res["oracles"].items()
                 if n != "entry" and v["ok"] and "reused_from" not in v}
        if fresh:
            store.setdefault(key, {}).update(fresh)
            cache.write_text(json.dumps(store, indent=1, ensure_ascii=False), encoding="utf-8")
    rec = reconcile(folder, base, report)
    res["reconciliation"] = rec
    print(f"conciliación  {'OK' if rec['ok'] else 'FALLO'}  {rec}")
    ok &= rec["ok"]
    discrepancy = (not rec["ok"]) or any(not v["ok"] and "infra" not in v for v in res["oracles"].values())
    res["status"] = "OK" if ok else ("FAIL" if discrepancy else "ERROR")
    if infra:
        res["infra_errors"] = infra
    out.write_text(json.dumps(res, indent=2, ensure_ascii=False), encoding="utf-8")
    print("validation.json:", res["status"], "->", out)
    return ok


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("folder", type=Path)
    ap.add_argument("--report", type=Path, default=None)
    ap.add_argument("--out", type=Path, default=None)
    ap.add_argument("--cache", type=Path, default=None, help="caché de resultados de §1–§9 por huella de entradas")
    ap.add_argument("--timeout", type=float, default=4 * 3600, help="segundos máximos por oráculo (defecto 4 h)")
    ap.add_argument("--min-free-gb", type=float, default=12.0,
                    help="memoria física libre necesaria antes de lanzar cada oráculo (defecto 12 GB; espera hasta 30 min)")
    a = ap.parse_args(argv)
    out = a.out or (a.folder / "validation.json")
    return 0 if run(a.folder, a.report, out, a.cache, a.timeout, a.min_free_gb) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
