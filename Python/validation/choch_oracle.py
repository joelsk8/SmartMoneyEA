"""
Oráculo independiente de CHOCH (docs/definitions.md §5, C1–C2).

Reproduce, solo a partir de velas OHLC y de N, los swings de la §1 y la estructura de la §2
(secuencia alternada, reemplazos, etiquetas, rupturas, doble ruptura, §2.6, R1–R4) y, sobre
ella, los CHOCH: C1 dice que CHOCH = toda ruptura contraria de la §2.3 (nunca la ruptura
inicial) y C2, que se evalúa en cada timeframe por separado. Sirve para:

  1. validar la exportación del EA (SmartMoneyEA v0.5.0, InpExportChoch=true):
         python -I choch_oracle.py <carpeta_de_exportación>
     por cada timeframe compara, uno a uno:
       - los eventos de estructura del EA con los de este oráculo (valida la entrada del CHOCH);
       - los CHOCH del EA con las rupturas contrarias de este oráculo;
       - los CHOCH del EA con las rupturas contrarias que exportó el propio EA;
     y comprueba que ninguna ruptura inicial es CHOCH, el anti-lookahead, el orden, la
     ausencia de duplicados, el calentamiento y los contadores del resumen;
  2. contrastar los resultados esperados de MQL5/Tests/TestChochRules.mq5:
         python -I choch_oracle.py --case "2610 L2600 | 2640 H2650 | 2655"
     (un tramo por cierre de vela: Close y, después, los swings H<precio>/L<precio>
     confirmados en ese cierre; misma notación que los casos de la §2).

No implementa Sweep, ciclo de vida ni entradas. Sin dependencias externas.
"""
from __future__ import annotations

import csv
import sys
from collections import Counter
from dataclasses import dataclass, field
from pathlib import Path

UP, DOWN, UNDEF = "UP", "DOWN", "UNDEFINED"


@dataclass
class Swing:
    kind: int            # +1 SH, -1 SL
    time: int            # vela del swing
    price: float
    confirmed_at: int
    label: str = "NONE"
    broken: bool = False


@dataclass
class Event:
    type: str            # INITIAL | BOS | CONTRARY | REPLACE
    direction: int
    bar_time: int
    confirmed_at: int
    level: float
    level_time: int
    level_label: str
    replaced_level: float = 0.0
    replaced_time: int = 0
    replaced_label: str = "NONE"
    trend_after: str = UNDEF


@dataclass
class Structure:
    """§2 de un timeframe. Estado explícito; cada cierre: rupturas (R4.1) y después swings (R4.2)."""
    seq: list = field(default_factory=list)
    trend: str = UNDEF
    events: list = field(default_factory=list)
    warmup_end: int | None = None

    def _last(self, kind):
        for s in reversed(self.seq):
            if s.kind == kind:
                return s
        return None

    def _break(self, kind, bar_time, close_time, close):
        s = self._last(kind)
        if s is None or s.broken:
            return
        if not (close > s.price if kind > 0 else close < s.price):
            return
        new_trend = UP if kind > 0 else DOWN
        if self.trend == UNDEF:
            typ = "INITIAL"
            if self.warmup_end is None:
                self.warmup_end = close_time
        elif self.trend == new_trend:
            typ = "BOS"
        else:
            typ = "CONTRARY"
        s.broken = True
        self.trend = new_trend
        self.events.append(Event(typ, kind, bar_time, close_time, s.price, s.time, s.label,
                                 trend_after=self.trend))

    def _label(self, kind, price, prev):
        if prev is None:
            return "NONE"
        if kind > 0:
            return "HH" if price > prev.price else "LH"
        return "LL" if price < prev.price else "HL"

    def _add(self, sw, bar_time, close_time):
        if self.seq and self.seq[-1].kind == sw.kind:
            cur = self.seq[-1]
            if not (sw.price > cur.price if sw.kind > 0 else sw.price < cur.price):
                return
            prev = self.seq[-3] if len(self.seq) >= 3 else None
            new = Swing(sw.kind, sw.time, sw.price, sw.confirmed_at, self._label(sw.kind, sw.price, prev))
            self.seq[-1] = new
            self.events.append(Event("REPLACE", sw.kind, bar_time, close_time, new.price, new.time, new.label,
                                     cur.price, cur.time, cur.label, self.trend))
            return
        prev = self.seq[-2] if len(self.seq) >= 2 else None
        self.seq.append(Swing(sw.kind, sw.time, sw.price, sw.confirmed_at, self._label(sw.kind, sw.price, prev)))

    def close(self, bar_time, close_time, close, swings):
        self._break(+1, bar_time, close_time, close)       # doble ruptura: SH -> SL con el estado resultante
        self._break(-1, bar_time, close_time, close)
        sh = [s for s in swings if s.kind > 0]
        sl = [s for s in swings if s.kind < 0]
        if sh and sl and sh[0].time == sl[0].time:         # §2.6: la misma vela confirma SH + SL
            if not self.seq:
                self._add(sh[0], bar_time, close_time)
                self._add(sl[0], bar_time, close_time)
            elif self.seq[-1].kind < 0:
                self._add(sh[0], bar_time, close_time)
            else:
                self._add(sl[0], bar_time, close_time)
        else:
            for s in swings:
                self._add(s, bar_time, close_time)


