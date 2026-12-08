"""
Oráculo independiente de Mitigation (docs/definitions.md §8) y Engulfing M5 (§9).

Reproduce, solo a partir de velas OHLC y de (N, k, dígitos):
  - por timeframe: CHOCH (choch_oracle.py), Displacements (displacement_oracle.py) y FVG (fvg_oracle.py);
  - Mitigation: primer toque con mecha del borde cercano por una vela M1 que abre desde el
    confirmedAt del FVG (alcista Low <= top, bajista High >= bottom). Invalidación: primer cierre
    M1 más allá del borde lejano (alcista Close < bottom, bajista Close > top);
  - Engulfing M5 (cuerpos): alcista C_P < O_P, C_A > O_A, O_A <= C_P, C_A > O_P (bajista simétrico);
  - confirmación: Engulfing de la misma dirección con confirmedAt >= mitigación y < invalidación,
    todos con ordinal; datos de la ventana.

Formulación distinta de la del EA: el primer toque y el primer cierre se buscan con árboles de
segmentos (mínimos/máximos) sobre toda la serie M1, y las ventanas con búsqueda binaria sobre la
lista de Engulfings, en lugar de recorrer las velas una a una con FVG activos.

Uso:
  1. validar la exportación del EA (SmartMoneyEA v0.8.0, InpExportConfirmation=true):
         python -I confirmation_oracle.py <carpeta_de_exportación>
  2. contrastar los esperados de MQL5/Tests/TestConfirmationRules.mq5:
         python -I confirmation_oracle.py --case <archivo_de_caso>
     (ver run_case: líneas "FVG tf dir confirmedAt top bottom", "M1 t O H L C", "M5 t O H L C [P]",
      "CHOCH tf dir confirmedAt" con tiempos en minutos y precios en puntos).

No implementa entradas ni gestión. Sin dependencias externas.
"""
from __future__ import annotations

import sys
from bisect import bisect_left, bisect_right
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from choch_oracle import Structure, chochs_of, detect_swings  # noqa: E402
from displacement_oracle import _bars, _read, displacements  # noqa: E402
from fvg_oracle import fvgs  # noqa: E402

TF_SECONDS = {"PERIOD_H4": 14400, "PERIOD_H1": 3600, "PERIOD_M30": 1800, "PERIOD_M15": 900, "PERIOD_M5": 300,
              "PERIOD_M1": 60}
TF_RANK = {tf: i for i, tf in enumerate(TF_SECONDS)}
FAR = 1 << 62


class SegTree:
    """Primer índice >= i cuyo valor es <= x (sobre los valores dados; para máximos, negarlos)."""

    def __init__(self, vals):
        self.n = 1
        while self.n < max(1, len(vals)):
            self.n *= 2
        self.t = [FAR] * (2 * self.n)
        self.t[self.n:self.n + len(vals)] = vals
        for i in range(self.n - 1, 0, -1):
            self.t[i] = min(self.t[2 * i], self.t[2 * i + 1])

    def first_le(self, i, x):
        return self._go(1, 0, self.n, i, x)

    def _go(self, node, lo, hi, i, x):
        if hi <= i or self.t[node] > x:
            return -1
        if hi - lo == 1:
            return lo
        mid = (lo + hi) // 2
        r = self._go(2 * node, lo, mid, i, x)
        return r if r >= 0 else self._go(2 * node + 1, mid, hi, i, x)


