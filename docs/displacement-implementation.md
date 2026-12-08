# Displacement v0.6.0: especificación técnica

Cómo se implementan las reglas de `definitions.md` §6. Este documento **no define reglas**; si algo de aquí contradice la §6, manda la §6.

## Componentes

| Archivo | Papel |
|---|---|
| `Include/SmartMoneyEA/DisplacementEngine.mqh` (`CDisplacementEngine`) | Motor **puro** de un timeframe. Recibe, vela cerrada a vela cerrada, el OHLC, los CHOCH emitidos en ese cierre y el fin del calentamiento de la §2.5. Emite `DisplacementEvent` |
| `Include/SmartMoneyEA/DisplacementFeed.mqh` (`CDisplacementFeed`) | Oyente (`CChochBarListener`) del `CChochFeed` del mismo timeframe. Lee el OHLC del historial, ceba el ATR y exporta CSV |
| `Include/SmartMoneyEA/ChochFeed.mqh` | Gancho opcional `SetListener`: llama al oyente después de procesar cada vela en la §2 y la §5, y en cada reinicio. No cambia nada del CHOCH |
| `Include/SmartMoneyEA/Types.mqh` | `DisplacementEvent` |
| `Experts/SmartMoneyEA.mq5` | Un `CDisplacementFeed` por timeframe (H4…M1), inputs `InpDispK_*`, `InpLogDisplacement`, `InpExportDisplacement` |
| `Tests/TestDisplacementRules.mq5` + `DisplacementTestFramework.mqh` | Casos de especificación, referencia de fuerza bruta, robustez y capacidad |
| `Python/validation/displacement_oracle.py` | Oráculo independiente: §1 + §2 + §5 (vía `choch_oracle.py`) y §6 desde OHLC |

Las fases §1–§5 no cambian: sus 42 exportaciones de v0.5.0 son idénticas byte a byte en v0.6.0.

## Motor (`CDisplacementEngine::OnBarClose`)

Por cada vela cerrada `t`:

1. Orden (R2): el cierre debe ser posterior a la apertura y al cierre anterior; si no, `-1` y el estado no cambia.
2. CHOCH del cierre, en su orden de emisión: un CHOCH de otro timeframe o de otra vela es una **anomalía** y se descarta. Cada CHOCH válido pasa a ser el **vigente** y abre su ventana (ordinal a 0). Tras el bucle, el vigente es el último emitido hasta `t` inclusive (C5).
3. Si hay 14 TR anteriores: `cuerpo_pts = |pts(Close) − pts(Open)|`, con `pts(x) = round(x / punto)`. Es Displacement ⇔ `cuerpo_pts > 0` y `cuerpo_pts × 14 ≥ k × ΣTR_pts × (1 − 1e-9)`.
   - Dirección: el signo de `pts(Close) − pts(Open)`.
   - Vínculo si hay CHOCH vigente de la misma dirección: `ordinal = ++ordinal de la ventana`, `barsSinceChoch = índice(t) − índice(vela del CHOCH)`.
   - `in_warmup = (fin §2.5 == 0) o confirmedAt < fin §2.5`.
4. Después se añade al anillo la TR de `t` (`max(H−L, |H−Cprev|, |L−Cprev|)` en puntos), así que nunca entra en su propio ATR.

**Memoria.** Anillo fijo de 14 TR y suma entera; eventos sin recorte (`ArrayResize` con reserva de 4 096).

## Feed (`CDisplacementFeed`)

- Recibe cada vela en la misma llamada que la estructura y el CHOCH, después de ellos (orden §6.5).
- **Cebado.** Antes de la primera vela entregada pasa al motor las 15 velas anteriores del historial (marcadas `primed=1`). Ninguna genera eventos, porque no tiene 14 TR anteriores, y la primera vela entregada ya es evaluable.
- Si el OHLC del historial no coincide con la vela (hora o Close), cuenta una **alerta de datos** y fuerza la reconstrucción (debe ser 0).
- Reinicio de la estructura → reinicio del motor, nuevo cebado y exportación desde cero.

## Exportación (`InpExportDisplacement = true`)

Activa también la exportación del CHOCH (Python necesita `_struct_bars.csv` y `_chochs.csv`). Mismo prefijo `v<versión>_<tester|live>_<símbolo>_<TF>`:

| Archivo | Columnas |
|---|---|
| `_disp_bars.csv` | `time,close_time,open,high,low,close,primed` |
| `_displacements.csv` | `direction,bar_time,confirmed_at,bar_index,open,close,body,body_points,tr_sum_points,atr,k,body_atr,linked,choch_bar_time,choch_direction,choch_confirmed_at,ordinal,bars_since_choch,in_warmup` |
| `_disp_meta.csv` | `symbol,timeframe,digits,point,k,bars,primed_bars,first_evaluated_bar,displacements,linked,chochs_seen,anomalies,data_alerts` |

`bar_index` cuenta desde la primera vela de `_disp_bars.csv` (cebado incluido).

```
python -I Python/validation/displacement_oracle.py "%APPDATA%\MetaQuotes\Terminal\Common\Files\SmartMoneyEA"
```

El oráculo:
- recalcula los CHOCH desde `_struct_bars.csv` y comprueba que las velas del Displacement sean las mismas que las entregadas a la estructura;
- calcula cada ATR desde cero (suma de las 14 TR previas) y busca hacia atrás el CHOCH vigente de cada vela;
- compara todos los campos;
- comprueba Open, Close, cuerpo, ATR, `k` y `body/ATR` exportados, que no haya look-ahead (CHOCH ligado de la misma vela o anterior, `confirmedAt` = cierre), ni duplicados, que los ordinales sean consecutivos por CHOCH, que los vínculos apunten a CHOCH exportados, y el resumen.

## Tests (`TestDisplacementRules`)

- **Especificación (17).** En cada caso: esperados escritos a mano, invariantes (look-ahead, ATR/`k`/cuerpo coherentes, orden) y una **referencia de fuerza bruta** con formulación distinta. Los esperados se contrastaron con `displacement_oracle.py --case`.
- **Robustez (9).** Los 6 timeframes; CHOCH de otro timeframe o de otra vela; R2; anti-lookahead (el resultado con las primeras `t` velas es el prefijo del completo); inmutabilidad; Reset y `k ≤ 0`; propiedad motor = referencia en 30 series aleatorias de 3 000 velas (con Doji, doble CHOCH, ordinales ≥ 3); 300 000 eventos sin recorte.
- **Mutación.** 21 de 22 mutaciones detectadas. La única no detectada (`>` en lugar de `≥`) es **equivalente**: con la tolerancia relativa de `k`, el umbral efectivo queda estrictamente por debajo de `k × ΣTR`, así que ambas comparaciones coinciden siempre.
