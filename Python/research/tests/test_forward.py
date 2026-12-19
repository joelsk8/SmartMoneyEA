"""Tests ligeros del análisis del forward SIGNAL_ONLY (research/forward.py), con arranques sintéticos."""
import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

import pandas as pd

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from research import forward as fw  # noqa: E402

ROOT = Path(__file__).resolve().parents[3]
BASE = json.loads((ROOT / "research" / "configs" / "baseline.json").read_text(encoding="utf-8"))["inputs"]
SH_COLS = ["setup_id", "signal_time", "signal_status", "exec_status", "tp_mode", "plan_status", "open_time", "exit_time",
           "exit_reason", "r", "duration_seconds"]


def meta_rows(**over):
    m = {"ea_version": "0.10.0", "trading": "0", "tester": "0", "account_trade_mode": "0", "htf_mode": "0", "sl_buffer_points": "0",
         "max_sl_points": "0", "tp_mode": "0", "tp_rr": "2", "liq_min_rr": "1", "risk_percent": "1",
         "max_delay_seconds": "60", "magic": "20261205", "InpSwingStrengthH4": "2", "InpLiqK_H1": "0.10000000000000001",
         "InpEnableTrading": "0"}
    m.update(over)
    return m


def make_segment(root: Path, name: str, shadow: list, meta=None, trades=0, validation="OK"):
    exp = root / name / "exports"
    exp.mkdir(parents=True)
    pre = f"{name}_XAUUSD"
    if meta is not False:
        pd.DataFrame(list((meta or meta_rows()).items()), columns=["key", "value"]).to_csv(exp / f"{pre}_entry_meta.csv", index=False)
    rows = []
    for sid, o, x, reason, r, mode, ex in shadow:
        rows.append([sid, o, "TRIGGERED", ex, mode, "OPENED", o, x, reason, r, x - o])
    pd.DataFrame(rows, columns=SH_COLS).to_csv(exp / f"{pre}_shadow.csv", index=False)
    pd.DataFrame([[1]] * trades, columns=["setup_id"]).to_csv(exp / f"{pre}_trades.csv", index=False)
    if validation:
        (root / name / "validation.json").write_text(json.dumps({"status": validation}), encoding="utf-8")
    return root / name


class OnePosition(unittest.TestCase):
    def frame(self, rows):
        return pd.DataFrame(rows, columns=["segment", "setup_id", "open_time", "exit_time", "exit_reason", "r"])

    def test_overlap_discarded(self):
        v = self.frame([("A", 1, 100, 500, "SL", -1.0), ("A", 2, 200, 300, "TP", 2.0), ("A", 3, 500, 900, "TP", 2.0)])
        acc = fw.one_position(v)
        self.assertEqual(acc["setup_id"].tolist(), [1, 3])   # 2 abre con 1 abierta; 3 abre justo al cerrar 1 (como D)

    def test_end_blocks_and_order_by_open(self):
        v = self.frame([("B", 9, 1000, 1100, "TP", 2.0), ("A", 5, 10, 1050, "END", 0.3)])
        self.assertEqual(fw.one_position(v)["setup_id"].tolist(), [5])

    def test_across_segments(self):
        v = self.frame([("A", 1, 100, 200, "SL", -1.0), ("B", 1, 150, 400, "TP", 2.0), ("B", 2, 250, 300, "SL", -1.0)])
        self.assertEqual(fw.one_position(v)["setup_id"].tolist(), [1, 2])


class Classify(unittest.TestCase):
    def m(self, n, e, lo, hi):
        return {"n": n, "expectancy": e, "expectancy_ci95": [lo, hi]}

    def test_rules(self):
        self.assertEqual(fw.classify(self.m(34, 0.2, 0.1, 0.3)), "INSUFICIENTE")
        self.assertEqual(fw.classify(self.m(35, 0.2, -0.3, 0.7)), "CONFIRMA")
        self.assertEqual(fw.classify(self.m(35, -0.4, -0.8, -0.01)), "CONTRADICE")
        self.assertEqual(fw.classify(self.m(40, 0.5, 0.1, 0.9)), "NO_CONCLUYENTE")   # fuera del IC de D
        self.assertEqual(fw.classify(self.m(40, -0.1, -0.5, 0.3)), "NO_CONCLUYENTE")


class Segments(unittest.TestCase):
    def setUp(self):
        self.d = Path(tempfile.mkdtemp())

    def tearDown(self):
        shutil.rmtree(self.d, ignore_errors=True)

    def test_valid_segment(self):
        s = make_segment(self.d, "FWD_20261214_0101", [(1, 100, 200, "TP", 2.0, "FIXED_RR", "SIGNAL_ONLY")])
        self.assertEqual(fw.segment_problems(s, BASE), [])

    def test_safety_checks(self):
        s = make_segment(self.d, "FWD_20261214_0101", [], meta=meta_rows(trading="1", account_trade_mode="2", tp_rr="2.5"),
                         trades=1, validation="FAIL")
        p = " | ".join(fw.segment_problems(s, BASE))
        for word in ("trading=1", "account_trade_mode=2", "tp_rr=2.5", "operaciones reales", "validación capa 1 FAIL"):
            self.assertIn(word, p)

    def test_not_closed(self):
        s = make_segment(self.d, "FWD_20261214_0101", [], meta=False)
        self.assertIn("no cerrado", fw.segment_problems(s, BASE)[0])

    def test_load_virtuals_filters(self):
        s = make_segment(self.d, "FWD_20261214_0101", [
            (1, 100, 200, "TP", 2.0, "FIXED_RR", "SIGNAL_ONLY"),
            (1, 100, 300, "TP", 3.1, "NEXT_LIQUIDITY", "SIGNAL_ONLY"),
            (2, 400, 500, "SL", -1.0, "FIXED_RR", "STALE")])
        v = fw.load_virtuals(s)
        self.assertEqual(v["key"].tolist(), ["FWD_20261214_0101#1"])


