"""
Oráculo independiente de la formación de Liquidity (docs/definitions.md §1 y §3).

Reproduce, solo a partir de velas OHLC y de los parámetros (N, k, H, dígitos), los
swings brutos (§1) y todos los eventos de Liquidity (§3): SWING, POOL_FORMED y
POOL_EXTENDED. Sirve para:

  1. validar la exportación del EA (SmartMoneyEA v0.3.0, InpExportLiquidity=true):
         python liquidity_oracle.py <carpeta_de_exportación>
     compara evento a evento lo que emitió el EA con lo que produce este oráculo;
  2. contrastar los resultados esperados de MQL5/Tests/TestLiquidityRules.mq5
     (se usó así al escribirlos, con la misma notación de velas).

No implementa ciclo de vida ni Sweep. Sin dependencias externas.
"""
from __future__ import annotations

import csv
import math
import sys
from dataclasses import dataclass, field
from pathlib import Path

ATR_PERIOD = 14


@dataclass
class Bar:
    time: int        # apertura (epoch) o simplemente el índice en datos sintéticos
    close_time: int  # cierre = apertura de la vela siguiente
    open: float
    high: float
    low: float
    close: float


@dataclass
class Swing:
    kind: int        # +1 SWING_HIGH, -1 SWING_LOW
    bar: int         # índice de la vela del swing
    price: float
    confirm_bar: int  # índice de la vela cuyo cierre lo confirma (bar + N)


@dataclass
class Event:
    kind: str        # SWING | POOL_FORMED | POOL_EXTENDED
    swing_type: int
    confirm_bar: int
    swing_bar: int
    swing_price: float
    pool_id: int = -1
    level: float = 0.0
    level_before: float = 0.0
    zone_low: float = 0.0
    zone_high: float = 0.0
    members: int = 0
    prev_bar: int = -1
    age: int = -1
    has_atr: bool = False
    atr: float = 0.0
    tol: float = 0.0


@dataclass
class Pool:
    id: int
    kind: int
    zone_low: float
    zone_high: float
    members: list = field(default_factory=list)   # índices de vela de los miembros
    last_bar: int = -1
    last_confirm: int = -1

    @property
    def level(self) -> float:
        return self.zone_high if self.kind > 0 else self.zone_low


def detect_swings(bars: list[Bar], n: int) -> list[Swing]:
    """§1: swings estrictos, en orden de confirmación (y SH antes que SL en la misma vela)."""
    out = []
    for i in range(n, len(bars) - n):
        hi = bars[i].high
        lo = bars[i].low
        if all(bars[i - k].high < hi and bars[i + k].high < hi for k in range(1, n + 1)):
            out.append(Swing(+1, i, hi, i + n))
        if all(bars[i - k].low > lo and bars[i + k].low > lo for k in range(1, n + 1)):
            out.append(Swing(-1, i, lo, i + n))
    return out


