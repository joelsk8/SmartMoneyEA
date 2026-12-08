"""Tests ligeros del pipeline de ejecución (sin MT5 ni oráculos reales): salud del tester y estados de
validation.json (incidente de memoria del 2026-12-07, decisiones D-012/D-013)."""
import importlib.util
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

PY = Path(__file__).resolve().parents[2]


def _load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


sys.path.insert(0, str(PY / "backtesting"))
run_all = _load("run_all_under_test", PY / "validation" / "run_all.py")
run_backtest = _load("run_backtest_under_test", PY / "backtesting" / "run_backtest.py")

GOOD_LOG = "SmartMoneyEA v0.10.0\nfinal balance 17197.21 USD\ntest passed\n"
EXPORTS = [f"X_XAUUSD_{n}.csv" for n in ("entry_meta", "cf_meta", "trades", "signals", "M1_fvgs")]


class TesterHealth(unittest.TestCase):
    def folder(self):
        d = Path(tempfile.mkdtemp())
        (d / "tester_report.htm").write_text("x", encoding="utf-8")
        return d

    def test_healthy(self):
        self.assertEqual(run_backtest.tester_health(self.folder(), GOOD_LOG, EXPORTS), [])

    def test_out_of_memory_anomalies(self):
        log = GOOD_LOG + "CEngulfingEngine - ANOMALÍA: sin memoria para la confirmación\n" * 3
        p = run_backtest.tester_health(self.folder(), log, EXPORTS)
        self.assertTrue(any("sin memoria (3)" in x for x in p))

    def test_aborted_tester(self):
        log = 'last test passed with result "critical runtime error 502 in OnTester function"\n'
        p = run_backtest.tester_health(self.folder(), log, EXPORTS[2:])
        self.assertTrue(any("crítico" in x for x in p))
        self.assertTrue(any("final balance" in x for x in p))
        self.assertTrue(any("entry_meta" in x for x in p))

    def test_missing_report(self):
        d = Path(tempfile.mkdtemp())
        self.assertIn("falta tester_report.htm", run_backtest.tester_health(d, GOOD_LOG, EXPORTS))

    def test_reads_excerpt_and_manifest_when_revalidating(self):
        d = self.folder()
        (d / "tester_log_excerpt.txt").write_text(GOOD_LOG, encoding="utf-8")
        (d / "manifest.json").write_text(json.dumps({"sha256": {"exports": {n: "h" for n in EXPORTS}}}), encoding="utf-8")
        self.assertEqual(run_backtest.tester_health(d), [])


class ValidationStatus(unittest.TestCase):
    def export(self):
        d = Path(tempfile.mkdtemp())
        (d / "X_XAUUSD_entry_meta.csv").write_text("key,value\ninitial_balance,10000\nfinal_balance,10100\n", encoding="utf-8")
        (d / "X_XAUUSD_trades.csv").write_text("profit,commission,swap\n100,0,0\n", encoding="utf-8")
        return d

    def fake(self, rc, stderr=""):
        return mock.patch.object(run_all.subprocess, "run",
                                 return_value=subprocess.CompletedProcess([], rc, stdout="", stderr=stderr))

    def run_it(self, d, **kw):
        out = d / "validation.json"
        ok = run_all.run(d, None, out, None, **kw)
        return ok, json.loads(out.read_text(encoding="utf-8"))

    def test_all_ok(self):
        with self.fake(0):
            ok, v = self.run_it(self.export())
        self.assertTrue(ok)
        self.assertEqual(v["status"], "OK")

    def test_memory_error_is_infra_and_stops(self):
        with self.fake(1, "Traceback ...\nMemoryError") as m:
            ok, v = self.run_it(self.export())
        self.assertFalse(ok)
        self.assertEqual(v["status"], "ERROR")
        self.assertEqual(m.call_count, 1)                    # no se lanzan los oráculos siguientes
        self.assertEqual(v["infra_errors"], ["liquidity"])

    def test_discrepancy_is_fail(self):
        with self.fake(1, "RESULTADO: FALLO"):
            ok, v = self.run_it(self.export())
        self.assertEqual(v["status"], "FAIL")

    def test_timeout_is_infra(self):
        with mock.patch.object(run_all.subprocess, "run", side_effect=subprocess.TimeoutExpired("x", 1)):
            ok, v = self.run_it(self.export(), timeout=1)
        self.assertEqual(v["status"], "ERROR")

    def test_low_memory_does_not_launch(self):
        with mock.patch.object(run_all, "wait_for_memory", return_value=1.0), self.fake(0) as m:
            ok, v = self.run_it(self.export(), min_free_gb=12)
        self.assertEqual(v["status"], "ERROR")
        self.assertEqual(m.call_count, 0)

    def test_no_export_is_fail_not_running(self):
        ok, v = self.run_it(Path(tempfile.mkdtemp()))
        self.assertEqual(v["status"], "FAIL")
        self.assertIn("se esperaba", v["error"])


