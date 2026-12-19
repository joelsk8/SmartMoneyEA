"""Forward SIGNAL_ONLY (demo): recolección de arranques y análisis frente a D/T (research/forward/PROTOCOL.md).

Subcomandos (desde Python/):
  python -m research.forward collect [--common DIR] [--dest DIR] [--ex5 FILE]
        Comprueba antes que el .ex5 del terminal del forward (C:\\MT5_FWD, D-028) es el binario v0.10.0 congelado
        (SHA-256 d32f5c10…); si no, se niega. Copia los archivos FWD_<AAAAMMDD_HHMM>_XAUUSD_*.csv de Common\\Files\\SmartMoneyEA a
        research/forward/runs/<arranque>/exports/ y escribe collect.json (SHA-256 y si el arranque está cerrado).
        Nunca borra ni modifica los originales; un archivo ya recolectado con otro contenido es un error.
  python -m research.forward analyze [--runs DIR] [--out DIR] [--research DIR] [--allow-unvalidated]
        Une los arranques por su prefijo, toma las virtuales TP 2R (FIXED_RR) de las señales SIGNAL_ONLY, aplica
        una posición a la vez (§14.3) y compara la expectancy en R a precio con B-D (y T, solo como referencia).

El forward nunca se mezcla con D, T ni noviembre: carpetas, prefijo y reportes propios. No cambia ningún parámetro.
"""
from __future__ import annotations

import argparse
import csv
import datetime as dt
import hashlib
import json
import math
import os
import re
import shutil
import sys
from pathlib import Path

import pandas as pd

if __package__ in (None, ""):
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
    __package__ = "research"

from . import metrics  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
RESEARCH = ROOT / "research"
FWD = RESEARCH / "forward"
COMMON = Path(os.environ.get("APPDATA", "")) / "MetaQuotes" / "Terminal" / "Common" / "Files" / "SmartMoneyEA"
# D-028: terminal portable exclusivo del forward y binario v0.10.0 congelado (fuentes 08c350d, mismo binario que B-NOV)
FWD_TERMINAL_EX5 = Path(r"C:\MT5_FWD\MQL5\Experts\SmartMoneyEA.ex5")
FROZEN_EX5_SHA256 = "d32f5c1029712fea65686494462d2186daea1a8d851a727609938d3d411c2c1c"
FROZEN_EA_VERSION = "0.10.0"
PREFIX_RE = re.compile(r"^(FWD_\d{8}_\d{4})_([A-Z0-9.]+)_(.+)\.csv$")
MIN_N = 35                                   # PROTOCOL.md §5: mínimo para la evaluación estadística
# Referencia congelada (PROTOCOL.md §4): B-D, R a precio de sus 281 operaciones, bootstrap 10 000, semilla 20261207
D_REF = {"n": 281, "expectancy": 0.227758, "expectancy_ci95": [0.056940, 0.398577]}
T_REF_EXPECTANCY = 0.100118                  # T sellado (R neta); solo descriptivo
PARAM_KEYS = {                               # entry_meta -> input de baseline.json (deben coincidir: baseline congelado)
    "htf_mode": "InpHtfMode", "sl_buffer_points": "InpSlBufferPoints", "max_sl_points": "InpMaxSlPoints",
    "tp_mode": "InpTpMode", "tp_rr": "InpTpRR", "liq_min_rr": "InpLiqMinRR", "risk_percent": "InpRiskPercent",
    "max_delay_seconds": "InpSignalMaxDelaySec", "magic": "InpMagic"}


def sha256(p: Path) -> str:
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def now() -> str:
    return dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds")


