"""TP 2R frente a siguiente liquidez (D-11), por pares sobre las mismas señales (operaciones virtuales D-09).

Pre-registrado (research/PREREGISTRATION.md):
  - población principal: señales TRIGGERED del período (las que la estrategia operaría si no tuviera
    posición abierta), con el resultado por señal; una señal sin plan válido en un modo cuenta 0 R en ese
    modo (el modo de liquidez también filtra señales);
  - secundaria: solo las señales con plan válido y salida SL/TP en los dos modos (intersección);
  - descriptiva: todas las señales con precio (incluye las rechazadas por HTF);
  - las virtuales censuradas (END) quedan fuera de la diferencia y se cuentan.
La comparación no sirve para elegir el ganador en la misma muestra: el TP por defecto (2R) solo cambiaría
con IC de la diferencia > 0 en D **y** confirmación en el forward.
"""
from __future__ import annotations

import numpy as np
import pandas as pd

from . import metrics as M


def paired(shadow: pd.DataFrame) -> dict:
    if shadow.empty:
        return {}
    s = shadow.copy()
    s["r"] = pd.to_numeric(s["r"], errors="coerce")
    a = s[s["tp_mode"] == "FIXED_RR"].set_index("setup_id")
    b = s[s["tp_mode"] == "NEXT_LIQUIDITY"].set_index("setup_id")
    ids = a.index.intersection(b.index)
    a, b = a.loc[ids], b.loc[ids]
    out = {}
    pops = {"triggered": a["signal_status"] == "TRIGGERED", "all_quoted": pd.Series(True, index=ids)}
    for name, mask in pops.items():
        aa, bb = a[mask], b[mask]
        censored = (aa["exit_reason"] == "END") | (bb["exit_reason"] == "END")
        aa, bb = aa[~censored], bb[~censored]
        ra = np.where(aa["plan_status"] == "OPENED", aa["r"], 0.0).astype(float)
        rb = np.where(bb["plan_status"] == "OPENED", bb["r"], 0.0).astype(float)
        both = ((aa["plan_status"] == "OPENED") & (bb["plan_status"] == "OPENED")).to_numpy()
        res = {"signals": int(len(aa)), "censored_excluded": int(censored.sum()),
               "liq_plan_status": bb["plan_status"].value_counts().to_dict(),
               "fixed_plan_status": aa["plan_status"].value_counts().to_dict()}
        for label, x, y in (("per_signal", ra, rb), ("intersection", ra[both], rb[both])):
            d = y - x
            blk = {"n": int(d.size)}
            if d.size:
                means, _ = M.bootstrap(d)
                blk.update({"mean_r_2r": float(x.mean()), "mean_r_liq": float(y.mean()), "mean_diff_liq_minus_2r": float(d.mean()),
                            "diff_ci95": M.ci(means), "p_boot_diff_le0": M.p_bootstrap_le0(d)})
                lo = blk["diff_ci95"][0]
                blk["liq_better_ci_above_0"] = bool(lo > 0)
            res[label] = blk
        out[name] = res
    return out


def portfolio(base_summary: dict, liq_summary: dict | None) -> dict:
    keys = ["n", "expectancy", "expectancy_ci95", "win_rate", "profit_factor", "max_dd_r", "net_r"]
    return {"tp_2r": {k: base_summary.get(k) for k in keys},
            "tp_next_liquidity": ({k: liq_summary.get(k) for k in keys} if liq_summary else None)}
