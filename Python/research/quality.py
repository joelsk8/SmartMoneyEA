"""Calidad de datos (metodología §6.1): desfase del servidor, cobertura M1, huecos y spread."""
from __future__ import annotations

import datetime as dt

import numpy as np
import pandas as pd

from .dataset import to_utc, us_dst

GAP_SECONDS = 5 * 60          # hueco = más de 5 minutos sin velas dentro de la sesión del día
DAY_COVERAGE_MIN = 0.95       # días marcados
MONTH_COVERAGE_MIN = 0.90     # mes fuera del veredicto (regla pre-registrada)


def server_offset(m: pd.DataFrame) -> dict:
    """Verifica con los datos que el servidor sigue el cierre de Nueva York: la pausa diaria (mayor hueco
    de cada día laborable) debe caer a la misma hora del servidor en horario de verano y de invierno de EE. UU."""
    t = m["time"].to_numpy(dtype="int64")
    if t.size < 2:
        return {"verified": False, "reason": "sin datos"}
    gaps = np.diff(t)
    idx = np.where((gaps > GAP_SECONDS) & (gaps < 6 * 3600))[0]          # pausas intradía (sin fines de semana)
    if idx.size == 0:
        return {"verified": False, "reason": "sin pausas"}
    resume = t[idx + 1]
    hours = (resume % 86400) // 3600
    days = [dt.datetime.fromtimestamp(int(x), dt.timezone.utc).date() for x in resume]
    dst = np.array([us_dst(d) for d in days])
    def mode(a):
        if a.size == 0:
            return None
        v, c = np.unique(a, return_counts=True)
        return int(v[np.argmax(c)]), float(c.max() / a.size)
    s, w = mode(hours[dst]), mode(hours[~dst])
    # Reanudación tras la pausa diaria del oro (18:00 NY) = 01:00 del servidor si servidor = NY + 7
    ok = all(x is None or (x[0] == 1 and x[1] >= 0.8) for x in (s, w)) and (s is not None or w is not None)
    return {"verified": bool(ok), "resume_hour_server_us_summer": s, "resume_hour_server_us_winter": w,
            "assumed": "servidor = UTC+3 con horario de verano de EE. UU., UTC+2 sin él (cierre de NY)"}


def coverage(m: pd.DataFrame, start: int, end: int) -> dict:
    t = m["time"].to_numpy(dtype="int64")
    t = t[(t >= start) & (t < end)]
    day = t // 86400
    df = pd.DataFrame({"day": day})
    counts = df.groupby("day").size()
    wd = pd.to_datetime(counts.index * 86400, unit="s").dayofweek
    counts = counts[wd < 5]
    ref = float(np.percentile(counts.to_numpy(), 90)) if counts.size else 0.0     # día completo de referencia, medido
    cov = (counts / ref).clip(upper=1.0) if ref else counts * 0.0
    # días laborables sin ninguna vela
    alld = pd.date_range(pd.to_datetime(start, unit="s").normalize(), pd.to_datetime(end - 1, unit="s").normalize(), freq="D")
    alld = alld[alld.dayofweek < 5]
    daynums = np.asarray((alld - pd.Timestamp(0)) // pd.Timedelta(days=1), dtype="int64")
    missing = [int(d) for d in daynums if d not in counts.index]
    full = pd.Series(0.0, index=pd.Index(daynums, name="day"))
    full.loc[cov.index.intersection(full.index)] = cov
    month = pd.to_datetime(full.index * 86400, unit="s").strftime("%Y-%m")
    mcov = full.groupby(month).mean()
    gaps = np.diff(t)
    same_day = (t[1:] // 86400) == (t[:-1] // 86400)
    gi = np.where((gaps > GAP_SECONDS + 60) & same_day)[0]
    gap_list = [(int(t[i]) + 60, int(t[i + 1])) for i in gi]
    return {"ref_bars_per_day": ref, "days": int(full.size), "days_below_95": int((full < DAY_COVERAGE_MIN).sum()),
            "days_missing": len(missing), "month_coverage": {k: round(float(v), 4) for k, v in mcov.items()},
            "months_excluded": [k for k, v in mcov.items() if v < MONTH_COVERAGE_MIN], "gaps": gap_list,
            "gaps_count": len(gap_list), "gaps_minutes_total": int(sum(b - a for a, b in gap_list) / 60)}


def trades_crossing_gaps(trades: pd.DataFrame, gaps) -> np.ndarray:
    if trades.empty or not gaps:
        return np.zeros(len(trades), dtype=bool)
    g0 = np.array([a for a, _ in gaps])
    g1 = np.array([b for _, b in gaps])
    out = []
    for o, c in zip(trades["open_time"], trades["close_time"]):
        out.append(bool(np.any((g0 < c) & (g1 > o))))
    return np.array(out)


def spread_stats(m: pd.DataFrame, start: int, end: int) -> dict:
    x = m[(m["time"] >= start) & (m["time"] < end)]
    if x.empty:
        return {}
    utc = to_utc(x["time"].to_numpy(dtype="int64"))
    d = pd.to_datetime(utc, unit="s")
    by_month = x.groupby(d.strftime("%Y-%m").to_numpy())["spread"].median()
    by_hour = x.groupby(d.hour.to_numpy())["spread"].median()
    return {"median": float(x["spread"].median()), "p90": float(x["spread"].quantile(0.9)),
            "by_month_median": {k: float(v) for k, v in by_month.items()},
            "by_hour_utc_median": {int(k): float(v) for k, v in by_hour.items()}}