class Oracle:
    def __init__(self, n: int, k: float, horizon: int, digits: int):
        self.n, self.k, self.h, self.digits = n, k, horizon, digits
        self.point = 10.0 ** -digits

    # --- comparaciones (§3.7) -------------------------------------------------
    def gt(self, a: float, b: float) -> bool:
        return a - b > 0.5 * self.point

    def lt(self, a: float, b: float) -> bool:
        return b - a > 0.5 * self.point

    def range_ok(self, hi: float, lo: float, tol: float) -> bool:
        return round(hi - lo, self.digits) <= tol + 1e-6 * self.point

    # --- §3.2 -----------------------------------------------------------------
    def true_ranges(self, bars: list[Bar]) -> list[float | None]:
        trs: list[float | None] = [None]
        for j in range(1, len(bars)):
            b, pc = bars[j], bars[j - 1].close
            trs.append(round(max(b.high - b.low, abs(b.high - pc), abs(b.low - pc)), self.digits))
        return trs

    def atr_at(self, trs, c: int):
        if c + 1 < ATR_PERIOD + 1:
            return None
        s = 0.0
        for j in range(c - ATR_PERIOD + 1, c + 1):
            s += trs[j]
        return s / ATR_PERIOD

    def warmup_bar(self) -> int:
        return self.h + 2 * self.n + 1

    # --- §3.3–§3.6 ------------------------------------------------------------
    def eligible(self, bars, kind, zone_hi, zone_lo, last_bar, price, s_bar, tol):
        between = s_bar - last_bar - 1
        if between < 0 or between > self.h:
            return None
        nh, nl = max(zone_hi, price), min(zone_lo, price)
        if not self.range_ok(nh, nl, tol):
            return None
        for j in range(last_bar + 1, s_bar):
            if kind > 0 and self.gt(bars[j].high, nh):
                return None
            if kind < 0 and self.lt(bars[j].low, nl):
                return None
        return nh, nl, between

    def run(self, bars: list[Bar], swings: list[Swing] | None = None):
        if swings is None:
            swings = detect_swings(bars, self.n)
        trs = self.true_ranges(bars)
        events: list[Event] = []
        pools: list[Pool] = []
        loose: dict[tuple, bool] = {}          # (kind, bar) -> suelto
        joined: dict[tuple, tuple] = {}        # (kind, bar) -> (pool_id, confirm_bar de entrada)
        order: list[Swing] = []                # swings ya procesados, en orden

        by_confirm: dict[int, list[Swing]] = {}
        for s in swings:
            by_confirm.setdefault(s.confirm_bar, []).append(s)

        for c in range(len(bars)):
            batch = sorted(by_confirm.get(c, []), key=lambda s: -s.kind)   # SH -> SL
            atr = self.atr_at(trs, c)
            for s in batch:
                has_atr = atr is not None
                tol = self.k * atr if has_atr else 0.0
                base = dict(swing_type=s.kind, confirm_bar=c, swing_bar=s.bar, swing_price=s.price,
                            has_atr=has_atr, atr=atr if has_atr else 0.0, tol=tol)
                events.append(Event("SWING", **base))
                if has_atr:
                    best = None
                    for p in pools:
                        if p.kind != s.kind:
                            continue
                        r = self.eligible(bars, s.kind, p.zone_high, p.zone_low, p.last_bar, s.price, s.bar, tol)
                        if r and (best is None or p.last_confirm > best[0].last_confirm):
                            best = (p, r)
                    if best:
                        p, (nh, nl, between) = best
                        before, prev = p.level, p.last_bar
                        p.zone_high, p.zone_low = nh, nl
                        p.members.append(s.bar)
                        p.last_bar, p.last_confirm = s.bar, c
                        joined[(s.kind, s.bar)] = (p.id, c)
                        events.append(Event("POOL_EXTENDED", **base, pool_id=p.id, level=p.level, level_before=before,
                                            zone_low=nl, zone_high=nh, members=len(p.members), prev_bar=prev, age=between))
                    else:
                        for o in reversed(order):
                            if s.bar - o.bar - 1 > self.h:
                                break
                            if o.kind != s.kind or not loose.get((o.kind, o.bar)):
                                continue
                            r = self.eligible(bars, s.kind, o.price, o.price, o.bar, s.price, s.bar, tol)
                            if not r:
                                continue
                            nh, nl, between = r
                            p = Pool(len(pools) + 1, s.kind, nl, nh, [o.bar, s.bar], s.bar, c)
                            pools.append(p)
                            loose[(o.kind, o.bar)] = False
                            joined[(o.kind, o.bar)] = (p.id, c)
                            joined[(s.kind, s.bar)] = (p.id, c)
                            events.append(Event("POOL_FORMED", **base, pool_id=p.id, level=p.level, zone_low=nl,
                                                zone_high=nh, members=2, prev_bar=o.bar, age=between))
                            break
                loose[(s.kind, s.bar)] = (s.kind, s.bar) not in joined
                order.append(s)
        return events, pools, joined, swings


