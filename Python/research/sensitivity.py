"""Sensibilidad de un parámetro cada vez (D-12): tabla de estabilidad. Nunca se elige el mejor.

Se reporta para cada variante: operaciones, expectancy y su IC, y si cambia el signo o el IC respecto de
su referencia (baseline B-D; las variantes de LiqMinRR se comparan con B-D-LIQ, porque ese parámetro
solo actúa con TP por liquidez). La tabla se ordena por el orden pre-registrado, no por resultado.
"""
from __future__ import annotations

import math

import pandas as pd


def stability(ref: dict, rows: list[dict]) -> pd.DataFrame:
    """rows: [{"variant", "reference", "summary": {...}}] en el orden pre-registrado; ref: {run_id: summary}."""
    out = []
    for r in rows:
        s, b = r["summary"], ref[r["reference"]]
        e, eb = s.get("expectancy", math.nan), b.get("expectancy", math.nan)
        ci, cib = s.get("expectancy_ci95", (math.nan, math.nan)), b.get("expectancy_ci95", (math.nan, math.nan))
        sign_change = (e > 0) != (eb > 0) if e == e and eb == eb else None
        out.append({"variant": r["variant"], "reference": r["reference"], "change": r.get("change", ""), "n": s.get("n", 0),
                    "n_ref": b.get("n", 0), "expectancy": e, "ci95_lo": ci[0], "ci95_hi": ci[1], "expectancy_ref": eb,
                    "sign_change": sign_change, "ci_excludes_0": (ci[0] > 0 or ci[1] < 0) if ci[0] == ci[0] else None,
                    "ref_ci_excludes_0": (cib[0] > 0 or cib[1] < 0) if cib[0] == cib[0] else None,
                    "win_rate": s.get("win_rate"), "profit_factor": s.get("profit_factor"), "max_dd_r": s.get("max_dd_r")})
    return pd.DataFrame(out)


def neighbours_keep_sign(table: pd.DataFrame) -> bool | None:
    if table.empty:
        return None
    sc = table["sign_change"].dropna()
    return bool(not sc.any()) if len(sc) else None
