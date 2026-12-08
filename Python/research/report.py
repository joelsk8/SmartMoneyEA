"""Reportes de Research (D-18): Markdown + CSV + JSON + PNG.

Subcomandos:
  analyze <run_dir> --out <dir> [--label L] [--sealed] [--unseal]
        Una ejecución. Compuerta: validation.json en OK. --sealed (T) solo produce las métricas
        pre-registradas; --unseal abre el resto y queda registrado en research/holdout_log.md.
  close-d --research <dir>
        Cierra D: sensibilidad, comparación de TP de cartera, modelo de ticks y veredicto D-15 de D.
        Escribe reports/D_CLOSE/ y el candado d_closed.json (sin él, el runner no ejecuta T).
  final --research <dir>
        Veredicto final con la condición de T (expectancy de T > 0 y dentro del IC de D).
"""
from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import math
import sys
from pathlib import Path

import numpy as np
import pandas as pd

if __package__ in (None, ""):
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
    __package__ = "research"

from . import breakdowns, costs, exits, funnel, metrics, null_model, quality, robustness, sensitivity, tp_compare  # noqa: E402
from .dataset import GateError, Run  # noqa: E402
from .verdict import verdict  # noqa: E402

BLUE, ORANGE, INK, INK2 = "#257de0", "#f47230", "#191919", "#666666"
PREREG_METRICS = ["n", "net_r", "expectancy", "expectancy_ci95", "ci_half_width", "win_rate", "win_rate_wilson95",
                  "profit_factor", "max_dd_r", "max_dd_pct", "p_boot_le0"]


# ---------------------------------------------------------------------- utilidades
def clean(o):
    if isinstance(o, dict):
        return {str(k): clean(v) for k, v in o.items()}
    if isinstance(o, (list, tuple)):
        return [clean(v) for v in o]
    if isinstance(o, (np.integer,)):
        return int(o)
    if isinstance(o, (np.floating, float)):
        f = float(o)
        return None if math.isnan(f) else ("inf" if math.isinf(f) else round(f, 6))
    if isinstance(o, (np.bool_,)):
        return bool(o)
    return o


def dump(path: Path, obj):
    path.write_text(json.dumps(clean(obj), indent=2, ensure_ascii=False), encoding="utf-8")


def fmt(x, nd=3):
    if x is None:
        return "—"
    if isinstance(x, str):
        return x
    if isinstance(x, (tuple, list)):
        return "[" + ", ".join(fmt(v, nd) for v in x) + "]"
    if isinstance(x, (bool, np.bool_)):
        return "sí" if x else "no"
    try:
        f = float(x)
    except (TypeError, ValueError):
        return str(x)
    if math.isnan(f):
        return "—"
    if math.isinf(f):
        return "∞"
    return f"{f:.{nd}f}" if not float(f).is_integer() or nd == 0 else f"{int(f)}"


def md_table(df: pd.DataFrame, nd=3, max_rows=200) -> str:
    if df is None or df.empty:
        return "_(sin datos)_\n"
    df = df.head(max_rows)
    head = "| " + " | ".join(map(str, df.columns)) + " |\n|" + "---|" * len(df.columns) + "\n"
    return head + "".join("| " + " | ".join(fmt(v, nd) for v in row) + " |\n" for row in df.itertuples(index=False))


def kv_table(d: dict, nd=3) -> str:
    return md_table(pd.DataFrame([(k, v) for k, v in d.items()], columns=["métrica", "valor"]), nd)


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def ts(x):
    return dt.datetime.fromtimestamp(int(x), dt.timezone.utc).strftime("%Y-%m-%d %H:%M")


# ---------------------------------------------------------------------- gráficos
def _ax(title, xlabel, ylabel):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    fig, ax = plt.subplots(figsize=(8, 3.6), dpi=110)
    ax.set_title(title, loc="left", fontsize=11, color=INK)
    ax.set_xlabel(xlabel, color=INK2, fontsize=9)
    ax.set_ylabel(ylabel, color=INK2, fontsize=9)
    ax.grid(True, color="#e6e6e6", linewidth=0.6)
    ax.set_axisbelow(True)
    for s in ("top", "right"):
        ax.spines[s].set_visible(False)
    for s in ("left", "bottom"):
        ax.spines[s].set_color("#bbbbbb")
    ax.tick_params(colors=INK2, labelsize=8)
    return fig, ax, plt