class EntryOracleTolerance(unittest.TestCase):
    """D-020 (sustituye a D-014): magnitud 1e-3 R en todos los modelos; con ticks reales (modelo 4) se comprueba el
    signo del deslizamiento en lugar de la magnitud."""

    def setUp(self):
        sys.path.insert(0, str(PY / "validation"))
        self.eo = _load("entry_oracle_under_test", PY / "validation" / "entry_oracle.py")

    def run_folder(self, model):
        d = Path(tempfile.mkdtemp())
        (d / "exports").mkdir()
        if model is not None:
            (d / "manifest.json").write_text(json.dumps({"tester": {"model": model}}), encoding="utf-8")
        return d / "exports"

    def test_real_ticks(self):
        self.assertTrue(self.eo.is_real_ticks(self.run_folder(4)))
        self.assertEqual(self.eo.real_vs_virtual_tolerance(self.run_folder(4)), 1e-3)

    def test_ohlc_and_unknown(self):
        self.assertFalse(self.eo.is_real_ticks(self.run_folder(1)))
        self.assertFalse(self.eo.is_real_ticks(self.run_folder(None)))
        self.assertEqual(self.eo.real_vs_virtual_tolerance(self.run_folder(1)), 1e-3)
        self.assertEqual(self.eo.real_vs_virtual_tolerance(self.run_folder(None)), 1e-3)


MON_0100 = 1641776400   # 2022-01-10 01:00:00 (hora del servidor)


