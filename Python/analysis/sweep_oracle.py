"""
Oráculo independiente de Sweep (docs/definitions.md §4, S1–S5).

Reproduce, solo a partir de velas OHLC y de los parámetros (N, k, H, dígitos), las
unidades de liquidez de la §3 (con liquidity_oracle.py) y, sobre ellas, cada versión de
unidad, su primer cruce y los Sweeps. Sirve para:

  1. validar la exportación del EA (SmartMoneyEA v0.4.0, InpExportSweep=true):
         python -I sweep_oracle.py <carpeta_de_exportación>
     compara Sweep a Sweep y unidad a unidad lo que emitió el EA con este oráculo;
  2. contrastar los resultados esperados de MQL5/Tests/TestSweepRules.mq5
     (misma notación de velas que los tests de Liquidity).

Formulación deliberadamente distinta de la del motor MQL5: aquí se construye primero la
vida de cada versión de unidad (vela en que nace y vela en que se sustituye) y después se
busca, unidad por unidad, su primer cruce.

No implementa ciclo de vida, CHOCH ni entradas. Sin dependencias externas.
"""
from __future__ import annotations

import csv
import sys
from dataclasses import dataclass
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from liquidity_oracle import Bar, Oracle  # noqa: E402


@dataclass
class Unit:
    id: int
    kind: str            # SWING | POOL
    side: int            # +1 buy-side (SWING_HIGH / EQH), -1 sell-side (SWING_LOW / EQL)
    pool_id: int
    version: int
    level: float
    zone_low: float
    zone_high: float
    members: list        # índices de vela de los miembros, cronológicos
    has_atr: bool
    atr: float
    tol: float
    born: int            # vela cuyo cierre la creó (elegible desde la vela born + 1)
    retired: int | None = None   # vela cuyo cierre la sustituyó (se evalúa hasta esa vela inclusive)
    cross_bar: int | None = None
    swept: bool = False


@dataclass
class Sweep:
    unit: Unit
    bar: int
    penetration: float
    has_atr: bool
    atr: float
    in_warmup: bool


class SweepOracle:
    def __init__(self, n: int, k: float, horizon: int, digits: int):
        self.liq = Oracle(n, k, horizon, digits)
        self.digits = digits
        self.point = 10.0 ** -digits

    def gt(self, a, b):
        return a - b > 0.5 * self.point

    def lt(self, a, b):
        return b - a > 0.5 * self.point

    def units_from_liquidity(self, events) -> list[Unit]:
        """§3.5 + S5: vida de cada versión de unidad a partir de los eventos de la §3."""
        units: list[Unit] = []
        loose: dict[tuple, Unit] = {}       # (side, bar del swing) -> unidad individual vigente
        current: dict[int, Unit] = {}       # pool_id -> versión vigente

        def new(**kw):
            u = Unit(id=len(units) + 1, **kw)
            units.append(u)
            return u

        for e in events:                    # orden de emisión de Liquidity
            c = e.confirm_bar
            common = dict(side=e.swing_type, has_atr=e.has_atr, atr=e.atr, tol=e.tol, born=c)
            if e.kind == "SWING":
                loose[(e.swing_type, e.swing_bar)] = new(kind="SWING", pool_id=-1, version=0, level=e.swing_price,
                                                         zone_low=e.swing_price, zone_high=e.swing_price,
                                                         members=[e.swing_bar], **common)
                continue
            loose.pop((e.swing_type, e.swing_bar)).retired = c
            if e.kind == "POOL_FORMED":
                loose.pop((e.swing_type, e.prev_bar)).retired = c
                members, version = [e.prev_bar, e.swing_bar], 1
            else:
                prev = current[e.pool_id]
                prev.retired = c
                members, version = prev.members + [e.swing_bar], prev.version + 1
            current[e.pool_id] = new(kind="POOL", pool_id=e.pool_id, version=version, level=e.level,
                                     zone_low=e.zone_low, zone_high=e.zone_high, members=members, **common)
        return units

    def run(self, bars: list[Bar]):
        events, _, _, swings = self.liq.run(bars)
        units = self.units_from_liquidity(events)
        trs = self.liq.true_ranges(bars)
        wb = self.liq.warmup_bar()
        sweeps: list[Sweep] = []
        for u in units:
            last = len(bars) - 1 if u.retired is None else u.retired
            for j in range(u.born + 1, last + 1):           # S3: desde la vela siguiente a su nacimiento
                b = bars[j]
                if not (self.gt(b.high, u.level) if u.side > 0 else self.lt(b.low, u.level)):
                    continue                                 # S4: igualar no es cruzar
                u.cross_bar = j
                u.swept = (not self.gt(b.close, u.level)) if u.side > 0 else (not self.lt(b.close, u.level))
                if u.swept:                                  # S1
                    pen = round((b.high - u.level) if u.side > 0 else (u.level - b.low), self.digits)
                    atr = self.liq.atr_at(trs, j)
                    sweeps.append(Sweep(u, j, pen, atr is not None, atr or 0.0, j < wb))
                break                                        # S4: un solo primer cruce
        sweeps.sort(key=lambda s: (s.bar, -s.unit.side, s.unit.id))
        return sweeps, units, events, swings


