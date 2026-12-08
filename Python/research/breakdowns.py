"""Desgloses descriptivos (metodología §6.4). Celdas con menos de 10 operaciones: solo el número.
Los p-valores por subgrupo son exploratorios y llevan corrección de Benjamini-Hochberg."""
from __future__ import annotations

import numpy as np
import pandas as pd

from . import metrics as M

MIN_CELL = 10
N_BOOT_CELL = 2000


def table(t: pd.DataFrame, by: str, r_col: str = "r_net") -> pd.DataFrame:
    rows = []
    if t.empty or by not in t.columns:
        return pd.DataFrame()
    for key, g in t.groupby(by, observed=True, dropna=False):
        r = g[r_col].to_numpy(float)
        row = {"group": by, "value": str(key), "n": len(r)}
        if len(r) >= MIN_CELL:
            means, _ = M.bootstrap(r, n_boot=N_BOOT_CELL)
            lo, hi = M.ci(means)
            row.update({"net_r": r.sum(), "expectancy": r.mean(), "ci95_lo": lo, "ci95_hi": hi,
                        "win_rate": float(np.mean(r > 0)), "profit_factor": M.profit_factor(r),
                        "p_boot_le0": M.p_bootstrap_le0(r, n_boot=N_BOOT_CELL)})
        rows.append(row)
    return pd.DataFrame(rows)


def binned(t: pd.DataFrame, col: str, name: str, q: int = 3) -> pd.Series:
    x = pd.to_numeric(t[col], errors="coerce") if col in t.columns else pd.Series(np.nan, index=t.index)
    if x.notna().sum() < q:
        return pd.Series(["NA"] * len(t), index=t.index, name=name)
    try:
        b = pd.qcut(x.rank(method="first"), q, labels=[f"T{i + 1}" for i in range(q)])
    except ValueError:
        return pd.Series(["NA"] * len(t), index=t.index, name=name)
    edges = x.groupby(b, observed=True).agg(["min", "max"])
    lab = {k: f"{k} [{v['min']:.3g}..{v['max']:.3g}]" for k, v in edges.iterrows()}
    return b.map(lab).astype(str).where(x.notna(), "NA").rename(name)


def all_breakdowns(t: pd.DataFrame) -> pd.DataFrame:
    if t.empty:
        return pd.DataFrame()
    t = t.copy()
    t["htf_at_choch"] = t["htf_h4_at_choch"].astype(str) + "/" + t["htf_h1_at_choch"].astype(str)
    t["htf_at_signal"] = t["htf_h4"].astype(str) + "/" + t["htf_h1"].astype(str)
    for col, name in [("sweep_depth_points", "sweep_depth_points_t"), ("sweep_depth_atr", "sweep_depth_atr_t"),
                      ("sl_dist_points", "sl_dist_points_t"), ("sl_dist_atr", "sl_dist_atr_t"), ("next_liq_r", "next_liq_r_t"),
                      ("choch_to_entry_min", "choch_to_entry_min_t"), ("disp_body_atr", "disp_body_atr_t"),
                      ("fvg_size_atr", "fvg_size_atr_t"), ("mit_penetration_pct", "mit_penetration_t"),
                      ("spread_points", "spread_t")]:
        t[name] = binned(t, col, name)
    t["fvg_first"] = np.where(t.get("fvg_position", pd.Series(np.nan, index=t.index)) == 1, "FIRST", "LATER")
    groups = ["dir_name", "month", "weekday", "hour_utc", "session", "sweep_tf", "liq_type", "sweep_count",
              "sweep_depth_points_t", "sweep_depth_atr_t", "sl_dist_points_t", "sl_dist_atr_t", "next_liq_r_t",
              "choch_to_entry_min_t", "disp_body_atr_t", "fvg_size_atr_t", "fvg_first", "mit_penetration_t",
              "engulf_touches_zone", "htf_at_choch", "htf_at_signal", "vol_tercile", "spread_t"]
    out = pd.concat([table(t, g) for g in groups if g in t.columns], ignore_index=True)
    if "p_boot_le0" in out.columns:
        out["q_bh_exploratory"] = M.benjamini_hochberg(out["p_boot_le0"].to_numpy(float))
    return out
