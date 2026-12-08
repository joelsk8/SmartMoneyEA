"""Batería de robustez (D-13, metodología §6.6). Walk-forward solo como estabilidad: no se reajusta nada."""
from __future__ import annotations

import math

import numpy as np
import pandas as pd

from . import metrics as M


def permutation(r, n_perm=M.N_BOOT, seed=M.SEED) -> dict:
    """Distribución del drawdown máximo y de la peor racha al permutar el orden de las operaciones."""
    r = np.asarray(r, float)
    if r.size < 2:
        return {}
    rng = np.random.default_rng(seed)
    dds, sts = np.empty(n_perm), np.empty(n_perm)
    for i in range(n_perm):
        p = rng.permutation(r)
        eq = np.concatenate([[0.0], np.cumsum(p)])
        dds[i] = np.max(np.maximum.accumulate(eq) - eq)
        sts[i] = M.streaks(p)[1]
    obs_dd, obs_st = M.drawdown(r)[0], M.streaks(r)[1]
    return {"dd_r_observed": obs_dd, "dd_r_p50": float(np.median(dds)), "dd_r_p95": float(np.quantile(dds, 0.95)),
            "dd_observed_percentile": float(np.mean(dds <= obs_dd)), "loss_streak_observed": int(obs_st),
            "loss_streak_p95": float(np.quantile(sts, 0.95))}


def trim(r) -> dict:
    """Sin el 5 % de mejores / peores operaciones (mínimo 2)."""
    r = np.sort(np.asarray(r, float))
    n = r.size
    k = max(2, math.ceil(0.05 * n))
    if n <= 2 * k:
        return {"k": k, "n": n}
    return {"k": k, "n": n, "expectancy_without_best": float(r[:-k].mean()), "expectancy_without_worst": float(r[k:].mean()),
            "expectancy_without_both": float(r[k:-k].mean())}


def leave_one_out(t: pd.DataFrame, cols=("month", "session", "dir_name", "sweep_tf")) -> pd.DataFrame:
    rows = []
    for c in cols:
        if c not in t.columns:
            continue
        for v in sorted(t[c].astype(str).unique()):
            rest = t[t[c].astype(str) != v]["r_net"].to_numpy(float)
            rows.append({"dimension": c, "removed": v, "n_removed": int((t[c].astype(str) == v).sum()), "n_rest": int(rest.size),
                         "expectancy_rest": float(rest.mean()) if rest.size else math.nan,
                         "net_r_rest": float(rest.sum()) if rest.size else math.nan})
    return pd.DataFrame(rows)


def month_concentration(t: pd.DataFrame) -> dict:
    net = t["r_net"].sum()
    by = t.groupby("month")["r_net"].sum()
    if net <= 0 or by.empty:
        return {"max_month_share": math.nan, "month": None}
    m = by.idxmax()
    return {"max_month_share": float(by.max() / net), "month": m}


def halves(t: pd.DataFrame, start: int, end: int) -> dict:
    mid = start + (end - start) / 2
    a = t[t["signal_time"] < mid]["r_net"].to_numpy(float)
    b = t[t["signal_time"] >= mid]["r_net"].to_numpy(float)
    f = lambda x: {"n": int(x.size), "expectancy": float(x.mean()) if x.size else math.nan, "net_r": float(x.sum())}  # noqa: E731
    return {"split_server_ts": int(mid), "first": f(a), "second": f(b)}


def rolling_windows(t: pd.DataFrame, months: int = 6) -> pd.DataFrame:
    if t.empty:
        return pd.DataFrame()
    per = pd.PeriodIndex(t["month"], freq="M")
    rows = []
    for p0 in pd.period_range(per.min(), per.max() - (months - 1), freq="M"):
        mask = (per >= p0) & (per <= p0 + months - 1)
        r = t.loc[mask, "r_net"].to_numpy(float)
        rows.append({"from": str(p0), "to": str(p0 + months - 1), "n": int(r.size),
                     "expectancy": float(r.mean()) if r.size else math.nan, "net_r": float(r.sum())})
    return pd.DataFrame(rows)
