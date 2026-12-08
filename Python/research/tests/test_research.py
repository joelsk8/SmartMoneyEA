"""Tests de la capa 2 (sin dependencias fuera de numpy/pandas/matplotlib).

    cd Python && python -m unittest discover -s research/tests -v

Casos calculados a mano, bootstrap determinista, compuerta, sellado, uniones y veredicto.
SMA_REF_EXPORT (opcional): carpeta con una exportación validada para los tests de integración.
"""
import json
import math
import os
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

from research import metrics as M  # noqa: E402
from research import null_model, robustness, sensitivity  # noqa: E402
from research.dataset import GateError, Run, session_of, to_utc, us_dst  # noqa: E402
from research.verdict import verdict  # noqa: E402

REF = os.environ.get("SMA_REF_EXPORT")


class Metrics(unittest.TestCase):
    def test_hand_case(self):
        r = [-1, 2, -1, 2, -1]
        s = M.summary(r, boot=False)
        self.assertEqual(s["n"], 5)
        self.assertAlmostEqual(s["net_r"], 1.0)
        self.assertAlmostEqual(s["expectancy"], 0.2)
        self.assertAlmostEqual(s["win_rate"], 0.4)
        self.assertAlmostEqual(s["profit_factor"], 4 / 3)
        self.assertAlmostEqual(s["payoff"], 2.0)
        self.assertAlmostEqual(s["breakeven_win_rate"], 1 / 3)
        self.assertAlmostEqual(s["max_dd_r"], 1.0)
        self.assertEqual((s["max_win_streak"], s["max_loss_streak"]), (1, 1))
        self.assertAlmostEqual(s["t_stat"], 0.2 / (np.std(r, ddof=1) / math.sqrt(5)))

    def test_drawdown_and_streaks(self):
        self.assertEqual(M.drawdown([1, -1, -1, -1, 2])[0], 3.0)
        self.assertEqual(M.drawdown([-1, -1])[0], 2.0)            # desde 0
        self.assertEqual(M.streaks([1, 1, -1, -1, -1, 1]), (2, 3))
        self.assertAlmostEqual(M.drawdown_pct([100, 110, 99, 120]), 10.0)

    def test_wilson(self):
        lo, hi = M.wilson(5, 10)
        self.assertAlmostEqual(lo, 0.2366, places=3)
        self.assertAlmostEqual(hi, 0.7634, places=3)

    def test_bootstrap_deterministic(self):
        r = np.array([-1, 2, -1, -1, 2, 2, -1, 0.5])
        a, _ = M.bootstrap(r)
        b, _ = M.bootstrap(r)
        self.assertTrue(np.array_equal(a, b))
        lo, hi = M.ci(a)
        self.assertLess(lo, r.mean())
        self.assertGreater(hi, r.mean())
        self.assertLess(M.p_bootstrap_le0(np.full(50, 1.0) + np.linspace(-0.1, 0.1, 50)), 0.01)

    def test_bh(self):
        q = M.benjamini_hochberg([0.01, 0.04, 0.03, np.nan])
        self.assertAlmostEqual(q[0], 0.03)
        self.assertAlmostEqual(q[1], 0.04)
        self.assertTrue(np.isnan(q[3]))


class Context(unittest.TestCase):
    def test_sessions(self):
        self.assertEqual([session_of(h) for h in (23, 3, 7, 12, 16, 21)], ["ASIA", "ASIA", "LONDON", "LDN_NY", "NY", "NY"])

    def test_dst_offset(self):
        import datetime as dt
        self.assertTrue(us_dst(dt.date(2025, 7, 1)))
        self.assertFalse(us_dst(dt.date(2025, 12, 1)))
        winter = int(dt.datetime(2025, 1, 15, 10, tzinfo=dt.timezone.utc).timestamp())
        summer = int(dt.datetime(2025, 7, 15, 10, tzinfo=dt.timezone.utc).timestamp())
        self.assertEqual(int(to_utc([winter])[0]), winter - 7200)
        self.assertEqual(int(to_utc([summer])[0]), summer - 10800)


class Robustness(unittest.TestCase):
    def test_trim_and_permutation(self):
        r = np.array([-1.0] * 10 + [2.0] * 10)
        t = robustness.trim(r)
        self.assertEqual(t["k"], 2)
        self.assertAlmostEqual(t["expectancy_without_best"], (-10 + 16) / 18)
        p = robustness.permutation(r, n_perm=200)
        self.assertGreaterEqual(p["dd_r_p95"], p["dd_r_p50"])

    def test_sensitivity_sign(self):
        ref = {"B": {"n": 50, "expectancy": 0.2, "expectancy_ci95": (-0.1, 0.5)}}
        rows = [{"variant": "v1", "reference": "B", "summary": {"n": 40, "expectancy": -0.1, "expectancy_ci95": (-0.4, 0.2)}}]
        tab = sensitivity.stability(ref, rows)
        self.assertTrue(bool(tab["sign_change"].iloc[0]))
        self.assertFalse(sensitivity.neighbours_keep_sign(tab))


