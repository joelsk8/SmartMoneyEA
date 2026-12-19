"""Ejecuciones de INGENIERÍA (v0.11.0): equivalencia con el baseline y pruebas de cuentas pequeñas.

No son ejecuciones de Research: no usan runs.json (pre-registrado), no generan reportes de R ni entran en D/T/Forward.
Cada una lanza el tester con los inputs de configs/baseline.json + los inputs nuevos de v0.11.0 en su valor por
defecto + los --set indicados, y guarda en research/runs_eng/<id>/:
  manifest.json  (commit, .ini, .ex5, fuentes, inputs, hashes de las exportaciones; exportaciones fuera de git)
  validation.json (capa 1, Python/validation/run_all.py) con --validate
  equivalence.json con --compare <carpeta de exportaciones de referencia>

Equivalencia: cada exportación de la referencia debe existir con el mismo contenido. Se admiten SOLO:
  - el prefijo del nombre (etiqueta de exportación);
  - en los *_meta.csv: ea_version y export_tag, y las claves nuevas de v0.11.0;
  - en _signals.csv: las columnas añadidas al final por v0.11.0 (lot_mode, risk_real_money, risk_real_pct).

Uso:
  python run_engineering.py --id EQ-D --from 2021.10.01 --to 2026.01.01 --compare ../../research/runs/B-D/exports
  python run_engineering.py --id SA-100 --from 2025.01.01 --to 2025.07.01 --deposit 100 --validate
  python run_engineering.py --id FX-100 ... --deposit 100 --set InpLotMode=1 --set InpMaxRiskPercent=2 --validate
"""
from __future__ import annotations

import argparse
import csv
import datetime as dt
import hashlib
import json
import shutil
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
import mt5  # noqa: E402
from run_backtest import EA_V011_DEFAULT_INPUTS, EA_EX5, EA_SRC, ini_value  # noqa: E402

RESEARCH = ROOT / "research"
OUT = RESEARCH / "runs_eng"
META_ALLOWED = {"ea_version", "export_tag"}
V011_META_KEYS = {"lot_mode", "fixed_lot", "max_risk_percent", "exec_RISK_ABOVE_MAX", "exec_PAUSED",
                  "InpLotMode", "InpFixedLot", "InpMaxRiskPercent", "InpShowPanel"}
V011_SIGNAL_COLUMNS = ["lot_mode", "risk_real_money", "risk_real_pct"]


def now() -> str:
    return dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds")


def git(*args) -> str:
    return subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True).stdout.strip()


def parse_value(v: str):
    if v.lower() in ("true", "false"):
        return v.lower() == "true"
    try:
        return int(v)
    except ValueError:
        try:
            return float(v)
        except ValueError:
            return v


