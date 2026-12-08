# Cierre de D (desarrollo)

Cerrado: 2026-12-08T22:34:44+00:00. Después de este cierre no se cambia ninguna regla ni criterio.

## Veredicto D-15 en D: **PROMETEDOR** 

| métrica | valor |
|---|---|
| ci_lower_gt_0 | sí |
| p_null_lt_0.05 | sí |
| positive_with_2x_spread | sí |
| positive_without_top5pct | sí |
| no_month_over_40pct | sí |
| both_halves_positive | sí |
| t_positive_within_d_ci | — |
| sensitivity_keeps_sign | sí |


IC 95 % de la expectancy: [0.036, 0.383] · semiancho 0.173 · p nulo 0.009

La condición de T se evalúa una sola vez en `reports/FINAL/`.

## TP 2R frente a siguiente liquidez — cartera (B-D frente a B-D-LIQ)

```json
{
 "tp_2r": {
  "n": 281,
  "expectancy": 0.208522,
  "expectancy_ci95": [
   0.036325,
   0.38253
  ],
  "win_rate": 0.409253,
  "profit_factor": 1.346276,
  "max_dd_r": 11.851892,
  "net_r": 58.594678
 },
 "tp_next_liquidity": {
  "n": 116,
  "expectancy": 0.105348,
  "expectancy_ci95": [
   -0.166495,
   0.381807
  ],
  "win_rate": 0.387931,
  "profit_factor": 1.169582,
  "max_dd_r": 12.529257,
  "net_r": 12.220336
 }
}
```

## TP — pares sobre las mismas señales (B-D)

```json
{
 "triggered": {
  "signals": 307,
  "censored_excluded": 0,
  "liq_plan_status": {
   "LIQ_TOO_CLOSE": 186,
   "OPENED": 117,
   "NO_LIQUIDITY": 4
  },
  "fixed_plan_status": {
   "OPENED": 307
  },
  "per_signal": {
   "n": 307,
   "mean_r_2r": 0.211726,
   "mean_r_liq": 0.054167,
   "mean_diff_liq_minus_2r": -0.157559,
   "diff_ci95": [
    -0.301022,
    -0.016744
   ],
   "p_boot_diff_le0": 0.984702,
   "liq_better_ci_above_0": false
  },
  "intersection": {
   "n": 117,
   "mean_r_2r": 0.179487,
   "mean_r_liq": 0.142131,
   "mean_diff_liq_minus_2r": -0.037356,
   "diff_ci95": [
    -0.196432,
    0.119539
   ],
   "p_boot_diff_le0": 0.686031,
   "liq_better_ci_above_0": false
  }
 },
 "all_quoted": {
  "signals": 1190,
  "censored_excluded": 0,
  "liq_plan_status": {
   "LIQ_TOO_CLOSE": 680,
   "OPENED": 505,
   "NO_LIQUIDITY": 4,
   "PRICE_BEYOND_SL": 1
  },
  "fixed_plan_status": {
   "OPENED": 1189,
   "PRICE_BEYOND_SL": 1
  },
  "per_signal": {
   "n": 1190,
   "mean_r_2r": 0.039496,
   "mean_r_liq": -0.017589,
   "mean_diff_liq_minus_2r": -0.057085,
   "diff_ci95": [
    -0.126825,
    0.014298
   ],
   "p_boot_diff_le0": 0.944706,
   "liq_better_ci_above_0": false
  },
  "intersection": {
   "n": 505,
   "mean_r_2r": -0.019802,
   "mean_r_liq": -0.041447,
   "mean_diff_liq_minus_2r": -0.021645,
   "diff_ci95": [
    -0.103402,
    0.06156
   ],
   "p_boot_diff_le0": 0.70143,
   "liq_better_ci_above_0": false
  }
 }
}
```

## Modelo de ticks alternativo

```json
{
 "baseline_model": 1,
 "alt_model": 4,
 "baseline": {
  "n": 281,
  "net_r": 58.594678,
  "expectancy": 0.208522,
  "expectancy_ci95": [
   0.036325,
   0.38253
  ],
  "ci_half_width": 0.173103,
  "win_rate": 0.409253,
  "win_rate_wilson95": [
   0.353362,
   0.467591
  ],
  "profit_factor": 1.346276,
  "max_dd_r": 11.851892,
  "max_dd_pct": 11.010713,
  "p_boot_le0": 0.009599
 },
 "alt": {
  "n": 282,
  "net_r": 57.256059,
  "expectancy": 0.203036,
  "expectancy_ci95": [
   0.029076,
   0.37884
  ],
  "ci_half_width": 0.174882,
  "win_rate": 0.407801,
  "win_rate_wilson95": [
   0.352057,
   0.466024
  ],
  "profit_factor": 1.333138,
  "max_dd_r": 11.907062,
  "max_dd_pct": 11.080804,
  "p_boot_le0": 0.011099
 }
}
```

