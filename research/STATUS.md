# Estado de Research & Validation (v0.10.0) — 2026-12-08 (actualizado tras D-018–D-020)

Fuente de verdad por ejecución: `runs/run_status.csv` (y `STATUS.json` en cada carpeta). Decisiones D-012…D-026.
Nada está commiteado (HEAD = `7f52232`, v0.9.0).

## D: CERRADO formalmente (2026-12-08T22:34:44+00:00)
`report.py close-d` sobre los 19 reportes (B-D, B-D-LIQ, B-D-ALTMODEL, S01–S16), todos con validación OK. Candado:
`reports/D_CLOSE/d_closed.json`. Después del cierre no se cambia ninguna regla ni criterio (pre-registro §8).

| Ejecución | Estado | Detalle |
|---|---|---|
| B-D (baseline 1:200) | VALID | n=281, E=0,2085 R, IC95 [0,036; 0,383], PF 1,35, p nulo 0,009 |
| B-D-LIQ | VALID | n=116, E=0,105 R, IC95 [−0,166; 0,382] |
| B-D-ALTMODEL | VALID (D-020) | n=282, E=0,203 R, IC95 [0,029; 0,379]; deslizamiento real−virtual mediana 0,003 R, suma −0,36 R |
| S01–S16 | VALID | S01 (D-018+D-022), S09 (D-018), S10 (D-019), S11 (D-018+D-019) revalidadas sin backtest; las 16 mantienen el signo de su referencia |

## Veredicto D-15 en D (formal)
**PROMETEDOR**: se cumplen todas las condiciones evaluables en D (IC inferior > 0, p nulo < 0,05, positivo con 2× spread y
sin el 5 % mejor, ningún mes > 40 %, ambas mitades positivas, la sensibilidad mantiene el signo). La condición de T
(positivo y dentro del IC de D) se evalúa una sola vez en `reports/FINAL/`; solo con ella podría pasar a ROBUSTO.

## T (holdout 2026-01-01 → 2026-10-31): ejecutado una sola vez y sellado
Abierto el 2026-12-09T00:52:23Z desde el commit `08c350d` (`holdout_log.md`), con `run_batch.py --runs B-T`: modelo 1,
1:200, baseline congelado. Tester sano, validación capa 1 OK (7 oráculos y conciliación), cobertura completa (ningún mes
excluido, 0 operaciones censuradas). Reporte sellado (solo métricas pre-registradas) en `reports/B-T/`:
n=49, E=+0,100 R, IC95 [−0,270; 0,527], PF 1,16, p_boot(E≤0)=0,33. T solo no es significativo (n pequeño); la condición
pre-registrada (T positivo y dentro del IC de D [0,036; 0,383]) se cumple.

## Veredicto FINAL (D-15): **ROBUSTO**
`reports/FINAL/verdict.json`: se cumplen las 8 condiciones. Tras T no se cambia nada (pre-registro §8).

## Noviembre de 2026 (`B-NOV`): DIAGNÓSTICO CONTAMINADO, no holdout
Período ya visto en desarrollo (verificación de v0.10.0): no interviene en el veredicto ni en ninguna decisión. Ejecutado
el 2026-12-09 desde `f51878d` con el baseline congelado (modelo 1, 1:200); tester sano, validación OK. n=3 (BUY −1 R,
SELL −1 R, SELL +2 R): E=0,000 R, net 0,0 R. Con 3 operaciones no es informativo. `reports/FINAL/`, `D_CLOSE/` y
`B-T/` no cambian (hashes verificados antes y después).

## Siguiente paso
Forward `SIGNAL_ONLY` en demo preparado y pre-registrado (`research/forward/PROTOCOL.md`, D-026), **no iniciado**:
análisis `python -m research.forward`, recolector y reglas de comparación listos. Falta la cuenta demo (Standard,
10 000 USD, 1:200) y un terminal siempre encendido. No se inicia sin orden expresa del usuario.