def run(run_id: str, date_from: str, date_to: str, deposit: float, overrides: dict, compile_first: bool,
        expert: str | None = None) -> Path:
    cfg = json.loads((RESEARCH / "configs" / "baseline.json").read_text(encoding="utf-8"))
    if mt5.terminal_running():
        raise SystemExit("terminal64 abierto: ciérralo")
    out = OUT / run_id
    exp = out / "exports"
    if exp.exists():
        shutil.rmtree(exp)
    exp.mkdir(parents=True)
    comp = mt5.compile_mq5(EA_SRC, out / "compile.log") if compile_first else "(sin compilar: .ex5 actual)"
    if compile_first and "0 errors" not in comp:
        raise SystemExit(f"compilación: {comp}")
    inputs = dict(cfg["inputs"])
    for k, v in EA_V011_DEFAULT_INPUTS.items():
        inputs.setdefault(k, v)
    inputs.update(overrides)
    inputs["InpExportTag"] = run_id
    tester = dict(cfg["tester"])
    if expert:                                   # p. ej. la copia del binario v0.10.0 congelado (referencia)
        tester["Expert"] = expert
    ex5 = mt5.DATA / "MQL5" / "Experts" / tester["Expert"]
    report_name = f"SmartMoneyEA_eng_{run_id}"
    tester.update({"Model": cfg["models"]["baseline"], "FromDate": date_from, "ToDate": date_to, "Deposit": deposit,
                   "Report": report_name, "ReplaceReport": 1, "ShutdownTerminal": 1})
    ini = out / "tester.ini"
    mt5.write_ini(ini, {"Tester": tester, "TesterInputs": {k: ini_value(v) for k, v in inputs.items()}})
    for p in mt5.COMMON.glob(f"{run_id}_*"):
        p.unlink()
    agent = mt5.LogTail(mt5.AGENT_LOGS)
    t0 = time.time()
    mt5.run_terminal(ini)
    secs = round(time.time() - t0, 1)
    log = [ln.split("\t")[-1].strip() for ln in agent.new_text().splitlines()]
    files = sorted(mt5.COMMON.glob(f"{run_id}_*"))
    if not files:
        raise SystemExit("el tester no produjo exportaciones")
    for p in files:
        shutil.move(str(p), exp / p.name)
    rep = mt5.DATA / f"{report_name}.htm"
    if rep.exists():
        shutil.copy2(rep, out / "tester_report.htm")
    problems = [ln for ln in log if any(k in ln.lower() for k in ("critical", "sin memoria", "out of memory", "virtualalloc"))]
    manifest = {"run_id": run_id, "kind": "engineering (v0.11.0)", "created_utc": now(), "seconds": secs,
                "period": {"from": date_from, "to": date_to}, "deposit": deposit, "overrides": overrides,
                "git": {"head": git("rev-parse", "HEAD"), "dirty": bool(git("status", "--porcelain"))},
                "compile": comp, "inputs": inputs,
                "final_balance": [ln for ln in log if "final balance" in ln.lower()][-1:],
                "tester_problems": problems,
                "sha256": {"tester.ini": mt5.sha256(ini), "SmartMoneyEA.ex5": mt5.sha256(ex5), "expert": tester["Expert"],
                           "mql5_sources": {str(p.relative_to(ROOT)).replace("\\", "/"): mt5.sha256(p)
                                            for p in sorted((ROOT / "MQL5").rglob("*.mq*"))},
                           "exports": {p.name: mt5.sha256(p) for p in sorted(exp.iterdir())}}}
    (out / "manifest.json").write_text(json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"{run_id}: tester {secs} s, {len(files)} exportaciones{' | PROBLEMAS: ' + '; '.join(problems) if problems else ''}")
    return out


def prefix_of(folder: Path) -> str:
    metas = list(folder.glob("*_entry_meta.csv"))
    if len(metas) != 1:
        raise SystemExit(f"{folder}: se esperaba un _entry_meta.csv")
    return metas[0].name[: -len("_XAUUSD_entry_meta.csv")] if "_XAUUSD_" in metas[0].name else metas[0].name.split("_")[0]


def file_hash(p: Path) -> str:
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def compare_kv(ref: Path, new: Path) -> list[str]:
    def kv(p):
        with open(p, newline="", encoding="latin-1") as f:
            return {r["key"]: r["value"] for r in csv.DictReader(f)}
    a, b = kv(ref), kv(new)
    errs = [f"{k}: {a[k]} -> {b.get(k, '<falta>')}" for k in a if k not in META_ALLOWED and a[k] != b.get(k)]
    extra = [k for k in b if k not in a and k not in V011_META_KEYS]
    errs += [f"clave nueva no prevista: {k}" for k in extra]
    return errs


def compare_signals(ref: Path, new: Path) -> list[str]:
    with open(ref, newline="", encoding="latin-1") as fa, open(new, newline="", encoding="latin-1") as fb:
        ra, rb = csv.reader(fa), csv.reader(fb)
        ha, hb = next(ra), next(rb)
        if hb != ha + V011_SIGNAL_COLUMNS:
            return [f"cabecera distinta: {hb[len(ha):]} añadidas / esperado {V011_SIGNAL_COLUMNS}"]
        errs, n = [], 0
        for n, (x, y) in enumerate(zip(ra, rb), 1):
            if y[: len(ha)] != x:
                errs.append(f"fila {n} distinta")
                if len(errs) > 20:
                    break
        na, nb = sum(1 for _ in ra), sum(1 for _ in rb)
        if na or nb:
            errs.append(f"número de filas distinto (sobran {na} en la referencia, {nb} en la nueva)")
        return errs


