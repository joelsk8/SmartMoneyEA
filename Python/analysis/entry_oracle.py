"""
Oráculo independiente de Entry & Management + Risk Management (docs/definitions.md §10–§14).

A partir de las exportaciones del EA (SmartMoneyEA v0.9.0, InpExportEntry=true), recalcula por su cuenta:
  - §10 vínculo Sweep -> CHOCH M1: vela M1 del extremo, invalidación por mecha, primer CHOCH M1
    de la dirección correspondiente con vela >= la del extremo, Sweep de referencia (el más profundo);
  - §11 vida del setup (siguiente CHOCH M1, mecha más allá del extremo de referencia, primer disparo),
    FVG M1 candidatos (Displacement en la vela 2 ligado al CHOCH del setup), Engulfing M5 de ordinal 1,
    calentamiento y contexto HTF (tendencia de la §2.3 desde los eventos de estructura H4/H1);
  - §12 SL/TP y §13 lote, a partir del precio de mercado exportado en cada señal;
  - §14: una posición a la vez, señales tardías, históricas y duplicados.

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


class Oracle:
    def __init__(self, folder: Path, base: str):
        self.folder, self.base = folder, base
        self.meta = meta(folder / f"{base}_entry_meta.csv")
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
        for k, v in enumerate(self.invs):
            ev.append((int(v["confirmed_at"]), 4, 0, k, v))
        for k, l in enumerate(self.links):
            ev.append((int(l["engulfing_confirmed_at"]), 5, 0, k, l))
        ev = [e for e in ev if e[0] <= self.end]
        ev.sort(key=lambda e: e[:4])
        first_bar = self.bt[0] if self.bt else 0
        mode = int(self.meta["htf_mode"])
        sweeps, alive, recs, sigs = [], [], [], []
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
                    lo, hi = bisect_left(self.bt, bt), bisect_left(self.bt, conf)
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
                     "candidates_invalidated": 0, "candidates_spent": 0, "end_reason": 0, "end_time": 0}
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
                if (x["displacement"] == "1" and x["choch_linked"] == "1" and int(x["choch_bar_time"]) == r["choch_bar_time"]
                        and int(x["choch_direction"]) == r["direction"] and int(x["direction"]) == r["direction"]):
                    state["cands"].append({"bar3": int(x["bar3_time"]), "conf": t, "top": int(x["top_points"]),
                                           "bottom": int(x["bottom_points"]), "warm": int(x["in_warmup"]), "st": 0})
                    r["candidates"] += 1
            elif phase == 4:
                v, r = obj, state["cur"]
                if r is None:
                    continue
                for c in state["cands"]:
                    if c["bar3"] == int(v["fvg_bar3_time"]) and c["st"] == 0:
                        c["st"] = 1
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
                end_cur(3, t)
        return sweeps, recs, sigs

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
        self.compare("Setups", self.ea_setups, linked,
                     ["id", "direction", "choch_bar_time", "choch_confirmed_at", "choch_level", "choch_in_warmup",
                      "htf_h4_at_choch", "htf_h1_at_choch", "linked_at", "sweep_count", "ref_sweep_seq", "ref_timeframe",
                      "ref_extreme_points", "candidates", "candidates_invalidated", "candidates_spent", "end_reason", "end_time"])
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
        self.check_invariants(sweeps, linked, sigs)
        return not self.errors

    # ---------------------------------------------------------------- §12–§14
    def check_execution(self):
        m = self.meta
        start, delay = int(m["start_time"]), int(m["max_delay_seconds"])
        buf, max_sl, rr = int(m["sl_buffer_points"]), int(m["max_sl_points"]), float(m["tp_rr"])
        tp_mode, liq_min = int(m["tp_mode"]), float(m["liq_min_rr"])
        risk_pct, step = float(m["risk_percent"]), float(m["volume_step"])
        vmin, vmax = float(m["volume_min"]), float(m["volume_max"])
        tick_size, tick_value = float(m["tick_size"]), float(m["tick_value"])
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
            bid, ask, stops = int(s["bid_points"]), int(s["ask_points"]), int(s["stops_level_points"])
            spread, x = ask - bid, int(s["extreme_points"])
            if int(s["spread_points"]) != spread:
                self.err(f"señal {sid}: spread")
            entry = ask if d > 0 else bid
            sl = x - buf if d > 0 else x + spread + buf
            dist = entry - sl if d > 0 else sl - entry
            status = "OK"
            if (d > 0 and bid <= sl) or (d < 0 and ask >= sl):
                status = "PRICE_BEYOND_SL"
            elif (bid - sl if d > 0 else sl - ask) < max(stops, 0):
                status = "SL_TOO_CLOSE"
            elif max_sl > 0 and dist > max_sl:
                status = "SL_TOO_FAR"
            tp = None
            if status == "OK":
                if tp_mode == 0:
                    tpd = int(math.floor(rr * dist + 0.5))
                    tp = entry + d * tpd
                else:
                    n = self.nearest(d, bid, ask, self.levels(d, t))
                    if n is None:
                        status = "NO_LIQUIDITY"
                    else:
                        tp = n[0] if d > 0 else n[0] + spread
                        tpd = d * (tp - entry)
                        if tpd < liq_min * dist - 1e-9:
                            status = "LIQ_TOO_CLOSE"
                if status == "OK":
                    gap = tp - bid if d > 0 else ask - tp
                    if tpd <= 0 or gap < max(stops, 1):
                        status = "TP_TOO_CLOSE"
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
            if abs(risk - round(bal * risk_pct / 100.0, 2)) > 0.011:
                self.err(f"señal {sid}: riesgo {risk} != {bal} x {risk_pct}%")
            if abs(lpl - dist * self.point / tick_size * tick_value) > 1e-6 * max(1.0, lpl):
                self.err(f"señal {sid}: pérdida por lote {lpl} != {dist * self.point / tick_size * tick_value}")
            exp = math.floor(bal * risk_pct / 100.0 / lpl / step + 1e-9) * step if lpl > 0 else 0.0
            capped = 0
            if exp < vmin - 1e-12:
                exp = 0.0
            elif exp > vmax + 1e-12:
                exp, capped = math.floor(vmax / step + 1e-9) * step, 1
            self.lot_checks += 1
            if exp == 0.0:
                if ex != "LOT_BELOW_MIN":
                    self.err(f"señal {sid}: lote bajo el mínimo y estado {ex}")
                continue
            if abs(lots - exp) > 1e-9 or int(s["lot_capped"]) != capped:
                self.err(f"señal {sid}: lote EA={lots} oráculo={exp}")
            if lots * lpl > risk + 1e-6:
                self.err(f"señal {sid}: el riesgo real supera el permitido")
            if ex not in ("OPENED", "SIGNAL_ONLY", "NO_MARGIN", "ORDER_FAILED"):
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
        # Simulación con velas M1 (Bid; Ask = Bid + spread de la entrada), SL primero
        spread = int(s["spread_points"])
        i = bisect_left(self.bt, o - o % 60)
        sim = None
        for j in range(i, len(self.bt)):
            if d > 0:
                hs, ht = self.bl[j] <= sl, self.bh[j] >= tp
            else:
                hs, ht = self.bh[j] + spread >= sl, self.bl[j] + spread <= tp
            if hs or ht:
                sim = ("SL" if hs else "TP", self.bt[j], hs and ht)
                break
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
            if int(s["engulfing_bar_time"]) + 300 != t:
                self.err(f"señal {s['setup_id']}: instante distinto del cierre de la vela A")
            if int(s["processed_at"]) < t:
                self.err(f"look-ahead: señal {s['setup_id']} procesada antes de su instante")
        m = self.meta
        counts = {"sweeps": len(sweeps), "setups": len(setups), "signals": len(sigs), "chochs_m1": len(self.chochs),
                  "trades_closed": sum(1 for t in self.ea_trades if t["status"] == "CLOSED")}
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
                f"({getattr(self, 'sim_ambiguous', 0)} velas ambiguas)")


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
