# CHOCH v0.5.0: especificación técnica

Cómo se implementan las reglas de `definitions.md` §5. Este documento **no define reglas**; si algo de aquí contradice la §5, manda la §5.

## Componentes

| Archivo | Papel |
|---|---|
| `Include/SmartMoneyEA/ChochEngine.mqh` (`CChochEngine`) | Motor **puro** de un timeframe. Recibe, vela cerrada a vela cerrada, los eventos de estructura de ese cierre en su orden de emisión. Emite `ChochEvent`. No lee datos de mercado ni decide rupturas |
| `Include/SmartMoneyEA/ChochFeed.mqh` (`CChochFeed`) | Oyente (`CStructureBarListener`) del `CStructureFeed` del mismo timeframe. Pasa cada vela y sus eventos al motor. Exporta CSV |
| `Include/SmartMoneyEA/StructureFeed.mqh` | Gancho opcional `SetListener`: llama al oyente justo después de procesar cada vela en la estructura, y en cada reinicio. Getter `Swings()`. No cambia nada de la §2 |
| `Include/SmartMoneyEA/Types.mqh` | `ChochEvent` |
| `Experts/SmartMoneyEA.mq5` | Un `CChochFeed` para cada `CStructureFeed` (H4, H1, M30, M15, M5, M1). Inputs de depuración, logs y resumen final |
| `Tests/TestChochRules.mq5` + `ChochTestFramework.mqh` | Casos de especificación por la cadena real §2 → §5, invariantes, robustez y capacidad |
| `Python/validation/choch_oracle.py` | Oráculo independiente: reproduce §1 + §2 + §5 desde OHLC y valida la exportación |

`MarketStructure.mqh` y `StructureEngine.mqh` no cambian. La exportación de Liquidity y Sweep de v0.5.0 es idéntica byte a byte a la de v0.4.0, y el número de eventos de estructura (4 622) no cambia.

## Motor (`CChochEngine::OnStructureBar`)

Por cada vela cerrada:

1. Se valida el orden: el cierre debe ser posterior a la apertura y al cierre anterior (R2). Si no, devuelve `-1` y el estado no cambia.
2. Se recorren los eventos del cierre **en el orden en que los emitió la §2** (SH → SL en la doble ruptura):
   - un evento de otro timeframe (C2) o de otra vela (R1/R2) se descarta y cuenta como **anomalía**;
   - `INITIAL` → no es CHOCH (C1). Fija el fin del calentamiento (§2.5). Una segunda ruptura inicial sin `Reset` es una anomalía;
   - `CONTRARY` → **CHOCH** (C1), sin ninguna condición adicional. Se copian timeframe, dirección, vela, `confirmedAt`, nivel, swing roto y su etiqueta; `inWarmup = confirmedAt < fin del calentamiento`;
   - `BOS` y `REPLACE` → no son CHOCH.
3. Comprobaciones de coherencia de la §2 (no son reglas del CHOCH; deben dar 0 anomalías): una contraria exige una ruptura inicial previa y deja la tendencia en su dirección.

**Memoria.** Los CHOCH no se recortan nunca (`ArrayResize` con reserva de 1 024).

**Consultas.** `GetEvent` (índice 0 = más reciente), `EventCount`, `TotalEvents`, `ContraryReceived`, `InitialReceived`, `BosReceived`, `ReplaceReceived`, `Anomalies`, `WarmupEndTime`.

## Feed (`CChochFeed`)

- `Init(structureFeed, digits, export, tag)` se registra como oyente del feed de estructura. Por eso recibe exactamente las mismas velas, en el mismo orden y en la misma llamada, tanto en el escaneo inicial como en tiempo real.
- Lee los `r` eventos nuevos de cada cierre en cuanto se emiten. El buffer de eventos de la §2 (`InpMaxStoredSwings`) solo tiene que guardar los de un cierre (como mucho 2 rupturas + 2 reemplazos), así que **no limita el historial de CHOCH**. El EA exige `InpMaxStoredSwings ≥ 4`; si aun así faltaran eventos, se cuenta una **alerta de capacidad** (debe ser 0).
- Comprueba en cada vela que el fin del calentamiento visto por el CHOCH es el de la §2.5 (`WarmupConfirmedAt`). Si no, cuenta un desajuste (debe ser 0).
- Si la estructura se reinicia (pérdida de referencia), el motor de CHOCH también se reinicia y su exportación empieza desde cero.
- `TakeNewEvents()` devuelve los CHOCH nuevos desde la última llamada, para el diario (`InpLogChoch`).

