"""
Oráculo independiente de Entry & Management + Risk Management (docs/definitions.md §10–§14).

A partir de las exportaciones del EA (SmartMoneyEA v0.10.0, InpExportEntry=true), recalcula por su cuenta:
  - §10 vínculo Sweep -> CHOCH M1: vela M1 del extremo, invalidación por mecha, primer CHOCH M1
    de la dirección correspondiente con vela >= la del extremo, Sweep de referencia (el más profundo);
  - §11 vida del setup (siguiente CHOCH M1, mecha más allá del extremo de referencia, primer disparo),
    FVG M1 candidatos (Displacement en la vela 2 ligado al CHOCH del setup), Engulfing M5 de ordinal 1,
    calentamiento y contexto HTF (tendencia de la §2.3 desde los eventos de estructura H4/H1);
  - §12 SL/TP y §13 lote, a partir del precio de mercado exportado en cada señal;
  - §14: una posición a la vez, señales tardías, históricas y duplicados;
  - v0.10.0 (Research, solo observación): funnel por setup (Displacement M1 ligados, FVG ligados, candidatos
    mitigados, etapa máxima y motivo de no entrada), historia de cada candidato (_setup_candidates.csv),
    plan de las señales que no operan y operaciones virtuales en los dos modos de TP (_shadow.csv), que se
    contrastan con una simulación propia sobre velas M1 y con las operaciones reales.

Las capas §1–§9 se toman de sus exportaciones, que validan sus propios oráculos
(choch, sweep, fvg, confirmation...). La formulación es distinta de la del EA: lista global de eventos
ordenada por (instante, fase) y búsquedas directas sobre la serie M1 completa; la tendencia HTF sale de
trend_after de los eventos de estructura en lugar de los CHOCH.

Uso:
    python -I entry_oracle.py <carpeta_de_exportación>

Sin dependencias externas.
"""
from __future__ import annotations

import csv
import json
import math
import sys
from bisect import bisect_left, bisect_right
from pathlib import Path

TF_SECONDS = {"PERIOD_H4": 14400, "PERIOD_H1": 3600, "PERIOD_M30": 1800, "PERIOD_M15": 900, "PERIOD_M5": 300,
              "PERIOD_M1": 60}
TF_RANK = {tf: i for i, tf in enumerate(TF_SECONDS)}
SWEEP_TFS = ("PERIOD_H1", "PERIOD_M30", "PERIOD_M15")
END = {0: "OPEN", 1: "SUPERSEDED", 2: "SWEEP_INVALIDATED", 3: "TRIGGERED"}


def read(path: Path):
    with open(path, newline="", encoding="latin-1") as f:
        return list(csv.DictReader(f))


def meta(path: Path):
    return {r["key"]: r["value"] for r in read(path)}


def pts(price: str, point: float) -> int:
    return int(math.floor(float(price) / point + 0.5))


R_TOL_DEFAULT = 1e-3       # la operación real y su virtual deben dar la misma R (OHLC M1)
DAY = 86400
REOPEN_FROM, REOPEN_TO = 3600, 3660   # D-019: minuto 01:00 del servidor (hay cotizaciones, la sesión de trading no ha abierto)
REOPEN_REAL_LIMIT = 3720              # D-019: la operación real debe cerrar antes de las 01:02 del mismo día...
#                                       ...o (D-022, ampliación) en la primera vela M1 desde las 01:01 que vuelve a tocar el nivel


def is_real_ticks(folder: Path) -> bool:
    """True si el manifiesto de la ejecución (carpeta padre de las exportaciones) dice modelo 4 = ticks reales."""
    mp = folder.parent / "manifest.json"
    try:
        return int(json.loads(mp.read_text(encoding="utf-8"))["tester"]["model"]) == 4
    except (OSError, ValueError, KeyError, TypeError):
        return False


def real_vs_virtual_tolerance(folder: Path) -> float:
    """Tolerancia de magnitud real/virtual: 1e-3 R en todos los modelos. Con ticks reales (modelo 4) la magnitud no
    se limita: la comprobación es de signo (D-020, sustituye a D-014). Ver compare_real_virtual."""
    return R_TOL_DEFAULT


def compare_real_virtual(real_reason: str, real_close: int, real_r: float, reason: str, x: int, rv: float,
                         real_ticks: bool, first_touch: int | None = None) -> str | None:
    """Contraste de una operación real cerrada con su virtual del mismo plan (misma entrada). None = coinciden.

    - Motivo idéntico siempre.
    - Instante idéntico, salvo D-019: la virtual sale en el minuto 01:00 del servidor (cotizaciones con la sesión de
      trading cerrada) y la real cierra después, antes de las 01:02 del mismo día (primer tick de la sesión), o
      (D-022) dentro de la vela M1 first_touch: la primera, desde las 01:01, cuyo rango vuelve a tocar el nivel de
      salida (la calcula el oráculo con las velas M1 entre la salida virtual y la real; None = no hay).
    - R: |real − virtual| ≤ 1e-3 (OHLC M1). Con ticks reales (D-020): sin límite de magnitud, pero el SL nunca se
      ejecuta mejor que su nivel ni el TP peor (deslizamiento en el sentido del hueco); otro motivo, 1e-3.
    """
    if real_reason != reason:
        return "motivo"
    if real_close != x:
        day = x - x % DAY
        in_window = REOPEN_FROM <= x - day < REOPEN_TO and x < real_close
        touch_ok = first_touch is not None and first_touch <= real_close < first_touch + 60
        if not (in_window and (real_close < day + REOPEN_REAL_LIMIT or touch_ok)):
            return "instante"
    dr = real_r - rv
    if real_ticks and reason == "SL":
        return None if dr <= R_TOL_DEFAULT else "R (SL mejor que su nivel)"
    if real_ticks and reason == "TP":
        return None if dr >= -R_TOL_DEFAULT else "R (TP peor que su nivel)"
    return None if abs(dr) <= R_TOL_DEFAULT else "R"


