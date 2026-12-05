"""
Oráculo independiente de Displacement (docs/definitions.md §6, C1–C5).

Reproduce, solo a partir de velas OHLC y de (N, k, dígitos), los CHOCH de la §5 (con
choch_oracle.py, que recalcula §1 + §2) y, sobre ellos, los Displacements:

  C1  |Close − Open| ≥ k × ATR(14), ATR = media de las 14 TR ANTERIORES (sin la vela);
      Close > Open alcista, Close < Open bajista, Close = Open nunca; confirmado al cierre.
  C2  cada timeframe por separado.
  C3+C5  vínculo con el CHOCH vigente tras el cierre de la vela (el último emitido hasta
      esa vela inclusive), solo si es de la misma dirección.
  C4  todos se registran; los ligados llevan ordinal (1, 2, …) y velas desde el CHOCH.

Formulación distinta de la del motor MQL5: aquí se calcula la ATR de cada vela desde cero
(suma de las 14 TR previas) y el CHOCH vigente se busca hacia atrás para cada vela.
Aritmética en puntos enteros: cuerpo_pts × 14 ≥ k × ΣTR_pts × (1 − 1e-9).

Uso:
  1. validar la exportación del EA (SmartMoneyEA v0.6.0, InpExportDisplacement=true):
         python -I displacement_oracle.py <carpeta_de_exportación>
  2. contrastar los esperados de MQL5/Tests/TestDisplacementRules.mq5:
         python -I displacement_oracle.py --case "O H L C [U|D]; ..." [k] [dígitos]
     (un tramo por vela; U/D = CHOCH alcista/bajista emitido en el cierre de esa vela,
      UD = dos CHOCH en el mismo cierre, en ese orden).

No implementa FVG, mitigación, engulfing ni entradas. Sin dependencias externas.
"""
from __future__ import annotations

import csv
import sys
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from choch_oracle import Structure, chochs_of, detect_swings  # noqa: E402

PERIOD = 14
REL_TOL = 1e-9


def displacements(bars, k, point, chochs_by_bar, warmup_end, first_index=0):
    """bars: lista de dicts (time, close_time, open, high, low, close). chochs_by_bar: time ->
    lista de CHOCH (dirección, bar_time, confirmed_at) en orden de emisión. Devuelve tuplas."""
    pts = lambda x: int(round(x / point))
    trs = [None]
    for j in range(1, len(bars)):
        h, l, pc = pts(bars[j]["high"]), pts(bars[j]["low"]), pts(bars[j - 1]["close"])
        trs.append(max(h - l, abs(h - pc), abs(l - pc)))
    # CHOCH vigente tras el cierre de cada vela (C5) y su índice de vela
    vigente, ordinal, out = None, {}, []
    for i, b in enumerate(bars):
        for c in chochs_by_bar.get(b["time"], []):
            vigente = (c, i)
        if i < first_index or i - 1 < PERIOD:          # hacen falta las TR de las velas i-14 … i-1
            continue
        s = sum(trs[i - PERIOD:i])                     # 14 TR anteriores, sin la vela i
        o, c_ = pts(b["open"]), pts(b["close"])
        body = abs(c_ - o)
        if body == 0 or not (body * PERIOD >= k * s * (1.0 - REL_TOL)):
            continue
        d = 1 if c_ > o else -1
        linked = vigente is not None and vigente[0][0] == d
        if linked:
            key = (vigente[0][1], vigente[0][0])
            ordinal[key] = ordinal.get(key, 0) + 1
        out.append({
            "direction": d, "bar_time": b["time"], "confirmed_at": b["close_time"], "bar_index": i,
            "body_points": body, "tr_sum_points": s,
            "linked": int(linked),
            "choch_bar_time": vigente[0][1] if linked else 0,
            "choch_direction": vigente[0][0] if linked else 0,
            "choch_confirmed_at": vigente[0][2] if linked else 0,
            "ordinal": ordinal[(vigente[0][1], vigente[0][0])] if linked else 0,
            "bars_since_choch": i - vigente[1] if linked else -1,
            "in_warmup": int(warmup_end is None or b["close_time"] < warmup_end),
        })
    return out


# ----------------------------------------------------------------------------------------
def _read(path: Path) -> list[dict]:
    with path.open(newline="", encoding="ascii") as f:
        return list(csv.DictReader(f))