## Exportación (`InpExportChoch = true`)

Archivos en `%APPDATA%\MetaQuotes\Terminal\Common\Files\SmartMoneyEA\`, prefijo `v<versión>_<tester|live>_<símbolo>_<TF>`, para los 6 timeframes:

| Archivo | Columnas |
|---|---|
| `_struct_bars.csv` | `time,close_time,open,high,low,close,fed` — `fed=1`: vela entregada a la §2; `fed=0`: las `2N+2` velas anteriores a la primera, para detectar su swing más antiguo |
| `_structure_events.csv` | `type,direction,bar_time,confirmed_at,level,level_time,level_label,replaced_level,replaced_time,replaced_label,trend_after` (todos los eventos de la §2) |
| `_chochs.csv` | `direction,bar_time,confirmed_at,level,broken_swing_time,broken_swing_label,in_warmup` |
| `_choch_meta.csv` | `symbol,timeframe,strength,digits,first_fed_bar,bars,structure_events,initial,contrary,bos,replace,chochs,warmup_end,anomalies,capacity_alerts,warmup_mismatches,export_alerts` |

Validación:

```
python -I Python/validation/choch_oracle.py "%APPDATA%\MetaQuotes\Terminal\Common\Files\SmartMoneyEA"
```

El oráculo vuelve a detectar los swings (§1) desde `_struct_bars.csv` y reproduce la §2 desde la primera vela entregada. Compara uno a uno:
- los eventos de estructura del EA con los suyos;
- los CHOCH del EA con sus rupturas contrarias;
- los CHOCH del EA con las rupturas contrarias que exportó el propio EA.

Además comprueba que ninguna ruptura inicial es CHOCH, que `confirmedAt` es el cierre de la vela que rompe, que el swing roto es anterior, el orden cronológico, que no haya duplicados, el fin del calentamiento y todos los contadores del resumen (anomalías, alertas y desajustes a 0).
Para excluir el calentamiento en un análisis, descartar los CHOCH con `in_warmup = 1` (por construcción no hay ninguno) o, con el criterio de la §2.5, los anteriores a `warmup_end`.

## Tests (`TestChochRules`)

- **Casos de especificación.** Se usa la notación de pasos de la §2 y se pasan por `CStructureEngine` real y `CChochEngine`. Se compara la lista exacta de CHOCH (paso, dirección, nivel, swing roto, etiqueta, calentamiento) y, en cada caso, los invariantes: CHOCH 1:1 con las rupturas contrarias en el mismo orden, ninguna inicial como CHOCH, `confirmedAt` = cierre, swing roto anterior, sin anomalías y sin recorte.
  Cubren contraria alcista y bajista, inicial sola, inicial + BOS, sin ruptura, las tres dobles rupturas, cadena de contrarias (HL, LH, LL, HH), swing NONE, R4 con reemplazo, cierre igual al nivel, nivel consumido y §2.6.
- **Origen de los esperados.** Se calcularon a mano y se contrastaron con `choch_oracle.py --case` sobre la misma notación.
- **Robustez.** Evento de otro timeframe (C2) y de otra vela, vela repetida/anterior/sin cerrar, contraria sin inicial previa, segunda inicial, inicial/BOS/reemplazo no son CHOCH, contrarias seguidas sin filtro, orden SH → SL, `Reset`,
  propiedad 1:1 en 40 estructuras aleatorias de 2 000 velas (incluye dobles contrarias en una vela), mismo historial con el buffer mínimo de la §2 (4 eventos) y capacidad de 300 000 CHOCH sin recorte.
- **Pruebas de mutación.** Se probaron 20 mutaciones del motor y todas hacen fallar algún test:
  - inicial, BOS o reemplazo como CHOCH; solo el primer evento del cierre; orden inverso en el cierre;
  - nivel, swing roto, etiqueta, dirección o `confirmedAt` mal copiados; calentamiento inclusivo o sobrescrito;
  - sin filtro de timeframe, de vela o de orden (R2); `Reset` que no borra; historial recortado a 200;
  - contraria que exige una inicial previa o un cambio de dirección; anomalías sin contar.
