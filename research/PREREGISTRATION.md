# Pre-registro — Research & Validation (SmartMoneyEA v0.10.0)

Fecha: 2026-12-07. Escrito **antes** de ejecutar ningún baseline. Su huella (árbol git con todo el código, las
configuraciones y este archivo) está en `preregistration_fingerprint.json` y se copia en el manifiesto de cada ejecución.
Diseño aprobado: decisiones D-01 a D-19 con las correcciones del usuario (holdout T sin noviembre). Nada de lo que sigue
cambia una regla de `docs/definitions.md` §1–§14.

## 1. Objeto
Medir y validar la estrategia tal como está definida. No se optimiza. Cualquier idea de mejora se anota en
`hypotheses.md` y no se implementa en esta fase.

## 2. Reglas y código
- Reglas: `docs/definitions.md` §1–§14 (commit base `7f52232`, v0.9.0).
- v0.10.0 añade solo observación (funnel, candidatos, operaciones virtuales, precio de las señales rechazadas, MFE/MAE
  ampliados, ATR, `_m1_market.csv`, metadatos, `InpExportTag`). Verificado en noviembre de 2026: las 80 exportaciones de
  §1–§9 son idénticas byte a byte a v0.9.0 y las operaciones no cambian.
- Validación previa: regresión de las 9 suites MQL5 en OK (`regression_v0.10.0.json`, 524 tests) y capa 1
  (`validation.json`) en OK sobre la exportación de referencia.

## 3. Datos y cuenta (D-01, D-02, D-14, D-17)
- Solo datos de Pepperstone (`PepperstoneBS-MT5-Live01`), XAUUSD, M1 como base. Sin datos externos.
- Histórico M1 del servidor desde **2021-05-04** (log del tester, 2026-12-07). Ticks reales desde **2025-01-02**.
- Modelo del baseline: D-02 dice "ticks reales si el servidor los da para todo el período; si no, OHLC M1". Como no
  cubren D, **baseline = OHLC M1 (`Model=1`)**; modelo alternativo = `Model=4` (ticks reales desde 2025-01-02 y ticks
  generados antes, como hace el tester).
- Cuenta Standard, apalancamiento **1:200**, depósito 10 000 USD, riesgo 1 %, `InpEnableTrading=true` en el tester.
- Comisión: **no se supone**. Se toma de los deals del tester (`commission` de `_trades.csv` y del informe). Swap: el que
  aplica el tester. Ambos entran en la R neta.

## 4. Períodos (D-03 corregido)
| Período | Tester | Uso |
|---|---|---|
| **D** desarrollo | `FromDate` 2021-10-01 → 2025-12-31 | todo visible: desgloses, sensibilidad, robustez |
| **T** holdout limpio | 2026-01-01 → 2026-10-31 | **sellado**, se ejecuta una sola vez tras cerrar D; solo métricas pre-registradas |
| Noviembre 2026 | 2026-11-01 → 2026-11-30 | **contaminado** (ya visto en desarrollo): diagnóstico aparte, fuera de T y del veredicto |
| Forward | desde diciembre de 2026 | `SIGNAL_ONLY` en demo, separado estadísticamente del histórico |

- `FromDate` de D = primer mes completo tras ~4 meses de histórico (500 velas H4 de calentamiento) desde 2021-05-04.
- **Inicio evaluable** de cada ejecución = máximo entre `FromDate` y todos los fines de calentamiento del EA
  (estructura, liquidez, CHOCH H4/H1/M1). Se cuentan las operaciones cuya señal cae en
  [inicio evaluable, fin del período). Las operaciones abiertas al final (`END`) se reportan como censuradas.
- Meses con cobertura M1 < 90 % se reportan pero quedan fuera del veredicto. Siempre se da el resultado con y sin las
  operaciones que cruzan un hueco > 5 min.

## 5. Métrica principal y métricas (D-04, D-05)
- **Principal:** expectancy en R neta (R de precio + (comisión + swap) / riesgo real en el SL), en D, con IC 95 %
  bootstrap (10 000 remuestras, semilla 20261207).
- Secundarias: las de `Python/research/metrics.py` (net R, win rate con Wilson, profit factor con IC, payoff, win rate de
  equilibrio, t-stat, p bootstrap, drawdown en R y en %, duración del drawdown, rachas, recovery factor, operaciones por
  mes, exposición, peso de las mejores, duración, fin de semana, salidas, MFE/MAE). Sin Sharpe, Sortino ni Ulcer.
