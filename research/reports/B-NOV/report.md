# Reporte B-NOV — noviembre de 2026: período contaminado, solo diagnóstico

- Ejecución: `B-NOV` · prefijo `B-NOV_XAUUSD` · EA 0.10.0 · modelo 1
- Período evaluable (servidor): 2026-11-02 01:00 → 2026-12-01 00:00 (excl.)
- Validación capa 1: **OK** · operaciones censuradas (END): 0
- Meses fuera del veredicto por cobertura < 90 %: ninguno
- Veredicto preliminar D-15 (sin T ni sensibilidad): **INSUFICIENTE** 

## 1. General

| métrica | valor |
|---|---|
| n | 3 |
| net_r | 0 |
| expectancy | 0 |
| median_r | -1 |
| sd_r | 1.732 |
| win_rate | 0.333 |
| win_rate_wilson95 | [0.061, 0.792] |
| profit_factor | 1 |
| avg_win | 2 |
| avg_loss | -1 |
| payoff | 2 |
| breakeven_win_rate | 0.333 |
| t_stat | 0 |
| expectancy_ci95 | [-1, 2] |
| ci_half_width | 1.500 |
| profit_factor_ci95 | [0, 4] |
| p_boot_le0 | 0.703 |
| max_dd_r | 2 |
| recovery_factor_r | 0 |
| max_win_streak | 1 |
| max_loss_streak | 2 |
| max_dd_pct | 1.919 |
| dd_duration_days | 10.807 |
| best_r | 2 |
| worst_r | -1 |
| top3_share_net | — |
| top5pct_share_net | — |
| duration_mean_h | 1 |
| duration_median_h | 0.878 |
| exposure_pct | 0.432 |
| trades_per_month | 3.153 |
| crossed_weekend_pct | 0 |


## 2. Mensual

| value | n |
|---|---|
| 2026-11 | 3 |


## 3. BUY / SELL

| value | n |
|---|---|
| BUY | 1 |
| SELL | 2 |


## 4. Sesión (UTC: Asia 22–07, Londres 07–12, solape 12–16, NY 16–22)

| value | n |
|---|---|
| LDN_NY | 1 |
| LONDON | 2 |


## 5. Hora UTC

| value | n |
|---|---|
| 8 | 1 |
| 11 | 1 |
| 14 | 1 |


## 6. Funnel

| etapa | alcanzan |
|---|---|
| 1 setup creado (CHOCH vinculado) | 152 |
| 2 Displacement M1 ligado | 110 |
| 3 FVG candidato | 87 |
| 4 candidato mitigado | 79 |
| 5 disparo (Engulfing ordinal 1) | 15 |
| 6 pasa calentamiento y HTF | 3 |
| 7 operación abierta | 3 |
| 8 salida SL/TP | 3 |


Sweeps evaluables: 347 {'LINKED': 246, 'INVALIDATED': 78, 'CONSUMED_DEAD': 23} · CHOCH M1 de la ejecución: 1285 (sin Sweep: 1132)


## 7. Motivos de no entrada

| block | item | count |
|---|---|---|
| sweeps | evaluables (sin BEFORE_START) | 347 |
| sweep_status | LINKED | 246 |
| sweep_status | INVALIDATED | 78 |
| sweep_status | CONSUMED_DEAD | 23 |
| no_entry_reason | NO_ENGULFING | 64 |
| no_entry_reason | NO_DISPLACEMENT | 42 |
| no_entry_reason | NO_FVG | 23 |
| no_entry_reason | NOT_MITIGATED | 8 |
| setup_end_reason | SUPERSEDED | 117 |
| setup_end_reason | SWEEP_INVALIDATED | 20 |
| setup_end_reason | TRIGGERED | 15 |
| signal_status | REJECTED_HTF | 12 |
| signal_status | TRIGGERED | 3 |
| htf_rejection | AGAINST_H4+H1 | 9 |
| htf_rejection | AGAINST_H1 | 3 |
| exec_status | NOT_TRIGGERED | 12 |
| exec_status | OPENED | 3 |
| trade_exit | SL | 2 |
| trade_exit | TP | 1 |


