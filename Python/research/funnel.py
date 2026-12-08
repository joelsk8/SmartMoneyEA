"""Funnel y motivos de no entrada (D-08, metodología §6.5). Solo cuenta lo que exporta el EA."""
from __future__ import annotations

import pandas as pd

STAGES = {1: "1 setup creado (CHOCH vinculado)", 2: "2 Displacement M1 ligado", 3: "3 FVG candidato",
          4: "4 candidato mitigado", 5: "5 disparo (Engulfing ordinal 1)"}


def htf_reason(row) -> str:
    d = int(row["direction"])
    bad = [tf for tf, v in (("H4", row["htf_h4"]), ("H1", row["htf_h1"])) if int(v) != d]
    und = [tf for tf, v in (("H4", row["htf_h4"]), ("H1", row["htf_h1"])) if int(v) == 0]
    if und:
        return "UNDEFINED_" + "+".join(und)
    return "AGAINST_" + "+".join(bad) if bad else "OK"


def funnel(run) -> dict:
    ws = run.load("entry_sweeps")
    ws = ws[run.in_window(ws["confirmed_at"])]
    ev = ws[ws["status"] != "BEFORE_START"]
    st = run.load("setups")
    st = st[run.in_window(st["choch_confirmed_at"])]
    sig = run.signals()
    tr = run.trades(include_censored=True)
    reach = {STAGES[k]: int((st["max_stage"] >= k).sum()) for k in STAGES}
    passed = sig[sig["status"] == "TRIGGERED"]
    reach["6 pasa calentamiento y HTF"] = int(len(passed))
    reach["7 operación abierta"] = int((sig["exec_status"] == "OPENED").sum())
    reach["8 salida SL/TP"] = int(tr["closed"].sum()) if not tr.empty else 0
    rej_htf = sig[sig["status"] == "REJECTED_HTF"]
    return {
        "sweeps_total": int(len(ws)), "sweeps_evaluable": int(len(ev)),
        "sweep_status": ev["status"].value_counts().to_dict(),
        "setups": int(len(st)), "stage_reached": reach,
        "no_entry_reason": st.loc[st["no_entry_reason"].notna(), "no_entry_reason"].value_counts().to_dict(),
        "setup_end_reason": st["end_reason"].value_counts().to_dict(),
        "signal_status": sig["status"].value_counts().to_dict(),
        "htf_rejection_detail": rej_htf.apply(htf_reason, axis=1).value_counts().to_dict() if len(rej_htf) else {},
        "exec_status": sig["exec_status"].value_counts().to_dict(),
        "trade_exit": tr["exit_reason"].value_counts().to_dict() if not tr.empty else {},
        "chochs_m1_run": int(run.meta.get("chochs_m1", 0)), "chochs_m1_unlinked_run": int(run.meta.get("chochs_unlinked", 0)),
    }


def funnel_table(f: dict) -> pd.DataFrame:
    rows = [("sweeps", "evaluables (sin BEFORE_START)", f["sweeps_evaluable"])]
    rows += [("sweep_status", k, v) for k, v in f["sweep_status"].items()]
    rows += [("stage", k, v) for k, v in f["stage_reached"].items()]
    rows += [("no_entry_reason", k, v) for k, v in f["no_entry_reason"].items()]
    rows += [("setup_end_reason", k, v) for k, v in f["setup_end_reason"].items()]
    rows += [("signal_status", k, v) for k, v in f["signal_status"].items()]
    rows += [("htf_rejection", k, v) for k, v in f["htf_rejection_detail"].items()]
    rows += [("exec_status", k, v) for k, v in f["exec_status"].items()]
    rows += [("trade_exit", k, v) for k, v in f["trade_exit"].items()]
    return pd.DataFrame(rows, columns=["block", "item", "count"])
