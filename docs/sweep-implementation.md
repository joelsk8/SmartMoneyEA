# Sweep v0.4.0: especificación técnica

Cómo se implementan las reglas de `definitions.md` §4. Este documento **no define reglas**; si algo de aquí contradice la §4, manda la §4.

## Componentes

| Archivo | Papel |
|---|---|
| `Include/SmartMoneyEA/SweepEngine.mqh` (`CSweepEngine`) | Motor **puro** de un timeframe. Recibe, vela cerrada a vela cerrada, `High`, `Low`, `Close` y los eventos de Liquidity de ese cierre. Emite Sweeps. No lee datos de mercado |
| `Include/SmartMoneyEA/SweepFeed.mqh` (`CSweepFeed`) | Oyente (`CLiquidityBarListener`) del `CLiquidityFeed` del mismo timeframe. Pasa cada vela y sus eventos al motor. Exporta CSV |
| `Include/SmartMoneyEA/LiquidityFeed.mqh` | Gancho opcional `SetListener`: llama al oyente justo después de procesar cada vela en Liquidity, y en cada reinicio. No cambia nada de Liquidity |
| `Include/SmartMoneyEA/Types.mqh` | `ENUM_SWEEP_UNIT_KIND`, `SweepUnit`, `SweepEvent` |
| `Experts/SmartMoneyEA.mq5` | Un `CSweepFeed` para cada `CLiquidityFeed` (H1, M30, M15). Inputs de depuración, logs y resumen final |
| `Tests/TestSweepRules.mq5` + `SweepTestFramework.mqh` | Casos de especificación con velas sintéticas, por la cadena real §1 → §3 → §4 |
| `Python/validation/sweep_oracle.py` | Oráculo independiente: reproduce §1 + §3 + §4 desde OHLC y valida la exportación |

Las Fases 1–3 no cambian. La exportación de Liquidity de v0.4.0 es idéntica byte a byte a la de v0.3.0.

## Motor (`CSweepEngine::OnBarClose`)

Por cada vela cerrada:

1. Se valida el orden: la vela y su cierre deben ser posteriores a los anteriores. Si no, devuelve `-1`.
2. Se calcula el TR normalizado y el ATR(14) de esta vela, con la misma fórmula que la §3.2. Requiere 15 velas.
3. Calentamiento: el de Liquidity, `H + 2N + 2` velas.
4. **S3 (1), evaluación.** Se recorren las unidades vigentes y sin cruzar: primero las buy-side y después las sell-side, cada grupo en orden de creación. Para cada una:
   - cruce = `High − nivel > point/2` (buy-side) o `nivel − Low > point/2` (sell-side);
   - si hay cruce: Sweep si `Close − nivel ≤ point/2` (buy-side) o `nivel − Close ≤ point/2` (sell-side). Se anota el primer cruce en la unidad (S4) y, si es Sweep, se emite el `SweepEvent`;
   - las unidades cruzadas dejan de evaluarse.
5. **S3 (2), eventos de Liquidity del cierre**, en el orden en que se emitieron:
   - `SWING` → unidad individual nueva (nivel = precio del swing);
   - `POOL_FORMED` → se retiran las unidades individuales del swing nuevo y del emparejado, y nace la versión 1 del pool;
   - `POOL_EXTENDED` → se retiran la unidad individual del swing nuevo y la versión vigente del pool, y nace la versión siguiente con los miembros acumulados.

   Cada unidad nueva es elegible desde este cierre, es decir, desde la vela siguiente. Si un evento es incoherente (otro timeframe, otro cierre, miembro inexistente), se registra una **anomalía**; debe haber 0.

**Memoria.** Las unidades (todas las versiones) y los eventos no se recortan nunca, porque las unidades no caducan. Solo se evalúan las que están en la lista de unidades vigentes sin cruzar.

