# Entry & Management + Risk Management v0.9.0: especificación técnica

Cómo se implementan las reglas de `definitions.md` §10–§14. Este documento **no define reglas**: si algo de aquí contradice esas secciones, mandan ellas.

## Componentes

| Archivo | Papel |
|---|---|
| `Include/SmartMoneyEA/SetupEngine.mqh` (`CSetupEngine`) | Motor **puro** de §10–§11. Recibe velas M1, Sweeps, CHOCH M1, FVG M1, invalidaciones, confirmaciones de Engulfing y CHOCH de H4/H1. Emite `SetupSweep`, `SetupRecord` y `EntrySignal` |
| `Include/SmartMoneyEA/EntryRisk.mqh` | Funciones **puras** de §12–§13: `PlanEntry` (SL, TP y validaciones), `SelectNextLiquidity` y `LotsForRisk` |
| `Include/SmartMoneyEA/EntryFeed.mqh` (`CEntryFeed`) | Recoge las fuentes, alimenta el motor en el orden de la §10.6, ejecuta las señales con `CTrade`, gestiona la posición y exporta |
| `Include/SmartMoneyEA/Types.mqh` | `ENUM_HTF_MODE`, `ENUM_TP_MODE`, `SetupSweep`, `SetupRecord`, `EntrySignal` |
| `Include/SmartMoneyEA/ConfirmationFeed.mqh` | Oyente opcional `CConfirmationBarListener` (aditivo): recibe cada vela M1/M5 procesada y puede limitar la compuerta |
| `Include/SmartMoneyEA/ChochEngine.mqh` | Getter `WarmupDirection()` (aditivo): dirección de la ruptura inicial, para la tendencia HTF |
| `Include/SmartMoneyEA/SweepEngine.mqh` | Getter `LastCloseTime()` (aditivo): para la compuerta |
| `Experts/SmartMoneyEA.mq5` | `CEntryFeed g_entry`, inputs de Entry y riesgo; Liquidity y Sweep se actualizan ahora **antes** de Mitigation/Engulfing en cada tick |
| `Tests/TestEntryRules.mq5` | Especificación, SL/TP/lote y robustez |
| `Python/validation/entry_oracle.py` | Oráculo independiente de §10–§14 sobre las exportaciones |

Las fases §1–§9 no cambian: sus 79 exportaciones de v0.8.0 son idénticas byte a byte en v0.9.0.

## Motor de setups (`CSetupEngine`)

- **Velas M1:** guarda las últimas 400; la vela de un Sweep dura como mucho 60. En cada vela:
  - invalida los Sweeps vivos cuya mecha supera el extremo (§10.3);
  - cierra el setup abierto si la mecha supera el extremo de referencia (§11.3).
- **`AddSweep`:** calcula el extremo y su vela M1 (§10.2) y aplica `BEFORE_START` (§10.6) y la invalidación dentro de la propia vela. Después busca, por búsqueda binaria, el primer CHOCH M1 de su dirección con vela igual o posterior a la del extremo:
  - si no hay ninguno → `ALIVE`;
  - si es el setup abierto → `LINKED`;
  - si no → `CONSUMED_DEAD`.
- **`AddChoch`:** cierra el setup anterior (`SUPERSEDED`), crea el nuevo y vincula los Sweeps vivos de su dirección. Como cada CHOCH M1 cierra el anterior, hay **como mucho un setup abierto**.
- **`AddFvg`, `AddInvalidation`, `AddLink`:** gestionan los candidatos del setup abierto y el disparo. El disparo aplica, en este orden, calentamiento y HTF, y cierra el setup (`TRIGGERED`).
- **Tendencia HTF en t:** si t es anterior al fin del calentamiento → `UNDEFINED`. Si no, la dirección del último CHOCH con `confirmedAt` ≤ t y, si no hay ninguno, la de la ruptura inicial (equivale a la tendencia de la §2.3).
- **Anomalías** (deben ser 0): eventos que llegan después de su instante, velas fuera de orden, timeframes fuera de lo previsto.

## Feed (`CEntryFeed`)

- **Fuentes:** Sweeps de H1/M30/M15 (en una cola ordenada por instante y timeframe), CHOCH M1, FVG M1, CHOCH H4/H1 con su calentamiento, fin del calentamiento M1, invalidaciones de la §8 y confirmaciones de la §9.
- **Compuerta:** `CfGateLimit()` devuelve el instante hasta el que los tres motores de Sweep han entregado sus eventos. `CConfirmationFeed` usa el mínimo de su compuerta y esta.
- **Orden en cada instante C:**
  1. `OnCfM1Bar`: eventos con `confirmedAt < C`, vela M1, eventos en C (Sweeps → CHOCH → FVG) e invalidaciones de C;
  2. `OnCfM5Bar`: confirmaciones de Engulfing de C y ejecución de las señales nuevas.