# --- Validación de la exportación del EA ---------------------------------------
def _read_csv(path: Path) -> list[dict]:
    with path.open(newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def validate_export(folder: Path) -> bool:
    ok_all = True
    metas = sorted(p for p in folder.glob("*_meta.csv")
                   if not p.name.endswith(("_sweep_meta.csv", "_choch_meta.csv", "_disp_meta.csv", "_fvg_meta.csv", "_cf_meta.csv", "_entry_meta.csv")))
    if not metas:
        print(f"No hay archivos *_meta.csv en {folder}")
        return False
    for meta_path in metas:
        prefix = meta_path.name[: -len("_meta.csv")]
        meta = {r["key"]: r["value"] for r in _read_csv(meta_path)}
        n, k, h, digits = int(meta["strength"]), float(meta["k"]), int(meta["horizon"]), int(meta["digits"])
        rows = _read_csv(folder / f"{prefix}_bars.csv")
        bars = [Bar(int(r["time"]), int(r["close_time"]), float(r["open"]), float(r["high"]),
                    float(r["low"]), float(r["close"])) for r in rows]
        idx = [int(r["bar_index"]) for r in rows]
        if idx != list(range(len(idx))):
            print(f"[{prefix}] ERROR: índices de vela no consecutivos")
            ok_all = False
            continue
        got = _read_csv(folder / f"{prefix}_events.csv")
        oracle = Oracle(n, k, h, digits)
        exp, pools, _, swings = oracle.run(bars)

        time_of = [b.time for b in bars]
        mism = 0
        if len(got) != len(exp):
            print(f"[{prefix}] ERROR: {len(got)} eventos exportados, oráculo {len(exp)}")
            mism += 1
        for i, (g, e) in enumerate(zip(got, exp)):
            problems = []
            def chk(name, cond):
                if not cond:
                    problems.append(name)
            chk("tipo", g["type"] == e.kind)
            chk("swing_type", int(g["swing_type"]) == e.swing_type)
            chk("confirmed_at", int(g["confirmed_at"]) == bars[e.confirm_bar].close_time)
            chk("swing_time", int(g["swing_time"]) == time_of[e.swing_bar])
            chk("swing_bar_index", int(g["swing_bar_index"]) == e.swing_bar)
            chk("swing_price", abs(float(g["swing_price"]) - e.swing_price) < 0.5 * oracle.point)
            chk("pool_id", int(g["pool_id"]) == e.pool_id)
            chk("level", abs(float(g["level"]) - e.level) < 0.5 * oracle.point)
            chk("level_before", abs(float(g["level_before"]) - e.level_before) < 0.5 * oracle.point)
            chk("zone", abs(float(g["zone_low"]) - e.zone_low) < 0.5 * oracle.point and
                abs(float(g["zone_high"]) - e.zone_high) < 0.5 * oracle.point)
            chk("members", int(g["member_count"]) == e.members)
            chk("prev_bar", int(g["prev_member_bar_index"]) == e.prev_bar)
            chk("age", int(g["age_bars"]) == e.age)
            chk("has_atr", (g["has_atr"] == "1") == e.has_atr)
            chk("atr", abs(float(g["atr"]) - e.atr) <= 1e-9 * max(1.0, abs(e.atr)))
            chk("tol", abs(float(g["tol"]) - e.tol) <= 1e-9 * max(1.0, abs(e.tol)))
            if problems:
                mism += 1
                if mism <= 10:
                    print(f"[{prefix}] evento #{i}: difiere en {problems}\n   EA:      {g}\n   oráculo: {e}")
        wb = oracle.warmup_bar()
        wexp = bars[wb].close_time if wb < len(bars) else 0
        if int(meta.get("warmup_end", "0")) != wexp:
            print(f"[{prefix}] ERROR: fin de calentamiento {meta.get('warmup_end')} != oráculo {wexp}")
            mism += 1
        n_pools = sum(1 for e in exp if e.kind == "POOL_FORMED")
        n_ext = sum(1 for e in exp if e.kind == "POOL_EXTENDED")
        status = "OK" if mism == 0 else f"{mism} DIFERENCIAS"
        print(f"[{prefix}] {status}: {len(bars)} velas, {len(swings)} swings, {n_pools} pools formados, "
              f"{n_ext} ampliaciones, {len(exp)} eventos (N={n} k={k} H={h})")
        ok_all &= mism == 0
    return ok_all


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(2)
    sys.exit(0 if validate_export(Path(sys.argv[1])) else 1)
