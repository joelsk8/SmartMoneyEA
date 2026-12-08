"""MFE / MAE y salidas (metodología §6.3 y §6.6). Solo genera hipótesis; nunca cambia reglas."""
from __future__ import annotations

import numpy as np
import pandas as pd


def exits(t_all: pd.DataFrame) -> dict:
    if t_all.empty:
        return {"n": 0}
    n = len(t_all)
    reason = t_all["exit_reason"].where(t_all["closed"], "END")
    out = {"n": n, "pct": {k: float(v / n * 100) for k, v in reason.value_counts().items()}}
    t = t_all[t_all["closed"]]
    sl, tp = t[t["exit_reason"] == "SL"], t[t["exit_reason"] == "TP"]
    out["sl_reached_mfe_pct"] = {str(x): float(np.mean(sl["mfe_r"] >= x) * 100) if len(sl) else np.nan for x in (0.5, 1.0, 1.5)}
    out["tp_mae_max_r"] = float(tp["mae_r"].max()) if len(tp) else np.nan
    out["tp_mae_median_r"] = float(tp["mae_r"].median()) if len(tp) else np.nan
    out["mfe_r_median"] = float(t["mfe_r"].median()) if len(t) else np.nan
    out["mae_r_median"] = float(t["mae_r"].median()) if len(t) else np.nan
    out["time_to_mfe_median_h"] = float(t["time_to_mfe_seconds"].median() / 3600) if len(t) else np.nan
    return out


def r_histogram(r, width: float = 0.25) -> pd.DataFrame:
    r = np.asarray(r, float)
    if r.size == 0:
        return pd.DataFrame(columns=["bin_lo", "bin_hi", "count"])
    lo, hi = np.floor(r.min() / width) * width, np.ceil(r.max() / width) * width + width
    edges = np.arange(lo, hi + 1e-9, width)
    c, e = np.histogram(r, edges)
    return pd.DataFrame({"bin_lo": e[:-1], "bin_hi": e[1:], "count": c})