def slippage_text(d: list) -> str:
    """Resumen del deslizamiento real − virtual en R (D-020): n, mediana de |Δ|, media, suma, nº > 0,01 R y máximo |Δ|."""
    if not d:
        return "n=0"
    a = sorted(abs(x) for x in d)
    n = len(a)
    med = a[n // 2] if n % 2 else (a[n // 2 - 1] + a[n // 2]) / 2
    return (f"n={n} mediana|Δ|={med:.4f} media={sum(d) / n:+.4f} suma={sum(d):+.4f} "
            f">0,01R={sum(1 for x in a if x > 0.01)} máx|Δ|={a[-1]:.4f}")


def retried(signal: dict, trade: dict | None) -> bool:
    """§14.3 K3: la orden se reintentó (la operación abrió después de procesar la señal, o acabó ORDER_FAILED).
    En ese caso el EA crea las virtuales con el precio del primer intento y la señal guarda el del último (D-018)."""
    if signal["exec_status"] == "ORDER_FAILED":
        return True
    return trade is not None and int(trade["open_time"]) > int(signal["processed_at"])


class Oracle:
    def __init__(self, folder: Path, base: str):
        self.folder, self.base = folder, base
        self.meta = meta(folder / f"{base}_entry_meta.csv")
        self.r_tol = real_vs_virtual_tolerance(folder)
        self.real_ticks = is_real_ticks(folder)
        self.slippage = []            # D-020: R real − R virtual de las operaciones contrastadas (se reporta)
        self.reopen_cases = 0         # D-019: cierres en la reapertura de las 01:00 aceptados
        self.retry_cases = 0          # D-018: señales con reintento cuyas virtuales usan el precio del primer intento
        self.point = float(self.meta["point"])
        p = self.point
        f = lambda s: folder / f"{base}_{s}.csv"  # noqa: E731
        bars = read(f("cf_m1_bars"))
        self.bt = [int(r["time"]) for r in bars]
        self.bc = [int(r["close_time"]) for r in bars]
        self.bh = [pts(r["high"], p) for r in bars]
        self.bl = [pts(r["low"], p) for r in bars]
        m5 = read(f("cf_m5_bars"))
        self.m5close = {int(r["time"]): r["close"] for r in m5}
        self.m5ct = {int(r["time"]): int(r["close_time"]) for r in m5}
        self.end = max(self.bc[-1] if self.bc else 0, max((int(r["close_time"]) for r in m5), default=0))
        self.m1_warm = int(meta(f("M1_choch_meta"))["warmup_end"])
        self.trend = {}
        for tf in ("H4", "H1"):
            ev = read(f(f"{tf}_structure_events"))
            self.trend[tf] = ([int(r["confirmed_at"]) for r in ev],
                              [{"UP": 1, "DOWN": -1}.get(r["trend_after"], 0) for r in ev])
        self.sweeps = []
        for tf in SWEEP_TFS:
            for k, r in enumerate(read(f(f"{tf[7:]}_sweeps"))):
                r["timeframe"], r["_k"] = tf, k
                self.sweeps.append(r)
        self.units = {tf: read(f(f"{tf[7:]}_sweep_units")) for tf in SWEEP_TFS}
        self.chochs = read(f("M1_chochs"))
        self.fvgs = read(f("M1_fvgs"))
        self.invs = [r for r in read(f("invalidations")) if r["fvg_timeframe"] == "PERIOD_M1"]
        self.links = [r for r in read(f("engulf_links")) if r["fvg_timeframe"] == "PERIOD_M1"]
        self.disps = read(f("M1_displacements"))
        self.mits = [r for r in read(f("mitigations")) if r["fvg_timeframe"] == "PERIOD_M1"]
        self.ea_cands = read(f("setup_candidates"))
        self.ea_shadow = read(f("shadow"))
        mk = read(f("m1_market"))
        self.mk_spread = {int(r["time"]): int(r["spread"]) for r in mk}
        self.ea_sweeps = read(f("entry_sweeps"))
        self.ea_setups = read(f("setups"))
        self.ea_signals = read(f("signals"))
        self.ea_trades = read(f("trades"))
        self.errors = []

    def err(self, msg):
        if len(self.errors) < 25:
            print("   -", msg)
        self.errors.append(msg)

    def trend_at(self, tf, t):
        ts, ds = self.trend[tf]
        i = bisect_right(ts, t)
        return ds[i - 1] if i else 0

    # ---------------------------------------------------------------- §10–§11 simulación
    def simulate(self):
        ev = []
        for i, c in enumerate(self.bc):
            ev.append((c, 0, 0, 0, i))
        for s in self.sweeps:
            ev.append((int(s["confirmed_at"]), 1, TF_RANK[s["timeframe"]], s["_k"], s))
        for k, c in enumerate(self.chochs):
            ev.append((int(c["confirmed_at"]), 2, 0, k, c))
        for k, x in enumerate(self.fvgs):
            ev.append((int(x["confirmed_at"]), 3, 0, k, x))
        for k, x in enumerate(self.disps):
            ev.append((int(x["confirmed_at"]), 4, 0, k, x))
        for k, m in enumerate(self.mits):
            ev.append((int(m["confirmed_at"]), 5, 0, k, m))
        for k, v in enumerate(self.invs):
            ev.append((int(v["confirmed_at"]), 6, 0, k, v))
        for k, l in enumerate(self.links):
            ev.append((int(l["engulfing_confirmed_at"]), 7, 0, k, l))
        ev = [e for e in ev if e[0] <= self.end]
        ev.sort(key=lambda e: e[:4])
        first_bar = self.bt[0] if self.bt else 0
        mode = int(self.meta["htf_mode"])
        sweeps, alive, recs, sigs, clog = [], [], [], [], []
        state = {"cur": None, "cands": []}

        def beyond(d, h, l, x):
            return l < x if d > 0 else h > x

        def end_cur(reason, t):
            r = state["cur"]
            if r is not None:
                r["end_reason"], r["end_time"] = reason, t
                state["cur"], state["cands"] = None, []

        def link(w, r, t):
            w["status"], w["status_time"], w["setup_id"] = "LINKED", t, r["id"]
            if not r["linked"]:
                r["linked"], r["linked_at"] = True, t
                r["ref"] = w
            else:
                e, x = w["extreme_points"], r["ref"]["extreme_points"]
                deeper = e < x if r["direction"] > 0 else e > x
                if deeper or (e == x and TF_RANK[w["timeframe"]] < TF_RANK[r["ref"]["timeframe"]]):
                    r["ref"] = w
            r["sweep_count"] += 1

        for t, phase, _, _, obj in ev:
            if phase == 0:
                i = obj
                for w in list(alive):
                    if self.bt[i] > w["extreme_bar_time"] and beyond(w["direction"], self.bh[i], self.bl[i], w["extreme_points"]):
                        w["status"], w["status_time"] = "INVALIDATED", self.bc[i]
                        alive.remove(w)
                r = state["cur"]
                if r is not None and r["linked"] and beyond(r["direction"], self.bh[i], self.bl[i], r["ref"]["extreme_points"]):
                    end_cur(2, self.bc[i])
            elif phase == 1:
                s = obj
                d = 1 if int(s["side"]) == -1 else -1
                bt, conf = int(s["bar_time"]), int(s["confirmed_at"])
                x = pts(s["low"] if d > 0 else s["high"], self.point)
                w = {"seq": len(sweeps) + 1, "timeframe": s["timeframe"], "unit_id": int(s["unit_id"]), "direction": d,
                     "bar_time": bt, "confirmed_at": conf, "extreme_points": x, "extreme_bar_time": bt, "extreme_exact": 0,
                     "in_warmup": int(s["in_warmup"]), "htf_h4": self.trend_at("H4", conf),
                     "htf_h1": self.trend_at("H1", conf), "status": "", "status_time": conf, "setup_id": 0}
                sweeps.append(w)
                if not self.bt or bt < first_bar:
                    w["status"] = "BEFORE_START"
                else:
                    # velas M1 de la vela del Sweep ya CERRADAS en confirmedAt (sin look-ahead): tras un hueco, la
                    # última M1 antes del hueco se cierra con la primera vela posterior, que puede llegar después
                    lo, hi = bisect_left(self.bt, bt), bisect_right(self.bc, conf)
                    vals = [(self.bl[j] if d > 0 else self.bh[j], j) for j in range(lo, hi)]
                    hit = [j for v, j in vals if (v <= x if d > 0 else v >= x)]
                    if hit:
                        w["extreme_exact"], w["extreme_bar_time"] = 1, self.bt[hit[0]]
                    elif vals:
                        best = min(vals, key=lambda vj: (vj[0] if d > 0 else -vj[0], vj[1]))
                        w["extreme_bar_time"] = self.bt[best[1]]
                    if self.m1_warm == 0 or w["extreme_bar_time"] < self.m1_warm:
                        w["status"] = "BEFORE_START"
                    elif any(self.bt[j] > w["extreme_bar_time"] and beyond(d, self.bh[j], self.bl[j], x) for j in range(lo, hi)):
                        w["status"] = "INVALIDATED"
                    else:
                        match = next((r for r in recs if r["choch_bar_time"] >= w["extreme_bar_time"] and r["direction"] == d), None)
                        if match is None:
                            w["status"] = "ALIVE"
                            alive.append(w)
                        elif match is state["cur"]:
                            link(w, match, conf)
                        else:
                            w["status"], w["setup_id"] = "CONSUMED_DEAD", match["id"]
            elif phase == 2:
                c = obj
                end_cur(1, t)
                r = {"id": len(recs) + 1, "direction": int(c["direction"]), "choch_bar_time": int(c["bar_time"]),
                     "choch_confirmed_at": t, "choch_level": c["level"], "choch_in_warmup": int(c["in_warmup"]),
                     "htf_h4_at_choch": self.trend_at("H4", t), "htf_h1_at_choch": self.trend_at("H1", t),
                     "linked": False, "linked_at": 0, "sweep_count": 0, "ref": None, "candidates": 0,
                     "candidates_invalidated": 0, "candidates_spent": 0, "end_reason": 0, "end_time": 0,
                     "disp_seen": 0, "fvg_linked_seen": 0, "candidates_mitigated": 0}
                recs.append(r)
                state["cur"], state["cands"] = r, []
                for w in list(alive):
                    if w["direction"] == r["direction"] and r["choch_bar_time"] >= w["extreme_bar_time"]:
                        link(w, r, t)
                        alive.remove(w)
            elif phase == 3:
                x, r = obj, state["cur"]
                if r is None:
                    continue
                same = (x["choch_linked"] == "1" and int(x["choch_bar_time"]) == r["choch_bar_time"]
                        and int(x["choch_direction"]) == r["direction"] and int(x["direction"]) == r["direction"])
                if same:
                    r["fvg_linked_seen"] += 1
                if same and x["displacement"] == "1":
                    lg = {"setup_id": r["id"], "fvg_bar3_time": int(x["bar3_time"]), "fvg_confirmed_at": t,
                          "top_points": int(x["top_points"]), "bottom_points": int(x["bottom_points"]),
                          "in_warmup": int(x["in_warmup"]), "mitigation_id": -1, "mitigated_at": 0, "ordinal1_at": 0,
                          "status": "ACTIVE", "status_time": 0}
                    clog.append(lg)
                    state["cands"].append({"bar3": int(x["bar3_time"]), "conf": t, "top": int(x["top_points"]),
                                           "bottom": int(x["bottom_points"]), "warm": int(x["in_warmup"]), "st": 0, "log": lg})
                    r["candidates"] += 1
            elif phase == 4:
                x, r = obj, state["cur"]
                if (r is not None and x["linked"] == "1" and int(x["choch_bar_time"]) == r["choch_bar_time"]
                        and int(x["choch_direction"]) == r["direction"] and int(x["direction"]) == r["direction"]):
                    r["disp_seen"] += 1
            elif phase == 5:
                m, r = obj, state["cur"]
                if r is None:
                    continue
                for c in state["cands"]:
                    if c["bar3"] == int(m["fvg_bar3_time"]) and c["st"] == 0 and c["log"]["mitigated_at"] == 0:
                        c["log"]["mitigation_id"], c["log"]["mitigated_at"] = int(m["id"]), t
                        r["candidates_mitigated"] += 1
                        break
            elif phase == 6:
                v, r = obj, state["cur"]
                if r is None:
                    continue
                for c in state["cands"]:
                    if c["bar3"] == int(v["fvg_bar3_time"]) and c["st"] == 0:
                        c["st"] = 1
                        c["log"]["status"], c["log"]["status_time"] = "INVALIDATED", t
                        r["candidates_invalidated"] += 1
                        break
            else:
                k, r = obj, state["cur"]
                if k["ordinal"] != "1" or r is None:
                    continue
                c = next((c for c in state["cands"] if c["bar3"] == int(k["fvg_bar3_time"]) and c["st"] == 0), None)
                if c is None:
                    continue
                if not r["linked"]:
                    c["st"] = 2
                    c["log"]["status"], c["log"]["status_time"], c["log"]["ordinal1_at"] = "SPENT", t, t
                    r["candidates_spent"] += 1
                    continue
                ref, d = r["ref"], r["direction"]
                h4, h1 = self.trend_at("H4", t), self.trend_at("H1", t)
                warm = bool(ref["in_warmup"] or r["choch_in_warmup"] or c["warm"] or int(k["in_warmup"]))
                ok = {0: h4 == d and h1 == d, 1: h4 == d, 2: h1 == d, 3: True}[mode]
                sigs.append({"setup_id": r["id"], "direction": d,
                             "status": "REJECTED_WARMUP" if warm else ("TRIGGERED" if ok else "REJECTED_HTF"),
                             "time": t, "engulfing_bar_time": int(k["engulfing_bar_time"]),
                             "signal_price": self.m5close[int(k["engulfing_bar_time"])], "fvg_bar3_time": c["bar3"],
                             "fvg_confirmed_at": c["conf"], "fvg_top_points": c["top"], "fvg_bottom_points": c["bottom"],
                             "mitigation_id": int(k["mitigation_id"]), "mitigation_confirmed_at": int(k["mitigation_confirmed_at"]),
                             "choch_bar_time": r["choch_bar_time"], "choch_confirmed_at": r["choch_confirmed_at"],
                             "sweep_count": r["sweep_count"], "ref_sweep_seq": ref["seq"], "sweep_timeframe": ref["timeframe"],
                             "sweep_unit_id": ref["unit_id"], "sweep_bar_time": ref["bar_time"],
                             "sweep_confirmed_at": ref["confirmed_at"], "extreme_points": ref["extreme_points"],
                             "htf_h4": h4, "htf_h1": h1, "in_warmup": int(warm)})
                c["log"]["status"], c["log"]["status_time"], c["log"]["ordinal1_at"] = "TRIGGERED", t, t
                end_cur(3, t)
        self.clog = clog
        return sweeps, recs, sigs

    # ---------------------------------------------------------------- funnel (v0.10.0, observación)
    @staticmethod
    def max_stage(r):
        if r["end_reason"] == "TRIGGERED":
            return 5
        if r["candidates_mitigated"] > 0:
            return 4
        if r["candidates"] > 0:
            return 3
        return 2 if r["disp_seen"] > 0 else 1

    @staticmethod
    def no_entry(r):
        if r["end_reason"] == "TRIGGERED":
            return ""
        if r["candidates"] == 0:
            if r["disp_seen"] == 0:
                return "NO_DISPLACEMENT"
            return "FVG_WITHOUT_DISPLACEMENT" if r["fvg_linked_seen"] > 0 else "NO_FVG"
        if r["candidates_mitigated"] == 0:
            return "CANDIDATES_INVALIDATED" if r["candidates_invalidated"] == r["candidates"] else "NOT_MITIGATED"
        return "NO_ENGULFING" if r["candidates_mitigated"] > r["candidates_spent"] else "ENGULFING_BEFORE_LINK"

    # ---------------------------------------------------------------- liquidez contraria (§12.3)
    def levels(self, d, t):
        side = 1 if d > 0 else -1
        out = []
        for tf in SWEEP_TFS:
            per = TF_SECONDS[tf]
            for u in self.units[tf]:
                if int(u["side"]) != side or int(u["active_from"]) > t:
                    continue
                au = int(u["active_until"])
                if au != 0 and au <= t:
                    continue
                if u["crossed"] == "1" and int(u["cross_bar_time"]) + per <= t:
                    continue
                out.append((pts(u["level"], self.point), TF_RANK[tf], tf, int(u["unit_id"])))
        return out

    @staticmethod
    def nearest(d, bid, ask, lv):
        sp = ask - bid
        c = [x for x in lv if (x[0] > ask if d > 0 else x[0] + sp < bid)]
        if not c:
            return None
        return min(c, key=lambda x: (x[0] if d > 0 else -x[0], x[1], x[3]))

    # ---------------------------------------------------------------- comparación
    def compare(self, name, ea, ora, keys):
        if len(ea) != len(ora):
            self.err(f"{name}: EA {len(ea)}, oráculo {len(ora)}")
        for i, (a, b) in enumerate(zip(ea, ora)):
            diff = [k for k in keys if str(a[k]) != str(b[k])]
            if diff:
                self.err(f"{name} #{i}: " + ", ".join(f"{k} EA={a[k]} oráculo={b[k]}" for k in diff))
                return

    def run(self) -> bool:
        sweeps, recs, sigs = self.simulate()
        self.compare("Sweeps", self.ea_sweeps, sweeps,
                     ["seq", "timeframe", "unit_id", "direction", "bar_time", "confirmed_at", "extreme_points", "extreme_bar_time",
                      "extreme_exact", "in_warmup", "htf_h4", "htf_h1", "status", "status_time", "setup_id"])
        linked = [dict(r, end_reason=END[r["end_reason"]], ref_sweep_seq=r["ref"]["seq"], ref_timeframe=r["ref"]["timeframe"],
                       ref_extreme_points=r["ref"]["extreme_points"]) for r in recs if r["linked"]]
        for r in linked:
            r["max_stage"], r["no_entry_reason"] = self.max_stage(r), self.no_entry(r)
        self.compare("Setups", self.ea_setups, linked,
                     ["id", "direction", "choch_bar_time", "choch_confirmed_at", "choch_level", "choch_in_warmup",
                      "htf_h4_at_choch", "htf_h1_at_choch", "linked_at", "sweep_count", "ref_sweep_seq", "ref_timeframe",
                      "ref_extreme_points", "candidates", "candidates_invalidated", "candidates_spent", "end_reason", "end_time",
                      "disp_seen", "fvg_linked_seen", "candidates_mitigated", "max_stage", "no_entry_reason"])
        self.compare("Candidatos", self.ea_cands, self.clog,
                     ["setup_id", "fvg_bar3_time", "fvg_confirmed_at", "top_points", "bottom_points", "in_warmup", "mitigation_id",
                      "mitigated_at", "ordinal1_at", "status", "status_time"])
        for s in sigs:
            lv = self.levels(s["direction"], s["time"])
            sp = pts(s["signal_price"], self.point)
            n = self.nearest(s["direction"], sp, sp, lv)
            s["next_liq_points"], s["next_liq_timeframe"], s["next_liq_unit_id"] = (n[0], n[2], n[3]) if n else (0, "", 0)
        self.compare("Señales", self.ea_signals, sigs,
                     ["setup_id", "direction", "status", "time", "engulfing_bar_time", "signal_price", "fvg_bar3_time",
                      "fvg_confirmed_at", "fvg_top_points", "fvg_bottom_points", "mitigation_id", "mitigation_confirmed_at",
                      "choch_bar_time", "choch_confirmed_at", "sweep_count", "ref_sweep_seq", "sweep_timeframe", "sweep_unit_id",
                      "sweep_bar_time", "sweep_confirmed_at", "extreme_points", "htf_h4", "htf_h1", "in_warmup",
                      "next_liq_points", "next_liq_timeframe", "next_liq_unit_id"])
        self.check_execution()
        self.check_shadow()
        self.check_invariants(sweeps, linked, sigs)
        return not self.errors

    # ---------------------------------------------------------------- §12–§14
    def check_execution(self):
        m = self.meta
        start, delay = int(m["start_time"]), int(m["max_delay_seconds"])
        tp_mode = int(m["tp_mode"])
        risk_pct, step = float(m["risk_percent"]), float(m["volume_step"])
        vmin, vmax = float(m["volume_min"]), float(m["volume_max"])
        tick_size, tick_value = float(m["tick_size"]), float(m["tick_value"])
        # v0.11.0 (§13.3): modo de lote. Las exportaciones anteriores no tienen estas claves (= riesgo %).
        lot_mode = int(m.get("lot_mode", 0))
        fixed_lot, max_risk = float(m.get("fixed_lot", 0) or 0), float(m.get("max_risk_percent", 0) or 0)
        budget_pct = max_risk if lot_mode == 1 else risk_pct
        trades = {int(t["setup_id"]): t for t in self.ea_trades}
        intervals = sorted((int(t["open_time"]), int(t["close_time"]), int(t["setup_id"])) for t in self.ea_trades)
        for a, b in zip(intervals, intervals[1:]):
            if b[0] < a[1]:
                self.err(f"operaciones solapadas: setups {a[2]} y {b[2]}")
        self.lot_checks = 0
        for s in self.ea_signals:
            sid, d, t, pa = int(s["setup_id"]), int(s["direction"]), int(s["time"]), int(s["processed_at"])
            ex = s["exec_status"]
            busy = any(o <= pa < c and k != sid for o, c, k in intervals)
            want = None
            if s["status"] != "TRIGGERED":
                want = "NOT_TRIGGERED"
            elif t < start:
                want = "HISTORICAL"
            elif busy:
                want = "POSITION_OPEN"
            elif pa - t > delay:
                want = "STALE"
            if want is not None and ex != want:
                self.err(f"señal {sid}: estado {ex}, esperado {want}")
            if want is not None or s["bid_points"] == "":
                if ex == "OPENED":
                    self.err(f"señal {sid}: abierta sin precio")
                continue
            if int(s["spread_points"]) != int(s["ask_points"]) - int(s["bid_points"]):
                self.err(f"señal {sid}: spread")
            status, entry, sl, tp, dist, tpd, _ = self.plan(s, tp_mode)
            if status != "OK":
                if ex != status:
                    self.err(f"señal {sid}: estado {ex}, esperado {status}")
                continue
            for k, v in (("entry_points", entry), ("sl_points", sl), ("tp_points", tp), ("sl_dist_points", dist),
                         ("tp_dist_points", tpd)):
                if int(s[k]) != v:
                    self.err(f"señal {sid}: {k} EA={s[k]} oráculo={v}")
            # §13.1 lote
            bal, risk, lpl, lots = float(s["balance"]), float(s["risk_money"]), float(s["loss_per_lot"]), float(s["lots"])
            if abs(risk - round(bal * budget_pct / 100.0, 2)) > 0.011:
                self.err(f"señal {sid}: riesgo {risk} != {bal} x {budget_pct}%")
            if abs(lpl - dist * self.point / tick_size * tick_value) > 1e-6 * max(1.0, lpl):
                self.err(f"señal {sid}: pérdida por lote {lpl} != {dist * self.point / tick_size * tick_value}")
            self.lot_checks += 1
            if "lot_mode" in s:                                    # v0.11.0: riesgo real registrado
                want_mode = "FIXED" if lot_mode == 1 else "RISK_PERCENT"
                if s["lot_mode"] != want_mode:
                    self.err(f"señal {sid}: lot_mode {s['lot_mode']}, esperado {want_mode}")
                if lpl > 0 and s["risk_real_money"] != "":
                    real = round(lots * lpl, 2)
                    if abs(float(s["risk_real_money"]) - real) > 0.0051 or \
                            abs(float(s["risk_real_pct"]) - (lots * lpl / bal * 100.0 if bal > 0 else 0.0)) > 1e-4:
                        self.err(f"señal {sid}: riesgo real {s['risk_real_money']} / {s['risk_real_pct']} % != {real}")
            if lot_mode == 1:
                # §13.3: lote fijo; sin entrada si el riesgo real supera el tope (exactamente en el tope sí opera)
                if abs(lots - fixed_lot) > 1e-9 or int(s["lot_capped"]) != 0:
                    self.err(f"señal {sid}: lote fijo EA={lots} esperado {fixed_lot}")
                above = lpl <= 0 or bal <= 0 or fixed_lot * lpl > bal * max_risk / 100.0 + 1e-9
                if above:
                    if ex != "RISK_ABOVE_MAX":
                        self.err(f"señal {sid}: riesgo real por encima del tope y estado {ex}")
                    continue
                if ex == "RISK_ABOVE_MAX":
                    self.err(f"señal {sid}: RISK_ABOVE_MAX con riesgo real dentro del tope")
            else:
                exp = math.floor(bal * risk_pct / 100.0 / lpl / step + 1e-9) * step if lpl > 0 else 0.0
                capped = 0
                if exp < vmin - 1e-12:
                    exp = 0.0
                elif exp > vmax + 1e-12:
                    exp, capped = math.floor(vmax / step + 1e-9) * step, 1
                if exp == 0.0:
                    if ex != "LOT_BELOW_MIN":
                        self.err(f"señal {sid}: lote bajo el mínimo y estado {ex}")
                    continue
                if abs(lots - exp) > 1e-9 or int(s["lot_capped"]) != capped:
                    self.err(f"señal {sid}: lote EA={lots} oráculo={exp}")
            if lots * lpl > risk + 1e-6:
                self.err(f"señal {sid}: el riesgo real supera el permitido")
            if ex not in ("OPENED", "SIGNAL_ONLY", "NO_MARGIN", "ORDER_FAILED", "PAUSED"):
                self.err(f"señal {sid}: plan válido con estado {ex}")
            if ex == "OPENED":
                tr = trades.get(sid)
                if tr is None:
                    self.err(f"señal {sid}: abierta sin operación")
                    continue
                self.check_trade(s, tr, entry, sl, tp, dist, d, delay)
        for sid in trades:
            if not any(int(s["setup_id"]) == sid and s["exec_status"] == "OPENED" for s in self.ea_signals):
                self.err(f"operación del setup {sid} sin señal OPENED")

    def plan(self, s, tp_mode):
        """§12 para una señal con precio: (estado, entrada, SL, TP, distancia SL, distancia TP, liquidez del TP)."""
        m = self.meta
        buf, max_sl, rr, liq_min = int(m["sl_buffer_points"]), int(m["max_sl_points"]), float(m["tp_rr"]), float(m["liq_min_rr"])
        d, t = int(s["direction"]), int(s["time"])
        bid, ask, stops = int(s["bid_points"]), int(s["ask_points"]), int(s["stops_level_points"])
        spread, x = ask - bid, int(s["extreme_points"])
        entry = ask if d > 0 else bid
        sl = x - buf if d > 0 else x + spread + buf
        dist = entry - sl if d > 0 else sl - entry
        status, tp, tpd, liq = "OK", None, None, None
        if (d > 0 and bid <= sl) or (d < 0 and ask >= sl):
            status = "PRICE_BEYOND_SL"
        elif (bid - sl if d > 0 else sl - ask) < max(stops, 0):
            status = "SL_TOO_CLOSE"
        elif max_sl > 0 and dist > max_sl:
            status = "SL_TOO_FAR"
        if status == "OK":
            if tp_mode == 0:
                tpd = int(math.floor(rr * dist + 0.5))
                tp = entry + d * tpd
            else:
                liq = self.nearest(d, bid, ask, self.levels(d, t))
                if liq is None:
                    status = "NO_LIQUIDITY"
                else:
                    tp = liq[0] if d > 0 else liq[0] + spread
                    tpd = d * (tp - entry)
                    if tpd < liq_min * dist - 1e-9:
                        status = "LIQ_TOO_CLOSE"
            if status == "OK":
                gap = tp - bid if d > 0 else ask - tp
                if tpd <= 0 or gap < max(stops, 1):
                    status = "TP_TOO_CLOSE"
        return status, entry, sl, tp, dist, tpd, liq

    # ---------------------------------------------------------------- operaciones virtuales (v0.10.0)
    def sim_m1(self, d, entry, sl, tp, open_time, entry_spread):
        """Primer cierre por SL/TP con velas M1 (Bid; Ask = Bid + spread de la vela). Devuelve
        (motivo, vela, ambigua) o None si los datos terminan antes. SL primero si la vela toca ambos."""
        i = bisect_left(self.bt, open_time - open_time % 60)
        for j in range(i, len(self.bt)):
            sp = self.mk_spread.get(self.bt[j], entry_spread)
            if d > 0:
                hs, ht = self.bl[j] <= sl, self.bh[j] >= tp
            else:
                hs, ht = self.bh[j] + sp >= sl, self.bl[j] + sp <= tp
            if hs or ht:
                return ("SL" if hs else "TP", self.bt[j], (hs and ht) or j == i)
        return None

    def first_touch_after_reopen(self, d: int, reason: str, sl: int, tp: int, x: int, until: int) -> int | None:
        """D-022: apertura de la primera vela M1 desde las 01:01 del día de x (reapertura de la sesión de trading)
        cuyo rango vuelve a tocar el nivel de salida (Bid; Ask = Bid + spread de la vela, como sim_m1). Solo mira
        velas posteriores a la salida virtual y hasta el cierre real; None si ninguna lo toca."""
        day = x - x % DAY
        i = bisect_left(self.bt, day + REOPEN_TO)
        for j in range(i, len(self.bt)):
            t = self.bt[j]
            if t > until:
                return None
            sp = self.mk_spread.get(t, 0)
            hi, lo = self.bh[j], self.bl[j]
            if reason == "SL":
                hit = lo <= sl if d > 0 else hi + sp >= sl
            else:
                hit = hi >= tp if d > 0 else lo + sp <= tp
            if hit:
                return t
        return None

    def check_shadow(self):
        m = self.meta
        delay = int(m["max_delay_seconds"])
        rows = {}
        for r in self.ea_shadow:
            k = (int(r["setup_id"]), r["tp_mode"])
            if k in rows:
                self.err(f"virtual duplicada {k}")
            rows[k] = r
        trades = {int(t["setup_id"]): t for t in self.ea_trades}
        expected, counts = 0, {"SL": 0, "TP": 0, "END": 0}
        self.v_agree = self.v_total = self.v_amb = self.v_dis_sell = 0
        for s in self.ea_signals:
            sid, d = int(s["setup_id"]), int(s["direction"])
            quoted = s["bid_points"] != ""
            if quoted and int(s["time"]) < int(m["start_time"]):
                self.err(f"señal {sid}: histórica con precio")
            if not quoted:
                if any(k[0] == sid for k in rows):
                    self.err(f"señal {sid}: virtual sin precio")
                continue
            # plan registrado en la señal (modo configurado), también si no opera
            st0, e0, sl0, tp0, dist0, tpd0, _ = self.plan(s, int(m["tp_mode"]))
            if st0 == "OK":
                for k, v in (("entry_points", e0), ("sl_points", sl0), ("tp_points", tp0), ("sl_dist_points", dist0),
                             ("tp_dist_points", tpd0)):
                    if s[k] == "" or int(s[k]) != v:
                        self.err(f"señal {sid} ({s['exec_status']}): plan {k} EA={s[k]} oráculo={v}")
            retry = retried(s, trades.get(sid))
            counted = False
            for mode, name in ((0, "FIXED_RR"), (1, "NEXT_LIQUIDITY")):
                expected += 1
                r = rows.get((sid, name))
                if r is None:
                    self.err(f"señal {sid}: falta la virtual {name}")
                    continue
                # D-018: con reintento (§14.3 K3) la virtual lleva el precio del primer intento y la señal el del último
                sq = s
                if (r["bid_points"], r["ask_points"]) != (s["bid_points"], s["ask_points"]):
                    if not retry:
                        self.err(f"virtual {sid}/{name}: precio {r['bid_points']}/{r['ask_points']} distinto del de la señal "
                                 f"{s['bid_points']}/{s['ask_points']} sin reintento")
                        continue
                    sq = dict(s, bid_points=r["bid_points"], ask_points=r["ask_points"])
                exec_ok = r["exec_status"] == s["exec_status"] or (retry and r["exec_status"] == "PENDING")
                if retry and not counted and (sq is not s or r["exec_status"] == "PENDING"):
                    self.retry_cases += 1
                    counted = True
                st, entry, sl, tp, dist, tpd, liq = self.plan(sq, mode)
                want = "OPENED" if st == "OK" else st
                if r["plan_status"] != want or r["signal_status"] != s["status"] or not exec_ok:
                    self.err(f"virtual {sid}/{name}: estado {r['plan_status']}/{r['signal_status']}/{r['exec_status']}, "
                             f"esperado {want}/{s['status']}/{s['exec_status']}")
                    continue
                if st != "OK":
                    if r["exit_reason"] != "NONE" or any(r[k] != "" for k in (
                            "open_time", "exit_time", "exit_points", "r", "mfe_points", "mae_points", "mfe_r", "mae_r",
                            "time_to_mfe_seconds", "time_to_mae_seconds", "duration_seconds")):
                        self.err(f"virtual {sid}/{name}: sin plan y con datos de salida")
                    continue
                ltf, lunit = (liq[2], str(liq[3])) if (mode == 1 and liq) else ("", "0")
                for k, v in (("entry_points", entry), ("sl_points", sl), ("tp_points", tp), ("sl_dist_points", dist),
                             ("tp_dist_points", tpd), ("tp_liq_timeframe", ltf), ("tp_liq_unit_id", lunit)):
                    if str(r[k]) != str(v):
                        self.err(f"virtual {sid}/{name}: {k} EA={r[k]} oráculo={v}")
                o, x, reason = int(r["open_time"]), int(r["exit_time"]), r["exit_reason"]
                if o != int(s["processed_at"]) or not (int(s["time"]) <= o <= int(s["time"]) + delay) or x < o:
                    self.err(f"virtual {sid}/{name}: instantes de apertura/salida")
                xp = int(r["exit_points"])
                if reason not in counts:
                    self.err(f"virtual {sid}/{name}: motivo {reason}")
                    continue
                counts[reason] += 1
                if (reason == "SL" and xp != sl) or (reason == "TP" and xp != tp):
                    self.err(f"virtual {sid}/{name}: precio de salida {xp}")
                rv = d * (xp - entry) / dist
                if abs(rv - float(r["r"])) > 1e-3:
                    self.err(f"virtual {sid}/{name}: R {r['r']} != {rv:.4f}")
                mfe, mae = int(r["mfe_points"]), int(r["mae_points"])
                if mfe < max(0, d * (xp - entry)) or mae < max(0, -d * (xp - entry)) or \
                        abs(float(r["mfe_r"]) - mfe / dist) > 1e-3 or abs(float(r["mae_r"]) - mae / dist) > 1e-3 or \
                        int(r["duration_seconds"]) != x - o or not (0 <= int(r["time_to_mfe_seconds"]) <= x - o) or \
                        not (0 <= int(r["time_to_mae_seconds"]) <= x - o):
                    self.err(f"virtual {sid}/{name}: MFE/MAE o duración incoherentes")
                if reason == "SL" and mae < dist - 0:
                    self.err(f"virtual {sid}/{name}: SL con MAE {mae} < distancia {dist}")
                # contraste con la operación real (mismo modo que el configurado)
                tr = trades.get(sid)
                if tr is not None and mode == int(m["tp_mode"]) and tr["status"] == "CLOSED" and \
                        pts(tr["entry_price"], self.point) == entry:
                    c = int(tr["close_time"])
                    ft = self.first_touch_after_reopen(d, reason, sl, tp, x, c) if c > x and reason in ("SL", "TP") else None
                    why = compare_real_virtual(tr["exit_reason"], c, float(tr["r_price"]), reason, x, rv, self.real_ticks, ft)
                    if why is None:
                        self.slippage.append(float(tr["r_price"]) - rv)
                        if int(tr["close_time"]) != x:
                            self.reopen_cases += 1
                    else:
                        self.err(f"virtual {sid}/{name}: distinta de la operación real en {why} "
                                 f"({tr['exit_reason']} {tr['close_time']} {tr['r_price']} frente a {reason} {x} {rv:.4f})")
                # contraste con la simulación M1 propia
                sim = self.sim_m1(d, entry, sl, tp, o, int(sq["ask_points"]) - int(sq["bid_points"]))
                self.v_total += 1
                if sim is None:
                    if reason == "END":
                        self.v_agree += 1
                    else:
                        self.err(f"virtual {sid}/{name}: {reason} sin toque en las velas M1")
                    continue
                if sim[2]:
                    self.v_amb += 1
                    continue
                if sim[0] == reason and sim[1] <= x < sim[1] + 60:
                    self.v_agree += 1
                elif d > 0:
                    self.err(f"virtual {sid}/{name}: EA {reason} en {x}, velas M1 {sim[0]} en {sim[1]}")
                else:
                    self.v_dis_sell += 1          # SELL: el spread real dentro de la vela puede diferir del de la vela
        if expected != len(self.ea_shadow) or int(m["shadow_rows"]) != len(self.ea_shadow):
            self.err(f"virtuales: EA {len(self.ea_shadow)} (meta {m['shadow_rows']}), esperadas {expected}")
        for k, mk in (("SL", "shadow_sl"), ("TP", "shadow_tp"), ("END", "shadow_end")):
            if int(m[mk]) != counts[k]:
                self.err(f"meta {mk}: EA {m[mk]}, oráculo {counts[k]}")
        nonamb = self.v_total - self.v_amb
        if nonamb and self.v_dis_sell > max(1, 0.02 * nonamb):
            self.err(f"virtuales SELL en desacuerdo con las velas M1: {self.v_dis_sell} de {nonamb}")

    def check_trade(self, s, tr, entry, sl, tp, dist, d, delay):
        p, sid = self.point, int(s["setup_id"])
        o, c = int(tr["open_time"]), int(tr["close_time"])
        if not (int(s["time"]) <= o <= int(s["time"]) + delay):
            self.err(f"operación {sid}: apertura fuera de la ventana de la señal")
        for k, v in (("sl_price", sl), ("tp_price", tp)):
            if pts(tr[k], p) != v:
                self.err(f"operación {sid}: {k} {tr[k]} != {v * p}")
        fill = pts(tr["entry_price"], p)
        if fill != entry:
            self.err(f"operación {sid}: entrada {fill} != {entry} (deslizamiento)")
        if int(tr["sl_dist_points"]) != abs(fill - sl):
            self.err(f"operación {sid}: distancia del SL")
        for k in ("lots", "balance", "risk_money", "loss_per_lot", "spread_points"):
            if abs(float(tr[k]) - float(s[k])) > 1e-9:
                self.err(f"operación {sid}: {k} {tr[k]} != señal {s[k]}")
        if tr["ticket"] != s["ticket"] or int(tr["direction"]) != d:
            self.err(f"operación {sid}: ticket o dirección distintos de la señal")
        if tr["status"] != "CLOSED":
            return
        xp, reason = pts(tr["exit_price"], p), tr["exit_reason"]
        if reason == "SL" and d * (xp - sl) > 0:
            self.err(f"operación {sid}: salida por SL a un precio mejor que el SL")
        if reason == "TP" and d * (xp - tp) < 0:
            self.err(f"operación {sid}: salida por TP a un precio peor que el TP")
        r = d * (xp - fill) / abs(fill - sl)
        if abs(r - float(tr["r_price"])) > 1e-3:
            self.err(f"operación {sid}: R {tr['r_price']} != {r:.4f}")
        if float(tr["mae_r"]) < -1e-9 or float(tr["mfe_r"]) < -1e-9:
            self.err(f"operación {sid}: MFE/MAE negativos")
        # Simulación con velas M1 (Bid; Ask = Bid + spread de cada vela), SL primero
        sim = self.sim_m1(d, entry, sl, tp, o, int(s["spread_points"]))
        self.sim_total = getattr(self, "sim_total", 0) + 1
        if sim and sim[0] == reason and sim[1] <= c < sim[1] + 60:
            self.sim_agree = getattr(self, "sim_agree", 0) + 1
        if sim and sim[2]:
            self.sim_ambiguous = getattr(self, "sim_ambiguous", 0) + 1

    def check_invariants(self, sweeps, setups, sigs):
        ids = [int(r["id"]) for r in self.ea_setups]
        if len(ids) != len(set(ids)):
            self.err("setups duplicados")
        sids = [int(s["setup_id"]) for s in self.ea_signals]
        if len(sids) != len(set(sids)):
            self.err("más de una señal por setup")
        tids = [int(t["setup_id"]) for t in self.ea_trades]
        if len(tids) != len(set(tids)) or len({t["ticket"] for t in self.ea_trades}) != len(self.ea_trades):
            self.err("operaciones duplicadas")
        for s in self.ea_signals:
            t = int(s["time"])
            for k in ("sweep_confirmed_at", "choch_confirmed_at", "fvg_confirmed_at", "mitigation_confirmed_at"):
                if int(s[k]) > t:
                    self.err(f"look-ahead: señal {s['setup_id']} con {k} posterior")
            if self.m5ct.get(int(s["engulfing_bar_time"])) != t:      # cierre exportado (tras un hueco, la apertura siguiente)
                self.err(f"señal {s['setup_id']}: instante distinto del cierre de la vela A")
            if int(s["processed_at"]) < t:
                self.err(f"look-ahead: señal {s['setup_id']} procesada antes de su instante")
        m = self.meta
        counts = {"sweeps": len(sweeps), "setups": len(setups), "signals": len(sigs), "chochs_m1": len(self.chochs),
                  "trades_closed": sum(1 for t in self.ea_trades if t["status"] == "CLOSED"),
                  "candidates_logged": len(self.clog)}
        for k, v in counts.items():
            if int(m[k]) != v:
                self.err(f"meta {k}: EA {m[k]}, oráculo {v}")
        for k in ("anomalies", "data_alerts", "source_resets"):
            if int(m[k]) != 0:
                self.err(f"meta {k} = {m[k]}")

    def summary(self):
        st = {}
        for s in self.ea_signals:
            st[s["exec_status"]] = st.get(s["exec_status"], 0) + 1
        closed = [t for t in self.ea_trades if t["status"] == "CLOSED"]
        r = sum(float(t["r_price"]) for t in closed)
        return (f"{len(self.ea_sweeps)} Sweeps, {len(self.ea_setups)} setups, {len(self.ea_signals)} señales {st}, "
                f"{len(closed)} operaciones cerradas (suma {r:.2f} R), {self.lot_checks} lotes verificados, "
                f"simulación M1 coincide en {getattr(self, 'sim_agree', 0)}/{getattr(self, 'sim_total', 0)} "
                f"({getattr(self, 'sim_ambiguous', 0)} velas ambiguas); funnel y {len(self.clog)} candidatos verificados; "
                f"{len(self.ea_shadow)} virtuales, simulación M1 coincide en {self.v_agree}/{self.v_total - self.v_amb} "
                f"({self.v_amb} ambiguas o en la vela de apertura, {self.v_dis_sell} SELL en desacuerdo); "
                f"tolerancia real/virtual {self.r_tol:g} R{' (ticks reales: signo, D-020)' if self.real_ticks else ''}; "
                f"{self.retry_cases} señales con reintento (D-018), {self.reopen_cases} cierres en la reapertura de las 01:00 "
                f"(D-019/D-022); deslizamiento real−virtual {slippage_text(self.slippage)}")


def validate_export(folder: Path) -> bool:
    metas = sorted(folder.glob("*_entry_meta.csv"))
    if not metas:
        print("No hay exportaciones de Entry (*_entry_meta.csv) en", folder)
        return False
    ok = True
    for mp in metas:
        base = mp.name[: -len("_entry_meta.csv")]
        o = Oracle(folder, base)
        good = o.run()
        ok &= good
        print(f"[{base}] {'OK' if good else 'FALLO'}: {o.summary()}")
    print("RESULTADO:", "OK" if ok else "FALLO", f"({len(metas)} exportaciones)")
    return ok


def main(argv):
    if len(argv) != 1:
        print(__doc__)
        return 2
    return 0 if validate_export(Path(argv[0])) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
