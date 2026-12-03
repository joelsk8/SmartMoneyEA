# Changelog

Formato: [SemVer](https://semver.org/). Cada cambio de lógica que altere resultados de backtest incrementa la versión.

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
- `Python/analysis/sweep_oracle.py`: oráculo independiente (§1 + §3 + §4 desde OHLC, con una formulación distinta, unidad por unidad). Valida unidades y Sweeps exportados, el anti-lookahead y que no haya duplicados por versión.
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
- `Python/analysis/liquidity_oracle.py`: oráculo independiente (§1 + §3 desde OHLC) que valida la exportación evento a evento.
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