# --- Notación de velas de los tests (LiquidityTestFramework.mqh) ----------------
def build_bars(dsl: str) -> list[Bar]:
    def cents(s):
        return round(float(s) * 100)

    mode, cur, out = +1, None, []

    def marked(v):
        nonlocal cur
        out.append((v - 1000, v, v - 2000, v - 1000) if mode > 0 else (v + 1000, v + 2000, v, v + 1000))
        cur = v

    for tok in dsl.split():
        if tok in ("M+", "M-"):
            mode = +1 if tok == "M+" else -1
        elif tok[0] == "F":
            cnt, v = tok[1:].split("@")
            for _ in range(int(cnt)):
                marked(cents(v))
        elif tok[0] == "P":
            marked(cents(tok[1:]))
        elif tok[0] == "R":
            t = cents(tok[1:])
            d = t - cur
            ad = abs(d)
            steps = (ad + 999) // 1000
            frm = cur
            for i in range(1, steps + 1):
                off = (ad * i) // steps
                marked(frm - off if d < 0 else frm + off)
        elif tok[0] == "B":
            o, h, lo, c = (cents(x) for x in tok[1:].split("/"))
            out.append((o, h, lo, c))
            cur = h if mode > 0 else lo
        else:
            raise ValueError(f"token desconocido: {tok}")
    return [Bar(i, i + 1, o / 100.0, h / 100.0, lo / 100.0, c / 100.0) for i, (o, h, lo, c) in enumerate(out)]


def unit_tag(u: Unit) -> str:
    return f"s{u.members[0]}" if u.kind == "SWING" else f"p{u.pool_id}v{u.version}"


def canonical(dsl: str, n: int, k: float, h: int, side_filter: int):
    """Mismo texto canónico que SweepTestFramework.mqh."""
    orc = SweepOracle(n, k, h, 2)
    bars = build_bars(dsl)
    sweeps, units, _, _ = orc.run(bars)
    keep = lambda s: side_filter == 0 or (side_filter > 0) == (s > 0)
    pen = {s.unit.id: s.penetration for s in sweeps}
    out = []
    crossed = sorted((u for u in units if u.cross_bar is not None and keep(u.side)),
                     key=lambda u: (u.cross_bar, -u.side, u.id))
    for u in crossed:
        sd = "H" if u.side > 0 else "L"
        if u.swept:
            out.append(f"{u.cross_bar} SWP {sd} {unit_tag(u)} lv{u.level:.2f} pen{pen[u.id]:.2f}")
        else:
            out.append(f"{u.cross_bar} CRS {sd} {unit_tag(u)} lv{u.level:.2f}")
    states = []
    for u in units:
        if not keep(u.side):
            continue
        sd = "H" if u.side > 0 else "L"
        until = "-" if u.retired is None else str(u.retired)
        res = "open" if u.cross_bar is None else (f"swept{u.cross_bar}" if u.swept else f"crossed{u.cross_bar}")
        states.append(f"u{u.id} {sd} {unit_tag(u)} lv{u.level:.2f} from{u.born} until{until} {res}")
    return out, states, sweeps, bars


