# Liquidity v0.3.0: especificación técnica

Cómo se implementan las reglas de `definitions.md` §3. Este documento **no define reglas**; si algo de aquí contradice la §3, manda la §3.

## Componentes

| Archivo | Papel |
|---|---|
| `Include/SmartMoneyEA/LiquidityEngine.mqh` (`CLiquidityEngine`) | Motor **puro** de un timeframe. Recibe, vela cerrada a vela cerrada, `High`, `Low`, `Close` y los swings brutos con `confirmedAt` = ese cierre. Emite eventos. No lee datos de mercado |
| `Include/SmartMoneyEA/LiquidityFeed.mqh` (`CLiquidityFeed`) | Lee el mercado: su propio `CMarketStructure` y las velas del timeframe. Las entrega al motor en orden cronológico. Exporta CSV |
| `Include/SmartMoneyEA/Types.mqh` | `LiquiditySwing`, `LiquidityPool`, `LiquidityEvent`, `ENUM_LIQUIDITY_EVENT` |
| `Experts/SmartMoneyEA.mq5` | Un `CLiquidityFeed` para H1, M30 y M15. Inputs, logs y resumen final |
| `Tests/TestLiquidityRules.mq5` + `LiquidityTestFramework.mqh` | Casos de especificación con velas sintéticas |
| `Python/validation/liquidity_oracle.py` | Oráculo independiente: reproduce §1 + §3 desde OHLC y valida la exportación |

Las Fases 1 y 2 no cambian: `MarketStructure.mqh`, `StructureEngine.mqh` y `StructureFeed.mqh` siguen intactos.

## Motor (`CLiquidityEngine::OnBarClose`)

Por cada vela cerrada:

1. Se valida el orden: el cierre y la vela deben ser posteriores a los anteriores. Si no, devuelve `-1`.
2. Se añade la vela y su TR normalizado (§3.2). La primera vela no tiene TR.
3. Calentamiento (§3.7): cuando `velas procesadas ≥ H + 2N + 2`, se guardan la vela y su cierre.
4. ATR de este cierre: media simple de los 14 últimos TR, sumados en orden cronológico. Requiere 15 velas.
5. Swings del lote en orden **SH → SL**. Para cada swing S:
   - se emite `SWING`;
   - si hay ATR, `tol = k × ATR`;
   - entre los **pools** del mismo tipo que sean elegibles, gana el que tiene el `lastMemberConfirmedAt` mayor → `POOL_EXTENDED`;
   - si no hay ninguno: se recorren los **swings sueltos** del más reciente al más antiguo y el primero elegible forma pool → `POOL_FORMED`;
   - elegible = `velas entre ≤ H` y `NormalizeDouble(max − min) ≤ tol + 1e-6·point` y ninguna vela estrictamente entre con `High − max > point/2` (EQH) o `min − Low > point/2` (EQL).

**Memoria.** Swings, pools y eventos no se recortan nunca, porque el horizonte no hace caducar unidades. Las velas se guardan en una ventana deslizante que siempre conserva al menos `H + 2N + 22` velas: cubre las H velas entre miembros, ambos swings, las N velas derechas y el ATR.

**Consultas.** `GetSwing`, `GetPool`, `GetPoolById`, `GetPoolMembers` y `GetEvent` (índice 0 = más reciente). También `WarmupEndTime`, `BarsProcessed` y `RequiredSwingCapacity(bars, N)`.

## Feed (`CLiquidityFeed`)

- **Fuente propia de swings.** Es un `CMarketStructure` con el mismo N que la Fase 1, así que produce los mismos swings, pero con:
  - lookback = `max(InpSwingLookbackBars, H + 2N + 2)`, para que el calentamiento termine dentro del escaneo inicial;
  - capacidad = `2·ceil(lookback / (N+1)) + 2`, el peor caso de swings en esa ventana.

  `InpMaxStoredSwings` (200) no interviene. Con lookback 506 y N = 2 harían falta 338: el buffer compartido **sí** habría impuesto un límite accidental. Este es el punto 5 del encargo, y el EA lo indica en el diario al iniciar.
- **Control en ejecución.** Si el buffer está lleno y su swing más antiguo es posterior al inicio del rango que se va a entregar, se cuenta una **alerta de capacidad**. Aparece en el diario y en el `_meta.csv`, y debe ser 0.
- **Escaneo inicial = tiempo real.** La primera llamada entrega, vela a vela y por la misma función `OnBarClose`, la misma ventana que acaba de escanear `CMarketStructure` en ese tick. Las siguientes llamadas entregan solo las velas nuevas. Si se pierde la referencia (recarga del historial), se reinician el motor, los swings y la exportación.

## Exportación (`InpExportLiquidity = true`)

Archivos en `%APPDATA%\MetaQuotes\Terminal\Common\Files\SmartMoneyEA\`, con prefijo `v<versión>_<tester|live>_<símbolo>_<TF>`:

| Archivo | Columnas |
|---|---|
| `_bars.csv` | `bar_index,time,close_time,open,high,low,close`: todas las velas entregadas al motor, con índice 0 = inicio del escaneo |
| `_events.csv` | `type,swing_type,bar_time,confirmed_at,swing_time,swing_price,swing_bar_index,pool_id,level,level_before,zone_low,zone_high,member_count,prev_member_time,prev_member_bar_index,age_bars,has_atr,atr,tol` |
| `_meta.csv` | `symbol,timeframe,strength,k,horizon,digits,lookback,swing_capacity,warmup_bars,warmup_end,bars,events,capacity_alerts` |

Las horas se escriben en epoch (segundos), los precios con los dígitos del símbolo, y el ATR y la tol con 17 cifras significativas.

Validación:

```
python -I Python/validation/liquidity_oracle.py "%APPDATA%\MetaQuotes\Terminal\Common\Files\SmartMoneyEA"
```

El oráculo vuelve a detectar los swings (§1) desde `_bars.csv`, reproduce la §3 y compara evento a evento. También compara el fin del calentamiento. Para excluir el calentamiento en un análisis: descartar los eventos con `confirmed_at < warmup_end`.

## Tests (`TestLiquidityRules`)

- **Casos de especificación.** Se escriben con una notación de velas (ver la cabecera de `LiquidityTestFramework.mqh`). Los swings se detectan con la §1 real y llegan en su `confirmedAt`. Se comparan los eventos, el estado final de cada swing, el ATR/tol y el calentamiento.
- **Origen de los esperados.** Se contrastaron con el oráculo de Python sobre la misma notación.
- **Pruebas de mutación.** Se probaron 14 mutaciones del motor y todas hacen fallar algún caso: rango estricto, sin normalizar, igualdad que excluye, sin nivel intacto, suelto antes que pool, pool más antiguo, horizonte ±1, TR sin hueco, ATR/15, nivel EQH = mínimo, orden SL → SH, calentamiento ±1, ATR con 14 velas y suelto más antiguo.
