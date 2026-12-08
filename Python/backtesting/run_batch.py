"""Lote de ejecuciones, TODO EN SERIE: tester -> validación + reporte -> siguiente ejecución.

Nunca hay dos procesos pesados a la vez. Una validación de D usa decenas de GB, y en paralelo con otra
validación o con el tester agotó la memoria el 2026-12-07: el EA perdió datos ("sin memoria"), los
oráculos murieron con MemoryError y un run_backtest quedó colgado. Ver research/decisions.md D-012/D-013.

El lote se detiene en el primer fallo (guardia, tester inválido, validación FAIL o ERROR) para no
encadenar ejecuciones contaminadas; --keep-going solo sigue tras un FAIL de validación (discrepancia real).

Uso:  python run_batch.py --runs S01-SS1 S02-SS3 ... [--keep-going]
"""
from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
RUNS = ROOT / "research" / "runs"
sys.path.insert(0, str(HERE))
import mt5  # noqa: E402


def memory_ok(min_gb: float, what: str) -> bool:
    if mt5.wait_for_memory(min_gb):
        return True
    print(f"ERROR de infraestructura: memoria libre {mt5.free_memory_gb():.1f} GB < {min_gb} GB antes de {what}; "
          "el lote se detiene", flush=True)
    return False


def step(args: list, log: Path | None = None) -> int:
    cmd = [sys.executable, "-X", "utf8", str(HERE / "run_backtest.py"), *args]
    if log is None:
        r = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
        out = (r.stdout.strip().splitlines() or [r.stderr.strip()[-500:]])[-1]
        print(out, flush=True)
        if r.returncode != 0 and r.stderr.strip():
            print(r.stderr[-1500:], flush=True)
        return r.returncode
    with open(log, "w", encoding="utf-8") as f:
        r = subprocess.run(cmd, stdout=f, stderr=subprocess.STDOUT)
    tail = log.read_text(encoding="utf-8", errors="replace").strip().splitlines()
    print(tail[-1] if tail else "?", flush=True)
    return r.returncode


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--runs", nargs="+", required=True)
    ap.add_argument("--keep-going", action="store_true", help="seguir tras un FAIL de validación (nunca tras ERROR)")
    ap.add_argument("--min-free-gb", type=float, default=20.0,
                    help="memoria física libre exigida antes de cada tester y de cada validación (defecto 20 GB)")
    a = ap.parse_args(argv)
    worst = 0
    for rid in a.runs:
        if not memory_ok(a.min_free_gb, f"el tester de {rid}"):
            return 3
        rc = step(["--run", rid, "--no-validate"])
        if rc != 0:
            print(f"{rid}: tester no válido o rechazado (código {rc}); el lote se detiene", flush=True)
            return rc or 1
        if not memory_ok(a.min_free_gb, f"la validación de {rid}"):
            return 3
        rc = step(["--run", rid, "--revalidate"], RUNS / rid / "revalidate.out")
        vj = RUNS / rid / "validation.json"
        status = json.loads(vj.read_text(encoding="utf-8")).get("status", "?") if vj.exists() else "?"
        print(f"{rid}: validación {status}", flush=True)
        worst = max(worst, rc)
        if rc != 0 and not (a.keep_going and status == "FAIL"):
            print(f"{rid}: el lote se detiene (validación {status}, código {rc})", flush=True)
            return rc
    return worst


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