- **Ejecución:** NOT_TRIGGERED → HISTORICAL → POSITION_OPEN → STALE → `PlanEntry` → lote → margen → interruptor → `CTrade.Buy/Sell` con SL y TP.
  - Si la orden falla, queda pendiente y se reintenta en `Manage()` hasta agotar la ventana.
- **Posición:** `Manage()`, al principio de cada tick, actualiza MFE y MAE con Bid/Ask. Al cerrarse, lee el historial de deals (precio, motivo SL/TP, beneficio, comisión, swap) y escribe la operación.
- **Liquidez en t:** unidades del lado contrario con `activeFrom ≤ t`, sin sustituir en t, y no cruzadas antes de t (la vela del cruce cerrada, `crossBarTime + periodo ≤ t`).

## Exportación (`InpExportEntry = true`)

Activa también todas las exportaciones anteriores. Prefijo `v<versión>_<tester|live>_<símbolo>`:

| Archivo | Contenido |
|---|---|
| `_entry_sweeps.csv` | Cada Sweep: extremo, vela M1 del extremo, HTF, estado final (`ALIVE`, `LINKED`, `CONSUMED_DEAD`, `INVALIDATED`, `BEFORE_START`), instante del estado, setup |
| `_setups.csv` | Cada CHOCH M1 vinculado: Sweeps, referencia, candidatos (invalidados y gastados), HTF en el CHOCH, motivo e instante del fin |
| `_signals.csv` | Cada disparo: cadena completa, HTF, calentamiento, siguiente liquidez, estado del motor y de la ejecución, precio de mercado, SL, TP, distancias, balance, riesgo, pérdida por lote, lote y ticket |
| `_trades.csv` | Cada operación: entrada, SL, TP, lote, riesgo, salida, motivo, beneficio, R por precio y por dinero, MFE, MAE, duración, fin de semana, CHOCH M1 contrario, FVG invalidado, siguiente liquidez en R |
| `_entry_meta.csv` | Configuración, datos del símbolo y contadores por estado; anomalías, alertas de datos y reinicios de fuentes |

```
python -I Python/validation/entry_oracle.py "%APPDATA%\MetaQuotes\Terminal\Common\Files\SmartMoneyEA"
```

El oráculo:
- recalcula Sweeps, setups y señales con una lista global de eventos ordenada por (instante, fase), con búsquedas directas sobre la serie M1 completa y con la tendencia HTF tomada de `trend_after` de los eventos de estructura;
- compara campo a campo;
- recalcula el estado de ejecución, SL, TP, riesgo, pérdida por lote y lote con el precio exportado;
- comprueba las operaciones: ventana de apertura, precios, motivo coherente con el precio de salida, R y que no se solapen;
- comprueba duplicados, look-ahead y contadores;
- simula cada salida con velas M1 (SL primero) e informa de la coincidencia.

## Tests (`TestEntryRules`)

- **Especificación (30):** escenario base, CHOCH antes del extremo, en su misma vela (también confirmado junto al Sweep) o dentro de la vela del Sweep, dos velas que alcanzan el extremo, invalidación (también dentro de la propia vela) y empate, consumo sin setup, varios CHOCH, Sweep más profundo y empate por timeframe, invalidación del setup, FVG no candidatos, ordinal 2, ordinal 1 antes del vínculo, varios candidatos, mismo Engulfing, candidato invalidado, los cuatro modos HTF, UNDEFINED (también antes del fin del calentamiento HTF), HTF en el mismo instante y después, calentamiento, SELL, mismo instante, calentamiento M1.
- **Riesgo (22):** SL y TP en BUY y SELL, buffer, precio en el SL, distancia mínima y máxima, redondeo del TP, liquidez (más cercana, empate, SELL con spread, sin liquidez, R mínimo, TP demasiado cerca), lote (redondeo hacia abajo, mínimo con paso menor que el mínimo, máximo, paso, división exacta, entrada inválida).
- **Robustez (7):** eventos futuros no cambian lo emitido, ningún dato posterior a la señal, duplicados, entradas tardías y R2, inmutabilidad, Reset, capacidad (200 000 velas, 10 000 CHOCH, 5 000 señales).

Mutación: 37/37 en `SetupEngine.mqh` y `EntryRisk.mqh`; el oráculo detecta 18/18 exportaciones alteradas.
