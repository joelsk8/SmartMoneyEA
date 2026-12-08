# Metodología de Research & Validation (v0.10.0)

Esta fase **mide y valida** la estrategia de `definitions.md` §1–§14. No la mejora: ninguna regla cambia por un
resultado. El plan exacto, escrito antes de ver datos, está en `research/PREREGISTRATION.md` (huella en
`research/preregistration_fingerprint.json`).

## Dos capas
| Capa | Carpeta | Qué hace |
|---|---|---|
| 1 — validación | `Python/validation/` | 7 oráculos independientes que **recalculan las reglas** y comparan con el EA, incluido el funnel, la historia de candidatos y las operaciones virtuales (`entry_oracle.py`). `run_all.py` los ejecuta sobre una ejecución, concilia el beneficio con el informe del tester y escribe `validation.json` |
| 2 — investigación | `Python/research/` | **Sin reglas**: une exportaciones por clave y describe. Se niega a analizar una ejecución sin `validation.json` en OK |

Excepción documentada: `null_model.py` simula un SL/TP genérico sobre velas M1 (no la estrategia) para el modelo nulo.

Módulos de la capa 2: `schemas` (columnas exigidas), `dataset` (carga con compuerta, período evaluable, UTC, sesiones,
descriptores), `quality` (desfase del servidor, cobertura, huecos, spread), `metrics`, `breakdowns`, `funnel`, `exits`,
`tp_compare`, `costs`, `robustness`, `null_model`, `sensitivity`, `verdict` (D-15) y `report` (Markdown + CSV + JSON + PNG).
Tests: `cd Python && python -m unittest discover -s research/tests -t .` (con `SMA_REF_EXPORT=<exportación validada>`
se ejecutan también los de integración).

## Ejecutor
`Python/backtesting/run_backtest.py --run <id>` lanza una ejecución de `research/configs/runs.json`:
compila el EA, genera el `.ini` con **todos** los inputs fijados (el tester reutiliza los que no se listan), ejecuta el
tester, copia exportaciones e informe a `research/runs/<id>/`, escribe `manifest.json` (commit, huella del pre-registro y
SHA-256 de `.ini`, configuración, `.ex5`, fuentes MQL5, histórico y cada exportación), valida (capa 1) y reporta (capa 2) en
`research/reports/<id>/`. `Python/backtesting/run_suites.py` ejecuta la regresión de las 9 suites MQL5.

Controles: T exige `reports/D_CLOSE/d_closed.json` y se ejecuta una sola vez (registrado en `research/holdout_log.md`);
noviembre de 2026 solo después de T; tras cerrar D no se ejecutan más estudios de D.

## Períodos
- **D** 2021-10-01 → 2025-12-31 (inicio evaluable = máximo de los calentamientos): todo visible.
- **T** 2026-01-01 → 2026-10-31: sellado, una ejecución, solo métricas pre-registradas.
- **Noviembre 2026**: contaminado (visto durante el desarrollo), diagnóstico aparte.
- **Forward** desde diciembre de 2026 en `SIGNAL_ONLY` (demo): `research/forward/`.

## Registro
`research/decisions.md` (decisiones técnicas con lo visto antes de tomarlas), `research/hypotheses.md` (mejoras posibles,
no implementadas), `research/holdout_log.md`, `research/runs/index.csv`. Las exportaciones crudas no se commitean.