## Sensibilidad (orden pre-registrado; no se elige ninguna variante)

| variant | reference | change | n | n_ref | expectancy | ci95_lo | ci95_hi | expectancy_ref | sign_change | ci_excludes_0 | ref_ci_excludes_0 | win_rate | profit_factor | max_dd_r |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| S01-SS1 | B-D | SwingStrength (todos) = 1 | 317 | 281 | 0.002 | -0.155 | 0.158 | 0.209 | no | no | sí | 0.341 | 1.003 | 20.899 |
| S02-SS3 | B-D | SwingStrength (todos) = 3 | 277 | 281 | 0.074 | -0.094 | 0.246 | 0.209 | no | no | sí | 0.368 | 1.115 | 18.918 |
| S03-LIQK0075 | B-D | LiqK (todos) = 0,075 | 282 | 281 | 0.204 | 0.032 | 0.379 | 0.209 | no | sí | sí | 0.408 | 1.338 | 11.852 |
| S04-LIQK0125 | B-D | LiqK (todos) = 0,125 | 280 | 281 | 0.213 | 0.040 | 0.388 | 0.209 | no | sí | sí | 0.411 | 1.354 | 11.852 |
| S05-LIQH250 | B-D | Horizonte de liquidez = 250 | 281 | 281 | 0.209 | 0.036 | 0.383 | 0.209 | no | sí | sí | 0.409 | 1.346 | 11.852 |
| S06-LIQH1000 | B-D | Horizonte de liquidez = 1000 | 281 | 281 | 0.209 | 0.036 | 0.383 | 0.209 | no | sí | sí | 0.409 | 1.346 | 11.852 |
| S07-DISPK075 | B-D | DispK (todos) = 0,75 | 345 | 281 | 0.138 | -0.017 | 0.292 | 0.209 | no | no | sí | 0.386 | 1.221 | 16.569 |
| S08-DISPK125 | B-D | DispK (todos) = 1,25 | 209 | 281 | 0.206 | 0.009 | 0.408 | 0.209 | no | sí | sí | 0.407 | 1.344 | 14.802 |
| S09-HTF-H4 | B-D | HtfMode = H4 | 501 | 281 | 0.128 | 0.001 | 0.257 | 0.209 | no | sí | sí | 0.381 | 1.205 | 27.083 |
| S10-HTF-H1 | B-D | HtfMode = H1 | 451 | 281 | 0.056 | -0.075 | 0.186 | 0.209 | no | no | sí | 0.359 | 1.086 | 20.121 |
| S11-HTF-NONE | B-D | HtfMode = NONE | 932 | 281 | 0.012 | -0.081 | 0.104 | 0.209 | no | no | sí | 0.344 | 1.019 | 30.255 |
| S12-TPRR15 | B-D | TpRR = 1,5 | 292 | 281 | 0.132 | -0.012 | 0.274 | 0.209 | no | no | sí | 0.459 | 1.240 | 14.110 |
| S13-TPRR25 | B-D | TpRR = 2,5 | 278 | 281 | 0.248 | 0.054 | 0.443 | 0.209 | no | sí | sí | 0.363 | 1.382 | 15.667 |
| S14-LIQMINRR05 | B-D-LIQ | TP por liquidez con LiqMinRR = 0,5 | 194 | 116 | 0.076 | -0.104 | 0.255 | 0.105 | no | no | no | 0.479 | 1.146 | 13.800 |
| S15-LIQMINRR15 | B-D-LIQ | TP por liquidez con LiqMinRR = 1,5 | 72 | 116 | 0.198 | -0.194 | 0.607 | 0.105 | no | no | no | 0.361 | 1.301 | 8.884 |
| S16-SLBUF | B-D | SlBuffer = spread mediano de las señales TRIGGERED de B-D | 281 | 281 | 0.175 | 0.006 | 0.348 | 0.209 | no | sí | sí | 0.399 | 1.287 | 13.113 |