def plots(out: Path, t: pd.DataFrame, boot_means, fun: dict):
    if t.empty:
        return []
    files = []
    r = t["r_net"].to_numpy(float)
    eq = np.concatenate([[0.0], np.cumsum(r)])
    fig, ax, plt = _ax("Curva de equity (R neta acumulada)", "operación #", "R")
    ax.plot(np.arange(eq.size), eq, color=BLUE, linewidth=2)
    ax.axhline(0, color="#999999", linewidth=0.8)
    fig.tight_layout(); fig.savefig(out / "equity_r.png"); plt.close(fig); files.append("equity_r.png")
    dd = np.maximum.accumulate(eq) - eq
    fig, ax, plt = _ax("Drawdown (R desde el máximo)", "operación #", "R")
    ax.fill_between(np.arange(dd.size), -dd, 0, color=BLUE, alpha=0.35, linewidth=0)
    ax.plot(np.arange(dd.size), -dd, color=BLUE, linewidth=1.5)
    fig.tight_layout(); fig.savefig(out / "drawdown_r.png"); plt.close(fig); files.append("drawdown_r.png")
    fig, ax, plt = _ax("Distribución de R neta por operación", "R", "operaciones")
    ax.hist(r, bins=np.arange(math.floor(r.min() * 4) / 4, math.ceil(r.max() * 4) / 4 + 0.5, 0.25), color=BLUE,
            edgecolor="white", linewidth=2)
    fig.tight_layout(); fig.savefig(out / "r_hist.png"); plt.close(fig); files.append("r_hist.png")
    fig, ax, plt = _ax("MFE frente a MAE (en R)", "MAE (R)", "MFE (R)")
    for reason, col in (("SL", BLUE), ("TP", ORANGE)):
        g = t[t["exit_reason"] == reason]
        ax.scatter(g["mae_r"], g["mfe_r"], s=28, color=col, edgecolor="white", linewidth=1, label=f"salida {reason}")
    ax.legend(frameon=False, fontsize=8)
    fig.tight_layout(); fig.savefig(out / "mfe_mae.png"); plt.close(fig); files.append("mfe_mae.png")
    st = fun.get("stage_reached", {})
    if st:
        fig, ax, plt = _ax("Funnel por setup (etapa alcanzada)", "setups", "")
        names, vals = list(st.keys())[::-1], list(st.values())[::-1]
        ax.barh(names, vals, color=BLUE, height=0.6)
        for i, v in enumerate(vals):
            ax.text(v, i, f" {v}", va="center", fontsize=8, color=INK)
        ax.grid(axis="y", visible=False)
        fig.set_size_inches(8, 4.2)
        fig.tight_layout(); fig.savefig(out / "funnel.png"); plt.close(fig); files.append("funnel.png")
    if len(boot_means):
        fig, ax, plt = _ax("Bootstrap de la expectancy (10 000 remuestras)", "expectancy (R)", "frecuencia")
        ax.hist(boot_means, bins=60, color=BLUE, edgecolor="white", linewidth=0.5)
        ax.axvline(0, color=INK, linewidth=1)
        fig.tight_layout(); fig.savefig(out / "bootstrap.png"); plt.close(fig); files.append("bootstrap.png")
    return files


# ---------------------------------------------------------------------- una ejecución
def holdout_log(research: Path, line: str):
    p = research / "holdout_log.md"
    with open(p, "a", encoding="utf-8") as f:
        f.write(f"- {dt.datetime.now(dt.timezone.utc).isoformat(timespec='seconds')} — {line}\n")