def _bars(path: Path, flag: str):
    return [{"time": int(r["time"]), "close_time": int(r["close_time"]), "open": float(r["open"]),
             "high": float(r["high"]), "low": float(r["low"]), "close": float(r["close"]), flag: r[flag] == "1"}
            for r in _read(path)]


def validate_prefix(prefix: str, folder: Path) -> bool:
    dm = {r["key"]: r["value"] for r in _read(folder / f"{prefix}_disp_meta.csv")}
    cm = {r["key"]: r["value"] for r in _read(folder / f"{prefix}_choch_meta.csv")}
    tf, digits, point, k, n = dm["timeframe"], int(dm["digits"]), float(dm["point"]), float(dm["k"]), int(cm["strength"])
    errors: list[str] = []
    err = lambda m: errors.append(m)

    # §1 + §2 + §5 desde OHLC (independiente del EA)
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

    # §6 desde OHLC
    dbars = _bars(folder / f"{prefix}_disp_bars.csv", "primed")
    for a, b in zip(dbars, dbars[1:]):
        if a["close_time"] != b["time"]:
            err(f"velas no contiguas en {a['time']}")
            break
    first = next((i for i, b in enumerate(dbars) if not b["primed"]), len(dbars))
    if [b["time"] for b in dbars[first:]] != [b["time"] for b in fed] or any(
            (a["close"], a["close_time"]) != (b["close"], b["close_time"]) for a, b in zip(dbars[first:], fed)):
        err("las velas del Displacement no son las mismas que las entregadas a la estructura")
    if any(b["primed"] for b in dbars[first:]):
        err("vela de cebado después de la primera vela entregada")
    ora = displacements(dbars, k, point, chochs_by_bar, st.warmup_end, first)

    fmt = lambda x: f"{x:.{digits}f}"
    keys = ["direction", "bar_time", "confirmed_at", "bar_index", "body_points", "tr_sum_points", "linked",
            "choch_bar_time", "choch_direction", "choch_confirmed_at", "ordinal", "bars_since_choch", "in_warmup"]
    ea_rows = _read(folder / f"{prefix}_displacements.csv")
    ea = [{kk: int(r[kk]) for kk in keys} for r in ea_rows]
    if ea != ora:
        m = next((i for i, (a, b) in enumerate(zip(ea, ora)) if a != b), min(len(ea), len(ora)))
        err(f"Displacements: EA {len(ea)}, oráculo {len(ora)}; primera diferencia #{m}: "
            f"EA {ea[m] if m < len(ea) else '-'} | oráculo {ora[m] if m < len(ora) else '-'}")

    # Campos derivados del EA coherentes con OHLC, k y dígitos
    by_time = {b["time"]: b for b in dbars}
    for r in ea_rows:
        b = by_time.get(int(r["bar_time"]))
        if b is None:
            err(f"Displacement en vela inexistente {r['bar_time']}")
            continue
        if r["open"] != fmt(b["open"]) or r["close"] != fmt(b["close"]) or r["body"] != fmt(int(r["body_points"]) * point):
            err(f"Displacement {r['bar_time']}: Open/Close/cuerpo no coinciden con la vela")
        if abs(float(r["atr"]) - int(r["tr_sum_points"]) * point / PERIOD) > 1e-9 or float(r["k"]) != k:
            err(f"Displacement {r['bar_time']}: ATR o k incoherentes")
        if int(r["tr_sum_points"]) > 0 and abs(float(r["body_atr"]) - int(r["body_points"]) * PERIOD / int(r["tr_sum_points"])) > 1e-9:
            err(f"Displacement {r['bar_time']}: body/ATR incoherente")

    # Anti-lookahead, duplicados, ordinales y vínculos
    ea_t = [(e["bar_time"], e["direction"]) for e in ea]
    if len(set(ea_t)) != len(ea_t):
        err("Displacements duplicados")
    if [e["bar_time"] for e in ea] != sorted(e["bar_time"] for e in ea):
        err("Displacements fuera de orden")
    seq: dict[tuple, list] = {}
    for e in ea:
        if by_time.get(e["bar_time"], {}).get("close_time") != e["confirmed_at"]:
            err(f"Displacement {e['bar_time']}: confirmedAt no es el cierre de su vela")
        if e["linked"]:
            if not (e["choch_bar_time"] <= e["bar_time"] and e["choch_confirmed_at"] <= e["confirmed_at"]):
                err(f"Displacement {e['bar_time']}: ligado a un CHOCH posterior (look-ahead)")
            if e["choch_direction"] != e["direction"]:
                err(f"Displacement {e['bar_time']}: ligado a un CHOCH de otra dirección")
            seq.setdefault((e["choch_bar_time"], e["choch_direction"]), []).append(e["ordinal"])
        elif e["ordinal"] != 0 or e["bars_since_choch"] != -1 or e["choch_bar_time"] != 0:
            err(f"Displacement {e['bar_time']}: sin vínculo pero con datos de CHOCH")
    for key, ords in seq.items():
        if ords != list(range(1, len(ords) + 1)):
            err(f"ordinales del CHOCH {key} no consecutivos: {ords[:6]}")
    ea_chochs = {(int(r["direction"]), int(r["bar_time"]), int(r["confirmed_at"])) for r in _read(folder / f"{prefix}_chochs.csv")}
    for key in seq:
        if not any(c[0] == key[1] and c[1] == key[0] for c in ea_chochs):
            err(f"vínculo a un CHOCH que el EA no exportó: {key}")

    # Resumen
    nf = len(fed)
    expect = {"bars": len(dbars), "primed_bars": first, "displacements": len(ora), "linked": sum(o["linked"] for o in ora),
              "chochs_seen": sum(len(v) for v in chochs_by_bar.values()), "anomalies": 0, "data_alerts": 0}
    for kk, v in expect.items():
        if int(dm[kk]) != v:
            err(f"meta {kk}: EA {dm[kk]}, esperado {v}")
    fe = next((b["time"] for i, b in enumerate(dbars) if i >= first and i - 1 >= PERIOD), 0)
    if int(dm["first_evaluated_bar"]) != fe:
        err(f"primera vela evaluada: EA {dm['first_evaluated_bar']}, oráculo {fe}")

    linked = [o for o in ora if o["linked"]]
    confirmed = sum(1 for o in linked if o["ordinal"] == 1)
    same_bar = sum(1 for o in linked if o["bars_since_choch"] == 0)
    maxord = max((o["ordinal"] for o in linked), default=0)
    nchoch = expect["chochs_seen"]
    print(f"[{tf}] {'OK' if not errors else 'FALLO'}: {nf} velas (+{first} de cebado), {len(ora)} displacements "
          f"({sum(1 for o in ora if o['direction'] > 0)} UP / {sum(1 for o in ora if o['direction'] < 0)} DOWN), "
          f"{len(linked)} ligados, {len(ora) - len(linked)} sin CHOCH, {confirmed}/{nchoch} CHOCH confirmados "
          f"(ordinal 1), {same_bar} en la vela del CHOCH, ordinal máx {maxord}, "
          f"{sum(o['in_warmup'] for o in ora)} en calentamiento, k={k}")
    for e in errors[:15]:
        print("   - " + e)
    return not errors