def confirmation(m1, m5, fvg_list, chochs, warm, point):
    """m1/m5: velas (time, close_time, open, high, low, close[, primed]) en puntos enteros.
    fvg_list: dicts con tf, direction, bar3_time, confirmed_at, top_points, bottom_points, displacement,
    choch_linked, ordinal. chochs: tf -> lista (dirección, confirmedAt). warm: tf -> fin del calentamiento o None."""
    inw = lambda tf, t: warm.get(tf) is None or t < warm[tf]
    times = [b["time"] for b in m1]
    lows, highs = SegTree([b["low"] for b in m1]), SegTree([-b["high"] for b in m1])
    clo_min, clo_max = SegTree([b["close"] for b in m1]), SegTree([-b["close"] for b in m1])
    key = lambda f: (f["confirmed_at"], TF_RANK[f["tf"]], f["bar3_time"])
    mits, invs = [], []
    for f in sorted(fvg_list, key=key):
        s = bisect_left(times, f["confirmed_at"])               # primera vela M1 que abre desde el confirmedAt
        T, B, d = f["top_points"], f["bottom_points"], f["direction"]
        j = lows.first_le(s, T) if d > 0 else highs.first_le(s, -B)
        if j < 0 or j >= len(m1):
            continue
        b = m1[j]
        k = clo_min.first_le(j, B - 1) if d > 0 else clo_max.first_le(j, -(T + 1))
        k = k if 0 <= k < len(m1) else -1
        pen = T - b["low"] if d > 0 else b["high"] - B
        age = b["close_time"] - f["confirmed_at"]
        mits.append({"f": f, "j": j, "k": k, "row": {
            "fvg_timeframe": f["tf"], "fvg_direction": d, "fvg_bar3_time": f["bar3_time"],
            "fvg_confirmed_at": f["confirmed_at"], "fvg_top_points": T, "fvg_bottom_points": B,
            "fvg_displacement": f["displacement"], "fvg_choch_linked": f["choch_linked"], "fvg_ordinal": f["ordinal"],
            "bar_time": b["time"], "confirmed_at": b["close_time"], "penetration_points": pen,
            "reached_midpoint": int(2 * b["low"] <= T + B) if d > 0 else int(2 * b["high"] >= T + B),
            "reached_far_edge": int(b["low"] <= B) if d > 0 else int(b["high"] >= T),
            "closed_inside": int(B <= b["close"] <= T), "invalidated_same_bar": int(k == j),
            "age_seconds": age, "age_m1_bars": j - s + 1, "age_tf_periods": age // TF_SECONDS[f["tf"]],
            "in_warmup": int(inw(f["tf"], b["close_time"]))}})
    mits.sort(key=lambda m: (m["row"]["confirmed_at"], key(m["f"])))
    for i, m in enumerate(mits):
        m["row"] = {"id": i, **m["row"]}
        if m["k"] >= 0:
            c = m1[m["k"]]
            invs.append(((c["close_time"], key(m["f"])), {
                "mitigation_id": i, "fvg_timeframe": m["f"]["tf"], "fvg_direction": m["f"]["direction"],
                "fvg_bar3_time": m["f"]["bar3_time"], "fvg_confirmed_at": m["f"]["confirmed_at"],
                "mitigation_confirmed_at": m["row"]["confirmed_at"], "bar_time": c["time"], "confirmed_at": c["close_time"],
                "same_bar_as_mitigation": int(m["k"] == m["j"]), "age_seconds": c["close_time"] - m["f"]["confirmed_at"],
                "in_warmup": int(inw(m["f"]["tf"], c["close_time"]))}))
    invs = [r for _, r in sorted(invs, key=lambda x: x[0])]

    # Engulfings M5 (evento base)
    engs = []
    for i in range(1, len(m5)):
        P, A = m5[i - 1], m5[i]
        if A["primed"]:
            continue
        d = 0
        if P["close"] < P["open"] and A["close"] > A["open"] and A["open"] <= P["close"] and A["close"] > P["open"]:
            d = 1
        elif P["close"] > P["open"] and A["close"] < A["open"] and A["open"] >= P["close"] and A["close"] < P["open"]:
            d = -1
        if d:
            engs.append({"direction": d, "prev_bar_time": P["time"], "bar_time": A["time"], "confirmed_at": A["close_time"],
                         "in_warmup": int(inw("PERIOD_M5", A["close_time"])),
                         "_lo": min(P["low"], A["low"]), "_hi": max(P["high"], A["high"])})
    m5_closes = [b["close_time"] for b in m5 if not b["primed"]]
    by_dir = {d: [e for e in engs if e["direction"] == d] for d in (1, -1)}
    by_dir_t = {d: [e["confirmed_at"] for e in by_dir[d]] for d in (1, -1)}
    ch_t = {(tf, d): sorted(t for dd, t in lst if dd == d) for tf, lst in chochs.items() for d in (1, -1)}
    fvg_t = {}
    for f in fvg_list:
        fvg_t.setdefault(f["tf"], []).append(f["confirmed_at"])
    for v in fvg_t.values():
        v.sort()
    any_in = lambda lst, a, b: bisect_right(lst, a) < len(lst) and lst[bisect_right(lst, a)] <= b

    links = []
    for m in mits:
        f, r = m["f"], m["row"]
        d, mc = f["direction"], r["confirmed_at"]
        end = m1[m["k"]]["close_time"] if m["k"] >= 0 else FAR
        lst, lt = by_dir[d], by_dir_t[d]
        for o, e in enumerate(lst[bisect_left(lt, mc):bisect_left(lt, end)], start=1):
            ec = e["confirmed_at"]
            links.append(((ec, key(f)), {
                "engulfing_bar_time": e["bar_time"], "engulfing_confirmed_at": ec, "direction": d,
                "mitigation_id": r["id"], "fvg_timeframe": f["tf"], "fvg_bar3_time": f["bar3_time"],
                "fvg_confirmed_at": f["confirmed_at"], "mitigation_confirmed_at": mc, "ordinal": o,
                "m5_bars_since_mitigation": bisect_left(m5_closes, ec) - bisect_left(m5_closes, mc),
                "mitigation_inside_a": int(e["bar_time"] < mc),
                "opposite_choch_since": int(any_in(ch_t.get((f["tf"], -d), []), mc, ec)),
                "new_fvg_since": int(any_in(fvg_t.get(f["tf"], []), mc, ec)),
                "touches_zone": int(e["_lo"] <= f["top_points"]) if d > 0 else int(e["_hi"] >= f["bottom_points"]),
                "in_warmup": int(inw(f["tf"], ec))}))
    links = [r for _, r in sorted(links, key=lambda x: x[0])]
    for e in engs:
        del e["_lo"], e["_hi"]
    return [m["row"] for m in mits], invs, engs, links