- Sesiones en UTC (D-06): Asia 22–07, Londres 07–12, solape 12–16, NY 16–22. Desfase del servidor verificado con los datos
  (pausa diaria a la 01:00 del servidor en verano y en invierno de EE. UU. ⇒ UTC+3 / UTC+2).
- Contexto (D-07): HTF en Sweep/CHOCH/entrada, terciles de volatilidad (percentil del ATR(14) H1 entre los 60 días
  anteriores), spread en la entrada. Desgloses descriptivos; celdas con < 10 operaciones solo muestran el número;
  p-valores por subgrupo exploratorios con Benjamini-Hochberg.

## 6. Estudios de D
1. **B-D** baseline. 2. **B-D-LIQ** TP siguiente liquidez. 3. **B-D-ALTMODEL** modelo de ticks alternativo.
4. **Sensibilidad** (D-12), 16 ejecuciones de un parámetro cada vez (`configs/runs.json`, S01–S16): SwingStrength 1/3,
   LiqK 0,075/0,125, horizonte 250/1000, DispK 0,75/1,25, HtfMode H4/H1/NONE, TpRR 1,5/2,5, LiqMinRR 0,5/1,5 (con TP por
   liquidez, frente a B-D-LIQ, porque solo actúa en ese modo), SlBuffer = spread mediano medido en las señales TRIGGERED
   de B-D. TpMode = liquidez es B-D-LIQ. MaxSl no se varía. Tabla de estabilidad en el orden pre-registrado; **nunca se
   elige el mejor**.
5. **TP** (D-11): pares sobre las mismas señales con las operaciones virtuales de B-D. Población principal = señales
   TRIGGERED; una señal sin plan válido en un modo cuenta 0 R en ese modo. Secundaria = intersección de planes válidos.
   Bootstrap de la diferencia. Cartera: B-D frente a B-D-LIQ. Regla: el TP por defecto sigue en 2R salvo IC de la
   diferencia > 0 en D **y** confirmación en el forward.
6. **Robustez** (D-13): bootstrap, permutación del orden (drawdown y racha, 10 000), sin el 5 % mejor/peor (mín. 2),
   quitar cada mes/sesión/dirección/timeframe del Sweep, mitades de D, ventanas de 6 meses sin reajuste.
7. **Modelo nulo** (D-13): por operación real, 1 000 entradas al azar con la misma dirección, mes y sesión UTC, y la
   misma distancia de SL y TP; SL primero si una vela toca ambos. p = (1 + #{media nula ≥ media real}) / 1 001,
   comparando R de precio con R de precio.
8. **Costes** (D-14): estrés sumando 0,5×, 1× y 2× el spread mediano de las señales a cada lado; coste de equilibrio.

## 7. Veredicto (D-15), en D y a costes base
Orden de evaluación: Insuficiente → Claramente negativo → Robusto → Prometedor → Débil (`Python/research/verdict.py`).
- **Insuficiente:** < 30 operaciones o semiancho del IC > 0,5 R.
- **Claramente negativo:** límite superior del IC < 0.
- **Robusto:** IC inferior > 0; p nulo < 0,05; positivo con 2× spread; positivo sin el 5 % mejor; ningún mes > 40 % del net
  R; las dos mitades de D positivas; T positivo y dentro del IC de D; los vecinos de sensibilidad no cambian de signo.
- **Prometedor:** IC inferior > 0 o p nulo < 0,05, pero falla alguna condición de Robusto o falta T.
- **Débil:** el resto (si la expectancy no es positiva, se indica).
Una condición sin dato cuenta como no cumplida.

## 8. Sellado y orden
- D se cierra con `report.py close-d` (`reports/D_CLOSE/d_closed.json`). Sin ese candado el ejecutor no lanza T.
- T se ejecuta **una vez**; su reporte solo contiene las métricas pre-registradas. Abrir más exige `--unseal` y queda en
  `holdout_log.md`. Tras T no se cambia nada.
- Noviembre de 2026 se ejecuta después de T, como diagnóstico contaminado.
- La capa 2 se niega a analizar una ejecución sin `validation.json` en OK.