**Consultas.** `GetUnitById`, `GetEvent` (índice 0 = más reciente), `UnitCount`, `OpenUnitCount`, `Crossings`, `TotalEvents`, `Anomalies`, `WarmupEndTime`.

## Feed (`CSweepFeed`)

- `Init(liqFeed, export)` se registra como oyente del feed de Liquidity. Por eso recibe exactamente las mismas velas, en el mismo orden y en la misma llamada, tanto en el escaneo inicial como en tiempo real.
- Si Liquidity se reinicia (pérdida de referencia o rechazo), el motor de Sweep también se reinicia y su exportación empieza desde cero.
- `TakeNewEvents()` devuelve los Sweeps nuevos desde la última llamada, para el diario (`InpLogSweep`).

## Exportación (`InpExportSweep = true`)

Activa también la exportación de Liquidity, porque Python necesita `_bars.csv`. Archivos en `%APPDATA%\MetaQuotes\Terminal\Common\Files\SmartMoneyEA\`, con el mismo prefijo que Liquidity:

| Archivo | Columnas |
|---|---|
| `_sweeps.csv` | `side,unit_id,unit_kind,pool_id,version,level,zone_low,zone_high,member_count,members,unit_has_atr,unit_atr,tol,unit_active_from,bar_time,confirmed_at,bar_index,high,low,close,penetration,has_atr,atr,in_warmup` |
| `_sweep_units.csv` | `unit_id,unit_kind,side,pool_id,version,level,zone_low,zone_high,member_count,members,active_from,active_until,crossed,swept,cross_bar_time` (todas las versiones; `crossed=1, swept=0` = cruce sin Sweep) |
| `_sweep_meta.csv` | `timeframe,digits,warmup_bars,warmup_end,bars,units,crossings,sweeps,anomalies` |

`side`: `1` = buy-side, `-1` = sell-side. `members`: horas de vela (epoch) de los miembros, separadas por `;`. `pool_id` es el linaje (`-1` en unidades individuales).

Validación:

```
python -I Python/validation/sweep_oracle.py "%APPDATA%\MetaQuotes\Terminal\Common\Files\SmartMoneyEA"
```

El oráculo vuelve a detectar los swings y a formar la liquidez desde `_bars.csv`. Construye la vida de cada versión de unidad y busca, unidad por unidad, su primer cruce. Después compara todas las unidades y todos los Sweeps, comprueba que `unit_active_from ≤ bar_time` (sin look-ahead) y que no haya dos Sweeps de la misma versión, y compara el fin del calentamiento y las anomalías.
Para excluir el calentamiento en un análisis, descartar los Sweeps con `in_warmup = 1`.

## Tests (`TestSweepRules`)

- **Casos de especificación.** Se usa la notación de velas de Liquidity. Se comparan los primeros cruces (`SWP`/`CRS`), el estado de todas las versiones de unidad, el orden de emisión, las banderas de calentamiento y el ATR.
  En cada caso se comprueban además los invariantes: sin anomalías, sin look-ahead, un Sweep como mucho por versión y coherencia con el estado de la unidad.
- **Robustez.** Evento de otro timeframe (S2), velas repetidas o anteriores, margen de medio punto, unidad que no se evalúa con la vela de su propio cierre, Reset.
- **Origen de los esperados.** Se calcularon a mano y se contrastaron con `sweep_oracle.py --case` sobre la misma notación.
- **Pruebas de mutación.** Se probaron 18 mutaciones del motor y todas hacen fallar algún test:
  - cierre estricto (buy y sell), igualdad que cruza (buy y sell);
  - sin S4, cruce sin Sweep que no consume la unidad, eventos antes de evaluar (S3);
  - versión anterior que sigue vigente (S5), miembro emparejado suelto, swing nuevo suelto;
  - penetración con signo erróneo, ATR/15, TR sin hueco;
  - calentamiento +1, `in_warmup` inclusivo, orden sell → buy, nivel = zona baja, sin margen de medio punto.
