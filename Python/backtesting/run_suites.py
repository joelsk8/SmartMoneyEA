"""Regresión completa de las 12 suites MQL5 (MQL5/Tests): compila y ejecuta cada script en el terminal.

Uso:  python run_suites.py [--out regression.json] [--only TestX ...]
Cada suite imprime líneas "<Suite> <bloque>: N OK, M FAIL". La regresión pasa si compila sin errores
y todas las líneas tienen 0 FAIL.
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import re
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import mt5  # noqa: E402

SUITES = ["TestMarketStructure", "TestStructureRules", "TestLiquidityRules", "TestSweepRules", "TestChochRules",
          "TestDisplacementRules", "TestFvgRules", "TestConfirmationRules", "TestEntryRules", "TestRiskSizing",
          "TestConfigPanel", "TestVisualDiagnostics"]


def run_suite(name: str, tmp: Path) -> dict:
    src = mt5.DATA / "MQL5" / "Scripts" / "SmartMoneyEA" / f"{name}.mq5"
    res = {"suite": name, "compile": mt5.compile_mq5(src, tmp / f"compile_{name}.log")}
    if "0 errors" not in res["compile"]:
        res["ok"] = False
        return res
    ini = tmp / f"run_{name}.ini"
    ini.write_text(f"[StartUp]\r\nScript=SmartMoneyEA\\{name}\r\nSymbol=XAUUSD\r\nPeriod=M1\r\nShutdownTerminal=1\r\n",
                   encoding="ascii")
    tail = mt5.LogTail(mt5.TERMINAL_LOGS)
    mt5.run_terminal(ini, timeout=1800)
    lines = [ln.split("\t")[-1].strip() for ln in tail.new_text().splitlines() if name in ln]
    blocks = []
    for ln in lines:
        m = re.search(rf"{name}(\s+.*?)?:\s*(\d+)\s+OK,\s*(\d+)\s+FAIL", ln)
        if m:
            blocks.append({"block": (m.group(1) or "total").strip(), "ok": int(m.group(2)), "fail": int(m.group(3))})
    res["blocks"] = blocks
    res["ok"] = bool(blocks) and all(b["fail"] == 0 for b in blocks)
    return res


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=Path, default=None)
    ap.add_argument("--only", nargs="+", choices=SUITES, default=SUITES, help="solo estas suites")
    a = ap.parse_args(argv)
    if mt5.terminal_running():
        print("terminal64 abierto: ciérralo antes de la regresión")
        return 2
    tmp = Path(tempfile.mkdtemp(prefix="sma_suites_"))
    results = []
    for s in a.only:
        r = run_suite(s, tmp)
        results.append(r)
        tot = sum(b["ok"] for b in r.get("blocks", [])), sum(b["fail"] for b in r.get("blocks", []))
        print(f"{s:24s} {'OK' if r['ok'] else 'FALLO'}  {r['compile']}  {tot[0]} OK / {tot[1]} FAIL")
    ok = all(r["ok"] for r in results)
    out = {"created_utc": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"), "status": "OK" if ok else "FAIL",
           "suites": results}
    if a.out:
        a.out.write_text(json.dumps(out, indent=2, ensure_ascii=False), encoding="utf-8")
    print("REGRESIÓN:", out["status"])
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