class AnalyzeAndCollect(unittest.TestCase):
    def setUp(self):
        self.d = Path(tempfile.mkdtemp())

    def tearDown(self):
        shutil.rmtree(self.d, ignore_errors=True)

    def test_analyze_end_to_end(self):
        runs = self.d / "runs"
        make_segment(runs, "FWD_20261214_0101", [(1, 100, 200, "TP", 2.0, "FIXED_RR", "SIGNAL_ONLY"),
                                                 (2, 150, 250, "SL", -1.0, "FIXED_RR", "SIGNAL_ONLY")])
        make_segment(runs, "FWD_20261221_0101", [(1, 1000, 1100, "SL", -1.0, "FIXED_RR", "SIGNAL_ONLY")])
        make_segment(runs, "FWD_20261228_0101", [(1, 2000, 2100, "TP", 2.0, "FIXED_RR", "SIGNAL_ONLY")], validation="FAIL")
        res = fw.analyze(runs, self.d / "out", fw.RESEARCH)
        self.assertEqual(res["segments"], ["FWD_20261214_0101", "FWD_20261221_0101"])
        self.assertIn("FWD_20261228_0101", res["excluded"])
        self.assertEqual(res["metrics"]["n"], 2)                 # setup 2 del primer arranque descartado (§14.3)
        self.assertAlmostEqual(res["metrics"]["expectancy"], 0.5)
        self.assertEqual(res["classification"], "INSUFICIENTE")
        self.assertTrue((self.d / "out" / "report.md").exists())

    def test_d_reference_frozen(self):
        ref = fw.d_reference(fw.RESEARCH)
        self.assertEqual(ref["n"], 281)
        self.assertAlmostEqual(ref["expectancy"], fw.D_REF["expectancy"], places=6)

    def test_collect(self):
        common = self.d / "common"
        common.mkdir()
        (common / "FWD_20261214_0101_XAUUSD_shadow.csv").write_text("a", encoding="utf-8")
        (common / "FWD_20261214_0101_XAUUSD_entry_meta.csv").write_text("b", encoding="utf-8")
        (common / "B-D_XAUUSD_shadow.csv").write_text("x", encoding="utf-8")     # no es forward: se ignora
        ex5 = self.d / "SmartMoneyEA.ex5"
        ex5.write_bytes(b"binario congelado")
        frozen = fw.sha256(ex5)
        r = fw.collect(common, self.d / "runs", ex5, frozen)
        self.assertEqual(r, {"FWD_20261214_0101": {"files": 2, "closed": True}})
        self.assertTrue((common / "FWD_20261214_0101_XAUUSD_shadow.csv").exists())   # nunca borra los originales
        (common / "FWD_20261214_0101_XAUUSD_shadow.csv").write_text("cambiado", encoding="utf-8")
        info = json.loads((self.d / "runs" / "FWD_20261214_0101" / "collect.json").read_text(encoding="utf-8"))
        self.assertEqual(info["ex5_sha256"], frozen)
        with self.assertRaises(SystemExit):                       # arranque cerrado no puede cambiar
            fw.collect(common, self.d / "runs", ex5, frozen)

    def test_collect_refuses_other_binary(self):
        """D-028: un .ex5 distinto del congelado (p. ej. v0.11.0) o ausente impide recolectar."""
        common = self.d / "common2"
        common.mkdir()
        (common / "FWD_20261214_0101_XAUUSD_shadow.csv").write_text("a", encoding="utf-8")
        ex5 = self.d / "otro.ex5"
        ex5.write_bytes(b"v0.11.0")
        with self.assertRaises(SystemExit):
            fw.collect(common, self.d / "runs2", ex5)
        with self.assertRaises(SystemExit):
            fw.collect(common, self.d / "runs2", self.d / "no_existe.ex5")
        self.assertFalse((self.d / "runs2").exists())
        self.assertEqual(fw.FROZEN_EX5_SHA256, "d32f5c1029712fea65686494462d2186daea1a8d851a727609938d3d411c2c1c")

    def test_other_ea_version_excluded(self):
        seg = make_segment(self.d / "runs3", "FWD_20261214_0101", [], meta=meta_rows(ea_version="0.11.0"))
        probs = fw.segment_problems(seg, BASE)
        self.assertTrue(any("ea_version" in p for p in probs))


if __name__ == "__main__":
    unittest.main()