# ---------------------------------------------------------------------- recolección
def collect(common: Path = COMMON, dest: Path = FWD / "runs", ex5: Path = FWD_TERMINAL_EX5,
            frozen: str = FROZEN_EX5_SHA256) -> dict:
    """Copia cada arranque FWD a dest/<arranque>/exports/. Devuelve {arranque: {"files": n, "closed": bool}}.
    Antes verifica que el binario del terminal del forward es el congelado (D-028)."""
    ex5_hash = sha256(ex5) if ex5.exists() else None
    if ex5_hash != frozen:
        raise SystemExit(f"{ex5}: SHA-256 {ex5_hash or 'no existe'} != binario congelado {frozen} (D-028): no se recolecta")
    groups: dict[str, list[Path]] = {}
    for p in sorted(common.glob("FWD_*.csv")) if common.exists() else []:
        m = PREFIX_RE.match(p.name)
        if m:
            groups.setdefault(m.group(1), []).append(p)
    out = {}
    for seg, files in groups.items():
        exp = dest / seg / "exports"
        exp.mkdir(parents=True, exist_ok=True)
        prev = dest / seg / "collect.json"
        was_closed = prev.exists() and json.loads(prev.read_text(encoding="utf-8")).get("closed", False)
        hashes = {}
        for src in files:
            dst = exp / src.name
            h = sha256(src)
            # un arranque abierto sigue escribiendo y se actualiza; uno ya cerrado no puede cambiar
            if was_closed and (not dst.exists() or sha256(dst) != h):
                raise SystemExit(f"{dst}: el arranque {seg} ya se recolectó cerrado y el archivo ha cambiado")
            shutil.copy2(src, dst)
            hashes[src.name] = h
        closed = any(n.endswith("_entry_meta.csv") for n in hashes)   # las metas se escriben al detener el EA
        info = {"segment": seg, "collected_utc": now(), "source": str(common), "closed": closed,
                "ex5": str(ex5), "ex5_sha256": ex5_hash, "sha256": hashes}
        (dest / seg / "collect.json").write_text(json.dumps(info, indent=2, ensure_ascii=False), encoding="utf-8")
        out[seg] = {"files": len(hashes), "closed": closed}
    return out


# ---------------------------------------------------------------------- carga y comprobaciones
def read_meta(path: Path) -> dict:
    with open(path, newline="", encoding="latin-1") as f:
        return {r["key"]: r["value"] for r in csv.DictReader(f)}


def segment_problems(seg_dir: Path, baseline_inputs: dict, allow_unvalidated: bool = False) -> list[str]:
    """Motivos para excluir un arranque (lista vacía = válido para el análisis)."""
    exp = seg_dir / "exports"
    probs = []
    metas = list(exp.glob("*_entry_meta.csv"))
    if len(metas) != 1:
        return ["sin _entry_meta.csv (arranque no cerrado limpiamente)" if not metas else "más de un _entry_meta.csv"]
    m = read_meta(metas[0])
    if m.get("ea_version") != FROZEN_EA_VERSION:
        probs.append(f"ea_version={m.get('ea_version')} (debe ser {FROZEN_EA_VERSION}: binario congelado, D-028)")
    if m.get("trading") != "0":
        probs.append(f"trading={m.get('trading')} (debe ser 0: SIGNAL_ONLY)")
    if m.get("tester") != "0":
        probs.append(f"tester={m.get('tester')} (debe ser 0: en vivo)")
    if m.get("account_trade_mode") != "0":
        probs.append(f"account_trade_mode={m.get('account_trade_mode')} (debe ser 0: demo)")
    for mk, ik in PARAM_KEYS.items():
        if mk in m and float(m[mk]) != float(baseline_inputs[ik]):
            probs.append(f"{mk}={m[mk]} distinto del baseline ({baseline_inputs[ik]})")
    for k, v in m.items():                                   # inputs exportados en la meta
        if k.startswith("Inp") and k in baseline_inputs and k not in ("InpEnableTrading", "InpExportTag"):
            b = baseline_inputs[k]
            same = (float(v) == float(b)) if not isinstance(b, (bool, str)) else (str(v) in (str(int(b)), str(b)))
            if not same:
                probs.append(f"{k}={v} distinto del baseline ({b})")
    trades = list(exp.glob("*_trades.csv"))
    if trades and len(pd.read_csv(trades[0])):
        probs.append("hay operaciones reales en _trades.csv")
    if not allow_unvalidated:
        vj = seg_dir / "validation.json"
        st = json.loads(vj.read_text(encoding="utf-8")).get("status") if vj.exists() else None
        if st != "OK":
            probs.append(f"validación capa 1 {st or 'ausente'} (run_all.py sobre exports/)")
    return probs