def validate_export(folder: Path) -> bool:
    metas = sorted(folder.glob("*_disp_meta.csv"))
    if not metas:
        print(f"No hay exportaciones de Displacement en {folder}")
        return False
    ok = True
    for m in metas:
        ok &= validate_prefix(m.name[: -len("_disp_meta.csv")], folder)
    print("RESULTADO:", "OK" if ok else "FALLO", f"({len(metas)} timeframes)")
    return ok


def run_case(dsl: str, k: float, digits: int):
    bars, chochs = [], {}
    for i, seg in enumerate(s.strip() for s in dsl.split(";") if s.strip()):
        t = seg.split()
        bars.append({"time": i * 60, "close_time": (i + 1) * 60, "open": float(t[0]), "high": float(t[1]),
                     "low": float(t[2]), "close": float(t[3])})
        if len(t) > 4:
            chochs[i * 60] = [(1 if ch == "U" else -1, i * 60, (i + 1) * 60) for ch in t[4]]
    return displacements(bars, k, 10.0 ** -digits, chochs, 0)


def main(argv):
    if argv and argv[0] == "--case":
        k = float(argv[2]) if len(argv) > 2 else 1.0
        digits = int(argv[3]) if len(argv) > 3 else 2
        for d in run_case(argv[1], k, digits):
            print(f"vela {d['bar_index']}: dir {d['direction']:+d} cuerpo {d['body_points']} pts, sumTR {d['tr_sum_points']} "
                  f"pts, ligado={d['linked']} choch_vela={d['choch_bar_time'] // 60 if d['linked'] else '-'} "
                  f"ordinal={d['ordinal']} velas_desde={d['bars_since_choch']}")
        return 0
    if len(argv) != 1:
        print(__doc__)
        return 2
    return 0 if validate_export(Path(argv[0])) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
