"""Genera los presets del Strategy Tester (MQL5/Presets/SmartMoneyEA_Tester_*.set) a partir de los inputs del EA.

Cada preset contiene TODOS los inputs con su valor por defecto, salvo InpEnableTrading=true (para que el backtest
opere), el modo de lote y el origen de la configuración (Panel: el panel visual; los otros dos: los inputs). Los parámetros ajustables llevan un rango sugerido para Optimización (desactivado: "N").
No son configuraciones de Research: el baseline pre-registrado sigue siendo research/configs/baseline.json.

Uso:  python make_tester_presets.py [--install]     (--install los copia también a MQL5\\Profiles\\Tester del terminal)
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
EA = ROOT / "MQL5" / "Experts" / "SmartMoneyEA.mq5"
OUT = ROOT / "MQL5" / "Presets"
ENUMS = {"HTF_H4_AND_H1": 0, "TP_FIXED_RR": 0, "LOT_RISK_PERCENT": 0, "CONFIG_PANEL": 0}
PRESETS = {"SmartMoneyEA_Tester_Panel.set": {"InpEnableTrading": "true"},
           "SmartMoneyEA_Tester_RiskPercent.set": {"InpEnableTrading": "true", "InpConfigSource": "1"},
           "SmartMoneyEA_Tester_FixedLot.set": {"InpEnableTrading": "true", "InpLotMode": "1", "InpConfigSource": "1"}}
RANGES = {  # inicio, paso, fin
    "InpRiskPercent": ("0.5", "0.5", "5.0"), "InpMaxRiskPercent": ("1.0", "1.0", "10.0"), "InpFixedLot": ("0.01", "0.01", "0.05"),
    "InpHtfMode": ("0", "1", "3"), "InpTpMode": ("0", "1", "1"), "InpTpRR": ("1.0", "0.5", "4.0"), "InpLiqMinRR": ("0.5", "0.5", "3.0"),
    "InpSlBufferPoints": ("0", "10", "100"), "InpMaxSlPoints": ("0", "250", "2000"), "InpLotMode": ("0", "1", "1"),
    **{f"InpLiqK_{t}": ("0.05", "0.05", "0.2") for t in ("H1", "M30", "M15")},
    **{f"InpDispK_{t}": ("0.5", "0.25", "1.5") for t in ("H4", "H1", "M30", "M15", "M5", "M1")},
    **{f"InpSwingStrength{t}": ("1", "1", "4") for t in ("H4", "H1", "M30", "M15", "M5", "M1")}}


def ea_inputs(src: Path = EA) -> list[tuple[str, str, str]]:
    """(tipo, nombre, valor por defecto) de cada input, en el orden del EA."""
    out = []
    for m in re.finditer(r"^input\s+(?!group)(\w+)\s+(\w+)\s*=\s*([^;]+);", src.read_text(encoding="utf-8"), re.M):
        v = m.group(3).strip().strip('"')
        out.append((m.group(1), m.group(2), str(ENUMS.get(v, v))))
    return out


def preset_text(overrides: dict) -> str:
    lines = ["; SmartMoneyEA - preset del Strategy Tester (generado por make_tester_presets.py)",
             "; El balance inicial, el apalancamiento y las fechas se eligen en la pestaña Configuración del Tester"]
    for typ, name, default in ea_inputs():
        v = overrides.get(name, default)
        if typ == "string":
            lines.append(f"{name}={v}")
        else:
            a, step, b = RANGES.get(name, ("false", "0", "true") if typ == "bool" else (v, "1", v))
            lines.append(f"{name}={v}||{a}||{step}||{b}||N")
    return "\r\n".join(lines) + "\r\n"


def write(folder: Path) -> None:
    folder.mkdir(parents=True, exist_ok=True)
    for name, ov in PRESETS.items():
        (folder / name).write_bytes(preset_text(ov).encode("utf-16"))       # bytes: sin traducir los saltos de línea
        print(folder / name)


def main(argv) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--install", action="store_true")
    a = ap.parse_args(argv)
    write(OUT)
    if a.install:
        import mt5
        write(mt5.DATA / "MQL5" / "Profiles" / "Tester")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