def load_virtuals(seg_dir: Path) -> pd.DataFrame:
    """Virtuales TP 2R de las señales SIGNAL_ONLY del arranque, con su clave única (arranque, setup_id)."""
    exp = seg_dir / "exports"
    sh = pd.read_csv(next(exp.glob("*_shadow.csv")))
    v = sh[(sh["tp_mode"] == "FIXED_RR") & (sh["plan_status"] == "OPENED") & (sh["exec_status"] == "SIGNAL_ONLY")
           & (sh["signal_status"] == "TRIGGERED")].copy()
    v.insert(0, "segment", seg_dir.name)
    v["key"] = v["segment"] + "#" + v["setup_id"].astype(str)
    for c in ("signal_time", "open_time", "exit_time", "duration_seconds"):
        v[c] = v[c].astype("int64")
    v["r"] = v["r"].astype(float)
    return v


def one_position(v: pd.DataFrame) -> pd.DataFrame:
    """§14.3: con una posición abierta las señales nuevas se descartan. Orden por apertura (instante de proceso);
    una virtual se acepta si abre en o después de la salida de la última aceptada (como POSITION_OPEN en D:
    ocupado si apertura <= proceso < cierre). Las END (censuradas) también ocupan hasta su salida."""
    v = v.sort_values(["open_time", "segment", "setup_id"], kind="mergesort").reset_index(drop=True)
    keep, busy_until = [], -1
    for i, row in v.iterrows():
        if row["open_time"] >= busy_until:
            keep.append(i)
            busy_until = row["exit_time"]
    out = v.loc[keep].copy()
    out["accepted"] = True
    return out.reset_index(drop=True)


def classify(m: dict, d_ci=D_REF["expectancy_ci95"]) -> str:
    """PROTOCOL.md §5: INSUFICIENTE / CONTRADICE / CONFIRMA / NO_CONCLUYENTE."""
    n = m.get("n", 0)
    if n < MIN_N:
        return "INSUFICIENTE"
    lo, hi = m["expectancy_ci95"]
    e = m["expectancy"]
    if hi < 0:
        return "CONTRADICE"
    if e > 0 and d_ci[0] <= e <= d_ci[1]:
        return "CONFIRMA"
    return "NO_CONCLUYENTE"


def d_reference(research: Path = RESEARCH) -> dict:
    """Recalcula la referencia de B-D (R a precio) desde su reporte y comprueba que coincide con la congelada."""
    t = pd.read_csv(research / "reports" / "B-D" / "trades.csv")
    t = t[t["closed"]].sort_values("close_time")
    s = metrics.summary(t["r_price"].to_numpy(float))
    ref = {"n": s["n"], "expectancy": round(s["expectancy"], 6), "expectancy_ci95": [round(x, 6) for x in s["expectancy_ci95"]]}
    if ref["n"] != D_REF["n"] or abs(ref["expectancy"] - D_REF["expectancy"]) > 1e-6 or \
            any(abs(a - b) > 1e-6 for a, b in zip(ref["expectancy_ci95"], D_REF["expectancy_ci95"])):
        raise SystemExit(f"la referencia de B-D no coincide con la congelada en PROTOCOL.md: {ref} frente a {D_REF}")
    return ref