# ----------------------------------------------------------------------------------------
def tf_layers(folder: Path, prefix: str):
    """§1 + §2 + §5 + §6 + §7 de un timeframe desde OHLC."""
    fm = {r["key"]: r["value"] for r in _read(folder / f"{prefix}_fvg_meta.csv")}
    dm = {r["key"]: r["value"] for r in _read(folder / f"{prefix}_disp_meta.csv")}
    cm = {r["key"]: r["value"] for r in _read(folder / f"{prefix}_choch_meta.csv")}
    tf, point, k, n = fm["timeframe"], float(fm["point"]), float(dm["k"]), int(cm["strength"])
    sbars = _bars(folder / f"{prefix}_struct_bars.csv", "fed")
    fed = [b for b in sbars if b["fed"]]
    start = fed[0]["close_time"]
    by_close: dict[int, list] = {}
    for s in detect_swings(sbars, n):
        if s.confirmed_at >= start:
            by_close.setdefault(s.confirmed_at, []).append(s)
    st = Structure()
    for b in fed:
        st.close(b["time"], b["close_time"], b["close"], by_close.get(b["close_time"], []))
    chochs_by_bar: dict[int, list] = {}
    chl = []
    for c in chochs_of(st.events, st.warmup_end):
        chochs_by_bar.setdefault(c[1], []).append((c[0], c[1], c[2]))
        chl.append((c[0], c[2]))
    dbars = _bars(folder / f"{prefix}_disp_bars.csv", "primed")
    first = next((i for i, b in enumerate(dbars) if not b["primed"]), len(dbars))
    disps = displacements(dbars, k, point, chochs_by_bar, st.warmup_end, first)
    fl = [{"tf": tf, **f} for f in fvgs(dbars, point, disps, st.warmup_end, first)]
    return tf, fl, chl, st.warmup_end, int(fm["fvgs"])


def _pts_bars(path: Path, point: float, primed: bool):
    p = lambda x: int(round(float(x) / point))
    return [{"time": int(r["time"]), "close_time": int(r["close_time"]), "open": p(r["open"]), "high": p(r["high"]),
             "low": p(r["low"]), "close": p(r["close"]), "primed": primed and r["primed"] == "1"} for r in _read(path)]


