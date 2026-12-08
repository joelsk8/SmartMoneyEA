"""Veredicto pre-registrado (D-15, metodología §6.7), en D y a costes base.

Orden de evaluación (fijado antes del baseline, decisions.md D-002):
  1. Insuficiente: n < 30 o semiancho del IC 95 % de la expectancy > 0,5 R.
  2. Claramente negativo: límite superior del IC < 0.
  3. Robusto: todas las condiciones de abajo.
  4. Prometedor: límite inferior del IC > 0 o p nulo < 0,05 (pero falla alguna condición de Robusto o falta T).
  5. Débil: el resto (expectancy positiva con IC que incluye 0, o p nulo >= 0,10; si la expectancy no es
     positiva se indica "expectancy <= 0, compatible con ruido").
Una condición sin dato (p. ej. T aún sellado) cuenta como no cumplida para Robusto.
"""
from __future__ import annotations

import math

CONDITIONS = ["ci_lower_gt_0", "p_null_lt_0.05", "positive_with_2x_spread", "positive_without_top5pct",
              "no_month_over_40pct", "both_halves_positive", "t_positive_within_d_ci", "sensitivity_keeps_sign"]


def verdict(s: dict, *, p_null, stress_2x, without_best, month_share, halves, t_check, sens_keep) -> dict:
    n, (lo, hi) = s.get("n", 0), s.get("expectancy_ci95", (math.nan, math.nan))
    half = s.get("ci_half_width", math.nan)
    cond = {
        "ci_lower_gt_0": lo > 0,
        "p_null_lt_0.05": (p_null is not None and p_null < 0.05),
        "positive_with_2x_spread": (stress_2x is not None and stress_2x > 0),
        "positive_without_top5pct": (without_best is not None and without_best > 0),
        "no_month_over_40pct": (month_share is not None and month_share == month_share and month_share <= 0.40),
        "both_halves_positive": bool(halves and halves["first"]["expectancy"] > 0 and halves["second"]["expectancy"] > 0),
        "t_positive_within_d_ci": t_check,
        "sensitivity_keeps_sign": sens_keep,
    }
    note = ""
    if n < 30 or not (half <= 0.5):
        cat = "INSUFICIENTE"
    elif hi < 0:
        cat = "CLARAMENTE_NEGATIVO"
    elif all(cond[c] is True for c in CONDITIONS):
        cat = "ROBUSTO"
    elif lo > 0 or (p_null is not None and p_null < 0.05):
        cat = "PROMETEDOR"
    else:
        cat = "DEBIL"
        if s.get("expectancy", 0) <= 0:
            note = "expectancy <= 0, compatible con ruido"
    return {"category": cat, "note": note, "n": n, "ci95": (lo, hi), "ci_half_width": half, "p_null": p_null,
            "conditions": cond}