## 8. MFE / MAE

| métrica | valor |
|---|---|
| n | 3 |
| pct | {'SL': 66.66666666666666, 'TP': 33.33333333333333} |
| sl_reached_mfe_pct | {'0.5': 50.0, '1.0': 0.0, '1.5': 0.0} |
| tp_mae_max_r | 0.510 |
| tp_mae_median_r | 0.510 |
| mfe_r_median | 0.825 |
| mae_r_median | 1 |
| time_to_mfe_median_h | 0.878 |


## 9. Distribución de R

| bin_lo | bin_hi | count |
|---|---|---|
| -1 | -0.750 | 2 |
| -0.750 | -0.500 | 0 |
| -0.500 | -0.250 | 0 |
| -0.250 | 0 | 0 |
| 0 | 0.250 | 0 |
| 0.250 | 0.500 | 0 |
| 0.500 | 0.750 | 0 |
| 0.750 | 1 | 0 |
| 1 | 1.250 | 0 |
| 1.250 | 1.500 | 0 |
| 1.500 | 1.750 | 0 |
| 1.750 | 2 | 0 |
| 2 | 2.250 | 1 |


## 10. TP 2R frente a siguiente liquidez (pares, operaciones virtuales)

```json
{
 "triggered": {
  "signals": 3,
  "censored_excluded": 0,
  "liq_plan_status": {
   "OPENED": 2,
   "LIQ_TOO_CLOSE": 1
  },
  "fixed_plan_status": {
   "OPENED": 3
  },
  "per_signal": {
   "n": 3,
   "mean_r_2r": 0.0,
   "mean_r_liq": 0.3822,
   "mean_diff_liq_minus_2r": 0.3822,
   "diff_ci95": [
    0.0,
    1.0
   ],
   "p_boot_diff_le0": 0.037796,
   "liq_better_ci_above_0": false
  },
  "intersection": {
   "n": 2,
   "mean_r_2r": 0.5,
   "mean_r_liq": 0.5733,
   "mean_diff_liq_minus_2r": 0.0733,
   "diff_ci95": [
    0.0,
    0.1466
   ],
   "p_boot_diff_le0": 0.244276,
   "liq_better_ci_above_0": false
  }
 },
 "all_quoted": {
  "signals": 15,
  "censored_excluded": 0,
  "liq_plan_status": {
   "LIQ_TOO_CLOSE": 11,
   "OPENED": 4
  },
  "fixed_plan_status": {
   "OPENED": 15
  },
  "per_signal": {
   "n": 15,
   "mean_r_2r": 0.0,
   "mean_r_liq": 0.181013,
   "mean_diff_liq_minus_2r": 0.181013,
   "diff_ci95": [
    -0.42876,
    0.714347
   ],
   "p_boot_diff_le0": 0.282072,
   "liq_better_ci_above_0": false
  },
  "intersection": {
   "n": 4,
   "mean_r_2r": 0.5,
   "mean_r_liq": 0.6788,
   "mean_diff_liq_minus_2r": 0.1788,
   "diff_ci95": [
    0.0,
    0.42645
   ],
   "p_boot_diff_le0": 0.077092,
   "liq_better_ci_above_0": false
  }
 }
}
```


## 11. Robustez y modelo nulo

