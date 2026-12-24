"""Ejecutor de backtests de Research (D-16 a D-18).

Para una ejecución de research/configs/runs.json:
  1. compila el EA (MetaEditor) y comprueba que MT5 está cerrado;
  2. genera el .ini (UTF-16) con TODOS los inputs fijados (configs/baseline.json + overrides), modelo,
     fechas, depósito y apalancamiento; el tester reutiliza los inputs que no se listan, así que se listan todos;
  3. lanza el tester, copia exportaciones e informe a research/runs/<id>/ (exportaciones fuera de git);
  4. escribe manifest.json: commit, estado del árbol, huella del pre-registro, SHA-256 del .ini, de la
     configuración, del .ex5, de las fuentes MQL5, del histórico y de cada exportación, y las líneas del log
     sobre ticks e histórico;
  5. capa 1: Python/validation/run_all.py -> validation.json;
  6. capa 2: Python/research/report.py analyze -> research/reports/<id>/ (sellado para T).

Controles anti-overfitting:
  - T (kind "T") exige reports/D_CLOSE/d_closed.json y se ejecuta una sola vez (si ya existe, se niega);
    cada apertura queda en research/holdout_log.md;
  - NOV solo después de T; D-SENS solo con B-D ya reportado.

Uso:  python run_backtest.py --run B-D [--keep-heavy]
"""
from __future__ import annotations

import argparse
import csv
import datetime as dt
import json
import shutil
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(ROOT / "Python"))
import mt5  # noqa: E402
from research.schemas import SMALL_FILES  # noqa: E402

RESEARCH = ROOT / "research"
EA_SRC = mt5.DATA / "MQL5" / "Experts" / "SmartMoneyEA" / "SmartMoneyEA.mq5"
EA_EX5 = mt5.DATA / "MQL5" / "Experts" / "SmartMoneyEA" / "SmartMoneyEA.ex5"


def now():
    return dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds")


def git(*args) -> str:
    return subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True).stdout.strip()