def chochs_of(events, warmup_end):
    """C1: CHOCH = toda ruptura contraria, con su vela, nivel, dirección y confirmedAt."""
    out = []
    for e in events:
        if e.type == "CONTRARY":
            in_warmup = warmup_end is None or e.confirmed_at < warmup_end
            out.append((e.direction, e.bar_time, e.confirmed_at, e.level, e.level_time, e.level_label, in_warmup))
    return out


def detect_swings(bars, n):
    """§1: comparación estricta con N velas a cada lado; confirmedAt = cierre de la N-ésima vela derecha."""
    out = []
    for i in range(n, len(bars) - n):
        hi, lo = bars[i]["high"], bars[i]["low"]
        if all(hi > bars[i - k]["high"] and hi > bars[i + k]["high"] for k in range(1, n + 1)):
            out.append(Swing(+1, bars[i]["time"], hi, bars[i + n]["close_time"]))
        if all(lo < bars[i - k]["low"] and lo < bars[i + k]["low"] for k in range(1, n + 1)):
            out.append(Swing(-1, bars[i]["time"], lo, bars[i + n]["close_time"]))
    return out


# ----------------------------------------------------------------------------------------
# Validación de la exportación del EA
# ----------------------------------------------------------------------------------------
def _read(path: Path) -> list[dict]:
    with path.open(newline="", encoding="ascii") as f:
        return list(csv.DictReader(f))


