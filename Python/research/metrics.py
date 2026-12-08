"""Métricas pre-registradas (D-04, D-05, metodología §6.3). Sin Sharpe, Sortino ni Ulcer.

Todas las funciones son puras y deterministas (semilla fija). R ordenada por cierre.
"""
from __future__ import annotations

import math

import numpy as np

SEED = 20261207
N_BOOT = 10_000


def _rng(seed=SEED):
    return np.random.default_rng(seed)


def wilson(k: int, n: int, z: float = 1.959964):
    if n == 0:
        return (math.nan, math.nan)
    p = k / n
    den = 1 + z * z / n
    c = (p + z * z / (2 * n)) / den
    h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / den
    return (c - h, c + h)


def profit_factor(r):
    r = np.asarray(r, float)
    gl = -r[r < 0].sum()
    gw = r[r > 0].sum()
    return math.inf if gl == 0 and gw > 0 else (gw / gl if gl > 0 else math.nan)


def bootstrap(r, n_boot=N_BOOT, seed=SEED):
    """Medias y profit factors de remuestras con reemplazo."""
    r = np.asarray(r, float)
    if r.size == 0:
        return np.array([]), np.array([])
    idx = _rng(seed).integers(0, r.size, size=(n_boot, r.size))
    s = r[idx]
    means = s.mean(axis=1)
    gw = np.where(s > 0, s, 0).sum(axis=1)
    gl = -np.where(s < 0, s, 0).sum(axis=1)
    with np.errstate(divide="ignore", invalid="ignore"):
        pf = np.where(gl > 0, gw / gl, np.inf)
    return means, pf


def ci(a, level=0.95):
    a = np.asarray(a, float)
    a = a[~np.isnan(a)]
    if a.size == 0:
        return (math.nan, math.nan)
    lo = (1 - level) / 2
    return (float(np.quantile(a, lo)), float(np.quantile(a, 1 - lo)))


def p_bootstrap_le0(r, n_boot=N_BOOT, seed=SEED):
    """p-valor bootstrap de H0: expectancy <= 0 (remuestreo de la muestra centrada en 0)."""
    r = np.asarray(r, float)
    if r.size < 2:
        return math.nan
    m = r.mean()
    means, _ = bootstrap(r - m, n_boot, seed)
    return float((1 + np.sum(means >= m)) / (1 + n_boot))


def drawdown(r):
    """Drawdown máximo en R sobre la curva acumulada que empieza en 0; devuelve (máx, inicio, fin) en índices."""
    r = np.asarray(r, float)
    if r.size == 0:
        return 0.0, 0, 0
    eq = np.concatenate([[0.0], np.cumsum(r)])
    peak = np.maximum.accumulate(eq)
    dd = peak - eq
    j = int(np.argmax(dd))
    i = int(np.argmax(eq[: j + 1])) if j > 0 else 0
    return float(dd[j]), i, j


def drawdown_pct(balance):
    b = np.asarray(balance, float)
    if b.size == 0:
        return 0.0
    peak = np.maximum.accumulate(b)
    return float(np.max((peak - b) / peak) * 100.0)


def dd_duration_days(r, times):
    """Duración máxima (días) desde un máximo de la curva en R hasta recuperarlo (o hasta el final)."""
    r = np.asarray(r, float)
    if r.size == 0:
        return 0.0
    eq = np.cumsum(r)
    t = np.asarray(times, float)
    peak, peak_t, best = 0.0, t[0], 0.0
    for e, ti in zip(eq, t):
        if e >= peak:
            best = max(best, ti - peak_t)
            peak, peak_t = e, ti
    best = max(best, t[-1] - peak_t)
    return best / 86400.0


def streaks(r):
    r = np.asarray(r, float)
    mw = ml = cw = cl = 0
    for x in r:
        if x > 0:
            cw, cl = cw + 1, 0
        elif x < 0:
            cl, cw = cl + 1, 0
        else:
            cw = cl = 0
        mw, ml = max(mw, cw), max(ml, cl)
    return mw, ml


def summary(r, *, times=None, balance=None, durations=None, period_days=None, crossed_weekend=None,
            boot=True, seed=SEED) -> dict:
    """Bloque de métricas de §6.3 para un vector de R netas (ordenadas por cierre)."""
    r = np.asarray(r, float)
    n = int(r.size)
    out = {"n": n}
    if n == 0:
        return out
    wins, losses = r[r > 0], r[r < 0]
    mean = float(r.mean())
    sd = float(r.std(ddof=1)) if n > 1 else math.nan
    out.update({
        "net_r": float(r.sum()), "expectancy": mean, "median_r": float(np.median(r)), "sd_r": sd,
        "win_rate": float(wins.size / n), "win_rate_wilson95": wilson(int(wins.size), n),
        "profit_factor": profit_factor(r),
        "avg_win": float(wins.mean()) if wins.size else math.nan,
        "avg_loss": float(losses.mean()) if losses.size else math.nan,
    })
    payoff = out["avg_win"] / -out["avg_loss"] if wins.size and losses.size else math.nan
    out["payoff"] = payoff
    out["breakeven_win_rate"] = 1 / (1 + payoff) if payoff == payoff else math.nan
    out["t_stat"] = mean / (sd / math.sqrt(n)) if n > 1 and sd > 0 else math.nan
    if boot:
        means, pf = bootstrap(r, seed=seed)
        out["expectancy_ci95"] = ci(means)
        out["ci_half_width"] = (out["expectancy_ci95"][1] - out["expectancy_ci95"][0]) / 2
        out["profit_factor_ci95"] = ci(np.where(np.isinf(pf), np.nan, pf))
        out["p_boot_le0"] = p_bootstrap_le0(r, seed=seed)
    dd, i, j = drawdown(r)
    out["max_dd_r"] = dd
    out["recovery_factor_r"] = out["net_r"] / dd if dd > 0 else math.nan
    mw, ml = streaks(r)
    out["max_win_streak"], out["max_loss_streak"] = mw, ml
    if balance is not None:
        out["max_dd_pct"] = drawdown_pct(balance)
    if times is not None:
        out["dd_duration_days"] = dd_duration_days(r, times)
    srt = np.sort(r)[::-1]
    out["best_r"], out["worst_r"] = float(srt[0]), float(srt[-1])
    k5 = max(1, math.ceil(0.05 * n))
    net = out["net_r"]
    out["top3_share_net"] = float(srt[:3].sum() / net) if net > 0 else math.nan
    out["top5pct_share_net"] = float(srt[:k5].sum() / net) if net > 0 else math.nan
    if durations is not None:
        d = np.asarray(durations, float)
        out["duration_mean_h"] = float(d.mean() / 3600)
        out["duration_median_h"] = float(np.median(d) / 3600)
        if period_days:
            out["exposure_pct"] = float(d.sum() / (period_days * 86400) * 100)
    if period_days:
        out["trades_per_month"] = n / (period_days / 30.4375)
    if crossed_weekend is not None:
        out["crossed_weekend_pct"] = float(np.mean(np.asarray(crossed_weekend, float)) * 100)
    return out


def benjamini_hochberg(p):
    """q-valores de Benjamini-Hochberg (NaN se conserva)."""
    p = np.asarray(p, float)
    q = np.full(p.shape, np.nan)
    ok = ~np.isnan(p)
    pv = p[ok]
    m = pv.size
    if m == 0:
        return q
    order = np.argsort(pv)
    ranked = pv[order] * m / (np.arange(m) + 1)
    ranked = np.minimum.accumulate(ranked[::-1])[::-1]
    out = np.empty(m)
    out[order] = np.minimum(ranked, 1.0)
    q[ok] = out
    return q
