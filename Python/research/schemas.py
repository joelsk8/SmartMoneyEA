"""Esquemas versionados de las exportaciones que usa la capa 2 (SmartMoneyEA v0.10.0).

La capa 2 no recalcula reglas: solo une por claves y describe. Si falta una columna, la carga falla.
"""
SCHEMA_VERSION = "research/1 (EA v0.10.0)"

REQUIRED = {
    "entry_meta": ["key", "value"],
    "trades": ["setup_id", "ticket", "direction", "status", "signal_time", "open_time", "entry_price", "sl_price", "tp_price",
               "sl_dist_points", "lots", "balance", "risk_money", "loss_per_lot", "spread_points", "close_time", "exit_price",
               "exit_reason", "profit", "commission", "swap", "r_price", "r_money", "mfe_r", "mae_r", "duration_seconds",
               "crossed_weekend", "next_liq_r", "mfe_points", "mae_points", "time_to_mfe_seconds", "time_to_mae_seconds"],
    "signals": ["setup_id", "direction", "status", "exec_status", "time", "processed_at", "fvg_bar3_time", "fvg_top_points",
                "fvg_bottom_points", "mitigation_id", "choch_bar_time", "choch_confirmed_at", "sweep_count", "sweep_timeframe",
                "sweep_unit_id", "sweep_bar_time", "sweep_confirmed_at", "extreme_points", "htf_h4", "htf_h1", "in_warmup",
                "next_liq_points", "bid_points", "ask_points", "spread_points", "sl_dist_points", "tp_dist_points",
                "atr_h1_points", "atr_m15_points"],
    "setups": ["id", "direction", "choch_confirmed_at", "htf_h4_at_choch", "htf_h1_at_choch", "linked_at", "sweep_count",
               "ref_timeframe", "end_reason", "end_time", "disp_seen", "fvg_linked_seen", "candidates", "candidates_mitigated",
               "max_stage", "no_entry_reason"],
    "setup_candidates": ["setup_id", "fvg_bar3_time", "status"],
    "entry_sweeps": ["seq", "timeframe", "unit_id", "direction", "confirmed_at", "level_points", "extreme_points", "status"],
    "shadow": ["setup_id", "signal_time", "signal_status", "exec_status", "tp_mode", "plan_status", "spread_points",
               "sl_dist_points", "tp_dist_points", "open_time", "exit_time", "exit_reason", "r", "mfe_r", "mae_r"],
    "m1_market": ["time", "open", "high", "low", "close", "spread", "tick_volume"],
    "M1_fvgs": ["bar3_time", "size_atr", "disp_body_atr"],
    "mitigations": ["id", "penetration_pct"],
    "engulf_links": ["mitigation_id", "ordinal", "touches_zone"],
}

# Archivos que deben conservarse aunque se borren las exportaciones pesadas de una ejecución de sensibilidad
SMALL_FILES = ["entry_meta", "trades", "signals", "setups", "setup_candidates", "entry_sweeps", "shadow"]

TF_SWEEP_UNITS = {"PERIOD_H1": "H1", "PERIOD_M30": "M30", "PERIOD_M15": "M15"}