# ---------------------------------------------------------------------- análisis
def analyze(runs: Path = FWD / "runs", out: Path = RESEARCH / "reports" / "FWD", research: Path = RESEARCH,
            allow_unvalidated: bool = False) -> dict:
    base = json.loads((research / "configs" / "baseline.json").read_text(encoding="utf-8"))["inputs"]
    segs, excluded, parts = [], {}, []
    for seg in sorted(p for p in runs.glob("FWD_*") if p.is_dir()) if runs.exists() else []:
        probs = segment_problems(seg, base, allow_unvalidated)
        if probs:
            excluded[seg.name] = probs
            continue
        segs.append(seg.name)
        parts.append(load_virtuals(seg))
    v = pd.concat(parts, ignore_index=True) if parts else pd.DataFrame(
        columns=["segment", "setup_id", "key", "open_time", "exit_time", "exit_reason", "r", "duration_seconds"])
    if len(v) and v["key"].duplicated().any():
        raise SystemExit("clave (arranque, setup_id) duplicada")
    acc = one_position(v) if len(v) else v.assign(accepted=[])
    closed = acc[acc["exit_reason"].isin(["SL", "TP"])].sort_values("exit_time")
    m = metrics.summary(closed["r"].to_numpy(float), times=closed["exit_time"].to_numpy(float) if len(closed) else None)
    d_ref = d_reference(research)
    res = {"generated_utc": now(), "protocol": "research/forward/PROTOCOL.md", "segments": segs, "excluded": excluded,
           "allow_unvalidated": allow_unvalidated,
           "virtuals_signal_only_fixed_rr": int(len(v)), "accepted_one_position": int(len(acc)),
           "censored_end": int((acc["exit_reason"] == "END").sum()) if len(acc) else 0,
           "metric": "R a precio de las virtuales TP 2R, una posición a la vez (§14.3)",
           "metrics": {k: m.get(k) for k in ("n", "net_r", "expectancy", "expectancy_ci95", "ci_half_width", "win_rate",
                                              "win_rate_wilson95", "profit_factor", "max_dd_r", "p_boot_le0")},
           "reference_D_price_r": d_ref, "reference_T_sealed_net_expectancy": T_REF_EXPECTANCY,
           "classification": classify(m, d_ref["expectancy_ci95"]) if not allow_unvalidated else "DESCRIPTIVO (sin validar)"}
    out.mkdir(parents=True, exist_ok=True)
    (out / "forward.json").write_text(json.dumps(res, indent=2, ensure_ascii=False, default=float), encoding="utf-8")
    acc.to_csv(out / "virtual_trades.csv", index=False)
    fmt = lambda x: "—" if x is None or (isinstance(x, float) and math.isnan(x)) else (  # noqa: E731
        f"[{x[0]:.3f}; {x[1]:.3f}]" if isinstance(x, (list, tuple)) else (f"{x:.3f}" if isinstance(x, float) else str(x)))
    md = ["# Forward SIGNAL_ONLY — comparación con D/T (PROTOCOL.md)\n",
          f"Generado: {res['generated_utc']}. Arranques: {', '.join(segs) or 'ninguno'}. "
          f"Excluidos: {', '.join(excluded) or 'ninguno'}.\n",
          f"Clasificación: **{res['classification']}** (mínimo {MIN_N} operaciones).\n",
          "| métrica | forward | B-D (R a precio) |", "|---|---|---|",
          f"| n | {m.get('n', 0)} | {d_ref['n']} |",
          f"| expectancy | {fmt(m.get('expectancy'))} | {fmt(d_ref['expectancy'])} |",
          f"| IC 95 % | {fmt(m.get('expectancy_ci95'))} | {fmt(d_ref['expectancy_ci95'])} |",
          f"| net R | {fmt(m.get('net_r'))} | |", f"| PF | {fmt(m.get('profit_factor'))} | |",
          f"| win rate | {fmt(m.get('win_rate'))} | |", f"| DD máx (R) | {fmt(m.get('max_dd_r'))} | |",
          f"\nT (sellado, R neta, solo referencia): {T_REF_EXPECTANCY:.3f}. Virtuales SIGNAL_ONLY TP 2R: {len(v)}; "
          f"aceptadas con una posición a la vez: {len(acc)}; censuradas (END): {res['censored_end']}.\n"]
    for k, p in excluded.items():
        md.append(f"- Excluido {k}: {'; '.join(p)}")
    (out / "report.md").write_text("\n".join(md) + "\n", encoding="utf-8")
    return res


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("collect")
    c.add_argument("--common", type=Path, default=COMMON)
    c.add_argument("--dest", type=Path, default=FWD / "runs")
    c.add_argument("--ex5", type=Path, default=FWD_TERMINAL_EX5, help=".ex5 del terminal del forward (D-028)")
    a = sub.add_parser("analyze")
    a.add_argument("--runs", type=Path, default=FWD / "runs")
    a.add_argument("--out", type=Path, default=RESEARCH / "reports" / "FWD")
    a.add_argument("--research", type=Path, default=RESEARCH)
    a.add_argument("--allow-unvalidated", action="store_true", help="solo descriptivo: incluye arranques sin validación OK")
    x = ap.parse_args(argv)
    if x.cmd == "collect":
        r = collect(x.common, x.dest, x.ex5)
    else:
        r = analyze(x.runs, x.out, x.research, x.allow_unvalidated)
        r = {k: r[k] for k in ("segments", "excluded", "metrics", "classification")}
    print(json.dumps(r, indent=1, ensure_ascii=False, default=float))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