class NullModel(unittest.TestCase):
    def test_simulate_known_path(self):
        # Bid sube 1 punto por vela; spread 0. BUY con SL 5 y TP 10 desde la vela 0: gana TP.
        n = 50
        op = np.arange(n, dtype=np.int64) * 1
        hi, lo, cl, sp = op + 1, op, op + 1, np.zeros(n, dtype=np.int64)
        r, c = null_model._simulate(lo, hi, sp, op, [0], +1, 5.0, 10.0, cl)
        self.assertEqual(r[0], 2.0)
        r, c = null_model._simulate(lo, hi, sp, op, [0], -1, 5.0, 10.0, cl)   # SELL pierde
        self.assertEqual(r[0], -1.0)
        r, c = null_model._simulate(lo, hi, sp, op, [45], +1, 50.0, 100.0, cl)  # sin toque: censurada
        self.assertTrue(c[0])

    def test_same_bar_sl_first(self):
        op = np.array([100, 100], dtype=np.int64)
        hi, lo = np.array([120, 120]), np.array([80, 80])
        r, _ = null_model._simulate(lo, hi, np.zeros(2, np.int64), op, [0], +1, 10.0, 10.0, op)
        self.assertEqual(r[0], -1.0)


class Verdict(unittest.TestCase):
    base = dict(p_null=0.01, stress_2x=0.1, without_best=0.1, month_share=0.2,
                halves={"first": {"expectancy": 0.1}, "second": {"expectancy": 0.2}}, t_check=True, sens_keep=True)

    def v(self, **s):
        d = {"n": 100, "expectancy": 0.3, "expectancy_ci95": (0.1, 0.5), "ci_half_width": 0.2}
        d.update(s)
        return d

    def test_order(self):
        self.assertEqual(verdict(self.v(n=20), **self.base)["category"], "INSUFICIENTE")
        self.assertEqual(verdict(self.v(ci_half_width=0.6), **self.base)["category"], "INSUFICIENTE")
        self.assertEqual(verdict(self.v(expectancy=-0.4, expectancy_ci95=(-0.6, -0.1)), **self.base)["category"],
                         "CLARAMENTE_NEGATIVO")
        self.assertEqual(verdict(self.v(), **self.base)["category"], "ROBUSTO")
        self.assertEqual(verdict(self.v(), **dict(self.base, t_check=None))["category"], "PROMETEDOR")
        weak = verdict(self.v(expectancy=0.1, expectancy_ci95=(-0.1, 0.3)), **dict(self.base, p_null=0.2))
        self.assertEqual(weak["category"], "DEBIL")
        neg = verdict(self.v(expectancy=-0.05, expectancy_ci95=(-0.3, 0.2)), **dict(self.base, p_null=0.6))
        self.assertEqual((neg["category"], neg["note"] != ""), ("DEBIL", True))


@unittest.skipUnless(REF and Path(REF).is_dir(), "SMA_REF_EXPORT no definido")
class Integration(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        shutil.copytree(REF, self.tmp / "run" / "exports")

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def test_gate_refuses_without_ok(self):
        d = self.tmp / "run"
        (d / "exports" / "validation.json").unlink(missing_ok=True)
        with self.assertRaises(GateError):
            Run(d)
        (d / "validation.json").write_text(json.dumps({"status": "FAIL"}), encoding="utf-8")
        with self.assertRaises(GateError):
            Run(d)

    def test_joins_and_sealed(self):
        from research import report
        d = self.tmp / "run"
        (d / "validation.json").write_text(json.dumps({"status": "OK"}), encoding="utf-8")
        run = Run(d)
        t = run.trades()
        sig = run.load("signals")
        self.assertEqual(len(t), len(set(t["setup_id"])))
        for _, row in t.iterrows():
            s = sig[sig["setup_id"] == row["setup_id"]].iloc[0]
            self.assertEqual(s["exec_status"], "OPENED")
            self.assertEqual(row["sweep_timeframe"], s["sweep_timeframe"])
        res = report.analyze(d, self.tmp / "rep", sealed=True)
        self.assertTrue(res["sealed"])
        self.assertEqual(sorted(p.name for p in (self.tmp / "rep").iterdir()), ["report.md", "summary.json"])
        self.assertNotIn("funnel", res)


if __name__ == "__main__":
    unittest.main()