def compare(ref_dir: Path, new_dir: Path) -> dict:
    pa, pb = prefix_of(ref_dir), prefix_of(new_dir)
    res = {"reference": str(ref_dir), "reference_prefix": pa, "new": str(new_dir), "new_prefix": pb, "files": {}}
    ref_files = sorted(p for p in ref_dir.iterdir() if p.name.startswith(pa + "_"))
    new_names = {p.name[len(pb):] for p in new_dir.iterdir() if p.name.startswith(pb + "_")}
    for p in ref_files:
        suffix = p.name[len(pa):]
        q = new_dir / (pb + suffix)
        if not q.exists():
            res["files"][suffix] = ["falta en la nueva"]
            continue
        if suffix.endswith("_signals.csv"):
            errs = compare_signals(p, q)
        elif suffix.endswith("meta.csv"):
            errs = compare_kv(p, q)
        else:
            errs = [] if file_hash(p) == file_hash(q) else ["contenido distinto"]
        res["files"][suffix] = errs or "IDENTICO"
    for s in sorted(new_names - {p.name[len(pa):] for p in ref_files}):
        res["files"][s] = ["archivo nuevo no previsto"]
    res["status"] = "EQUIVALENT" if all(v == "IDENTICO" for v in res["files"].values()) else "DIFFERENT"
    return res


def validate(out: Path) -> str:
    rep = out / "tester_report.htm"
    cmd = [sys.executable, "-I", str(ROOT / "Python" / "validation" / "run_all.py"), str(out / "exports"),
           "--out", str(out / "validation.json")] + (["--report", str(rep)] if rep.exists() else [])
    subprocess.run(cmd, cwd=ROOT / "Python" / "validation")
    v = json.loads((out / "validation.json").read_text(encoding="utf-8"))
    return v.get("status", "?")


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--id", required=True)
    ap.add_argument("--from", dest="date_from")
    ap.add_argument("--to", dest="date_to")
    ap.add_argument("--deposit", type=float, default=10000)
    ap.add_argument("--set", action="append", default=[], help="Input=valor")
    ap.add_argument("--compile", action="store_true", help="compila el EA antes del tester")
    ap.add_argument("--expert", default=None, help="experto del tester relativo a MQL5\\Experts (por defecto el de baseline.json)")
    ap.add_argument("--no-run", action="store_true", help="solo compara/valida una ejecución existente")
    ap.add_argument("--compare", type=Path, default=None, help="carpeta de exportaciones de referencia")
    ap.add_argument("--validate", action="store_true", help="capa 1 (run_all.py) sobre las exportaciones")
    a = ap.parse_args(argv)
    overrides = {k: parse_value(v) for k, v in (s.split("=", 1) for s in a.set)}
    out = OUT / a.id
    if not a.no_run:
        if not (a.date_from and a.date_to):
            raise SystemExit("--from y --to son obligatorios")
        out = run(a.id, a.date_from, a.date_to, a.deposit, overrides, a.compile, a.expert)
    if a.compare:
        res = compare(a.compare.resolve(), out / "exports")
        res["created_utc"] = now()
        (out / "equivalence.json").write_text(json.dumps(res, indent=2, ensure_ascii=False), encoding="utf-8")
        bad = {k: v for k, v in res["files"].items() if v != "IDENTICO"}
        print(f"{a.id}: equivalencia {res['status']} ({len(res['files'])} archivos)" + (f" | {bad}" if bad else ""))
    if a.validate:
        print(f"{a.id}: validación capa 1 {validate(out)}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