def validate_prefix(base: str, folder: Path) -> bool:
    meta = {r["key"]: r["value"] for r in _read(folder / f"{base}_cf_meta.csv")}
    point = float(meta["point"])
    errors: list[str] = []
    err = errors.append

    fvg_list, chochs, warm = [], {}, {}
    for fm in sorted(folder.glob(f"{base}_*_fvg_meta.csv")):
        tf, fl, chl, we, n_ea = tf_layers(folder, fm.name[: -len("_fvg_meta.csv")])
        if len(fl) != n_ea:
            err(f"{tf}: FVG del EA {n_ea}, oráculo {len(fl)}")
        fvg_list += fl
        chochs[tf] = chl
        warm[tf] = we
    if len(warm) != 6:
        err(f"se esperaban 6 timeframes, hay {len(warm)}")

    m1 = _pts_bars(folder / f"{base}_cf_m1_bars.csv", point, False)
    m5 = _pts_bars(folder / f"{base}_cf_m5_bars.csv", point, True)
    for name, bars in (("M1", m1), ("M5", m5)):
        for a, b in zip(bars, bars[1:]):
            if a["close_time"] != b["time"]:
                err(f"velas {name} no contiguas en {a['time']}")
                break
    start = int(meta["start"])
    if not fvg_list or start != min(f["confirmed_at"] for f in fvg_list):
        err("el inicio no es el confirmedAt del primer FVG")
    if m1 and m1[0]["time"] < start:
        err("vela M1 anterior al inicio")
    if sum(b["primed"] for b in m5) > 1 or (m5 and m5[0]["primed"] and m5[0]["close_time"] > start) or \
            (len(m5) > 1 and m5[1]["close_time"] <= start):
        err("velas M5 de cebado incoherentes")

    mits, invs, engs, links = confirmation(m1, m5, fvg_list, chochs, warm, point)

    def compare(name, ea_rows, ora, float_keys=()):
        if not ora:
            if ea_rows:
                err(f"{name}: EA {len(ea_rows)}, oráculo 0")
            return
        keys = [k for k in ora[0] if k not in float_keys]
        ea = [{k: (r[k] if k == "fvg_timeframe" else int(r[k])) for k in keys} for r in ea_rows]
        orc = [{k: o[k] for k in keys} for o in ora]
        if ea != orc:
            m = next((i for i, (a, b) in enumerate(zip(ea, orc)) if a != b), min(len(ea), len(orc)))
            err(f"{name}: EA {len(ea)}, oráculo {len(orc)}; primera diferencia #{m}: "
                f"EA {ea[m] if m < len(ea) else '-'} | oráculo {orc[m] if m < len(orc) else '-'}")

    ea_mit = _read(folder / f"{base}_mitigations.csv")
    ea_inv = _read(folder / f"{base}_invalidations.csv")
    ea_eng = _read(folder / f"{base}_engulfings.csv")
    ea_lnk = _read(folder / f"{base}_engulf_links.csv")
    compare("Mitigaciones", ea_mit, mits)
    compare("Invalidaciones", ea_inv, invs)
    compare("Engulfings", ea_eng, engs)
    compare("Confirmaciones", ea_lnk, links)

    # Derivados e invariantes sobre la exportación del EA
    fmt = lambda pts: f"{pts * point:.{int(meta['digits'])}f}"
    m1_by_t = {b["time"]: b for b in m1}
    seen = set()
    for r in ea_mit:
        fk = (r["fvg_timeframe"], r["fvg_bar3_time"])
        if fk in seen:
            err(f"FVG {fk} mitigado dos veces")
        seen.add(fk)
        b = m1_by_t.get(int(r["bar_time"]))
        if b is None or int(r["bar_time"]) < int(r["fvg_confirmed_at"]) or int(r["confirmed_at"]) != b["close_time"]:
            err(f"mitigación {r['id']}: vela anterior al FVG o confirmedAt incoherente (look-ahead)")
            continue
        if (r["open"], r["high"], r["low"], r["close"]) != (fmt(b["open"]), fmt(b["high"]), fmt(b["low"]), fmt(b["close"])):
            err(f"mitigación {r['id']}: OHLC distinto de la vela M1")
        size = int(r["fvg_top_points"]) - int(r["fvg_bottom_points"])
        if abs(float(r["penetration_pct"]) - 100.0 * int(r["penetration_points"]) / size) > 1e-9:
            err(f"mitigación {r['id']}: porcentaje de penetración incoherente")
    mit_c = {int(r["id"]): int(r["confirmed_at"]) for r in ea_mit}
    inv_c = {}
    for v in ea_inv:
        mid = int(v["mitigation_id"])
        if mid in inv_c or int(v["confirmed_at"]) < mit_c.get(mid, FAR):
            err(f"invalidación de la mitigación {mid} duplicada o anterior a ella")
        inv_c[mid] = int(v["confirmed_at"])
    ords: dict[int, list] = {}
    for k in ea_lnk:
        mid, ec = int(k["mitigation_id"]), int(k["engulfing_confirmed_at"])
        if ec < mit_c.get(mid, FAR) or ec >= inv_c.get(mid, FAR):
            err(f"confirmación fuera de la ventana de la mitigación {mid}")
        ords.setdefault(mid, []).append(int(k["ordinal"]))
    for mid, o in ords.items():
        if o != list(range(1, len(o) + 1)):
            err(f"ordinales de la mitigación {mid} no consecutivos")

    expect = {"m1_bars": len(m1), "m5_bars": len(m5), "m5_primed": sum(b["primed"] for b in m5),
              "fvgs_registered": len(fvg_list), "mitigations": len(mits), "invalidations": len(invs),
              "engulfings": len(engs), "links": len(links), "anomalies": 0, "data_alerts": 0, "source_resets": 0}
    for kk, v in expect.items():
        if int(meta[kk]) != v:
            err(f"meta {kk}: EA {meta[kk]}, esperado {v}")

    confirmed = len({k["mitigation_id"] for k in links})
    print(f"[{base}] {'OK' if not errors else 'FALLO'}: {len(m1)} velas M1, {len(m5)} velas M5, {len(fvg_list)} FVG, "
          f"{len(mits)} mitigaciones ({sum(m['invalidated_same_bar'] for m in mits)} invalidadas en la misma vela), "
          f"{len(invs)} invalidaciones, {len(engs)} engulfings, {len(links)} confirmaciones, "
          f"{confirmed} mitigaciones confirmadas (ordinal 1)")
    for e in errors[:15]:
        print("   - " + e)
    return not errors


