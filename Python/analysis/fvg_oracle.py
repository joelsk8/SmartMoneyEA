"""
Oráculo independiente de FVG (docs/definitions.md §7, F1–F3).

Reproduce, solo a partir de velas OHLC y de (N, k, dígitos), los CHOCH de la §5 (choch_oracle.py),
los Displacements de la §6 (displacement_oracle.py) y, sobre ellos, los FVG:

  F1  tres velas entregadas consecutivas (1, 2, 3), por mechas:
        alcista  Low3 > High1  (zona High1 .. Low3);  bajista  High3 < Low1  (zona High3 .. Low1).
      Sin condición sobre la vela 2. Confirmado al cierre de la vela 3.
  F2  sin tamaño mínimo (>= 1 punto); tamaño y tamaño / ATR(14) de la vela 2 son datos.
  F3  todos se registran; si la vela 2 es un Displacement de la misma dirección, el FVG lo
      indica y hereda su vínculo (CHOCH, ordinal, barsSinceChoch).

Formulación distinta de la del motor MQL5: aquí se recorre la lista completa de velas con
índices (sin anillos) y se recalcula la suma de TR desde cero para cada vela 2.

Uso:
  1. validar la exportación del EA (SmartMoneyEA v0.7.0, InpExportFvg=true):
         python -I fvg_oracle.py <carpeta_de_exportación>
  2. contrastar los esperados de MQL5/Tests/TestFvgRules.mq5:
         python -I fvg_oracle.py --case "O H L C [U|D]; ..." [k] [dígitos] [velas_de_cebado]

No implementa relleno, invalidación, mitigación ni entradas. Sin dependencias externas.
"""
from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from choch_oracle import Structure, chochs_of, detect_swings  # noqa: E402
from displacement_oracle import PERIOD, _bars, _read, displacements  # noqa: E402


def fvgs(bars, point, disps, warmup_end, first_index=0):
    """bars: velas (cebado incluido); las de índice < first_index son de cebado y no forman FVG.
    disps: Displacements de la §6 (salida de displacements())."""
    pts = lambda x: int(round(x / point))
    by_bar = {d["bar_index"]: d for d in disps}
    out = []
    for i in range(first_index + 2, len(bars)):
        b1, b3 = bars[i - 2], bars[i]
        h1, l1, h3, l3 = pts(b1["high"]), pts(b1["low"]), pts(b3["high"]), pts(b3["low"])
        if l3 > h1:
            d, top, bottom = 1, l3, h1
        elif h3 < l1:
            d, top, bottom = -1, l1, h3
        else:
            continue
        j = i - 1                                           # vela 2
        valid = j - 1 >= PERIOD                             # TR de las velas j-14 … j-1 (la vela 0 no tiene TR)
        s = 0
        if valid:
            for q in range(j - PERIOD, j):
                h, l, pc = pts(bars[q]["high"]), pts(bars[q]["low"]), pts(bars[q - 1]["close"])
                s += max(h - l, abs(h - pc), abs(l - pc))
        disp = by_bar.get(j)
        has = disp is not None and disp["direction"] == d
        lk = has and disp["linked"] == 1
        out.append({
            "direction": d, "bar1_time": b1["time"], "bar2_time": bars[j]["time"], "bar3_time": b3["time"],
            "confirmed_at": b3["close_time"], "bar_index": i, "top_points": top, "bottom_points": bottom,
            "size_points": top - bottom, "atr_valid": int(valid), "tr_sum_points": s,
            "displacement": int(has), "choch_linked": int(lk),
            "choch_bar_time": disp["choch_bar_time"] if lk else 0,
            "choch_direction": disp["choch_direction"] if lk else 0,
            "choch_confirmed_at": disp["choch_confirmed_at"] if lk else 0,
            "ordinal": disp["ordinal"] if lk else 0,
            "bars_since_choch": disp["bars_since_choch"] if lk else -1,
            "in_warmup": int(warmup_end is None or b3["close_time"] < warmup_end),
        })
    return out