class EntryOracleRealVsVirtual(unittest.TestCase):
    """compare_real_virtual: D-019 (reapertura de las 01:00) y D-020 (signo del deslizamiento con ticks reales)."""

    def setUp(self):
        sys.path.insert(0, str(PY / "validation"))
        self.eo = _load("entry_oracle_under_test", PY / "validation" / "entry_oracle.py")
        self.cmp = self.eo.compare_real_virtual

    def test_identical(self):
        self.assertIsNone(self.cmp("SL", 1000, -1.0, "SL", 1000, -1.0, False))
        self.assertIsNone(self.cmp("TP", 1000, 2.0005, "TP", 1000, 2.0, False))

    def test_reason_always_strict(self):
        self.assertEqual(self.cmp("TP", 1000, 2.0, "SL", 1000, 2.0, True), "motivo")

    def test_ohlc_magnitude(self):
        self.assertEqual(self.cmp("SL", 1000, -1.0029, "SL", 1000, -1.0, False), "R")

    def test_reopen_window_accepted(self):
        # casos de S10/S11/S01: virtual 01:00:00–01:00:40, real 01:01:00–01:01:20, misma R
        for v, r in ((40, 60), (40, 80), (0, 60)):
            self.assertIsNone(self.cmp("SL", MON_0100 + r, -1.0, "SL", MON_0100 + v, -1.0, False))

    def test_reopen_window_limits(self):
        self.assertEqual(self.cmp("SL", MON_0100 + 120, -1.0, "SL", MON_0100 + 40, -1.0, False), "instante")   # 01:02
        self.assertEqual(self.cmp("SL", MON_0100 + 30, -1.0, "SL", MON_0100 + 40, -1.0, False), "instante")    # real antes
        self.assertEqual(self.cmp("SL", MON_0100 + 100, -1.0, "SL", MON_0100 + 60, -1.0, False), "instante")   # virtual 01:01
        self.assertEqual(self.cmp("SL", MON_0100 - 3600 + 60, -1.0, "SL", MON_0100 - 3600, -1.0, False), "instante")
        self.assertEqual(self.cmp("SL", MON_0100 + 60, -1.01, "SL", MON_0100 + 40, -1.0, False), "R")       # R distinta

    def test_reopen_first_touch(self):
        # D-022, caso S01 2280: virtual SL 01:00:00; la real cierra 01:06:20 en la primera vela (01:06) que vuelve a tocar
        v, r, touch = MON_0100, MON_0100 + 380, MON_0100 + 360
        self.assertIsNone(self.cmp("SL", r, -1.0, "SL", v, -1.0, False, touch))
        self.assertEqual(self.cmp("SL", r, -1.0, "SL", v, -1.0, False, None), "instante")          # ninguna vela toca
        self.assertEqual(self.cmp("SL", r, -1.0, "SL", v, -1.0, False, touch - 60), "instante")    # no es la primera
        self.assertEqual(self.cmp("SL", r, -1.01, "SL", v, -1.0, False, touch), "R")                # R distinta
        self.assertEqual(self.cmp("TP", r, -1.0, "SL", v, -1.0, False, touch), "motivo")
        self.assertEqual(self.cmp("SL", MON_0100 + 3600 + 380, -1.0, "SL", MON_0100 + 3600, -1.0, False,
                                  MON_0100 + 3600 + 360), "instante")                               # virtual fuera de las 01:00

    def test_first_touch_bars(self):
        o = self.eo.Oracle.__new__(self.eo.Oracle)
        # velas M1 01:00..01:07 del caso S01 2280 (BUY, SL 179089): la de las 01:00 abre bajo el SL, la primera que
        # vuelve a tocarlo desde las 01:01 es la de las 01:06 (mínimo 179087)
        lows = [179041, 179092, 179104, 179115, 179110, 179100, 179087, 179062]
        o.bt = [MON_0100 + 60 * k for k in range(8)]
        o.bl, o.bh = lows, [x + 50 for x in lows]
        o.mk_spread = {}
        f = o.first_touch_after_reopen
        self.assertEqual(f(1, "SL", 179089, 0, MON_0100, MON_0100 + 380), MON_0100 + 360)
        self.assertIsNone(f(1, "SL", 179089, 0, MON_0100, MON_0100 + 300))          # el cierre real llega antes del toque
        self.assertIsNone(f(1, "SL", 179000, 0, MON_0100, MON_0100 + 470))          # nada toca

    def test_real_ticks_sign(self):
        self.assertIsNone(self.cmp("SL", 1000, -1.5393, "SL", 1000, -1.0, True))      # hueco en contra en el SL
        self.assertIsNone(self.cmp("TP", 1000, 2.4885, "TP", 1000, 2.0, True))        # hueco a favor en el TP
        self.assertIsNotNone(self.cmp("SL", 1000, -0.98, "SL", 1000, -1.0, True))     # SL mejor que su nivel
        self.assertIsNotNone(self.cmp("TP", 1000, 1.98, "TP", 1000, 2.0, True))       # TP peor que su nivel
        self.assertEqual(self.cmp("SL", 1001, -1.5, "SL", 1000, -1.0, True), "instante")
        self.assertIsNone(self.cmp("END", 1000, 0.3, "END", 1000, 0.3, True))
        self.assertEqual(self.cmp("END", 1000, 0.35, "END", 1000, 0.3, True), "R")

    def test_retried(self):
        sig = {"exec_status": "OPENED", "processed_at": "100"}
        self.assertFalse(self.eo.retried(sig, {"open_time": "100"}))
        self.assertTrue(self.eo.retried(sig, {"open_time": "160"}))
        self.assertFalse(self.eo.retried(sig, None))
        self.assertTrue(self.eo.retried({"exec_status": "ORDER_FAILED", "processed_at": "100"}, None))

    def test_slippage_text(self):
        self.assertEqual(self.eo.slippage_text([]), "n=0")
        self.assertIn("n=3", self.eo.slippage_text([0.0, -0.02, 0.5]))
        self.assertIn(">0,01R=2", self.eo.slippage_text([0.0, -0.02, 0.5]))


