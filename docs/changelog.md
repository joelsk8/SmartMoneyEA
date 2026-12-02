# Changelog

Formato: [SemVer](https://semver.org/). Cada cambio de lógica que altere resultados de backtest incrementa la versión.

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