# ----------------------------------------------------------------------------------------
def validate_prefix(prefix: str, folder: Path) -> bool:
    fm = {r["key"]: r["value"] for r in _read(folder / f"{prefix}_fvg_meta.csv")}
    dm = {r["key"]: r["value"] for r in _read(folder / f"{prefix}_disp_meta.csv")}
    cm = {r["key"]: r["value"] for r in _read(folder / f"{prefix}_choch_meta.csv")}
    tf, digits, point, k, n = fm["timeframe"], int(fm["digits"]), float(fm["point"]), float(dm["k"]), int(cm["strength"])
    errors: list[str] = []
    err = errors.append

    # §1 + §2 + §5 desde OHLC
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
    for c in chochs_of(st.events, st.warmup_end):
        chochs_by_bar.setdefault(c[1], []).append((c[0], c[1], c[2]))

    # §6 y §7 desde OHLC
    dbars = _bars(folder / f"{prefix}_disp_bars.csv", "primed")
    first = next((i for i, b in enumerate(dbars) if not b["primed"]), len(dbars))
    if [b["time"] for b in dbars[first:]] != [b["time"] for b in fed]:
        err("las velas no son las mismas que las entregadas a la estructura")
    for a, b in zip(dbars, dbars[1:]):
        if a["close_time"] != b["time"]:
            err(f"velas no contiguas en {a['time']}")
            break
    disps = displacements(dbars, k, point, chochs_by_bar, st.warmup_end, first)
    ora = fvgs(dbars, point, disps, st.warmup_end, first)

    keys = list(ora[0].keys()) if ora else ["direction"]
    ea_rows = _read(folder / f"{prefix}_fvgs.csv")
    ea = [{kk: int(r[kk]) for kk in keys} for r in ea_rows]
    if ea != ora:
        m = next((i for i, (a, b) in enumerate(zip(ea, ora)) if a != b), min(len(ea), len(ora)))
        err(f"FVG: EA {len(ea)}, oráculo {len(ora)}; primera diferencia #{m}: "
            f"EA {ea[m] if m < len(ea) else '-'} | oráculo {ora[m] if m < len(ora) else '-'}")

    # Campos derivados del EA y coherencia con los Displacements exportados por el EA
    fmt = lambda x: f"{x:.{digits}f}"
    ea_disp = {int(r["bar_time"]): r for r in _read(folder / f"{prefix}_displacements.csv")}
    by_time = {b["time"]: b for b in dbars}
    seen = set()
    for r in ea_rows:
        tp, bp, sp, ts = int(r["top_points"]), int(r["bottom_points"]), int(r["size_points"]), int(r["tr_sum_points"])
        t3 = int(r["bar3_time"])
        if r["top"] != fmt(tp * point) or r["bottom"] != fmt(bp * point) or r["size"] != fmt(sp * point) or sp != tp - bp or sp < 1:
            err(f"FVG {t3}: zona o tamaño incoherentes")
        if abs(float(r["midpoint"]) - (tp + bp) * point / 2) > 1e-9 or abs(float(r["atr"]) - ts * point / PERIOD) > 1e-9:
            err(f"FVG {t3}: punto medio o ATR incoherentes")
        if abs(float(r["size_atr"]) - (sp * PERIOD / ts if ts > 0 else 0.0)) > 1e-9:
            err(f"FVG {t3}: tamaño/ATR incoherente")
        b3 = by_time.get(t3)
        if b3 is None or b3["close_time"] != int(r["confirmed_at"]):
            err(f"FVG {t3}: confirmedAt no es el cierre de la vela 3 (look-ahead)")
        if not (int(r["bar1_time"]) < int(r["bar2_time"]) < t3):
            err(f"FVG {t3}: velas fuera de orden")
        if t3 in seen:
            err(f"FVG {t3}: duplicado")
        seen.add(t3)
        dd = ea_disp.get(int(r["bar2_time"]))
        if r["displacement"] == "1":
            if dd is None or int(dd["direction"]) != int(r["direction"]):
                err(f"FVG {t3}: marcado con Displacement que el EA no exportó")
            elif (dd["linked"], dd["choch_bar_time"], dd["choch_direction"], dd["choch_confirmed_at"], dd["ordinal"],
                  dd["bars_since_choch"]) != (r["choch_linked"], r["choch_bar_time"], r["choch_direction"],
                                              r["choch_confirmed_at"], r["ordinal"], r["bars_since_choch"]):
                err(f"FVG {t3}: vínculo distinto del de su Displacement")
            elif abs(float(dd["body_atr"]) - float(r["disp_body_atr"])) > 1e-12:
                err(f"FVG {t3}: body/ATR distinto del de su Displacement")
        else:
            if dd is not None and int(dd["direction"]) == int(r["direction"]):
                err(f"FVG {t3}: la vela 2 es un Displacement de su dirección pero no está marcado")
            if (r["choch_linked"], r["ordinal"], r["bars_since_choch"], r["choch_bar_time"]) != ("0", "0", "-1", "0"):
                err(f"FVG {t3}: sin Displacement pero con datos de CHOCH")
    if [int(r["bar3_time"]) for r in ea_rows] != sorted(int(r["bar3_time"]) for r in ea_rows):
        err("FVG fuera de orden")

    expect = {"bars": len(dbars), "primed_bars": first, "fvgs": len(ora),
              "with_displacement": sum(o["displacement"] for o in ora),
              "choch_linked": sum(o["choch_linked"] for o in ora), "anomalies": 0}
    for kk, v in expect.items():
        if int(fm[kk]) != v:
            err(f"meta {kk}: EA {fm[kk]}, esperado {v}")

    up = sum(1 for o in ora if o["direction"] > 0)
    sizes = sorted(o["size_points"] for o in ora)
    print(f"[{tf}] {'OK' if not errors else 'FALLO'}: {len(fed)} velas (+{first} de cebado), {len(ora)} FVG "
          f"({up} UP / {len(ora) - up} DOWN), {expect['with_displacement']} con Displacement en la vela 2, "
          f"{expect['choch_linked']} ligados a un CHOCH, tamaño mediano {sizes[len(sizes) // 2] if sizes else 0} pts, "
          f"{sum(1 for o in ora if o['size_points'] == 1)} de 1 punto, {sum(o['in_warmup'] for o in ora)} en calentamiento")
    for e in errors[:15]:
        print("   - " + e)
    return not errors


