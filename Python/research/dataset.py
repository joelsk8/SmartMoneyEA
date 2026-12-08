"""Carga de una ejecución (con compuerta de validación) y dataset por operación / señal.

Capa 2: no contiene reglas de la estrategia. Solo une exportaciones por clave y añade descriptores
de contexto sin look-ahead (D-06, D-07). Todas las horas del EA son hora del servidor; la conversión
a UTC usa el desfase verificado con los datos en quality.server_offset().
"""
from __future__ import annotations

import datetime as dt
import json
from pathlib import Path

import numpy as np
import pandas as pd

from .schemas import REQUIRED, SCHEMA_VERSION, TF_SWEEP_UNITS


class GateError(RuntimeError):
    """La ejecución no tiene validation.json en OK: la capa 2 no la analiza."""


SESSIONS = [("ASIA", 22, 7), ("LONDON", 7, 12), ("LDN_NY", 12, 16), ("NY", 16, 22)]  # D-06, horas UTC


def session_of(hour_utc: int) -> str:
    for name, a, b in SESSIONS:
        if (a <= hour_utc < b) if a < b else (hour_utc >= a or hour_utc < b):
            return name
    return "?"


def us_dst(day: dt.date) -> bool:
    """Horario de verano de EE. UU.: segundo domingo de marzo -> primer domingo de noviembre."""
    def nth_sunday(y, m, n):
        d = dt.date(y, m, 1)
        d += dt.timedelta(days=(6 - d.weekday()) % 7)
        return d + dt.timedelta(weeks=n - 1)
    return nth_sunday(day.year, 3, 2) <= day < nth_sunday(day.year, 11, 1)


def server_offset_hours(ts: int) -> int:
    """Desfase servidor-UTC de un servidor con cierre de Nueva York (UTC+2 / UTC+3). Solo se usa
    si quality.server_offset() lo confirma con los datos; si no, el reporte lo marca."""
    day = dt.datetime.fromtimestamp(ts, dt.timezone.utc).date()
    return 3 if us_dst(day) else 2


def to_utc(ts):
    ts = np.asarray(ts, dtype="int64")
    off = np.array([server_offset_hours(int(t)) for t in ts], dtype="int64") if ts.size else ts
    return ts - off * 3600