```json
{
 "robustness": {
  "permutation": {
   "dd_r_observed": 2.0,
   "dd_r_p50": 2.0,
   "dd_r_p95": 2.0,
   "dd_observed_percentile": 1.0,
   "loss_streak_observed": 2,
   "loss_streak_p95": 2.0
  },
  "trim": {
   "k": 2,
   "n": 3
  },
  "month_concentration": {
   "max_month_share": null,
   "month": null
  },
  "halves": {
   "split_server_ts": 1794832200,
   "first": {
    "n": 2,
    "expectancy": -1.0,
    "net_r": -2.0
   },
   "second": {
    "n": 1,
    "expectancy": 2.0,
    "net_r": 2.0
   }
  },
  "without_gap_trades": {
   "n": 3,
   "net_r": 0.0,
   "expectancy": 0.0,
   "median_r": -1.0,
   "sd_r": 1.732051,
   "win_rate": 0.333333,
   "win_rate_wilson95": [
    0.061492,
    0.79234
   ],
   "profit_factor": 1.0,
   "avg_win": 2.0,
   "avg_loss": -1.0,
   "payoff": 2.0,
   "breakeven_win_rate": 0.333333,
   "t_stat": 0.0,
   "max_dd_r": 2.0,
   "recovery_factor_r": 0.0,
   "max_win_streak": 1,
   "max_loss_streak": 2,
   "best_r": 2.0,
   "worst_r": -1.0,
   "top3_share_net": null,
   "top5pct_share_net": null
  }
 },
 "null_model": {
  "available": true,
  "n_trades": 3,
  "n_null": 1000,
  "real_mean_r_price": 0.0,
  "null_mean_r": 0.042,
  "null_p95_mean_r": 1.0,
  "p_null": 0.731269,
  "censored_null_entries": 0,
  "by_direction": {
   "BUY": {
    "n": 1,
    "real_mean_r": -1.0,
    "null_mean_r": -0.223,
    "p_null": 1.0
   },
   "SELL": {
    "n": 2,
    "real_mean_r": 0.5,
    "null_mean_r": 0.1745,
    "p_null": 0.635365
   }
  }
 }
}
```

Quitar cada valor (leave-one-out):

| dimension | removed | n_removed | n_rest | expectancy_rest | net_r_rest |
|---|---|---|---|---|---|
| month | 2026-11 | 3 | 0 | — | — |
| session | LDN_NY | 1 | 2 | 0.500 | 1 |
| session | LONDON | 2 | 1 | -1 | -1 |
| dir_name | BUY | 1 | 2 | 0.500 | 1 |
| dir_name | SELL | 2 | 1 | -1 | -1 |
| sweep_tf | M15 | 2 | 1 | 2 | 2 |
| sweep_tf | M30 | 1 | 2 | -1 | -2 |


Ventanas de 6 meses (estabilidad, sin reajuste):

_(sin datos)_


## 12. Sensibilidad

Se reporta en `reports/D_CLOSE/` (una ejecución por variante, solo en D).


## 13. Calidad de datos

```json
{
 "server_offset": {
  "verified": true,
  "resume_hour_server_us_summer": null,
  "resume_hour_server_us_winter": [
   1,
   1.0
  ],
  "assumed": "servidor = UTC+3 con horario de verano de EE. UU., UTC+2 sin él (cierre de NY)"
 },
 "coverage": {
  "ref_bars_per_day": 1378.0,
  "days": 21,
  "days_below_95": 2,
  "days_missing": 0,
  "month_coverage": {
   "2026-11": 0.9898
  },
  "months_excluded": [],
  "gaps_count": 0,
  "gaps_minutes_total": 0
 },
 "spread": {
  "median": 10.0,
  "p90": 11.0,
  "by_month_median": {
   "2026-11": 10.0
  },
  "by_hour_utc_median": {
   "0": 11.0,
   "1": 11.0,
   "2": 11.0,
   "3": 11.0,
   "4": 11.0,
   "5": 11.0,
   "6": 11.0,
   "7": 10.0,
   "8": 9.0,
   "9": 9.0,
   "10": 9.0,
   "11": 9.0,
   "12": 10.0,
   "13": 10.0,
   "14": 10.0,
   "15": 10.0,
   "16": 10.0,
   "17": 8.0,
   "18": 8.0,
   "19": 8.0,
   "20": 8.0,
   "21": 17.0,
   "23": 11.0
  }
 }
}
```

Huecos > 5 min dentro del día: 0 (0 min). Operaciones que cruzan un hueco: 0.


## 14. Costes

