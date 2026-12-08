"""Costes (D-14): comisión determinada con los datos, swap real, estrés de spread y coste de equilibrio.

No se inventa ninguna cifra: la comisión es la que registran las operaciones del tester (y el informe);
el estrés usa múltiplos del spread mediano medido en las señales del propio período.
"""
from __future__ import annotations

import numpy as np
import pandas as pd

STRESS_MULTIPLES = (0.5, 1.0, 2.0)


def commission_info(trades: pd.DataFrame, meta: dict) -> dict:
    if trades.empty:
        return {"n": 0}
    c = trades["commission"].astype(float)
    lots = trades["lots"].astype(float)
    per_lot = (c.abs() / lots.replace(0, np.nan)).dropna()
    return {"n": int(len(trades)), "commission_total": float(c.sum()), "commission_nonzero_trades": int((c != 0).sum()),
            "commission_per_lot_roundturn_median": float(per_lot.median()) if len(per_lot) else 0.0,
            "swap_total": float(trades["swap"].sum()), "swap_nonzero_trades": int((trades["swap"] != 0).sum()),
            "swap_long_points": meta.get("swap_long"), "swap_short_points": meta.get("swap_short"),
            "account_server": meta.get("account_server"), "account_company": meta.get("account_company"),
            "leverage": meta.get("account_leverage")}


def stress(trades: pd.DataFrame, signal_spreads) -> dict:
    """R tras sumar k x spread mediano a cada lado (2 lados por operación), en puntos sobre la distancia del SL."""
    if trades.empty:
        return {}
    med = float(np.median(np.asarray(signal_spreads, float))) if len(signal_spreads) else float(trades["spread_points"].median())
    r = trades["r_net"].to_numpy(float)
    dist = trades["sl_dist_points"].to_numpy(float)
    out = {"median_signal_spread_points": med, "base_expectancy": float(r.mean()), "scenarios": {}}
    for k in STRESS_MULTIPLES:
        extra = 2 * k * med / dist
        rr = r - extra
        out["scenarios"][f"{k}x"] = {"extra_points_roundturn": 2 * k * med, "expectancy": float(rr.mean()),
                                     "net_r": float(rr.sum()), "win_rate": float(np.mean(rr > 0))}
    inv = np.mean(1.0 / dist)
    out["breakeven_extra_points_roundturn"] = float(r.mean() / inv) if r.mean() > 0 else 0.0
    out["breakeven_extra_r_per_trade"] = float(max(r.mean(), 0.0))
    return out


def stressed_r(trades: pd.DataFrame, med_spread: float, k: float) -> np.ndarray:
    return trades["r_net"].to_numpy(float) - 2 * k * med_spread / trades["sl_dist_points"].to_numpy(float)