class Run:
    def __init__(self, run_dir: Path, require_validation: bool = True):
        self.dir = Path(run_dir)
        self.exports = self.dir / "exports" if (self.dir / "exports").is_dir() else self.dir
        vpath = self.dir / "validation.json"
        if not vpath.exists():
            vpath = self.exports / "validation.json"
        self.validation = json.loads(vpath.read_text(encoding="utf-8")) if vpath.exists() else None
        if require_validation and (self.validation is None or self.validation.get("status") != "OK"):
            raise GateError(f"{self.dir}: validation.json ausente o no OK; la capa 2 no analiza esta ejecución")
        metas = sorted(self.exports.glob("*_entry_meta.csv"))
        if len(metas) != 1:
            raise RuntimeError(f"{self.exports}: se esperaba una exportación, hay {len(metas)}")
        self.prefix = metas[0].name[: -len("_entry_meta.csv")]
        mpath = self.dir / "manifest.json"
        self.manifest = json.loads(mpath.read_text(encoding="utf-8")) if mpath.exists() else {}
        m = self.load("entry_meta")
        self.meta = dict(zip(m["key"], m["value"]))
        self.point = float(self.meta["point"])
        self.schema = SCHEMA_VERSION
        self._cache = {}

    # ------------------------------------------------------------------ archivos
    def path(self, name: str) -> Path:
        return self.exports / f"{self.prefix}_{name}.csv"

    def has(self, name: str) -> bool:
        return self.path(name).exists()

    def load(self, name: str) -> pd.DataFrame:
        if hasattr(self, "_cache") and name in self._cache:
            return self._cache[name]
        df = pd.read_csv(self.path(name), encoding="latin-1", keep_default_na=False, na_values=[""], low_memory=False)
        need = REQUIRED.get(name, [])
        miss = [c for c in need if c not in df.columns]
        if miss:
            raise RuntimeError(f"{name}: faltan columnas {miss} (esquema {SCHEMA_VERSION})")
        if hasattr(self, "_cache"):
            self._cache[name] = df
        return df

    # ------------------------------------------------------------------ período evaluable
    def evaluable_start(self) -> int:
        """Máximo entre el arranque y todos los fines de calentamiento (§6.1 de la metodología)."""
        keys = ["start_time", "m1_warmup_end", "h4_warmup_end", "h1_warmup_end"]
        keys += [k for k in self.meta if k.startswith(("structure_warmup_", "liquidity_warmup_"))]
        return max(int(float(self.meta[k])) for k in keys if k in self.meta)

    def period_end(self) -> int:
        """Fin (exclusivo, hora del servidor) del período del estudio, del manifiesto; si no, el fin de los datos."""
        p = self.manifest.get("period", {})
        if p.get("end_exclusive"):
            d = dt.datetime.strptime(p["end_exclusive"], "%Y-%m-%d").replace(tzinfo=dt.timezone.utc)
            return int(d.timestamp())
        return int(float(self.meta["end_time"])) + 1

    def in_window(self, t) -> np.ndarray:
        t = np.asarray(t, dtype="float64")
        return (t >= self.evaluable_start()) & (t < self.period_end())

    # ------------------------------------------------------------------ datasets
    def signals(self) -> pd.DataFrame:
        s = self.load("signals").copy()
        s = s[self.in_window(s["time"])]
        s["time_utc"] = to_utc(s["time"].astype("int64"))
        return s

    def trades(self, include_censored: bool = False) -> pd.DataFrame:
        """Operaciones reales del período. R neta = R de precio + (comisión + swap) / riesgo real en el SL."""
        t = self.load("trades").copy()
        t = t[self.in_window(t["signal_time"])]
        t["closed"] = (t["status"] == "CLOSED") & t["exit_reason"].isin(["SL", "TP"])
        if not include_censored:
            t = t[t["closed"]]
        risk_at_sl = (t["lots"] * t["loss_per_lot"]).replace(0, np.nan)
        t["cost_money"] = t["commission"] + t["swap"]
        t["r_net"] = t["r_price"] + t["cost_money"] / risk_at_sl
        t["net_money"] = t["profit"] + t["cost_money"]
        t = t.sort_values(["close_time", "open_time"]).reset_index(drop=True)
        return self._describe(t)

    def _describe(self, t: pd.DataFrame) -> pd.DataFrame:
        if t.empty:
            return t
        sig = self.load("signals").set_index("setup_id")
        cols = ["sweep_timeframe", "sweep_unit_id", "sweep_confirmed_at", "sweep_count", "extreme_points", "choch_confirmed_at",
                "fvg_bar3_time", "fvg_top_points", "fvg_bottom_points", "mitigation_id", "htf_h4", "htf_h1", "atr_h1_points",
                "atr_m15_points", "tp_dist_points", "next_liq_points"]
        t = t.join(sig[cols], on="setup_id", rsuffix="_sig")
        st = self.load("setups").set_index("id")[["htf_h4_at_choch", "htf_h1_at_choch"]]
        t = t.join(st, on="setup_id")
        utc = to_utc(t["signal_time"].astype("int64"))
        dts = pd.to_datetime(utc, unit="s", utc=True)
        t["signal_utc"] = dts
        t["month"] = dts.strftime("%Y-%m")
        t["weekday"] = dts.dayofweek
        t["hour_utc"] = dts.hour
        t["session"] = [session_of(h) for h in dts.hour]
        t["dir_name"] = np.where(t["direction"] > 0, "BUY", "SELL")
        t["sweep_tf"] = t["sweep_timeframe"].map(lambda x: str(x).replace("PERIOD_", ""))
        # Sweep: profundidad y tipo de liquidez
        sw = self.load("entry_sweeps")
        sw = sw.drop_duplicates(["timeframe", "unit_id", "confirmed_at"]).set_index(["timeframe", "unit_id", "confirmed_at"])
        key = list(zip(t["sweep_timeframe"], t["sweep_unit_id"], t["sweep_confirmed_at"]))
        lvl = sw["level_points"].reindex(key).to_numpy(dtype="float64")
        t["sweep_depth_points"] = np.abs(t["extreme_points"].to_numpy(dtype="float64") - lvl)
        kinds = {}
        for tf, short in TF_SWEEP_UNITS.items():
            if self.has(f"{short}_sweep_units"):
                u = self.load(f"{short}_sweep_units")
                kinds.update({(tf, int(a)): b for a, b in zip(u["unit_id"], u["unit_kind"])})
        t["liq_type"] = [("SWING" if kinds.get((a, int(b)), "") == "SWING" else ("POOL" if (a, int(b)) in kinds else "?"))
                         for a, b in zip(t["sweep_timeframe"], t["sweep_unit_id"])]
        atr = t["atr_h1_points"].replace(0, np.nan)
        t["sweep_depth_atr"] = t["sweep_depth_points"] / atr
        t["sl_dist_atr"] = t["sl_dist_points"] / atr
        t["choch_to_entry_min"] = (t["signal_time"] - t["choch_confirmed_at"]) / 60.0
        # Confirmaciones (descriptivas)
        if self.has("M1_fvgs"):
            fv = self.load("M1_fvgs").drop_duplicates("bar3_time").set_index("bar3_time")
            t["fvg_size_atr"] = fv["size_atr"].reindex(t["fvg_bar3_time"]).to_numpy()
            t["disp_body_atr"] = fv["disp_body_atr"].reindex(t["fvg_bar3_time"]).to_numpy()
        if self.has("mitigations"):
            mi = self.load("mitigations").set_index("id")
            t["mit_penetration_pct"] = mi["penetration_pct"].reindex(t["mitigation_id"]).to_numpy()
        if self.has("engulf_links"):
            el = self.load("engulf_links")
            el = el[el["ordinal"] == 1].drop_duplicates("mitigation_id").set_index("mitigation_id")
            t["engulf_touches_zone"] = el["touches_zone"].reindex(t["mitigation_id"]).to_numpy()
        ca = self.load("setup_candidates")
        ca = ca.assign(pos=ca.groupby("setup_id").cumcount() + 1)
        pos = ca.set_index(["setup_id", "fvg_bar3_time"])["pos"]
        t["fvg_position"] = pos.reindex(list(zip(t["setup_id"], t["fvg_bar3_time"]))).to_numpy()
        # Contexto (D-07)
        t["vol_pct"] = self.atr_percentile(t["signal_time"].to_numpy(), t["atr_h1_points"].to_numpy())
        t["vol_tercile"] = pd.cut(t["vol_pct"], [-0.001, 1 / 3, 2 / 3, 1.001], labels=["LOW", "MID", "HIGH"])
        return t

    def h1_atr_series(self):
        """ATR(14) H1 (media simple de TR) desde las velas M1 exportadas, por vela H1 del servidor."""
        if "h1atr" in self._cache:
            return self._cache["h1atr"]
        m = self.load("m1_market")
        h = (m["time"] // 3600) * 3600
        g = pd.DataFrame({"h": h, "high": m["high"], "low": m["low"], "close": m["close"]}).groupby("h")
        bars = pd.DataFrame({"high": g["high"].max(), "low": g["low"].min(), "close": g["close"].last()})
        pc = bars["close"].shift(1)
        tr = np.maximum(bars["high"], pc) - np.minimum(bars["low"], pc)
        atr = tr.rolling(14).mean() / self.point
        out = (atr.index.to_numpy() + 3600, atr.to_numpy())          # instante en que la vela H1 cierra
        self._cache["h1atr"] = out
        return out

    def atr_percentile(self, times, values, days: int = 60, min_days: int = 20):
        """Percentil del ATR H1 de la señal entre las velas H1 cerradas de los `days` días anteriores."""
        if not self.has("m1_market"):
            return np.full(len(times), np.nan)
        ct, av = self.h1_atr_series()
        out = np.full(len(times), np.nan)
        first = ct[0] if len(ct) else 0
        for i, (t, v) in enumerate(zip(times, values)):
            if t - first < min_days * 86400 or not np.isfinite(v) or v <= 0:
                continue
            a, b = np.searchsorted(ct, t - days * 86400), np.searchsorted(ct, t, side="right")
            w = av[a:b]
            w = w[np.isfinite(w)]
            if w.size:
                out[i] = float(np.mean(w <= v))
        return out

    def shadow(self) -> pd.DataFrame:
        s = self.load("shadow").copy()
        return s[self.in_window(s["signal_time"])]

    def market(self) -> pd.DataFrame:
        return self.load("m1_market")