```json
{
 "commission": {
  "n": 3,
  "commission_total": 0.0,
  "commission_nonzero_trades": 0,
  "commission_per_lot_roundturn_median": 0.0,
  "swap_total": 0.0,
  "swap_nonzero_trades": 0,
  "swap_long_points": "-77.040000000000006",
  "swap_short_points": "27.699999999999999",
  "account_server": "PepperstoneBS-MT5-Live01",
  "account_company": "Pepperstone Markets Limited",
  "leverage": "200"
 },
 "stress": {
  "median_signal_spread_points": 9.0,
  "base_expectancy": 0.0,
  "scenarios": {
   "0.5x": {
    "extra_points_roundturn": 9.0,
    "expectancy": -0.011444,
    "net_r": -0.034332,
    "win_rate": 0.333333
   },
   "1.0x": {
    "extra_points_roundturn": 18.0,
    "expectancy": -0.022888,
    "net_r": -0.068664,
    "win_rate": 0.333333
   },
   "2.0x": {
    "extra_points_roundturn": 36.0,
    "expectancy": -0.045776,
    "net_r": -0.137327,
    "win_rate": 0.333333
   }
  },
  "breakeven_extra_points_roundturn": 0.0,
  "breakeven_extra_r_per_trade": 0.0
 }
}
```


## Desgloses adicionales (descriptivos y exploratorios; q de Benjamini-Hochberg)

| group | value | n |
|---|---|---|
| weekday | 0 | 2 |
| weekday | 4 | 1 |
| sweep_tf | M15 | 2 |
| sweep_tf | M30 | 1 |
| liq_type | SWING | 3 |
| sweep_count | 1 | 3 |
| sweep_depth_points_t | T1 [38..38] | 1 |
| sweep_depth_points_t | T2 [463..463] | 1 |
| sweep_depth_points_t | T3 [472..472] | 1 |
| sweep_depth_atr_t | T1 [0.0199..0.0199] | 1 |
| sweep_depth_atr_t | T2 [0.139..0.139] | 1 |
| sweep_depth_atr_t | T3 [0.264..0.264] | 1 |
| sl_dist_points_t | T1 [590..590] | 1 |
| sl_dist_points_t | T2 [914..914] | 1 |
| sl_dist_points_t | T3 [975..975] | 1 |
| sl_dist_atr_t | T1 [0.27..0.27] | 1 |
| sl_dist_atr_t | T2 [0.309..0.309] | 1 |
| sl_dist_atr_t | T3 [0.556..0.556] | 1 |
| next_liq_r_t | T1 [0.98..0.98] | 1 |
| next_liq_r_t | T2 [2.16..2.16] | 1 |
| next_liq_r_t | T3 [3.04..3.04] | 1 |
| choch_to_entry_min_t | T1 [3..3] | 1 |
| choch_to_entry_min_t | T2 [4..4] | 1 |
| choch_to_entry_min_t | T3 [27..27] | 1 |
| disp_body_atr_t | T1 [1.02..1.02] | 1 |
| disp_body_atr_t | T2 [1.29..1.29] | 1 |
| disp_body_atr_t | T3 [1.51..1.51] | 1 |
| fvg_size_atr_t | T1 [0.333..0.333] | 1 |
| fvg_size_atr_t | T2 [0.635..0.635] | 1 |
| fvg_size_atr_t | T3 [0.648..0.648] | 1 |
| fvg_first | FIRST | 3 |
| mit_penetration_t | T1 [72.9..72.9] | 1 |
| mit_penetration_t | T2 [79.2..79.2] | 1 |
| mit_penetration_t | T3 [89.1..89.1] | 1 |
| engulf_touches_zone | 1 | 3 |
| htf_at_choch | -1/-1 | 2 |
| htf_at_choch | 1/1 | 1 |
| htf_at_signal | -1/-1 | 2 |
| htf_at_signal | 1/1 | 1 |
| vol_tercile | nan | 3 |
| spread_t | T1 [8..8] | 1 |
| spread_t | T2 [9..9] | 1 |
| spread_t | T3 [10..10] | 1 |


## Gráficos

![equity_r.png](equity_r.png)
![drawdown_r.png](drawdown_r.png)
![r_hist.png](r_hist.png)
![mfe_mae.png](mfe_mae.png)
![funnel.png](funnel.png)
![bootstrap.png](bootstrap.png)
