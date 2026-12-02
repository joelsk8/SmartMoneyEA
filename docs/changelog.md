# Changelog

Formato: [SemVer](https://semver.org/). Cada cambio de lógica que altere resultados de backtest incrementa la versión.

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