def validate_prefix(prefix: str, folder: Path) -> bool:
    meta = {r["key"]: r["value"] for r in _read(folder / f"{prefix}_choch_meta.csv")}
    tf, n, digits = meta["timeframe"], int(meta["strength"]), int(meta["digits"])
    fmt = lambda x: f"{x:.{digits}f}"
    errors: list[str] = []

    def err(msg):
        if len(errors) < 15:
            errors.append(msg)
        else:
            errors.append(None)

    raw = _read(folder / f"{prefix}_struct_bars.csv")
    bars = [{"time": int(r["time"]), "close_time": int(r["close_time"]), "high": float(r["high"]),
             "low": float(r["low"]), "close": float(r["close"]), "fed": r["fed"] == "1"} for r in raw]
    for a, b in zip(bars, bars[1:]):
        if a["close_time"] != b["time"]:
            err(f"velas no contiguas: {a['time']} cierra en {a['close_time']}, la siguiente abre en {b['time']}")
    fed = [b for b in bars if b["fed"]]
    if not fed or fed[0]["time"] != int(meta["first_fed_bar"]):
        err("la primera vela entregada no coincide con first_fed_bar")

    # §1 + §2 desde OHLC
    swings = detect_swings(bars, n)
    start_close = fed[0]["close_time"] if fed else 0
    by_close: dict[int, list] = {}
    for s in swings:
        if s.confirmed_at >= start_close:
            by_close.setdefault(s.confirmed_at, []).append(s)
    st = Structure()
    for b in fed:
        st.close(b["time"], b["close_time"], b["close"], by_close.get(b["close_time"], []))

    def ev_key(e: Event):
        return (e.type, e.direction, e.bar_time, e.confirmed_at, fmt(e.level), e.level_time, e.level_label,
                fmt(e.replaced_level), e.replaced_time, e.replaced_label, e.trend_after)

    ora_events = [ev_key(e) for e in st.events]
    ea_rows = _read(folder / f"{prefix}_structure_events.csv")
    ea_events = [(r["type"], int(r["direction"]), int(r["bar_time"]), int(r["confirmed_at"]), r["level"],
                  int(r["level_time"]), r["level_label"], r["replaced_level"], int(r["replaced_time"]),
                  r["replaced_label"], r["trend_after"]) for r in ea_rows]
    if ea_events != ora_events:
        m = next((i for i, (a, b) in enumerate(zip(ea_events, ora_events)) if a != b), min(len(ea_events), len(ora_events)))
        err(f"estructura: EA {len(ea_events)} eventos, oráculo {len(ora_events)}; primera diferencia #{m}: "
            f"EA {ea_events[m] if m < len(ea_events) else '-'} | oráculo {ora_events[m] if m < len(ora_events) else '-'}")

    # §5: CHOCH
    ck = lambda c: (c[0], c[1], c[2], fmt(c[3]), c[4], c[5], int(c[6]))
    ora_ch = [ck(c) for c in chochs_of(st.events, st.warmup_end)]
    ch_rows = _read(folder / f"{prefix}_chochs.csv")
    ea_ch = [(int(r["direction"]), int(r["bar_time"]), int(r["confirmed_at"]), r["level"], int(r["broken_swing_time"]),
              r["broken_swing_label"], int(r["in_warmup"])) for r in ch_rows]
    if ea_ch != ora_ch:
        m = next((i for i, (a, b) in enumerate(zip(ea_ch, ora_ch)) if a != b), min(len(ea_ch), len(ora_ch)))
        err(f"CHOCH vs oráculo: EA {len(ea_ch)}, oráculo {len(ora_ch)}; primera diferencia #{m}: "
            f"EA {ea_ch[m] if m < len(ea_ch) else '-'} | oráculo {ora_ch[m] if m < len(ora_ch) else '-'}")

    # CHOCH vs las rupturas contrarias que exportó el propio EA (1:1, mismo orden)
    ea_contrary = [(e[1], e[2], e[3], e[4], e[5], e[6]) for e in ea_events if e[0] == "CONTRARY"]
    if [c[:6] for c in ea_ch] != ea_contrary:
        err(f"CHOCH ({len(ea_ch)}) no coincide 1:1 con las rupturas contrarias del EA ({len(ea_contrary)})")
    ea_initial = {(e[1], e[2], e[3], e[4], e[5]) for e in ea_events if e[0] == "INITIAL"}
    hits = [c for c in ea_ch if c[:5] in ea_initial]
    if hits:
        err(f"{len(hits)} CHOCH coinciden con una ruptura inicial: {hits[:3]}")
    if len(ea_initial) > 1:
        err(f"{len(ea_initial)} rupturas iniciales (como mucho 1)")

    # Anti-lookahead, orden y duplicados
    close_of = {b["time"]: b["close_time"] for b in fed}
    for c in ea_ch:
        if close_of.get(c[1]) != c[2]:
            err(f"CHOCH {c}: confirmedAt no es el cierre de su vela")
        if c[4] >= c[1]:
            err(f"CHOCH {c}: el swing roto no es anterior a la vela que rompe")
    if [c[2] for c in ea_ch] != sorted(c[2] for c in ea_ch):
        err("CHOCH fuera de orden cronológico")
    if len(set(ea_ch)) != len(ea_ch):
        err("CHOCH duplicados")
    for e in st.events:
        if e.type != "REPLACE" and e.level_time >= e.bar_time:
            err(f"oráculo: ruptura con swing no anterior ({e})")

    # Calentamiento (§2.5) y resumen
    wend = st.warmup_end or 0
    if int(meta["warmup_end"]) != wend:
        err(f"fin de calentamiento: EA {meta['warmup_end']}, oráculo {wend}")
    counts = {t: sum(1 for e in st.events if e.type == t) for t in ("INITIAL", "CONTRARY", "BOS", "REPLACE")}
    expect = {"bars": len(fed), "structure_events": len(st.events), "initial": counts["INITIAL"],
              "contrary": counts["CONTRARY"], "bos": counts["BOS"], "replace": counts["REPLACE"], "chochs": len(ora_ch),
              "anomalies": 0, "capacity_alerts": 0, "warmup_mismatches": 0, "export_alerts": 0}
    for k, v in expect.items():
        if int(meta[k]) != v:
            err(f"meta {k}: EA {meta[k]}, esperado {v}")
    if len(ch_rows) != int(meta["chochs"]):
        err("filas de _chochs.csv distintas del contador del resumen")

    in_w = sum(1 for c in ea_ch if c[6])
    shown = [e for e in errors if e is not None]
    status = "OK" if not errors else "FALLO"
    print(f"[{tf}] {status}: {len(fed)} velas, {len(st.events)} eventos de estructura "
          f"({counts['INITIAL']} inicial, {counts['CONTRARY']} contrarias, {counts['BOS']} BOS, {counts['REPLACE']} reemplazos), "
          f"{len(ea_ch)} CHOCH ({sum(1 for c in ea_ch if c[0] > 0)} UP / {sum(1 for c in ea_ch if c[0] < 0)} DOWN, "
          f"{in_w} en calentamiento), {sum(1 for v in Counter(c[1] for c in ea_ch).values() if v == 2)} velas con 2 CHOCH")
    for e in shown:
        print("   - " + e)
    if len(shown) < len(errors):
        print("   - ... (más errores)")
    return not errors