def validate_export(folder: Path) -> bool:
    metas = sorted(folder.glob("*_cf_meta.csv"))
    if not metas:
        print(f"No hay exportaciones de Mitigation/Engulfing en {folder}")
        return False
    ok = True
    for m in metas:
        ok &= validate_prefix(m.name[: -len("_cf_meta.csv")], folder)
    print("RESULTADO:", "OK" if ok else "FALLO", f"({len(metas)} exportaciones)")
    return ok


def run_case(path: Path):
    """Caso sintético: tiempos en minutos, precios en puntos."""
    fl, m1, m5, chochs, warm = [], [], [], {}, {}
    for line in path.read_text(encoding="utf-8").splitlines():
        t = line.split()
        if not t or t[0].startswith("#"):
            continue
        if t[0] == "FVG":
            fl.append({"tf": t[1], "direction": int(t[2]), "confirmed_at": int(t[3]) * 60, "bar3_time": int(t[3]) * 60 - TF_SECONDS[t[1]],
                       "top_points": int(t[4]), "bottom_points": int(t[5]), "displacement": 0, "choch_linked": 0, "ordinal": 0})
        elif t[0] in ("M1", "M5"):
            per = 60 if t[0] == "M1" else 300
            bar = {"time": int(t[1]) * 60, "close_time": int(t[1]) * 60 + per, "open": int(t[2]), "high": int(t[3]),
                   "low": int(t[4]), "close": int(t[5]), "primed": len(t) > 6 and t[6] == "P"}
            (m1 if t[0] == "M1" else m5).append(bar)
        elif t[0] == "CHOCH":
            chochs.setdefault(t[1], []).append((int(t[2]), int(t[3]) * 60))
        elif t[0] == "WARM":
            warm[t[1]] = int(t[2]) * 60
    return confirmation(m1, m5, fl, chochs, warm, 1.0)


def main(argv):
    if argv and argv[0] == "--case":
        mits, invs, engs, links = run_case(Path(argv[1]))
        for m in mits:
            print("MIT", {k: m[k] for k in ("id", "fvg_timeframe", "fvg_direction", "bar_time", "penetration_points",
                                            "reached_midpoint", "reached_far_edge", "closed_inside", "invalidated_same_bar",
                                            "age_m1_bars", "age_tf_periods")})
        for v in invs:
            print("INV", {k: v[k] for k in ("mitigation_id", "bar_time", "same_bar_as_mitigation")})
        for e in engs:
            print("ENG", {k: e[k] for k in ("direction", "bar_time")})
        for k in links:
            print("LNK", {kk: k[kk] for kk in ("engulfing_bar_time", "mitigation_id", "ordinal", "m5_bars_since_mitigation",
                                               "mitigation_inside_a", "opposite_choch_since", "new_fvg_since", "touches_zone")})
        return 0
    if len(argv) != 1:
        print(__doc__)
        return 2
    return 0 if validate_export(Path(argv[0])) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