def analyze(run_dir: Path, out: Path, *, label: str = "", sealed: bool = False, unseal: bool = False,
            research: Path | None = None, null: bool = True) -> dict:
    run = Run(run_dir)                                   # compuerta
    out.mkdir(parents=True, exist_ok=True)
    start, end = run.evaluable_start(), run.period_end()
    period_days = (end - start) / 86400
    tall = run.trades(include_censored=True)
    t = tall[tall["closed"]].reset_index(drop=True)
    has_mk = run.has("m1_market")
    q = {}
    if has_mk:
        mk = run.market()
        q = {"server_offset": quality.server_offset(mk), "coverage": quality.coverage(mk, start, end),
             "spread": quality.spread_stats(mk, start, end)}
        t["crosses_gap"] = quality.trades_crossing_gaps(t, q["coverage"]["gaps"])
        excl = set(q["coverage"]["months_excluded"])
    else:
        t["crosses_gap"] = False
        excl = set()
    tv = t[~t["month"].isin(excl)].reset_index(drop=True)          # meses con cobertura < 90 % fuera del veredicto
    bal0 = float(tv["balance"].iloc[0]) if len(tv) else 0.0
    balance = np.concatenate([[bal0], bal0 + np.cumsum(tv["net_money"].to_numpy(float))]) if len(tv) else []
    s = metrics.summary(tv["r_net"].to_numpy(float), times=tv["close_time"].to_numpy(float), balance=balance,
                        durations=tv["duration_seconds"].to_numpy(float), period_days=period_days,
                        crossed_weekend=tv["crossed_weekend"].to_numpy(float))
    head = {"run_id": run.manifest.get("run_id", run.dir.name), "label": label, "prefix": run.prefix,
            "ea_version": run.meta.get("ea_version"), "model": run.manifest.get("tester", {}).get("model"),
            "period": run.manifest.get("period"), "evaluable_start_server": ts(start), "period_end_exclusive_server": ts(end),
            "censored_trades": int((~tall["closed"]).sum()) if len(tall) else 0, "months_excluded_coverage": sorted(excl),
            "validation": run.validation.get("status"), "commission": costs.commission_info(tv, run.meta),
            "generated_utc": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds")}
    if sealed and not unseal:
        res = dict(head, sealed=True, metrics={k: s.get(k) for k in PREREG_METRICS})
        dump(out / "summary.json", res)
        md = [f"# {label or head['run_id']} — período sellado (solo métricas pre-registradas)\n",
              f"Período evaluable (servidor): {head['evaluable_start_server']} → {head['period_end_exclusive_server']} (excl.)  ",
              f"Validación capa 1: **{head['validation']}** · modelo {head['model']} · operaciones censuradas: {head['censored_trades']}\n",
              kv_table(res["metrics"]),
              "\nSin desgloses, por pre-registro (D-03). Abrir el resto exige `--unseal` y queda en `holdout_log.md`.\n"]
        (out / "report.md").write_text("\n".join(md), encoding="utf-8")
        return res
    if sealed and unseal and research is not None:
        holdout_log(research, f"--unseal de {head['run_id']}: reporte completo del período sellado")
    boot_means, _ = metrics.bootstrap(tv["r_net"].to_numpy(float)) if len(tv) else (np.array([]), None)
    fun = funnel.funnel(run)
    ex = exits.exits(tall)
    br = breakdowns.all_breakdowns(tv)
    sig = run.signals()
    pair = tp_compare.paired(run.shadow())
    cst = costs.stress(tv, sig.loc[sig["status"] == "TRIGGERED", "spread_points"].dropna().to_numpy(float))
    r = tv["r_net"].to_numpy(float)
    rob = {"permutation": robustness.permutation(r), "trim": robustness.trim(r),
           "month_concentration": robustness.month_concentration(tv) if len(tv) else {},
           "halves": robustness.halves(tv, start, end) if len(tv) else {},
           "without_gap_trades": metrics.summary(tv.loc[~tv["crosses_gap"], "r_net"].to_numpy(float), boot=False)}
    loo = robustness.leave_one_out(tv) if len(tv) else pd.DataFrame()
    roll = robustness.rolling_windows(tv)
    nm = null_model.null_model(run, tv) if (null and len(tv)) else {"available": False}
    pv = verdict(s, p_null=nm.get("p_null"), stress_2x=cst.get("scenarios", {}).get("2.0x", {}).get("expectancy"),
                 without_best=rob["trim"].get("expectancy_without_best"),
                 month_share=rob["month_concentration"].get("max_month_share"), halves=rob["halves"], t_check=None,
                 sens_keep=None)
    res = dict(head, sealed=False, metrics=s, funnel=fun, exits=ex, tp_paired=pair, costs=cst, robustness=rob,
               null_model=nm, quality={k: (v if k != "coverage" else {kk: vv for kk, vv in v.items() if kk != "gaps"})
                                       for k, v in q.items()}, preliminary_verdict=pv)
    dump(out / "summary.json", res)
    # CSV por sección
    tv.drop(columns=["signal_utc"], errors="ignore").to_csv(out / "trades.csv", index=False)
    br.to_csv(out / "breakdowns.csv", index=False)
    funnel.funnel_table(fun).to_csv(out / "funnel.csv", index=False)
    loo.to_csv(out / "leave_one_out.csv", index=False)
    roll.to_csv(out / "rolling_6m.csv", index=False)
    hist = exits.r_histogram(r)
    hist.to_csv(out / "r_histogram.csv", index=False)
    pngs = plots(out, tv, boot_means, fun)
    # Markdown, 14 secciones en el orden pedido
    def sect(name):
        return br[br["group"] == name].drop(columns=["group"]) if not br.empty else pd.DataFrame()
    cov = q.get("coverage", {})
    L = [f"# Reporte {label or head['run_id']}\n",
         f"- Ejecución: `{head['run_id']}` · prefijo `{run.prefix}` · EA {head['ea_version']} · modelo {head['model']}",
         f"- Período evaluable (servidor): {head['evaluable_start_server']} → {head['period_end_exclusive_server']} (excl.)",
         f"- Validación capa 1: **{head['validation']}** · operaciones censuradas (END): {head['censored_trades']}",
         f"- Meses fuera del veredicto por cobertura < 90 %: {', '.join(sorted(excl)) or 'ninguno'}",
         f"- Veredicto preliminar D-15 (sin T ni sensibilidad): **{pv['category']}** {pv['note']}\n",
         "## 1. General\n", kv_table({k: v for k, v in s.items()}),
         "\n## 2. Mensual\n", md_table(sect("month")),
         "\n## 3. BUY / SELL\n", md_table(sect("dir_name")),
         "\n## 4. Sesión (UTC: Asia 22–07, Londres 07–12, solape 12–16, NY 16–22)\n", md_table(sect("session")),
         "\n## 5. Hora UTC\n", md_table(sect("hour_utc")),
         "\n## 6. Funnel\n", md_table(pd.DataFrame(list(fun["stage_reached"].items()), columns=["etapa", "alcanzan"])),
         f"\nSweeps evaluables: {fun['sweeps_evaluable']} {fun['sweep_status']} · CHOCH M1 de la ejecución: "
         f"{fun['chochs_m1_run']} (sin Sweep: {fun['chochs_m1_unlinked_run']})\n",
         "\n## 7. Motivos de no entrada\n", md_table(funnel.funnel_table(fun)[lambda d: d["block"] != "stage"]),
         "\n## 8. MFE / MAE\n", kv_table({k: v for k, v in ex.items()}),
         "\n## 9. Distribución de R\n", md_table(hist),
         "\n## 10. TP 2R frente a siguiente liquidez (pares, operaciones virtuales)\n",
         "```json\n" + json.dumps(clean(pair), indent=1, ensure_ascii=False) + "\n```\n",
         "\n## 11. Robustez y modelo nulo\n", "```json\n" + json.dumps(clean({"robustness": rob, "null_model": nm}), indent=1,
                                                                      ensure_ascii=False) + "\n```\n",
         "Quitar cada valor (leave-one-out):\n", md_table(loo), "\nVentanas de 6 meses (estabilidad, sin reajuste):\n", md_table(roll),
         "\n## 12. Sensibilidad\n", "Se reporta en `reports/D_CLOSE/` (una ejecución por variante, solo en D).\n",
         "\n## 13. Calidad de datos\n", "```json\n" + json.dumps(clean(res["quality"]), indent=1, ensure_ascii=False) + "\n```\n",
         f"Huecos > 5 min dentro del día: {cov.get('gaps_count', '—')} ({cov.get('gaps_minutes_total', '—')} min). "
         f"Operaciones que cruzan un hueco: {int(tv['crosses_gap'].sum()) if len(tv) else 0}.\n",
         "\n## 14. Costes\n", "```json\n" + json.dumps(clean({"commission": head["commission"], "stress": cst}), indent=1,
                                                       ensure_ascii=False) + "\n```\n",
         "\n## Desgloses adicionales (descriptivos y exploratorios; q de Benjamini-Hochberg)\n",
         md_table(br[~br["group"].isin(["month", "dir_name", "session", "hour_utc"])] if not br.empty else br),
         "\n## Gráficos\n"] + [f"![{p}]({p})" for p in pngs]
    (out / "report.md").write_text("\n".join(L) + "\n", encoding="utf-8")
    return res


# ---------------------------------------------------------------------- cierre de D y veredicto final
def load_summary(research: Path, run_id: str) -> dict:
    return json.loads((research / "reports" / run_id / "summary.json").read_text(encoding="utf-8"))


def close_d(research: Path, preview: bool = False) -> dict:
    """Cierre de D. preview=True: mismo cálculo con los reportes que existan, en reports/D_CLOSE_PREVIEW/, SIN
    el candado d_closed.json (no desbloquea T ni bloquea estudios de D) y listando lo que falta."""
    cfg = json.loads((research / "configs" / "runs.json").read_text(encoding="utf-8"))
    missing = []

    def summary_or_none(rid):
        if preview and not (research / "reports" / rid / "summary.json").exists():
            missing.append(rid)
            return None
        return load_summary(research, rid)

    base = load_summary(research, "B-D")
    liq = summary_or_none("B-D-LIQ")
    alt = summary_or_none("B-D-ALTMODEL") or {"metrics": {}}
    refs = {"B-D": base["metrics"], "B-D-LIQ": (liq or {"metrics": {}})["metrics"]}
    rows = []
    for v in cfg["sensitivity"]:
        sm = summary_or_none(v["id"])
        if sm is None:
            continue
        rows.append({"variant": v["id"], "reference": v["reference"], "change": v["change"], "summary": sm["metrics"]})
    sens = sensitivity.stability(refs, rows)
    keep = sensitivity.neighbours_keep_sign(sens)
    s = base["metrics"]
    rob, nm, cst = base["robustness"], base["null_model"], base["costs"]
    vd = verdict(s, p_null=nm.get("p_null"), stress_2x=cst.get("scenarios", {}).get("2.0x", {}).get("expectancy"),
                 without_best=rob["trim"].get("expectancy_without_best"),
                 month_share=rob["month_concentration"].get("max_month_share"), halves=rob["halves"], t_check=None,
                 sens_keep=keep)
    out = research / "reports" / ("D_CLOSE_PREVIEW" if preview else "D_CLOSE")
    out.mkdir(parents=True, exist_ok=True)
    sens.to_csv(out / "sensitivity.csv", index=False)
    model_cmp = {"baseline_model": base.get("model"), "alt_model": alt.get("model"),
                 "baseline": {k: s.get(k) for k in PREREG_METRICS}, "alt": {k: alt["metrics"].get(k) for k in PREREG_METRICS}}
    present = [rid for rid in ["B-D", "B-D-LIQ", "B-D-ALTMODEL"] + [v["id"] for v in cfg["sensitivity"]] if rid not in missing]
    res = {"closed_utc": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"), "verdict_D": vd,
           "tp_portfolio": tp_compare.portfolio(s, liq["metrics"] if liq else None), "tp_paired": base["tp_paired"],
           "tick_model": model_cmp, "sensitivity_keeps_sign": keep,
           "inputs_sha256": {rid: sha256(research / "reports" / rid / "summary.json") for rid in present}}
    if preview:
        res["preview"] = True
        res["missing_reports"] = missing
        dump(out / "preview.json", res)
    else:
        dump(out / "d_closed.json", res)
    head = (["# Cierre de D — VISTA PREVIA (sin candado: D sigue abierto y T bloqueado)\n",
             f"Generado: {res['closed_utc']}. Reportes que faltan: {', '.join(missing) or 'ninguno'}.\n"] if preview else
            ["# Cierre de D (desarrollo)\n",
             f"Cerrado: {res['closed_utc']}. Después de este cierre no se cambia ninguna regla ni criterio.\n"])
    L = head + [
            f"## Veredicto D-15 en D: **{vd['category']}** {vd['note']}\n", kv_table(vd["conditions"]),
         f"\nIC 95 % de la expectancy: {fmt(vd['ci95'])} · semiancho {fmt(vd['ci_half_width'])} · p nulo {fmt(vd['p_null'])}\n",
         "La condición de T se evalúa una sola vez en `reports/FINAL/`.\n",
         "## TP 2R frente a siguiente liquidez — cartera (B-D frente a B-D-LIQ)\n",
         "```json\n" + json.dumps(clean(res["tp_portfolio"]), indent=1, ensure_ascii=False) + "\n```\n",
         "## TP — pares sobre las mismas señales (B-D)\n", "```json\n" + json.dumps(clean(res["tp_paired"]), indent=1, ensure_ascii=False) + "\n```\n",
         "## Modelo de ticks alternativo\n", "```json\n" + json.dumps(clean(model_cmp), indent=1, ensure_ascii=False) + "\n```\n",
         "## Sensibilidad (orden pre-registrado; no se elige ninguna variante)\n", md_table(sens)]
    (out / "report.md").write_text("\n".join(L) + "\n", encoding="utf-8")
    return res


def final(research: Path) -> dict:
    dc = json.loads((research / "reports" / "D_CLOSE" / "d_closed.json").read_text(encoding="utf-8"))
    base = load_summary(research, "B-D")
    tsum = load_summary(research, "B-T")
    lo, hi = base["metrics"]["expectancy_ci95"]
    te = tsum["metrics"].get("expectancy")
    t_check = bool(te is not None and te > 0 and lo <= te <= hi)
    s, rob, nm, cst = base["metrics"], base["robustness"], base["null_model"], base["costs"]
    vd = verdict(s, p_null=nm.get("p_null"), stress_2x=cst["scenarios"]["2.0x"]["expectancy"],
                 without_best=rob["trim"].get("expectancy_without_best"),
                 month_share=rob["month_concentration"].get("max_month_share"), halves=rob["halves"], t_check=t_check,
                 sens_keep=dc["sensitivity_keeps_sign"])
    out = research / "reports" / "FINAL"
    out.mkdir(parents=True, exist_ok=True)
    res = {"generated_utc": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"), "verdict": vd,
           "t_metrics": tsum["metrics"], "t_check": {"t_expectancy": te, "d_ci95": [lo, hi], "ok": t_check},
           "d_closed_sha256": sha256(research / "reports" / "D_CLOSE" / "d_closed.json")}
    dump(out / "verdict.json", res)
    L = ["# Veredicto final (D-15)\n", f"**{vd['category']}** {vd['note']}\n", kv_table(vd["conditions"]),
         f"\nT (sellado, abierto una vez): expectancy {fmt(te)} frente al IC de D {fmt([lo, hi])} → condición T: {fmt(t_check)}\n",
         "Noviembre de 2026 no interviene (período contaminado, diagnóstico aparte).\n"]
    (out / "report.md").write_text("\n".join(L), encoding="utf-8")
    return res


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    a = sub.add_parser("analyze")
    a.add_argument("run_dir", type=Path)
    a.add_argument("--out", type=Path, required=True)
    a.add_argument("--label", default="")
    a.add_argument("--sealed", action="store_true")
    a.add_argument("--unseal", action="store_true")
    a.add_argument("--no-null", action="store_true")
    a.add_argument("--research", type=Path, default=None)
    c = sub.add_parser("close-d")
    c.add_argument("--research", type=Path, required=True)
    c.add_argument("--preview", action="store_true",
                   help="vista previa en reports/D_CLOSE_PREVIEW/ con los reportes que existan; no escribe d_closed.json")
    f = sub.add_parser("final")
    f.add_argument("--research", type=Path, required=True)
    x = ap.parse_args(argv)
    try:
        if x.cmd == "analyze":
            r = analyze(x.run_dir, x.out, label=x.label, sealed=x.sealed, unseal=x.unseal, research=x.research,
                        null=not x.no_null)
            print(json.dumps(clean({k: r.get(k) for k in ("run_id", "metrics", "preliminary_verdict") if k in r}), ensure_ascii=False)[:3000])
        elif x.cmd == "close-d":
            r = close_d(x.research, preview=x.preview)
            print(json.dumps(clean(r["verdict_D"]), ensure_ascii=False))
        else:
            r = final(x.research)
            print(json.dumps(clean(r["verdict"]), ensure_ascii=False))
    except GateError as e:
        print("COMPUERTA:", e)
        return 3
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
