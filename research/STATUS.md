# Estado de Research & Validation (v0.10.0) — 2026-12-08 (actualizado tras D-018–D-020)

Fuente de verdad por ejecución: `runs/run_status.csv` (y `STATUS.json` en cada carpeta). Decisiones D-012…D-023.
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

## Siguiente paso
T (holdout 2026-01-01 → 2026-10-31) queda **habilitado** por el candado, pero no se ha ejecutado: se lanza una sola vez y
solo con la orden expresa del usuario. Después, noviembre de 2026 como diagnóstico contaminado y el forward.