# --- Validación de la exportación del EA ---------------------------------------
def _read_csv(path: Path) -> list[dict]:
    with path.open(newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def validate_export(folder: Path) -> bool:
    ok_all = True
    metas = sorted(folder.glob("*_sweep_meta.csv"))
    if not metas:
        print(f"No hay archivos *_sweep_meta.csv en {folder}")
        return False
    for meta_path in metas:
        prefix = meta_path.name[: -len("_sweep_meta.csv")]
        smeta = {r["key"]: r["value"] for r in _read_csv(meta_path)}
        lmeta = {r["key"]: r["value"] for r in _read_csv(folder / f"{prefix}_meta.csv")}
        n, k, h, digits = int(lmeta["strength"]), float(lmeta["k"]), int(lmeta["horizon"]), int(lmeta["digits"])
        rows = _read_csv(folder / f"{prefix}_bars.csv")
        bars = [Bar(int(r["time"]), int(r["close_time"]), float(r["open"]), float(r["high"]),
                    float(r["low"]), float(r["close"])) for r in rows]
        orc = SweepOracle(n, k, h, digits)
        sweeps, units, _, _ = orc.run(bars)
        t = [b.time for b in bars]
        ct = [b.close_time for b in bars]
        half = 0.5 * orc.point
        mism = 0

        def report(msg):
            nonlocal mism
            mism += 1
            if mism <= 10:
                print(f"[{prefix}] {msg}")

        # --- Unidades (todas las versiones y su primer cruce)
        gu = _read_csv(folder / f"{prefix}_sweep_units.csv")
        if len(gu) != len(units):
            report(f"ERROR: {len(gu)} unidades exportadas, oráculo {len(units)}")
        for g, u in zip(gu, units):
            p = []
            if int(g["unit_id"]) != u.id: p.append("id")
            if g["unit_kind"] != u.kind: p.append("kind")
            if int(g["side"]) != u.side: p.append("side")
            if int(g["pool_id"]) != u.pool_id: p.append("pool_id")
            if int(g["version"]) != u.version: p.append("version")
            if abs(float(g["level"]) - u.level) >= half: p.append("level")
            if abs(float(g["zone_low"]) - u.zone_low) >= half or abs(float(g["zone_high"]) - u.zone_high) >= half:
                p.append("zone")
            if int(g["member_count"]) != len(u.members): p.append("member_count")
            if g["members"] != ";".join(str(t[m]) for m in u.members): p.append("members")
            if int(g["active_from"]) != ct[u.born]: p.append("active_from")
            if int(g["active_until"]) != (0 if u.retired is None else ct[u.retired]): p.append("active_until")
            if (g["crossed"] == "1") != (u.cross_bar is not None): p.append("crossed")
            if (g["swept"] == "1") != u.swept: p.append("swept")
            if int(g["cross_bar_time"]) != (0 if u.cross_bar is None else t[u.cross_bar]): p.append("cross_bar_time")
            if p:
                report(f"unidad {u.id}: difiere en {p}\n   EA:      {g}\n   oráculo: {u}")

        # --- Sweeps
        gs = _read_csv(folder / f"{prefix}_sweeps.csv")
        if len(gs) != len(sweeps):
            report(f"ERROR: {len(gs)} sweeps exportados, oráculo {len(sweeps)}")
        for i, (g, s) in enumerate(zip(gs, sweeps)):
            u, b = s.unit, bars[s.bar]
            p = []
            if int(g["unit_id"]) != u.id: p.append("unit_id")
            if int(g["side"]) != u.side: p.append("side")
            if g["unit_kind"] != u.kind: p.append("kind")
            if int(g["pool_id"]) != u.pool_id or int(g["version"]) != u.version: p.append("pool/version")
            if abs(float(g["level"]) - u.level) >= half: p.append("level")
            if g["members"] != ";".join(str(t[m]) for m in u.members): p.append("members")
            if abs(float(g["tol"]) - u.tol) > 1e-9 * max(1.0, abs(u.tol)): p.append("tol")
            if int(g["unit_active_from"]) != ct[u.born]: p.append("unit_active_from")
            if int(g["bar_time"]) != b.time or int(g["confirmed_at"]) != b.close_time: p.append("vela")
            if int(g["bar_index"]) != s.bar: p.append("bar_index")
            if abs(float(g["penetration"]) - s.penetration) >= half: p.append("penetration")
            if (g["has_atr"] == "1") != s.has_atr: p.append("has_atr")
            if abs(float(g["atr"]) - s.atr) > 1e-9 * max(1.0, abs(s.atr)): p.append("atr")
            if (g["in_warmup"] == "1") != s.in_warmup: p.append("in_warmup")
            # anti-lookahead: la unidad era conocible antes de que abriera la vela que la barre
            if int(g["unit_active_from"]) > int(g["bar_time"]): p.append("LOOKAHEAD")
            if p:
                report(f"sweep #{i}: difiere en {p}\n   EA:      {g}\n   oráculo: unidad {u.id} vela {s.bar}")

        # --- Invariantes S4/S5: un Sweep como mucho por versión
        ids = [int(g["unit_id"]) for g in gs]
        if len(ids) != len(set(ids)):
            report("ERROR: hay versiones con más de un Sweep")

        wb = orc.liq.warmup_bar()
        wexp = ct[wb] if wb < len(bars) else 0
        if int(smeta.get("warmup_end", "0")) != wexp:
            report(f"ERROR: fin de calentamiento {smeta.get('warmup_end')} != oráculo {wexp}")
        if int(smeta.get("anomalies", "0")) != 0:
            report(f"ERROR: el motor registró {smeta.get('anomalies')} anomalías")

        crossings = sum(1 for u in units if u.cross_bar is not None)
        after = sum(1 for s in sweeps if not s.in_warmup)
        by_kind = {kd: sum(1 for s in sweeps if s.unit.kind == kd) for kd in ("SWING", "POOL")}
        status = "OK" if mism == 0 else f"{mism} DIFERENCIAS"
        print(f"[{prefix}] {status}: {len(bars)} velas, {len(units)} unidades, {crossings} primeros cruces, "
              f"{len(sweeps)} sweeps ({by_kind['SWING']} swing, {by_kind['POOL']} pool; {after} tras el calentamiento)")
        ok_all &= mism == 0
    return ok_all


if __name__ == "__main__":
    if len(sys.argv) == 7 and sys.argv[1] == "--case":
        # python sweep_oracle.py --case "<notación>" N k H filtro
        dsl, n, k, h, flt = sys.argv[2], int(sys.argv[3]), float(sys.argv[4]), int(sys.argv[5]), int(sys.argv[6])
        out, states, _, _ = canonical(dsl, n, k, h, flt)
        print("\n".join(out))
        print("--")
        print("\n".join(states))
        sys.exit(0)
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(2)
    sys.exit(0 if validate_export(Path(sys.argv[1])) else 1)
