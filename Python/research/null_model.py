"""Modelo nulo de entradas aleatorias emparejadas (D-13).

Excepción documentada a "la capa 2 no simula": aquí no se simula la estrategia, sino un SL/TP genérico
sobre las velas M1 exportadas. Para cada operación real se generan N entradas al azar con:
  - la misma dirección, el mismo mes (UTC) y el mismo bloque de sesión UTC (D-06);
  - la misma distancia de SL y de TP en puntos que la operación real;
  - entrada en la apertura de una vela M1 elegida al azar (BUY al Ask = Bid + spread de la vela,
    SELL al Bid); salida BUY con el Bid y SELL con el Ask (Bid + spread de cada vela);
  - si una vela toca SL y TP, cuenta el SL (conservador, como el oráculo); sin toque antes del fin de los
    datos, R al último cierre (censurada, se cuenta).
Estadístico: media de R de precio (sin comisión ni swap, igual base que la real) de una cartera nula
formada por la réplica j de cada operación. p = (1 + #{media nula >= media real}) / (1 + N).
"""
from __future__ import annotations

import numpy as np
import pandas as pd

from .dataset import session_of, to_utc

N_NULL = 1000
SEED = 20261207
CHUNK = 720


def _simulate(lo, hi, sp, op, starts, d, sl_d, tp_d, close):
    """R de cada entrada (vectorizado por bloques de velas)."""
    n = len(lo)
    s = np.asarray(starts, dtype=np.int64)
    entry = op[s] + (sp[s] if d > 0 else 0)
    sl = entry - d * sl_d
    tp = entry + d * tp_d
    r = np.full(s.size, np.nan)
    censored = np.zeros(s.size, dtype=bool)
    todo = np.arange(s.size)
    off = 0
    while todo.size:
        idx = s[todo][:, None] + off + np.arange(CHUNK)[None, :]
        valid = idx < n
        idx = np.minimum(idx, n - 1)
        if d > 0:
            hs = (lo[idx] <= sl[todo][:, None]) & valid
            ht = (hi[idx] >= tp[todo][:, None]) & valid
        else:
            hs = (hi[idx] + sp[idx] >= sl[todo][:, None]) & valid
            ht = (lo[idx] + sp[idx] <= tp[todo][:, None]) & valid
        any_s, any_t = hs.any(axis=1), ht.any(axis=1)
        fs = np.where(any_s, hs.argmax(axis=1), CHUNK)
        ft = np.where(any_t, ht.argmax(axis=1), CHUNK)
        done = (fs < CHUNK) | (ft < CHUNK)
        sl_first = fs <= ft                                  # misma vela: SL primero
        r[todo[done & sl_first]] = -1.0
        r[todo[done & ~sl_first]] = tp_d / sl_d
        end = ~done & ~valid[:, -1]
        if end.any():
            last = close[n - 1] + (0 if d > 0 else sp[n - 1])
            r[todo[end]] = d * (last - entry[todo[end]]) / sl_d
            censored[todo[end]] = True
        todo = todo[~done & ~end]
        off += CHUNK
    return r, censored


def null_model(run, trades: pd.DataFrame, n_null: int = N_NULL, seed: int = SEED) -> dict:
    if trades.empty or not run.has("m1_market"):
        return {"available": False}
    m = run.market()
    p = run.point
    t = m["time"].to_numpy(np.int64)
    op = np.rint(m["open"].to_numpy(float) / p).astype(np.int64)
    hi = np.rint(m["high"].to_numpy(float) / p).astype(np.int64)
    lo = np.rint(m["low"].to_numpy(float) / p).astype(np.int64)
    cl = np.rint(m["close"].to_numpy(float) / p).astype(np.int64)
    sp = m["spread"].to_numpy(np.int64)
    utc = to_utc(t)
    dts = pd.to_datetime(utc, unit="s")
    month = dts.strftime("%Y-%m").to_numpy()
    sess = np.array([session_of(h) for h in dts.hour])
    keys = pd.Series(np.arange(t.size)).groupby([month, sess]).apply(lambda x: x.to_numpy()).to_dict()
    rng = np.random.default_rng(seed)
    real = trades["r_price"].to_numpy(float)
    mat = np.full((len(trades), n_null), np.nan)
    cens = 0
    for i, row in enumerate(trades.itertuples()):
        cand = keys.get((row.month, row.session))
        if cand is None or cand.size == 0:
            continue
        d = int(row.direction)
        sl_d = float(row.sl_dist_points)
        tp_d = abs(round(float(row.tp_price) / p) - round(float(row.entry_price) / p))
        starts = rng.choice(cand, size=n_null, replace=True)
        r, c = _simulate(lo, hi, sp, op, starts, d, sl_d, tp_d, cl)
        mat[i] = r
        cens += int(c.sum())
    ok = ~np.isnan(mat).any(axis=1)
    null_means = mat[ok].mean(axis=0)
    real_mean = float(real[ok].mean())
    pval = float((1 + np.sum(null_means >= real_mean)) / (1 + n_null))
    by_dir = {}
    for name, dval in (("BUY", 1), ("SELL", -1)):
        mk = ok & (trades["direction"].to_numpy() == dval)
        if mk.sum():
            nm = mat[mk].mean(axis=0)
            rm = float(real[mk].mean())
            by_dir[name] = {"n": int(mk.sum()), "real_mean_r": rm, "null_mean_r": float(nm.mean()),
                            "p_null": float((1 + np.sum(nm >= rm)) / (1 + n_null))}
    return {"available": True, "n_trades": int(ok.sum()), "n_null": n_null, "real_mean_r_price": real_mean,
            "null_mean_r": float(null_means.mean()), "null_p95_mean_r": float(np.quantile(null_means, 0.95)),
            "p_null": pval, "censored_null_entries": cens, "by_direction": by_dir}
