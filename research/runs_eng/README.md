# Ejecuciones de ingeniería (v0.11.0)

**No son Research:** no usan `configs/runs.json`, no generan métricas de R y no entran en D, T, B-NOV ni en el forward.
Las genera `Python/backtesting/run_engineering.py`; las exportaciones quedan fuera de git (hashes en cada `manifest.json`).
Decisiones: D-028 y D-029 en `research/decisions.md`.

| Ejecución | Qué comprueba | Resultado |
|---|---|---|
| `EQ-D-REF010` | Binario v0.10.0 congelado (`d32f5c10…`), ventana D completa, valores del baseline | referencia |
| `EQ-D` | v0.11.0 con valores por defecto, misma ventana y datos | **EQUIVALENT**: 87/87 exportaciones idénticas (`equivalence.json`) |
| `EQ-D` frente a `runs/B-D` | Mismo código, histórico de otro servidor (`Pepperstone-Demo` frente a `PepperstoneBS-MT5-Live01`) | difiere por datos (`equivalence_vs_B-D_live01.json`) |
| `SA-50` … `SA-10000` | Riesgo 1 % con 50, 100, 200, 500, 1 000 y 10 000 USD (2025-01 → 2025-03) | capa 1 OK; ver `small_accounts.json` |
| `FX-50-T10`, `FX-100-T2` | Lote fijo 0,01 con tope del 10 % y del 2 % | capa 1 OK; `RISK_ABOVE_MAX` cuando el riesgo real supera el tope |
| `FX-INVALID` | Lote fijo 0,015 (no múltiplo del paso) | el EA no arranca (`INIT_PARAMETERS_INCORRECT`) |

Uso: `python run_engineering.py --help` (desde `Python/backtesting`).