def validate_export(folder: Path) -> bool:
    metas = sorted(folder.glob("*_fvg_meta.csv"))
    if not metas:
        print(f"No hay exportaciones de FVG en {folder}")
        return False
    ok = True
    for m in metas:
        ok &= validate_prefix(m.name[: -len("_fvg_meta.csv")], folder)
    print("RESULTADO:", "OK" if ok else "FALLO", f"({len(metas)} timeframes)")
    return ok


def run_case(dsl: str, k: float, digits: int, primed: int):
    bars, chochs = [], {}
    for i, seg in enumerate(s.strip() for s in dsl.split(";") if s.strip()):
        t = seg.split()
        bars.append({"time": i * 60, "close_time": (i + 1) * 60, "open": float(t[0]), "high": float(t[1]),
                     "low": float(t[2]), "close": float(t[3])})
        if len(t) > 4:
            chochs[i * 60] = [(1 if ch == "U" else -1, i * 60, (i + 1) * 60) for ch in t[4]]
    point = 10.0 ** -digits
    # Displacements: el feed evalúa también las velas de cebado (sin eventos, porque no tienen 14 TR)
    d = displacements(bars, k, point, chochs, 0)
    return fvgs(bars, point, d, 0, primed)


def main(argv):
    if argv and argv[0] == "--case":
        k = float(argv[2]) if len(argv) > 2 else 1.0
        digits = int(argv[3]) if len(argv) > 3 else 2
        primed = int(argv[4]) if len(argv) > 4 else 0
        for f in run_case(argv[1], k, digits, primed):
            print(f"vela3 {f['bar_index']}: dir {f['direction']:+d} zona {f['bottom_points']}-{f['top_points']} "
                  f"tam {f['size_points']} atr_ok={f['atr_valid']} sumTR={f['tr_sum_points']} disp={f['displacement']} "
                  f"choch={f['choch_bar_time'] // 60 if f['choch_linked'] else '-'} ord={f['ordinal']} "
                  f"desde={f['bars_since_choch']}")
        return 0
    if len(argv) != 1:
        print(__doc__)
        return 2
    return 0 if validate_export(Path(argv[0])) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