class EntryOracleShadowRetry(unittest.TestCase):
    """D-018: virtual creada con el precio del primer intento y exec_status PENDING durante el reintento §14.3 K3."""

    def setUp(self):
        sys.path.insert(0, str(PY / "validation"))
        self.eo = _load("entry_oracle_under_test", PY / "validation" / "entry_oracle.py")

    def oracle(self, signal, shadows, trades):
        o = self.eo.Oracle.__new__(self.eo.Oracle)
        o.meta = {"max_delay_seconds": "60", "start_time": "0", "tp_mode": "0", "shadow_rows": str(len(shadows)),
                  "shadow_sl": "0", "shadow_tp": str(sum(1 for r in shadows if r["exit_reason"] == "TP")), "shadow_end": "0"}
        o.point, o.real_ticks, o.r_tol = 0.01, False, 1e-3
        o.slippage, o.reopen_cases, o.retry_cases, o.errors = [], 0, 0, []
        o.ea_signals, o.ea_shadow, o.ea_trades = [signal], shadows, trades

        def plan(s, mode):                       # BUY, SL 1000, TP 2R (modo 0); modo 1 siempre demasiado cerca
            entry = int(s["ask_points"])
            dist = entry - 1000
            if mode == 1:
                return "LIQ_TOO_CLOSE", entry, 1000, None, dist, None, None
            return "OK", entry, 1000, entry + 2 * dist, dist, 2 * dist, None
        o.plan = plan
        o.sim_m1 = lambda d, e, sl, tp, ot, sp: ("TP", 480, False)      # vela M1 que contiene la salida (500)
        return o

    def rows(self, ask, exec_fixed, exec_liq, exit_time=500):
        dist = ask - 1000
        base = {"setup_id": "7", "signal_status": "TRIGGERED", "bid_points": str(ask - 10), "ask_points": str(ask),
                "tp_liq_timeframe": "", "tp_liq_unit_id": "0"}
        fixed = dict(base, tp_mode="FIXED_RR", exec_status=exec_fixed, plan_status="OPENED", entry_points=str(ask),
                     sl_points="1000", tp_points=str(ask + 2 * dist), sl_dist_points=str(dist), tp_dist_points=str(2 * dist),
                     open_time="100", exit_time=str(exit_time), exit_points=str(ask + 2 * dist), exit_reason="TP", r="2.0000",
                     mfe_points=str(2 * dist), mae_points="0", mfe_r="2.0", mae_r="0.0", time_to_mfe_seconds=str(exit_time - 100),
                     time_to_mae_seconds="0", duration_seconds=str(exit_time - 100))
        empty = {k: "" for k in ("open_time", "exit_time", "exit_points", "r", "mfe_points", "mae_points", "mfe_r", "mae_r",
                                 "time_to_mfe_seconds", "time_to_mae_seconds", "duration_seconds")}
        liq = dict(base, **empty, tp_mode="NEXT_LIQUIDITY", exec_status=exec_liq, plan_status="LIQ_TOO_CLOSE",
                   entry_points=str(ask), sl_points="1000", tp_points="0", sl_dist_points=str(dist), tp_dist_points="0",
                   exit_reason="NONE")
        return [fixed, liq]

    def signal(self, ask):
        return {"setup_id": "7", "direction": "1", "status": "TRIGGERED", "exec_status": "OPENED", "time": "100",
                "processed_at": "100", "bid_points": str(ask - 10), "ask_points": str(ask), "entry_points": str(ask),
                "sl_points": "1000", "tp_points": str(ask + 2 * (ask - 1000)), "sl_dist_points": str(ask - 1000),
                "tp_dist_points": str(2 * (ask - 1000))}

    def trade(self, ask, open_time, close_time=400):
        dist = ask - 1000
        return {"setup_id": "7", "status": "CLOSED", "entry_price": f"{ask * 0.01:.2f}", "open_time": str(open_time),
                "close_time": str(close_time), "exit_reason": "TP", "r_price": "2.0000"}

    def test_retry_accepted(self):
        # S09/S11 7814 y S01 17023: primer intento a 1337, reintento a 1389; la virtual NEXT_LIQUIDITY queda en PENDING
        o = self.oracle(self.signal(1389), self.rows(1337, "OPENED", "PENDING"), [self.trade(1389, 160)])
        o.check_shadow()
        self.assertEqual(o.errors, [])
        self.assertEqual(o.retry_cases, 1)
        self.assertEqual(o.slippage, [])                 # planes distintos: no se contrastan

    def test_without_retry_price_must_match(self):
        o = self.oracle(self.signal(1389), self.rows(1337, "OPENED", "OPENED"), [self.trade(1389, 100)])
        o.check_shadow()
        self.assertTrue(any("sin reintento" in e for e in o.errors))

    def test_pending_without_retry_fails(self):
        o = self.oracle(self.signal(1389), self.rows(1389, "OPENED", "PENDING"), [self.trade(1389, 100, 500)])
        o.check_shadow()
        self.assertTrue(any("estado" in e for e in o.errors))

    def test_same_plan_contrasted(self):
        o = self.oracle(self.signal(1389), self.rows(1389, "OPENED", "OPENED"), [self.trade(1389, 100, 500)])
        o.check_shadow()
        self.assertEqual(o.errors, [])
        self.assertEqual(len(o.slippage), 1)


if __name__ == "__main__":
    unittest.main()