def ini_value(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    return str(v)


def resolve_overrides(run: dict) -> dict:
    ov = dict(run.get("overrides", {}))
    for k, v in ov.items():
        if v == "<median_spread_B-D>":                       # S16: spread mediano medido en B-D (no elegido)
            s = json.loads((RESEARCH / "reports" / "B-D" / "summary.json").read_text(encoding="utf-8"))
            ov[k] = int(round(s["costs"]["median_signal_spread_points"]))
    return ov


MIN_FREE_GB_TESTER = 8.0       # memoria física libre antes de lanzar el tester (el agente usa ~0,5–2 GB)
# Señales de un tester que corrió sin memoria o abortó (incidente 2026-12-07: ALTMODEL, S09–S11)
HEALTH_PATTERNS = {"sin memoria": "anomalía del EA: sin memoria", "critical runtime error": "error crítico de ejecución",
                   "virtualalloc failed": "VirtualAlloc falló en el agente", "ontester critical error": "error crítico en OnTester",
                   "out of memory": "sin memoria"}
REQUIRED_EXPORTS = ("entry_meta", "cf_meta", "trades", "signals")
# v0.11.0: inputs nuevos que no están en baseline.json (pre-registrado, no se toca). Se fijan a su valor por
# defecto en el .ini porque el tester reutiliza el último valor de los inputs que no se listan.
EA_V011_DEFAULT_INPUTS = {"InpLotMode": 0, "InpFixedLot": 0.01, "InpMaxRiskPercent": 2.0, "InpShowPanel": False,
                           "InpConfigSource": 1,   # v0.12.0: siempre INPUTS; el panel nunca interviene en Research
                           "InpEnableVisualDiagnostics": False}   # v0.13.0: solo dibujo


def tester_health(out: Path, log_text: str | None = None, export_names=None) -> list[str]:
    """Problemas que invalidan la ejecución del tester (lista vacía = sana). Usa el log completo si se da
    o, al re-validar, tester_log_excerpt.txt, y la lista de exportaciones del manifiesto."""
    probs = []
    if log_text is None:
        ex = out / "tester_log_excerpt.txt"
        log_text = ex.read_text(encoding="utf-8", errors="replace") if ex.exists() else ""
    low = log_text.lower()
    for pat, why in HEALTH_PATTERNS.items():
        n = low.count(pat)
        if n:
            probs.append(f"{why} ({n})")
    if "final balance" not in low:
        probs.append("el log no tiene 'final balance' (tester incompleto)")
    if export_names is None:
        mp = out / "manifest.json"
        export_names = list(json.loads(mp.read_text(encoding="utf-8"))["sha256"]["exports"]) if mp.exists() else []
    for req in REQUIRED_EXPORTS:
        if not any(n.endswith(f"_{req}.csv") for n in export_names):
            probs.append(f"falta la exportación *_{req}.csv")
    if not (out / "tester_report.htm").exists():
        probs.append("falta tester_report.htm")
    return probs


def append_index(run: dict, out: Path, model, created, status: str, summ: dict | None = None):
    summ = summ or {}
    with open(RESEARCH / "runs" / "index.csv", "a", newline="", encoding="utf-8") as f:
        csv.writer(f).writerow([run["id"], run["kind"], model, run["from"], run["end_exclusive"], created, status,
                                summ.get("n", ""), summ.get("expectancy", "") if run["kind"] != "T" else "sellado",
                                mt5.sha256(out / "manifest.json") if (out / "manifest.json").exists() else "", "", ""])


def guard(run: dict, runs: list):
    kind = run["kind"]
    out = RESEARCH / "runs" / run["id"]
    if kind == "T":
        if not (RESEARCH / "reports" / "D_CLOSE" / "d_closed.json").exists():
            raise SystemExit("T bloqueado: D no está cerrado (falta reports/D_CLOSE/d_closed.json)")
        if out.exists():
            raise SystemExit("T ya se ejecutó: el holdout se abre una sola vez")
    if kind == "NOV" and not (RESEARCH / "runs" / "B-T" / "manifest.json").exists():
        raise SystemExit("NOV es diagnóstico posterior a T")
    if kind in ("D-SENS",) and not (RESEARCH / "reports" / "B-D" / "summary.json").exists():
        raise SystemExit("la sensibilidad exige B-D reportado")
    if kind != "T" and (RESEARCH / "reports" / "D_CLOSE" / "d_closed.json").exists() and kind.startswith("D"):
        raise SystemExit("D está cerrado: no se ejecutan más estudios de D")


def run_one(run_id: str, keep_heavy: bool = False, revalidate: bool = False, validate: bool = True) -> dict:
    cfg = json.loads((RESEARCH / "configs" / "baseline.json").read_text(encoding="utf-8"))
    rc = json.loads((RESEARCH / "configs" / "runs.json").read_text(encoding="utf-8"))
    run = next(r for r in rc["runs"] if r["id"] == run_id)
    if revalidate:
        return validate_and_report(run, RESEARCH / "runs" / run_id, keep_heavy)
    guard(run, rc["runs"])
    if mt5.terminal_running():
        raise SystemExit("terminal64 abierto: ciérralo")
    if not mt5.wait_for_memory(MIN_FREE_GB_TESTER):
        raise SystemExit(f"memoria libre {mt5.free_memory_gb():.1f} GB < {MIN_FREE_GB_TESTER} GB: no se lanza el tester "
                         "(¿hay una validación en marcha?)")
    out = RESEARCH / "runs" / run_id
    exp = out / "exports"
    if exp.exists():
        shutil.rmtree(exp)
    exp.mkdir(parents=True)
    if run["kind"] == "T":
        with open(RESEARCH / "holdout_log.md", "a", encoding="utf-8") as f:
            f.write(f"- {now()} — apertura ÚNICA del holdout T ({run['from']} → {run['end_exclusive']} excl.), "
                    f"commit {git('rev-parse', 'HEAD')}\n")
    comp = mt5.compile_mq5(EA_SRC, out / "compile.log")
    if "0 errors" not in comp:
        raise SystemExit(f"compilación: {comp}")
    inputs = dict(cfg["inputs"])
    for k, v in EA_V011_DEFAULT_INPUTS.items():
        inputs.setdefault(k, v)
    inputs.update(resolve_overrides(run))
    inputs["InpExportTag"] = run_id
    tester = dict(cfg["tester"])
    model = cfg["models"][run["model"]]
    report_name = f"SmartMoneyEA_research_{run_id}"
    tester.update({"Model": model, "FromDate": run["from"], "ToDate": run["to"], "Report": report_name,
                   "ReplaceReport": 1, "ShutdownTerminal": 1})
    ini = out / "tester.ini"
    mt5.write_ini(ini, {"Tester": tester, "TesterInputs": {k: ini_value(v) for k, v in inputs.items()}})
    for p in mt5.COMMON.glob(f"{run_id}_*"):
        p.unlink()
    agent, tlog = mt5.LogTail(mt5.AGENT_LOGS), mt5.LogTail(mt5.TESTER_LOGS)
    t0 = time.time()
    mt5.run_terminal(ini)
    secs = round(time.time() - t0, 1)
    logtxt = agent.new_text() + tlog.new_text()
    lines = [ln.split("\t")[-1].strip() for ln in logtxt.splitlines()]
    keep = [ln for ln in lines if any(k in ln.lower() for k in ("tick", "history", "final balance", "error", "critical",
                                                                    "anomal", "smartmoneyea v", "test passed", "leverage",
                                                                    "virtualalloc", "memory"))]
    (out / "tester_log_excerpt.txt").write_text("\n".join(keep[-400:]), encoding="utf-8")
    files = sorted(mt5.COMMON.glob(f"{run_id}_*"))
    if not files:
        raise SystemExit("el tester no produjo exportaciones")
    for p in files:
        shutil.move(str(p), exp / p.name)
    rep = mt5.DATA / f"{report_name}.htm"
    if rep.exists():
        shutil.copy2(rep, out / "tester_report.htm")
    manifest = {
        "run_id": run_id, "kind": run["kind"], "purpose": run["purpose"], "created_utc": now(), "seconds": secs,
        "period": {"from": run["from"], "to_tester": run["to"], "end_exclusive": run["end_exclusive"]},
        "git": {"head": git("rev-parse", "HEAD"), "dirty_files": git("status", "--porcelain").count("\n") + 1 if git("status", "--porcelain") else 0},
        "preregistration": json.loads((RESEARCH / "preregistration_fingerprint.json").read_text(encoding="utf-8"))
        if (RESEARCH / "preregistration_fingerprint.json").exists() else None,
        "tester": dict(tester, model=model, model_name={1: "1 minute OHLC", 4: "every tick based on real ticks"}[model]),
        "inputs": inputs, "reference": run.get("reference"), "compile": comp,
        "sha256": {"tester.ini": mt5.sha256(ini), "baseline.json": mt5.sha256(RESEARCH / "configs" / "baseline.json"),
                   "runs.json": mt5.sha256(RESEARCH / "configs" / "runs.json"), "SmartMoneyEA.ex5": mt5.sha256(EA_EX5),
                   "mql5_sources": {str(p.relative_to(ROOT)).replace("\\", "/"): mt5.sha256(p)
                                    for p in sorted((ROOT / "MQL5").rglob("*.mq*"))},
                   "history": {p.name: mt5.sha256(p) for p in sorted(mt5.HISTORY.glob("*.hcc"))},
                   "ticks": {p.name: p.stat().st_size for p in sorted(mt5.TICKS.glob("*.tkc"))},
                   "exports": {p.name: mt5.sha256(p) for p in sorted(exp.iterdir())}},
        "tick_and_history_log": [ln for ln in keep if "tick" in ln.lower() or "history" in ln.lower()][:60],
    }
    health = tester_health(out, logtxt, manifest["sha256"]["exports"])
    manifest["tester_health"] = {"ok": not health, "problems": health}
    (out / "manifest.json").write_text(json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"{run_id}: tester {secs} s")
    if health:
        print(f"{run_id}: TESTER_INVALID: " + "; ".join(health))
        append_index(run, out, model, manifest["created_utc"], "TESTER_INVALID")
        return {"status": "TESTER_INVALID", "metrics": {}}
    if not validate:
        return {"status": "PENDING", "metrics": {}}
    return validate_and_report(run, out, keep_heavy)


def validate_and_report(run: dict, out: Path, keep_heavy: bool) -> dict:
    """Capa 1 y, si está en OK, capa 2. También sirve para re-validar exportaciones ya generadas."""
    run_id, exp = run["id"], out / "exports"
    manifest = json.loads((out / "manifest.json").read_text(encoding="utf-8"))
    model = manifest["tester"]["model"]
    health = manifest.get("tester_health", {}).get("problems")
    if health is None:                                              # manifiestos anteriores a la comprobación
        health = tester_health(out)
    if health:
        print(f"{run_id}: TESTER_INVALID (no se valida): " + "; ".join(health))
        append_index(run, out, model, manifest["created_utc"], "TESTER_INVALID")
        return {"status": "TESTER_INVALID", "metrics": {}}
    for name, h in manifest["sha256"]["exports"].items():          # las exportaciones no han cambiado
        if (exp / name).exists() and mt5.sha256(exp / name) != h:
            raise SystemExit(f"{name}: hash distinto del manifiesto")
    missing = [n for n in manifest["sha256"]["exports"] if not (exp / n).exists()]
    if missing:
        raise SystemExit(f"faltan {len(missing)} exportaciones del manifiesto (¿ya se borraron las pesadas?): {missing[:3]}")
    # capa 1
    v = subprocess.run([sys.executable, "-X", "utf8", "-I", str(ROOT / "Python" / "validation" / "run_all.py"), str(exp),
                        "--report", str(out / "tester_report.htm"), "--out", str(out / "validation.json"),
                        "--cache", str(RESEARCH / "runs" / "oracle_cache.json")],
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
    print(v.stdout[-2500:], v.stderr[-1500:])
    try:
        status = json.loads((out / "validation.json").read_text(encoding="utf-8"))["status"]
    except (OSError, ValueError, KeyError):
        status = "ERROR"
    if status not in ("OK", "FAIL", "ERROR"):                       # RUNNING: run_all murió a medias
        status = "ERROR"
    summ = {}
    if status == "OK":
        args = [sys.executable, "-X", "utf8", "-m", "research.report", "analyze", str(out), "--out",
                str(RESEARCH / "reports" / run_id), "--label", f"{run_id} — {run['purpose']}", "--research", str(RESEARCH)]
        if run["kind"] == "T":
            args.append("--sealed")
        if run["kind"] == "D-SENS":
            args.append("--no-null")
        r = subprocess.run(args, cwd=ROOT / "Python", capture_output=True, text=True, encoding="utf-8")
        print(r.stdout[-1500:], r.stderr[-3000:])
        sp = RESEARCH / "reports" / run_id / "summary.json"
        if sp.exists():
            summ = json.loads(sp.read_text(encoding="utf-8")).get("metrics", {})
    else:
        print("validation.json NO OK: la capa 2 queda bloqueada para", run_id,
              "(ERROR = infraestructura: repetir la validación)" if status == "ERROR" else "")
    # D-006: las pesadas se borran SOLO tras validar en OK y reportar (antes se borraban también tras un FAIL/ERROR
    # y la ejecución quedaba sin posibilidad de re-validarse). Los hashes siguen en el manifiesto.
    if run["kind"] == "D-SENS" and not keep_heavy and status == "OK" and summ:
        # los nombres llevan el símbolo (<id>_XAUUSD_trades.csv): se compara el sufijo, no "<id>_trades.csv"
        small = tuple(f"_{n}.csv" for n in SMALL_FILES)
        for p in exp.iterdir():
            if p.suffix == ".csv" and not p.name.endswith(small):
                p.unlink()
    append_index(run, out, model, manifest["created_utc"], status, summ)
    print(f"{run_id}: validación {status}")
    return {"status": status, "metrics": summ}


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--run", required=True, nargs="+")
    ap.add_argument("--keep-heavy", action="store_true")
    ap.add_argument("--revalidate", action="store_true", help="repite capa 1 y 2 sin volver a lanzar el tester")
    ap.add_argument("--no-validate", action="store_true", help="solo tester y manifiesto (validar luego con --revalidate)")
    a = ap.parse_args(argv)
    worst = 0
    for rid in a.run:
        st = run_one(rid, a.keep_heavy, a.revalidate, not a.no_validate)["status"]
        # 0 = OK/PENDING; 1 = FAIL (discrepancia); 3 = ERROR/TESTER_INVALID (infraestructura: repetir)
        worst = max(worst, 0 if st in ("OK", "PENDING") else (1 if st == "FAIL" else 3))
    return worst


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