def validate_export(folder: Path) -> bool:
    metas = sorted(folder.glob("*_choch_meta.csv"))
    if not metas:
        print(f"No hay exportaciones de CHOCH en {folder}")
        return False
    ok = True
    for m in metas:
        ok &= validate_prefix(m.name[: -len("_choch_meta.csv")], folder)
    print("RESULTADO:", "OK" if ok else "FALLO", f"({len(metas)} timeframes)")
    return ok


# ----------------------------------------------------------------------------------------
# Casos de la notación de los tests MQL5 (pasos = cierres de vela M1)
# ----------------------------------------------------------------------------------------
def run_case(dsl: str):
    st = Structure()
    for k, seg in enumerate(s.strip() for s in dsl.split("|")):
        tok = seg.split()
        bar, close_time = k * 60, (k + 1) * 60
        sw = [Swing(+1 if t[0] == "H" else -1, bar, float(t[1:]), close_time) for t in tok[1:]]
        st.close(bar, close_time, float(tok[0]), sw)
    return st


def main(argv):
    if len(argv) >= 2 and argv[0] == "--case":
        st = run_case(argv[1])
        for e in st.events:
            extra = f" reemplazado={e.replaced_level:.2f}" if e.type == "REPLACE" else ""
            print(f"paso {e.bar_time // 60}: {e.type} {e.direction:+d} nivel={e.level:.2f} "
                  f"(swing paso {e.level_time // 60}, {e.level_label}){extra} -> {e.trend_after}")
        print(f"tendencia final {st.trend}, salida de UNDEFINED en paso "
              f"{'-' if st.warmup_end is None else st.warmup_end // 60 - 1}")
        for c in chochs_of(st.events, st.warmup_end):
            print(f"CHOCH paso {c[1] // 60} dir {c[0]:+d} nivel {c[3]:.2f} swing paso {c[4] // 60} {c[5]} "
                  f"in_warmup={int(c[6])}")
        return 0
    if len(argv) != 1:
        print(__doc__)
        return 2
    return 0 if validate_export(Path(argv[0])) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
