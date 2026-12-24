# Changelog

Formato: [SemVer](https://semver.org/). Cada cambio de lógica que altere resultados de backtest incrementa la versión.

## [0.13.0] — 2026-12-24 — Diagnóstico visual multi-timeframe (`definitions.md` §14.8)
**Ninguna regla, lote, SL, TP ni estado cambia.** Guía: `docs/visual-diagnostics.md`.
- **Corregido:** cambiar el timeframe del gráfico (o los inputs) quitaba el EA. MT5 vuelve a llamar a `OnInit` sin borrar las variables, y
  `ConfirmationFeed` y `EntryFeed` rechazaban registrar sus fuentes por segunda vez. Ahora un cambio de timeframe reanuda sin
  reiniciar nada, y los demás reinicios parten de un estado limpio.
- `VisualModel.mqh` (lee los motores), `VisualDiagnostics.mqh` (objetos y panel de 6 timeframes) y `VisualTypes.mqh`.
- `Indicators/SmartMoneyDiag.mq5`: el mismo dibujo en las pestañas de otros timeframes del Tester visual. Requiere enlazar la carpeta `Indicators` (README).
- `EntryFeed.mqh`: `EntryView`, copia de solo lectura de las señales resueltas.
- 14 inputs nuevos (`InpEnableVisualDiagnostics`, `InpShow…`, `InpVisualTesterTabs`, `InpMaxVisual…`). `run_backtest.py` y `run_engineering.py` desactivan el diagnóstico. Presets regenerados.
- `run_suites.py --only`.
- Verificado (XAUUSD, Pepperstone-Demo, enero–marzo de 2025; el período 2021–2025 completo no se ha repetido):
  - 87/87 exportaciones idénticas a v0.12.0 en 12 ejecuciones: gráfico en M1, M5, M15, M30, H1 y H4, sin visual y en el Tester visual.
  - Gráfico real (BTCUSD, sin trading): 8 cambios de timeframe sin reinicio, sin señales nuevas y con los mismos objetos al volver; cambio de
    símbolo con reinicio limpio. Con v0.12.0, el primer cambio de timeframe quitaba el EA.
  - 12 suites MQL5, 928 comprobaciones (`research/regression_v0.13.0.json`), y las 56 pruebas de Python (2 omitidas).

## [0.12.0] — 2026-12-21 — Panel de configuración de la entrada (`definitions.md` §14.7)
**Ninguna regla, lote ni estado cambia.** Con `InpConfigSource=CONFIG_INPUTS` el comportamiento es el de v0.11.1.
- `ConfigPanel.mqh`: panel visual con lote, riesgo, SL, TP y orden, botón APLICAR e indicador de estado. Campos de teclado en un
  gráfico normal; teclado numérico en pantalla en el Tester visual, donde MT5 descarta el texto de los campos.
- `ExecConfig.mqh`: los 11 parámetros de ejecución, su única validación (también para los inputs) y el archivo de configuración.
- `EntryFeed.mqh`: `ApplyExec` / `GetExec`; el resumen del Tester muestra la configuración usada y su origen.
- EA: `InpConfigSource` (`CONFIG_PANEL` por defecto). En el Tester visual el test espera a APLICAR antes de avanzar. **Cambio de
  comportamiento:** en el Tester, con ese valor, el EA opera aunque `InpEnableTrading=false`.
- Tester visual: los paneles se redibujan por reloj real y no por segundo simulado (mucho más rápido).
- `run_backtest.py` y `run_engineering.py` fijan `CONFIG_INPUTS`: el panel nunca interviene en Research. Preset nuevo `SmartMoneyEA_Tester_Panel.set`.
- Verificado (XAUUSD, Pepperstone-Demo, enero–marzo de 2025; el período 2021–2025 completo no se ha repetido):
  - `CONFIG_INPUTS`: 6 ejecuciones × 87 exportaciones idénticas a v0.11.0.
  - Panel en el Tester visual = panel guardado sin visual = los mismos valores por inputs: 3 configuraciones × 87 exportaciones.
  - Con configuraciones distintas solo cambian señales ejecutadas, trades, seguimiento de TP/SL y metadatos; la detección es idéntica.
  - Balance 50–1000 × riesgo 1/2/5/10 % desde el panel: ninguna operación supera su límite. Oráculo de entrada OK.
  - 11 suites MQL5, 718 comprobaciones (`research/regression_v0.12.0.json`), y las pruebas de Python.

## [0.11.1] — 2026-12-21 — Strategy Tester
**Ninguna regla, estado, lote ni exportación cambia** (salvo `ea_version`).
- Diario del Tester: línea `[LOTE]` por cada señal que no cabe en el riesgo (importe, % real y límite) y `RESUMEN DEL BACKTEST` al
  final, con el balance, los recuentos por estado y el riesgo real máximo. No se imprimen en optimización ni en vivo.
- Aviso en el Tester si `InpEnableTrading=false`. El valor por defecto no cambia.
- Los inputs inválidos de Entry & Risk se nombran en el diario. `InpRiskPercent` debe estar en (0, 100].
- El resumen de Entry cuenta `RISK_ABOVE_MAX` entre las descartadas por SL/TP/lote/margen (faltaba).
- Presets del Tester en `MQL5/Presets/`, generados por `make_tester_presets.py`, y guía en `docs/strategy-tester.md`.
- Pruebas (XAUUSD M1, 2025-01-01 → 2025-04-01, OHLC M1): exportaciones idénticas a v0.11.0 en 6 ejecuciones (522/522 archivos, salvo
  `ea_version`); 50/100/200/500/1000 USD × 2/5/10 % de riesgo, presets, HTF, SL, TP, liquidez y apalancamiento 1:30 sin superar nunca
  el límite de riesgo; oráculo de Entry OK en 4 configuraciones; inputs inválidos rechazados; optimización de `InpRiskPercent` OK.
- Regresión MQL5: 10 suites, 652 comprobaciones OK (`research/regression_v0.11.1.json`). No se repitió la equivalencia 2021–2025.

## [0.11.0] — 2026-12-19 — Cuentas pequeñas y panel (D1–D13)
### Definido (aprobado por el usuario; `definitions.md` §13.3 y §14.6)
- **Ninguna regla de §1–§12 ni la §13.1 cambia**; con los valores por defecto el comportamiento es idéntico al de v0.10.0.
- §13.3: `InpLotMode` (`LOT_RISK_PERCENT` por defecto, `LOT_FIXED` explícito), `InpFixedLot` (0,01) y tope duro
  `InpMaxRiskPercent` (2 % por defecto, techo 10 %); nunca se aumenta el riesgo automáticamente; riesgo real registrado.
- §14.6: panel de solo lectura con un único control (pausar / reanudar entradas nuevas), persistente; nunca activa el trading.
- D-028: el forward SIGNAL_ONLY corre en un terminal portable exclusivo con el binario v0.10.0 congelado.

### Implementado
- `RiskSizing.mqh` (puro): `SizePosition`, `ValidFixedLot`, `ValidMaxRiskPercent`, `MaxExecutableSlPoints`.
- `EntryRisk.mqh`: estados `RISK_ABOVE_MAX` (15) y `PAUSED` (16) al final del enum (los códigos anteriores no cambian).
- `EntryFeed.mqh`: el dimensionado pasa por `SizePosition` (en riesgo % llama a la misma `LotsForRisk`); pausa después
  de `InpEnableTrading`; `GetStatus()` de solo lectura; `_signals.csv` añade al final `lot_mode,risk_real_money,risk_real_pct`;
  `_entry_meta.csv` añade `lot_mode`, `fixed_lot`, `max_risk_percent` y los contadores de los estados nuevos.
- `Panel.mqh` (`CSmartPanel`): rectángulo, etiquetas y botón con prefijo `SMEA_PNL_`; `OnTimer` 1 s y `OnChartEvent` en el EA.
  No se crea en el tester no visual.
- EA: inputs `InpLotMode`, `InpFixedLot`, `InpMaxRiskPercent`, `InpShowPanel`; validación del lote fijo y del tope en
  `OnInit` (`INIT_PARAMETERS_INCORRECT`); variable global `SMEA_PAUSED_<magic>_<símbolo>`; `RunInfo` con los inputs nuevos.
- Oráculo de Entry: modo de lote fijo, `RISK_ABOVE_MAX`, `PAUSED` y comprobación del riesgo real (compatible con
  exportaciones de v0.10.0).
- Panel, ajuste tras la prueba visual (2026-12-21): los avisos de cuentas pequeñas se cortaban (OBJ_LABEL admite 63 caracteres y
  en el panel caben 57); se acortan y la suite comprueba que caben. El panel pasa a la esquina inferior izquierda, con el mismo
  tamaño, para no tapar las velas recientes. Sin cambios de lógica, estados, riesgo ni lotes.
- `run_backtest.py`: fija los inputs nuevos a su valor por defecto en el `.ini` (el tester reutiliza los no listados);
  `baseline.json` y `runs.json` (pre-registrados) no cambian.
- `run_engineering.py`: ejecuciones de ingeniería (equivalencia y cuentas pequeñas) en `research/runs_eng/`, fuera de Research.
- `forward.py`: `collect` verifica el SHA-256 del binario del terminal del forward (D-028) y `analyze` excluye arranques
  con `ea_version` ≠ 0.10.0.

### Tests
- Regresión MQL5: 10 suites, 648 comprobaciones OK (`research/regression_v0.11.0.json`), incluida la nueva
  `TestRiskSizing` (124: tabla de 50 a 10 000 USD, lote fijo y tope, validaciones, equivalencia con `LotsForRisk` en
  1 188 combinaciones y lógica del panel).
- `Python/research/tests`: 54 tests (+3 del forward: binario congelado y `ea_version`).
- Equivalencia y cuentas pequeñas: ver D-029 en `research/decisions.md`.

## [0.10.0] — 2026-12-08 — Fase 10: Research & Validation (sin commit; D abierto)
### Definido
- Diseño D-01…D-19 aprobado por el usuario (2026-12-05); pre-registro en `research/PREREGISTRATION.md` (huella en
  `research/preregistration_fingerprint.json`) e hipótesis en `research/hypotheses.md`.
- Decisiones técnicas D-001…D-017 en `research/decisions.md`. D-014 (tolerancia 0,01 R real/virtual con ticks reales) la aprobó el usuario.
- **Ninguna regla de §1–§14 cambia.**

### Implementado
- EA v0.10.0: input `InpExportTag` (prefijo de las exportaciones; en vivo se añade la fecha de arranque).
- `Python/analysis/` → `Python/validation/`: los 7 oráculos y `run_all.py` (capa 1 → `validation.json`).
- `Python/research/`: capa 2 (dataset, métricas, funnel, salidas, costes, robustez, modelo nulo, comparación de TP,
  sensibilidad, calidad, desgloses, veredicto D-15 y reporte; `report.py analyze | close-d [--preview] | final`).
- `Python/backtesting/`: `run_backtest.py` (tester + manifiesto + capa 1 + capa 2), `run_batch.py`, `run_suites.py` y `mt5.py`.
- Oráculo de Entry: D-009 y D-010 (extremo del Sweep entre las M1 ya cerradas; instante de la señal = cierre de la vela A).
- Robustez del pipeline tras el agotamiento de memoria del 2026-12-07 (D-012, D-013, D-015, D-016):
  - todo en serie, con ≥ 20 GB libres;
  - `tester_health` en el manifiesto y estado `TESTER_INVALID`;
  - `validation.json` con los estados `RUNNING`, `OK`, `FAIL` y `ERROR` (infraestructura), y tiempo máximo por oráculo;
  - las exportaciones pesadas se borran solo tras validar en OK, conservando los archivos pequeños.

### Ejecutado (D, 2021-10-01 → 2025-12-31, OHLC M1, 1:200)
- **VALID:** B-D, B-D-LIQ, S02–S08 y S12–S16.
- **FAIL** (discrepancias del oráculo de Entry; §1–§9 y conciliación OK):
  - B-D-ALTMODEL: deslizamiento de ticks reales por encima de 0,01 R;
  - S01, S09, S10 y S11: registro de virtuales del EA.
- Las ejecuciones inválidas por memoria están en `research/runs/_invalid/`; las de 1:100, en `_superseded/`.
- Veredicto preliminar de B-D: PROMETEDOR (n=281, E=0,2085 R, IC95 [0,036; 0,383], p nulo 0,009).
- **D no está cerrado** y T sigue bloqueado: ver `research/STATUS.md`.

### Tests
- `Python/research/tests`: 27 tests, incluidos los del pipeline (`test_pipeline.py`); 2 se omiten si no hay exportación de referencia.
- Regresión MQL5: 9 suites y 524 comprobaciones OK (`research/regression_v0.10.0.json`).

## [0.9.0] — 2026-12-05 — Fase 9: Entry & Management + Risk Management
### Definido (`definitions.md` §10–§14, aprobado por el usuario: A–K; A3, B4, D1 y J1 cerrados según la recomendación)
- §10 Vínculo Sweep → CHOCH M1:
  - lado: sell-side → BUY, buy-side → SELL (A1);
  - la vela del CHOCH debe ser ≥ la primera vela M1 que alcanza el extremo del Sweep (A2);
  - **invalidación (A3):** mecha M1 estrictamente más allá del extremo tras esa vela; igualar no invalida;
  - varios Sweeps: referencia = el más profundo, y si empatan, el de timeframe mayor (A4);
  - consumido por el primer CHOCH M1 de su dirección; si ese CHOCH ya no tiene setup abierto, queda consumido sin setup (A5);
  - §10.6: los Sweeps anteriores al calentamiento M1 se marcan `BEFORE_START`.
- §11 Setup y disparo:
  - candidatos: FVG M1 con Displacement en la vela 2 ligados al CHOCH del setup (B2);
  - disparo con el Engulfing M5 de ordinal 1 sobre un candidato de un setup vinculado y abierto, a mercado en su `confirmedAt` (B3, B6);
  - **vida del setup (B4):** termina con el siguiente CHOCH M1, con una mecha más allá del extremo de referencia o con el primer disparo, el que llegue antes;
  - un disparo por setup;
  - HTF `H4_AND_H1` por defecto (C);
  - sin entrada si algún elemento de la cadena está en calentamiento.
- §12 SL y TP:
  - **SL (D1):** BUY `extremo − buffer`; SELL `extremo + spread + buffer`. Buffer 0. Las velas son Bid y la distancia incluye el spread;
  - `PRICE_BEYOND_SL`, `SL_TOO_CLOSE` y `SL_TOO_FAR`; nunca se ajustan el SL ni el TP;
  - TP de 2 R fijos por defecto, o siguiente liquidez sin cruzar con un mínimo de 1 R (E);
  - sin BE, parciales, trailing ni salidas por tiempo; salida solo por SL o TP (F–I).
- §13 Riesgo (J1):
  - 1 % del balance;
  - pérdida por lote con `OrderCalcProfit`;
  - lote redondeado hacia abajo al paso;
  - por debajo del mínimo → sin entrada (nunca se sube); por encima del máximo → se limita y se marca;
  - comprobación de margen;
  - una posición del EA a la vez (J2); sin filtros de sesión, noticias o spread, ni límites diarios (J3).
- §14 Ejecución:
  - `InpEnableTrading=false` por defecto (`SIGNAL_ONLY`) (K1);
  - señales anteriores al arranque `HISTORICAL`, y recuperación de la posición por magic (K2);
  - `STALE` pasados 60 s; reintento de la orden dentro de esa ventana (K3).

### Implementado
- `SetupEngine.mqh` (`CSetupEngine`): motor puro de §10–§11.
- `EntryRisk.mqh`: `PlanEntry`, `SelectNextLiquidity` y `LotsForRisk`, puros.
- `EntryFeed.mqh` (`CEntryFeed`): fuentes, orden por instante, ejecución con `CTrade`, gestión de la posición (MFE/MAE, cierre desde el historial) y exportación.
  Archivos: `_entry_sweeps.csv`, `_setups.csv`, `_signals.csv`, `_trades.csv` y `_entry_meta.csv`.
- Cambios aditivos:
  - `ConfirmationFeed.mqh`: oyente `CConfirmationBarListener` (velas M1/M5 y límite de la compuerta);
  - `ChochEngine.mqh`: `WarmupDirection()`;
  - `SweepEngine.mqh`: `LastCloseTime()`;
  - `Types.mqh`: enums y estructuras de Entry.
- **Ninguna regla de la §1–§9 cambia.**
- EA v0.9.0:
  - inputs de Entry y riesgo, `InpLogEntry` e `InpExportEntry` (activa también las exportaciones anteriores);
  - en cada tick: primero la gestión de la posición, y Liquidity/Sweep antes de Mitigation/Engulfing.
- `Python/validation/entry_oracle.py`: oráculo independiente. Recalcula Sweeps, setups, señales, estado de ejecución, SL, TP y lote, y comprueba las operaciones, la simulación M1, duplicados y look-ahead.
  `liquidity_oracle.py` ignora también `*_entry_meta.csv`.
- `docs/entry-implementation.md`: especificación técnica.

### Tests
- `Tests/TestEntryRules.mq5`:
  - **30 casos de especificación** (§10–§11);
  - **22 de riesgo** (SL, TP, liquidez y lote en BUY y SELL);
  - **7 de robustez** (anti-lookahead, duplicados, tardíos y R2, inmutabilidad, Reset, 200 000 velas y 5 000 señales).
- Mutación del motor y del riesgo: **37 de 37** detectadas.
- Mutación del oráculo: **18 de 18** exportaciones alteradas detectadas (SL, TP, lote, extremo, HTF, estado, instante adelantado, señal u operación borrada o duplicada, motivo de salida, lote de la operación, referencia y fin del setup, estado y vela del Sweep).

### Validado
- `TestEntryRules`: **30 / 22 / 7**.
- Regresión sin cambios:
  - `TestConfirmationRules` 34 / 10 / 28/28;
  - `TestFvgRules` 33 / 11 / 18/18;
  - `TestDisplacementRules` 29 / 9 / 17/17;
  - `TestChochRules` 35 / 13 / 14/14;
  - `TestSweepRules` 28 / 10 / 23/23;
  - `TestLiquidityRules` 38 / 7 / 29/29;
  - `TestStructureRules` 33 / 24/24;
  - `TestMarketStructure` 16 OK.
- Compilación: 0 errores en `SmartMoneyEA` y en los nueve scripts de test (el aviso de `#property version` ya existía).
- Strategy Tester (XAUUSD M1, 2026.11.01–2026.11.30, modelo OHLC M1, 10 000 USD, 1:100, `InpEnableTrading=true`, valores por defecto):
  - las 79 exportaciones de v0.8.0 (§1–§9) son idénticas byte a byte;
  - **535 Sweeps:** 235 vinculados, 77 invalidados, 23 consumidos sin setup y 200 `BEFORE_START`;
  - **144 setups:** 110 sustituidos, 19 invalidados y 15 disparados;
  - **15 señales:** 12 rechazadas por HTF y 3 operaciones (BUY −1 R, SELL −1 R, SELL +2 R; suma 0 R; balance final 9 990,90);
  - 0 anomalías, 0 alertas de datos, 0 reinicios de fuentes;
  - los 7 oráculos dan OK; la simulación M1 coincide 3/3.
- Variantes:
  - `InpEnableTrading=false`: 3 `SIGNAL_ONLY` con el mismo plan;
  - `HTF_OFF` + siguiente liquidez: 4 operaciones (+2,72 R) y 11 `LIQ_TOO_CLOSE`.
  - Ambas coinciden con el oráculo.

## [0.8.0] — 2026-12-05 — Fase 8: Mitigation + Engulfing M5
### Definido (`definitions.md` §8 y §9, aprobado por el usuario: D1–D5, E1–E4 y derivadas)
- §8.1 (D1, D3) Mitigación = primer toque con mecha del borde cercano por una vela M1 cerrada (alcista `Low ≤ top`, bajista `High ≥ bottom`; el toque exacto cuenta). Una sola por FVG. Penetración (puntos y %), punto medio, borde lejano y cierre dentro son datos.
- §8.2 (D2) Invalidación = primer cierre M1 más allá del borde lejano (alcista `Close < bottom`, bajista `Close > top`). Evento independiente; puede coincidir con la mitigación. El «fill» es dato.
- §8.3 (D4, D5) Velas M1 para los FVG de los 6 timeframes, solo las que abren desde el `confirmedAt` del FVG. Sin caducidad; antigüedad como dato.
- §9.1 (E1) Engulfing M5 por cuerpos: alcista `C_P < O_P`, `C_A > O_A`, `O_A ≤ C_P`, `C_A > O_P` (bajista simétrico). P Doji nunca. Todos se registran como evento base.
- §9.2 (E2) Confirma una mitigación de su misma dirección si `confirmedAt(A) ≥ confirmedAt(mitigación)`; la ventana termina con la invalidación (en el mismo instante, la invalidación cierra antes). Un Engulfing puede confirmar varias mitigaciones.
- §9.3 (E3) Todos con ordinal; mitigación confirmada ⇔ ordinal 1. §9.4 (E4) Sin condición espacial; tocar la zona es dato.
- Sin Entry, gestión ni riesgo.

### Implementado
- `MitigationEngine.mqh` (`CMitigationEngine`) y `EngulfingEngine.mqh` (`CEngulfingEngine`): motores puros. Historial sin recorte; anomalías si llega un FVG, CHOCH o vela fuera de orden o tarde (debe ser 0).
- `ConfirmationFeed.mqh` (`CConfirmationFeed`): recoge FVG y CHOCH de los 6 timeframes, lee las velas M1/M5 del historial desde el primer FVG y las procesa por cierre (M1 antes que M5) con una **compuerta anti-lookahead** que espera a que todos los timeframes hayan entregado sus eventos hasta ese instante.
  Exportación CSV opcional: `_cf_m1_bars.csv`, `_cf_m5_bars.csv`, `_mitigations.csv`, `_invalidations.csv`, `_engulfings.csv`, `_engulf_links.csv` y `_cf_meta.csv`.
- `Types.mqh`: `MitigationEvent`, `InvalidationEvent`, `EngulfingEvent`, `EngulfingLink`. `FvgEngine.mqh`: getter `LastCloseTime()` (aditivo). **Ninguna regla de la §1–§7 cambia.**
- EA v0.8.0: un `CConfirmationFeed`, inputs `InpLogMitigation`, `InpLogEngulfing` e `InpExportConfirmation` (activa también las exportaciones anteriores). **Sigue sin abrir operaciones.**
- `Python/validation/confirmation_oracle.py`: oráculo independiente (§1–§7 con los oráculos anteriores; §8–§9 con árboles de segmentos y búsqueda binaria). `liquidity_oracle.py` ignora también `*_cf_meta.csv`.
- `docs/confirmation-implementation.md`: especificación técnica.

### Tests
- `Tests/TestConfirmationRules.mq5` con `ConfirmationTestFramework.mqh`: **28 casos de especificación** (toque exacto, sin toque, vela anterior al FVG, profundidad, punto medio exacto, atraviesa la zona, apertura con hueco, una sola mitigación, `Close = bottom`, bajistas,
  FVG solapados en orden canónico, FVG H4 medido en M1, calentamiento, Engulfing con igualdades, Doji, cebado, ventana completa con ordinales y datos, invalidación en el mismo instante, un Engulfing para dos mitigaciones, toque de zona solo por P), con referencia de fuerza bruta en cada caso.
  **10 tests de robustez** (FVG repetido/tardío/de otro timeframe, CHOCH/FVG tardíos, R2 y cebado tardío, propiedad en 25 series aleatorias con cobertura de todos los datos, anti-lookahead por prefijos, inmutabilidad, normalización, Reset, 60 000 eventos de cada tipo sin recorte) y **34 autocomprobaciones**.
- Esperados contrastados con `confirmation_oracle.py --case`. Mutación: **36 de 38** detectadas; las 2 restantes son equivalentes (el color de A ya lo implican `O_A ≤ C_P < O_P < C_A`, y con tiempos alineados al minuto `<` y `≤ −60 s` coinciden).

### Validado
- `TestConfirmationRules`: **34 / 10 / 28/28**. Regresión: `TestFvgRules` 33 / 11 / 18/18, `TestDisplacementRules` 29 / 9 / 17/17, `TestChochRules` 35 / 13 / 14/14, `TestSweepRules` 28 / 10 / 23/23, `TestLiquidityRules` 38 / 7 / 29/29, `TestStructureRules` 33 / 24/24, `TestMarketStructure` 16 OK.
- Compilación: 0 errores en `SmartMoneyEA` y en los ocho scripts de test (el aviso de `#property version` ya existía).
- Strategy Tester (XAUUSD M1, 2026.11.01–2026.11.30, mismos parámetros): 0 operaciones, balance 10 000. Las 72 exportaciones de v0.7.0 (§1–§7) son idénticas byte a byte en v0.8.0.
  Desde 2026.07.09 16:00 (primer FVG de H4): 139 145 velas M1 y 27 867 M5; 7 686 FVG, **7 512 mitigaciones** (1 587 invalidadas en la misma vela), **7 316 invalidaciones**, **3 872 Engulfings M5**, **46 764 confirmaciones**, **1 747 mitigaciones confirmadas** (ordinal 1).
  Mitigaciones / confirmadas por timeframe del FVG: H4 118 / 74, H1 177 / 98, M30 257 / 111, M15 448 / 154, M5 1 189 / 299, M1 5 323 / 1 011. 0 anomalías, 0 alertas de datos.
  Los cuatro tipos de evento coinciden uno a uno con el oráculo de Python. El oráculo detecta exportaciones alteradas (mitigación borrada, duplicada, adelantada o con penetración distinta, invalidación o Engulfing borrados, ordinal, confirmación duplicada, CHOCH contrario, OHLC).

## [0.7.0] — 2026-12-04 — Fase 7: FVG
### Definido (`definitions.md` §7, aprobado por el usuario: F1–F3 y derivadas)
- §7.1 (F1) Tres velas cerradas consecutivas, por mechas: alcista `Low₃ > High₁`, bajista `High₃ < Low₁`. Sin condición sobre la vela 2. `confirmedAt` = cierre de la vela 3.
- §7.2 (F2) Sin tamaño mínimo (≥ 1 punto). Tamaño en puntos y tamaño/ATR(14) de la vela 2 solo como dato.
- §7.3 (F3) Se registran todos; si la vela 2 es un Displacement de la misma dirección, el FVG hereda su vínculo (CHOCH, ordinal, `barsSinceChoch`).
- §7.4 Derivadas y técnicas: 6 timeframes, orden §2 → §5 → §6 → §7, tríos solapados sin fusionar, huecos de tiempo, velas de cebado, ATR no disponible, puntos enteros, calentamiento, historial sin recorte.
- Sin relleno, invalidación, mitigación, engulfing, entradas ni gestión de riesgo.

### Implementado
- `FvgEngine.mqh` (`CFvgEngine`): motor puro de la §7 (OHLC + Displacement de la vela + fin del calentamiento). Historial sin recorte; anomalías si llega un Displacement incoherente o una vela de cebado tardía (debe ser 0).
- `FvgFeed.mqh` (`CFvgFeed`): oyente del `CDisplacementFeed` del mismo timeframe. Exportación CSV opcional: `_fvgs.csv` y `_fvg_meta.csv` (las velas son las de `_disp_bars.csv`).
- `DisplacementFeed.mqh`: oyente opcional `CDisplacementBarListener` y getters (aditivos). **Ninguna regla de la §1–§6 cambia.**
- `Types.mqh`: `FvgEvent`.
- EA v0.7.0: un `CFvgFeed` por timeframe, inputs `InpLogFvg` e `InpExportFvg` (activa también las exportaciones de estructura, CHOCH y Displacement). **Sigue sin abrir operaciones.**
- `Python/validation/fvg_oracle.py`: oráculo independiente (§1 + §2 + §5 + §6 con los oráculos anteriores y §7 desde OHLC). `liquidity_oracle.py` ignora también `*_fvg_meta.csv`.
- `docs/fvg-implementation.md`: especificación técnica.

### Tests
- `Tests/TestFvgRules.mq5` con `FvgTestFramework.mqh` (usa el motor real de la §6): **18 casos de especificación** (alcista, bajista, igualdades, 1 punto, mechas frente a cuerpos, vela 2 Doji, Displacement en la vela 2 con y sin CHOCH,
  Displacement contrario, Displacement en la vela 3, herencia de ordinal 1 y 2 y de `barsSinceChoch`, doble CHOCH, tríos solapados, sin ATR, cebado, normalización, calentamiento), con invariantes y referencia de fuerza bruta en cada caso.
  **11 tests de robustez** (6 timeframes, Displacement de otra vela o timeframe, cebado tardío, R2, hueco de fin de semana, anti-lookahead por prefijos, inmutabilidad, Reset, propiedad en 30 series aleatorias de 3 000 velas con su cobertura, 300 000 FVG sin recorte) y **33 autocomprobaciones**.
- Esperados contrastados con `fvg_oracle.py --case`. Mutación: **25 de 25** detectadas.

### Validado
- `TestFvgRules`: **33 / 11 / 18/18**. Regresión: `TestDisplacementRules` 29 / 9 / 17/17, `TestChochRules` 35 / 13 / 14/14, `TestSweepRules` 28 / 10 / 23/23, `TestLiquidityRules` 38 / 7 / 29/29, `TestStructureRules` 33 / 24/24, `TestMarketStructure` 16 OK.
- Compilación: 0 errores en `SmartMoneyEA` y en los siete scripts de test (el aviso de `#property version` ya existía).
- Strategy Tester (XAUUSD M1, 2026.11.01–2026.11.30, mismos parámetros que v0.6.0): 0 operaciones, balance 10 000. Las 60 exportaciones de v0.6.0 (estructura, CHOCH, Displacement, Liquidity y Sweep) son idénticas byte a byte en v0.7.0.
  FVG (con Displacement en la vela 2 / ligados a un CHOCH): H4 130 (59 / 42), H1 187 (63 / 48), M30 274 (110 / 85), M15 472 (173 / 130), M5 1 230 (460 / 335), M1 5 393 (2 057 / 1 463). 0 anomalías.
  Los 7 686 FVG coinciden uno a uno con el oráculo de Python (zona, tamaño, ATR, Displacement y vínculo heredado), sin look-ahead ni duplicados. El oráculo detecta exportaciones alteradas (FVG borrado o duplicado, ordinal, Displacement, `confirmedAt`, OHLC).

## [0.6.0] — 2026-12-04 — Fase 6: Confirmation (Displacement)
### Definido (`definitions.md` §6, aprobado por el usuario: C1–C5)
- §6.1 (C1) Displacement = vela cerrada con `|Close − Open| ≥ k × ATR(14)`; ATR = media de las 14 TR anteriores, sin la vela evaluada. Close = Open nunca. `k` por timeframe, experimental 1,0.
- §6.2 (C2) H4, H1, M30, M15, M5 y M1, cada uno por separado con su ATR y su `k`. Sin filtro de timeframe.
- §6.3 (C3 + C5) Vínculo con el CHOCH vigente tras el cierre de la vela (el último emitido hasta esa vela inclusive), solo si es de la misma dirección. Inmutable.
- §6.4 (C4) Todos se registran; los ligados llevan ordinal y `barsSinceChoch`. CHOCH confirmado ⇔ existe el ordinal 1.
- §6.5 Resoluciones técnicas: orden de proceso, ATR cebado con historial, aritmética en puntos enteros con tolerancia relativa 1e-9 para `k`, ATR = 0, calentamiento, datos, historial sin recorte.
- Sin FVG, mitigación, engulfing, entradas ni gestión de riesgo.

### Implementado
- `DisplacementEngine.mqh` (`CDisplacementEngine`): motor puro de la §6 (OHLC + CHOCH del cierre + fin del calentamiento). Anillo de 14 TR en puntos enteros, CHOCH vigente, ordinales; historial sin recorte; anomalías si llega un CHOCH incoherente (debe ser 0).
- `DisplacementFeed.mqh` (`CDisplacementFeed`): oyente del `CChochFeed` del mismo timeframe (recibe cada vela después de la §2 y la §5). Lee el OHLC del historial y ceba el ATR con las 15 velas anteriores.
  Exportación CSV opcional: `_disp_bars.csv`, `_displacements.csv` y `_disp_meta.csv`.
- `ChochFeed.mqh`: oyente opcional `CChochBarListener` y getters (aditivos). **Ninguna regla de la §1–§5 cambia.**
- `Types.mqh`: `DisplacementEvent`.
- EA v0.6.0: un `CDisplacementFeed` por timeframe, inputs `InpDispK_H4 … InpDispK_M1` (1,0), `InpLogDisplacement` e `InpExportDisplacement` (activa también la exportación del CHOCH). **Sigue sin abrir operaciones.**
- `Python/validation/displacement_oracle.py`: oráculo independiente (recalcula §1 + §2 + §5 con `choch_oracle.py` y la §6 con ATR desde cero en cada vela). `liquidity_oracle.py` ignora también `*_disp_meta.csv`.
- `docs/displacement-implementation.md`: especificación técnica.

### Tests
- `Tests/TestDisplacementRules.mq5` con `DisplacementTestFramework.mqh`: **17 casos de especificación** (cuerpo = k×ATR, ±1 punto, alcista, bajista, Doji, Doji con ATR 0, ATR sin la vela y con la anterior,
  sin 14 TR, tolerancia con k = 1,1, normalización, ATR 0, sin CHOCH, ventana completa con misma vela, ordinales 1-2-3, cambio de dirección, siguiente CHOCH y doble CHOCH, primer posterior, calentamiento).
  En cada caso, invariantes y referencia de fuerza bruta. **9 tests de robustez** (6 timeframes, CHOCH de otro timeframe/vela, R2, anti-lookahead por prefijos, inmutabilidad, Reset y k ≤ 0,
  propiedad en 30 series aleatorias de 3 000 velas, 300 000 eventos sin recorte) y **29 autocomprobaciones**.
- Esperados contrastados con `displacement_oracle.py --case`. Mutación: 21 de 22 detectadas; la restante (`>` en lugar de `≥`) es equivalente por la tolerancia de `k`.

### Validado
- `TestDisplacementRules`: **29 / 9 / 17/17**. `TestChochRules`: **35 / 13 / 14/14**. `TestSweepRules`: **28 / 10 / 23/23**. `TestLiquidityRules`: **38 / 7 / 29/29**. `TestStructureRules`: **33 / 24/24**. `TestMarketStructure`: **16 OK**.
- Compilación: 0 errores en `SmartMoneyEA` y en los seis scripts de test (el aviso de `#property version` ya existía).
- Strategy Tester (XAUUSD M1, 2026.11.01–2026.11.30, OHLC en M1, N=2, k_liq=0,10, H=500, k_disp=1,0): 0 operaciones, balance 10 000. Las 42 exportaciones de v0.5.0 (estructura, CHOCH, Liquidity y Sweep) son idénticas byte a byte en v0.6.0.
  Displacements (ligados / CHOCH confirmados por ordinal 1): H4 81 (54 / 21 de 26), H1 113 (75 / 35 de 48), M30 178 (126 / 47 de 63), M15 283 (189 / 82 de 105), M5 689 (459 / 192 de 265), M1 2 993 (1 991 / 878 de 1 227).
  0 anomalías y 0 alertas de datos. Los 4 337 Displacements coinciden uno a uno con el oráculo de Python (vínculos, ordinales, `barsSinceChoch`, cuerpo y ΣTR en puntos), sin look-ahead, duplicados ni ordinales saltados.
  El oráculo detecta exportaciones alteradas (Displacement borrado, ordinal, vínculo, OHLC).

## [0.5.0] — 2026-12-04 — Fase 5: CHOCH
### Definido (`definitions.md` §5, aprobado por el usuario: C1–C2)
- §5.1 (C1) CHOCH = toda ruptura contraria de la §2.3, sin Sweep ni ninguna otra condición. La ruptura inicial desde `UNDEFINED` no es CHOCH.
  Reutiliza exactamente la vela, el nivel, la dirección y el `confirmedAt` de la ruptura contraria. La tendencia sigue siendo solo de la §2.3.
  La doble ruptura se conserva como en la §2.3: dos rupturas contrarias en el mismo cierre dan dos CHOCH (SH → SL). Sweep → CHOCH no forma parte de la definición.
- §5.2 (C2) Se evalúa en todos los timeframes de la §2 (H4, H1, M30, M15, M5 y M1), cada uno por separado, sin filtro ni input de timeframe.
- §5.3 (técnica) Datos del evento: timeframe, dirección, vela, nivel, swing roto, su etiqueta, `confirmedAt` y calentamiento.
- §5.4 Resoluciones derivadas o técnicas, sin reglas nuevas: calentamiento (`in_warmup`, por construcción siempre 0), orden en un cierre, nivel con reemplazo (R4), inmutabilidad, historial sin recorte, inicio del escaneo y reproducibilidad.
- C3–C6 (relación con el Sweep) quedan eliminadas por C1.
- La §2.3 solo cambia en la frase que remitía a la Fase 5, y la §4 en su frase de alcance. Sin ciclo de vida, entradas ni gestión de riesgo.

### Implementado
- `ChochEngine.mqh` (`CChochEngine`): motor puro de la §5. Escucha los eventos de estructura de cada cierre, en su orden de emisión, y emite `ChochEvent` por cada ruptura contraria.
  No decide rupturas ni tendencia. Guarda todos los CHOCH sin recorte y registra anomalías si la §2 entrega algo incoherente (debe ser 0).
- `ChochFeed.mqh` (`CChochFeed`): oyente del `CStructureFeed` del mismo timeframe. Lee los eventos de cada cierre en cuanto se emiten, así que el buffer de la §2 (`InpMaxStoredSwings`) no limita el historial de CHOCH.
  Cuenta alertas de capacidad y desajustes de calentamiento (deben ser 0). Exportación CSV opcional: `_struct_bars.csv`, `_structure_events.csv`, `_chochs.csv` y `_choch_meta.csv`.
- `StructureFeed.mqh`: oyente opcional `CStructureBarListener` y getter `Swings()` (aditivos). **`MarketStructure.mqh` y `StructureEngine.mqh` no cambian; ninguna regla de la §1 ni de la §2 cambia.**
- `Types.mqh`: `ChochEvent`.
- EA v0.5.0: un `CChochFeed` por timeframe de la estructura, inputs de depuración `InpLogChoch` e `InpExportChoch` (sin parámetros de reglas nuevos), validación `InpMaxStoredSwings ≥ 4` y resumen por timeframe. **Sigue sin abrir operaciones.**
- `Python/validation/choch_oracle.py`: oráculo independiente (§1 + §2 + §5 desde OHLC). Valida los eventos de estructura y los CHOCH exportados, que coincidan 1:1 con las rupturas contrarias, que ninguna inicial sea CHOCH, el anti-lookahead, el orden, los duplicados y el resumen.
- `liquidity_oracle.py`: ignora también los `*_choch_meta.csv` al buscar exportaciones (no cambia su lógica).
- `docs/choch-implementation.md`: especificación técnica.

### Tests
- `Tests/TestChochRules.mq5` con `ChochTestFramework.mqh` (notación de la §2, cadena real §2 → §5): **14 casos de especificación**.
  Cubren contrarias alcista y bajista, ruptura inicial sola y con BOS, sin ruptura, las tres dobles rupturas (UNDEFINED, UP y DOWN con 2 CHOCH), cadena de contrarias (HL, LH, LL, HH),
  swing NONE, R4 con reemplazo en el mismo cierre, cierre igual al nivel, nivel consumido y §2.6. En todos se comprueban también los invariantes (1:1 con las contrarias, ninguna inicial, `confirmedAt`, sin anomalías ni recorte).
  Además, **13 tests de robustez** (C2, R2, entradas incoherentes, sin condiciones adicionales, orden, Reset, propiedad 1:1 en 40 estructuras aleatorias de 2 000 velas, buffer mínimo de la §2 y 300 000 CHOCH sin recorte)
  y **35 autocomprobaciones** del framework.
- Los esperados coinciden con el oráculo de Python en los 14 casos. Pruebas de mutación: 20 de 20 mutaciones del motor detectadas.

### Validado
- `TestChochRules`: framework **35 OK**, robustez **13 OK**, especificación **14/14**. `TestSweepRules`: **28 / 10 / 23/23**. `TestLiquidityRules`: **38 / 7 / 29/29**.
  `TestStructureRules`: **24/24**, framework **33 OK**. `TestMarketStructure`: **16 OK, 0 FAIL**.
- Compilación: 0 errores en `SmartMoneyEA` y en los cinco scripts de test. El aviso de `#property version` ya existía.
- Strategy Tester (XAUUSD M1, 2026.11.01–2026.11.30, OHLC en M1, N=2, k=0,10, H=500): 0 operaciones, balance final 10 000. 4 622 eventos de estructura, igual que en v0.4.0.
  Liquidity y Sweep idénticas byte a byte a v0.4.0 (y `liquidity_oracle.py` / `sweep_oracle.py` siguen en OK). CHOCH (= rupturas contrarias), 0 en calentamiento:
  - H4 26, H1 48, M30 63, M15 105, M5 265 y M1 1 227 (1 734 en total). Cada timeframe tiene 1 ruptura inicial, que no es CHOCH.
  - 0 anomalías, 0 alertas de capacidad, 0 desajustes de calentamiento y 0 alertas de exportación.
  - M1 guarda los 1 227 CHOCH aunque el buffer de eventos de la §2 solo retiene 200 de sus 3 315 eventos.
  Los eventos de estructura y los CHOCH de los 6 timeframes coinciden uno a uno con el oráculo de Python, que recalcula los swings desde OHLC. Los CHOCH coinciden 1:1 con las rupturas contrarias exportadas por el EA.
  El oráculo detecta exportaciones alteradas (CHOCH borrado o añadido en una ruptura inicial, etiqueta, `in_warmup`, `confirmedAt`, una vela o un swing modificados).

## [0.4.0] — 2026-12-03 — Fase 4: Sweep
### Definido (`definitions.md` §4, aprobado por el usuario: S1–S5)
- §4.1 (S1) Buy-side: `High > nivel` y `Close ≤ nivel`. Sell-side: `Low < nivel` y `Close ≥ nivel`. Igualar el nivel no es Sweep; `Close = nivel` cuenta como dentro.
  Se confirma al cierre de la vela. Se guardan la penetración y el ATR(14), que es solo informativo. Sin ventana de X velas ni penetración mínima.
- §4.2 (S2) Una unidad solo la barre una vela cerrada de su propio timeframe (H1, M30 o M15).
- §4.3 (S3) En cada cierre, primero se evalúa el Sweep contra las unidades vigentes y después se incorporan los eventos de Liquidity de ese cierre (como la R4).
  *Nota derivada:* con la §1 y la §3.3, la vela del cierre k nunca puede cruzar una unidad creada o modificada en ese cierre. El ejemplo numérico de la sesión de decisión no es realizable; la regla no cambia.
- §4.4 (S4) Un solo primer cruce por unidad: si cierra dentro es Sweep; si cierra fuera, no. Después, esa unidad no genera más Sweeps. No define el ciclo de vida.
- §4.5 (S5) Cada `POOL_FORMED` o `POOL_EXTENDED` crea una versión nueva con su propio primer cruce. Una versión ya cruzada no se reabre. El linaje se conserva para el análisis.
- §4.6 Resoluciones derivadas o técnicas, documentadas sin reglas nuevas: miembros de un pool, varias unidades por vela, outside bar, sin caducidad, ATR y `tol` del evento,
  comparaciones, orden de emisión (buy → sell, por creación), cruce sin Sweep como estado, calentamiento y unidades anteriores al escaneo.
- Sin ciclo de vida, CHOCH, entradas ni gestión de riesgo. La §3 solo cambia en su frase de alcance, que ahora remite a la §4.

### Implementado
- `SweepEngine.mqh` (`CSweepEngine`): motor puro de la §4. Recibe OHLC y los eventos de Liquidity de cada cierre y es testeable con velas sintéticas.
  Lleva todas las versiones de unidad (`SweepUnit`) con su vigencia y su primer cruce, y emite `SweepEvent`. Registra anomalías si Liquidity entrega algo incoherente (debe ser 0).
- `SweepFeed.mqh` (`CSweepFeed`): oyente del `CLiquidityFeed` del mismo timeframe. Recibe cada vela con sus eventos, así que el escaneo inicial y el tiempo real siguen el mismo camino.
  Exportación CSV opcional: `_sweeps.csv`, `_sweep_units.csv` y `_sweep_meta.csv`.
- `LiquidityFeed.mqh`: oyente opcional `CLiquidityBarListener` (aditivo). `LiquidityEngine.mqh`: getters `PriceDigits()` y `PricePoint()`. **Ninguna regla de la §3 cambia**:
  la exportación de Liquidity de v0.4.0 es idéntica byte a byte a la de v0.3.0.
- `Types.mqh`: `ENUM_SWEEP_UNIT_KIND`, `SweepUnit` y `SweepEvent`.
- EA v0.4.0: un `CSweepFeed` por timeframe de Liquidity, inputs de depuración `InpLogSweep` e `InpExportSweep` (sin parámetros de reglas nuevos) y resumen por timeframe. **Sigue sin abrir operaciones.**
- `Python/validation/sweep_oracle.py`: oráculo independiente (§1 + §3 + §4 desde OHLC, con una formulación distinta, unidad por unidad). Valida unidades y Sweeps exportados, el anti-lookahead y que no haya duplicados por versión.
- `liquidity_oracle.py`: ignora los `*_sweep_meta.csv` al buscar exportaciones (no cambia su lógica).
- `docs/sweep-implementation.md`: especificación técnica.

### Tests
- `Tests/TestSweepRules.mq5` con `SweepTestFramework.mqh` (reutiliza la notación de Liquidity y pasa por la cadena real §1 → §3 → §4): **23 casos de especificación**.
  Cubren S1 en buy-side y sell-side (Close = nivel, cierre fuera, High/Low = nivel), elegibilidad desde la vela siguiente, primer cruce único y versiones de pool
  (formado con un swing barrido, ampliado tras un Sweep, ampliado sin cruzar), miembro de pool, EQL, varias unidades por vela, outside bar, sin caducidad con H=10,
  calentamiento (±1 vela) y ATR.
  En todos los casos se comprueban también los invariantes: sin anomalías, sin look-ahead, un Sweep como mucho por versión y orden de emisión.
  Además, **10 tests de robustez** (S2 con un evento de otro timeframe, orden cronológico, margen de medio punto, Reset) y **28 autocomprobaciones** del framework.
- Los esperados coinciden con el oráculo de Python en los 23 casos. Pruebas de mutación: 18 de 18 mutaciones del motor detectadas.

### Validado
- `TestSweepRules`: framework **28 OK**, robustez **10 OK**, especificación **23/23**. `TestLiquidityRules`: **38 / 7 / 29/29**. `TestStructureRules`: **24/24**, framework **33 OK**.
  `TestMarketStructure`: **16 OK, 0 FAIL**.
- Compilación: 0 errores en `SmartMoneyEA` y en los cuatro scripts de test. El aviso de `#property version` ya existía.
- Strategy Tester (XAUUSD M1, 2026.11.01–2026.11.30, OHLC en M1, N=2, k=0,10, H=500): 0 operaciones, balance final 10 000. 4 622 eventos de estructura, igual que en v0.3.0.
  Liquidity idéntica a v0.3.0 (22 / 32 / 60 pools). Sweep:
  - H1: 273 unidades, 209 primeros cruces y 108 Sweeps (43 tras el calentamiento).
  - M30: 423 unidades, 335 cruces y 165 Sweeps (92 tras el calentamiento).
  - M15: 677 unidades, 530 cruces y 262 Sweeps (199 tras el calentamiento).
  - 0 anomalías.
  Unidades y Sweeps coinciden uno a uno con el oráculo de Python, sin look-ahead y sin Sweeps duplicados por versión.
  Los datos reales incluyen velas con varios Sweeps (10 / 15 / 26), outside bars con Sweep en ambos lados y Sweeps de versiones v2 y v3.

## [0.3.0] — 2026-12-02 — Fase 3: formación de liquidez
### Definido (`definitions.md` §3, aprobado por el usuario: Decisiones 2–7)
- §3.1 Fuente: swings brutos de la §1 en H1, M30 y M15. Cada swing crea una unidad `SWING_HIGH` / `SWING_LOW`; EQH/EQL se forman con swings brutos.
- §3.2 `tol = k_TF × ATR(14)` del mismo timeframe. El ATR es la media simple de 14 TR y se toma en la N-ésima vela derecha del swing.
  Con menos de 15 velas cerradas no se evalúa. `k_TF` es experimental (0,10).
- §3.3 Grupo con `max − min ≤ tol` (inclusivo, todo el grupo). Nivel intacto entre el último miembro y el candidato; igualar el extremo no excluye.
  El nivel es el máximo (EQH) o el mínimo (EQL), y se guarda la zona `[min, max]`. Nace en el `confirmedAt` del 2.º swing; cada ampliación es un `POOL_EXTENDED` inmutable.
- §3.4 Cada swing está como máximo en un pool. Un pool elegible (el más reciente) gana a un swing suelto elegible (el más reciente). Sin fusiones ni reasignaciones.
- §3.5 Un swing es su propia unidad mientras está suelto y pasa al pool desde el evento que lo incluye. La pertenencia es permanente.
- §3.6 Horizonte `H_TF` (experimental, 500 velas) desde el último miembro. Solo limita la formación; no hace caducar unidades.
- §3.7 (técnica) Índice de vela, normalización, orden SH → SL y calentamiento de `H + 2N + 2` velas.
- §3.0 (Decisión 1) `SWING_HIGH`/`EQH` = buy-side liquidity; `SWING_LOW`/`EQL` = sell-side liquidity. Fuente: swings confirmados de H1, M30 y M15.
  Fuera de v0.3.0: session highs/lows, PDH/PDL, PWH/PWL, consolidation ranges y trendline liquidity. Internal/external liquidity: futura extensión.
- Sin ciclo de vida ni Sweep.

### Implementado
- `LiquidityEngine.mqh` (`CLiquidityEngine`): motor puro de la §3, sin datos de mercado y testeable con velas sintéticas.
- `LiquidityFeed.mqh` (`CLiquidityFeed`): entrega velas y swings al motor. El escaneo inicial y el tiempo real siguen el mismo camino.
  Usa su propio `CMarketStructure` (mismo N), con lookback `max(InpSwingLookbackBars, H+2N+2)` y buffer del peor caso `2·ceil(L/(N+1))+2`.
  `InpMaxStoredSwings = 200` no limita a Liquidity: con L = 506 y N = 2 harían falta 338. Si el buffer pudiera perder swings, se cuenta una alerta de capacidad.
  Exportación CSV opcional (velas, eventos y meta) en `Common\Files\SmartMoneyEA`.
- `Types.mqh`: `ENUM_LIQUIDITY_EVENT`, `LiquiditySwing`, `LiquidityPool`, `LiquidityEvent`.
- EA v0.3.0: inputs `InpLiqK_*`, `InpLiqHorizon*`, `InpLogLiquidity` y `InpExportLiquidity`; log `LIQ_WARMUP_END` y resumen por timeframe. **Sigue sin abrir operaciones.**
- `Python/validation/liquidity_oracle.py`: oráculo independiente (§1 + §3 desde OHLC) que valida la exportación evento a evento.
- `docs/liquidity-implementation.md`: especificación técnica.
- Sin cambios en `MarketStructure.mqh`, `StructureEngine.mqh` ni `StructureFeed.mqh`.

### Tests
- `Tests/TestLiquidityRules.mq5` con `LiquidityTestFramework.mqh`: **29 casos de especificación**.
  Cubren los ejemplos de las Decisiones 3, 4 y 5, el rango inclusivo, la normalización, el horizonte (±1 y medido desde el último miembro),
  el ATR (límite 14/15 velas y valor exacto con hueco), el calentamiento, el outside bar y la capacidad con H = 500 tras recortes.
  Además, **7 tests de capacidad** y **38 autocomprobaciones** del framework.
- Los esperados se contrastaron con el oráculo de Python. Pruebas de mutación: 14 de 14 mutaciones del motor detectadas.

### Validado
- `TestLiquidityRules`: framework **38 OK**, capacidad **7 OK**, especificación **29/29**. `TestStructureRules`: **24/24**, framework **33 OK**.
  `TestMarketStructure`: **16 OK, 0 FAIL**.
- Compilación: 0 errores en `SmartMoneyEA` y en los tres scripts de test. El aviso de `#property version` con versión mayor 0 ya existía en v0.2.0.
- Strategy Tester (XAUUSD M1, 2026.11.01–2026.11.30, OHLC en M1, N=2, k=0,10, H=500): 0 operaciones; 4 622 eventos de estructura, igual que en v0.2.0.
  Liquidity: H1 961 velas / 22 pools, M30 1 417 / 32, M15 2 327 / 60. 0 alertas de capacidad; calentamiento terminado en el primer cierre del test.
  Los 1 373 eventos exportados coinciden uno a uno con el oráculo de Python, escaneo inicial incluido.

## [0.2.0] — 2026-12-02 — Fase 2: estructura de mercado
### Definido (`definitions.md` §2, aprobado por el usuario)
- §2.1 Secuencia estructural siempre alternada `SH → SL → SH → SL…`. Un swing consecutivo del mismo tipo solo reemplaza al vigente si es
  estrictamente más extremo (SH más alto / SL más bajo); en empate se conserva el primero.
- §2.2 Clasificación frente al swing estructural anterior del mismo tipo: `HH` (SH > SH_prev), `LH` (SH ≤ SH_prev), `LL` (SL < SL_prev),
  `HL` (SL ≥ SL_prev); los primeros SH/SL son `NONE`. Un swing que reemplaza a otro se clasifica frente al mismo anterior.
- §2.3 Rupturas por cierre estricto del último SH / SL estructural (mechas y cierres iguales no rompen). Tendencia = dirección de la última
  ruptura: BOS (a favor), ruptura contraria (invierte) o ruptura inicial (desde `UNDEFINED`). Cada nivel genera como mucho una ruptura.
  Confirmación al cierre de la vela que rompe.
  **Doble ruptura** en un mismo cierre: orden determinista SH → SL (la del SL se evalúa con el estado resultante); sin orden intrabar.
- §2.4 R1–R5 contra la información futura y el repainting.
- §2.5 Registro de la vela en que cada timeframe sale de `UNDEFINED` (calentamiento), para excluirla en el análisis con Python. No cambia reglas.
- §2.6 Una misma vela que confirma SH + SL aporta solo el tipo esperado (el opuesto al último estructural). Con la estructura vacía entran
  ambos en el orden determinista SH → SL. No se infiere orden intrabar.
- §1: la fila "Alternancia" remite a §2.1. La definición de swing no cambia (los swings brutos siguen sin filtrar).

### Implementado
- `StructureEngine.mqh` (`CStructureEngine`): motor puro de §2.1–§2.6 y R1–R4. No lee datos de mercado y es testeable con datos sintéticos.
  R5 queda garantizada porque el estado de cada timeframe solo cambia al cierre de sus velas.
- `StructureFeed.mqh` (`CStructureFeed`): alimenta el motor vela cerrada a vela cerrada con el Close real y los swings de `CMarketStructure`
  confirmados en ese cierre.
- `Types.mqh`: `ENUM_STRUCTURE_TREND`, `ENUM_STRUCTURE_EVENT`, `StructureSwing`, `StructureEvent`. El campo `SwingPoint.label` lo rellena el motor.
- EA v0.2.0: un `CStructureFeed` por timeframe, input `InpLogStructure` y log `WARMUP_END` por timeframe. **Sigue sin abrir operaciones.**
- Sin cambios en `MarketStructure.mqh` ni en la detección de swings (§1).

### Tests
- `Tests/TestStructureRules.mq5`, con `StructureTestFramework.mqh` y `StructureEngineAdapter.mqh`. Tiene **24 casos de especificación**:
  14 de §2.1–§2.4, 4 de §2.6, 3 de §2.6 con estructura vacía y 3 de doble ruptura (tendencia previa UNDEFINED, UP y DOWN).
  Más **33 autocomprobaciones** del framework.
- Los resultados esperados se validaron contra un oráculo independiente de la especificación, con pruebas de mutación por regla.

### Validado
- `TestStructureRules`: **24/24** casos de especificación OK; framework **33 OK**. `TestMarketStructure`: **16 OK, 0 FAIL**.
- Compilación: 0 errores en `SmartMoneyEA`, `TestMarketStructure` y `TestStructureRules`.
- Strategy Tester (XAUUSD M1, 2026.11.01–2026.11.30, OHLC en M1, N=2 en todos los TF): 0 operaciones, 0 deals, balance final =
  depósito inicial; 0 avisos de R1/R2. Los 4 622 eventos de los 6 timeframes coinciden uno a uno con el oráculo de la §2, alimentado
  con los cierres reales y los swings del EA. Al repetir la prueba tras documentar la doble ruptura, la salida fue idéntica.

## [0.1.0] — 2026-12-01
### Añadido
- Arquitectura inicial: `MQL5/Experts`, `MQL5/Include/SmartMoneyEA`, `MQL5/Tests`.
- `Types.mqh`: `SwingPoint`, `ENUM_SWING_TYPE`, `ENUM_STRUCTURE_LABEL` (este último reservado para la Fase 2).
- `MarketStructure.mqh`: detección de Swing High / Swing Low confirmados (definición en `definitions.md` §1).
- `SmartMoneyEA.mq5`: orquestador multi-timeframe (H4, H1, M30, M15, M5, M1). **No opera.**
- `Tests/TestMarketStructure.mq5`: tests unitarios de la definición de swing.
- Integración con MT5 mediante junctions (`Experts`, `Scripts`, `Include` → repositorio) e includes estándar
  `#include <SmartMoneyEA\...>`. Instrucciones en `README.md`.

### Validado
- `TestMarketStructure`: **16 OK, 0 FAIL**.
- Strategy Tester (XAUUSD M1, 2026.11.01–2026.11.30, OHLC en M1, N=2 en todos los TF): 0 operaciones, 0 deals,
  balance final = depósito inicial. 10 290 swings registrados, con 0 duplicados, 0 desordenados y 0 publicados antes de `confirmedAt`.
