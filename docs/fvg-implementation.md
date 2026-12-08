# FVG v0.7.0: especificación técnica

Cómo se implementan las reglas de `definitions.md` §7. Este documento **no define reglas**; si algo de aquí contradice la §7, manda la §7.

## Componentes

| Archivo | Papel |
|---|---|
| `Include/SmartMoneyEA/FvgEngine.mqh` (`CFvgEngine`) | Motor **puro** de un timeframe. Recibe las velas de cebado (solo ATR) y, vela cerrada a vela cerrada, el OHLC, el Displacement de esa vela (si lo hubo) y el fin del calentamiento de la §2.5. Emite `FvgEvent` |
| `Include/SmartMoneyEA/FvgFeed.mqh` (`CFvgFeed`) | Oyente (`CDisplacementBarListener`) del `CDisplacementFeed` del mismo timeframe. Exporta CSV |
| `Include/SmartMoneyEA/DisplacementFeed.mqh` | Gancho opcional `SetListener`: llama al oyente con cada vela de cebado y con cada vela después de la §6, y en cada reinicio. No cambia nada del Displacement |
| `Include/SmartMoneyEA/Types.mqh` | `FvgEvent` |
| `Experts/SmartMoneyEA.mq5` | Un `CFvgFeed` por timeframe (H4…M1), inputs `InpLogFvg`, `InpExportFvg` |
| `Tests/TestFvgRules.mq5` + `FvgTestFramework.mqh` | Casos de especificación (§6 real → §7), referencia de fuerza bruta, robustez y capacidad |
| `Python/validation/fvg_oracle.py` | Oráculo independiente: §1 + §2 + §5 + §6 (vía `choch_oracle.py` y `displacement_oracle.py`) y §7 desde OHLC |

Las fases §1–§6 no cambian: sus 60 exportaciones de v0.6.0 son idénticas byte a byte en v0.7.0.

## Motor (`CFvgEngine`)

- `OnPrimeBar`: valida el orden (R2) y añade la TR de la vela al anillo de 14. Solo se acepta antes de la primera vela entregada; después es una **anomalía**. Las velas de cebado nunca son vela 1, 2 o 3.
- `OnBarClose`, por cada vela entregada `t`:
  1. R2; guarda la suma de las 14 TR anteriores a `t` (o «no disponible») y añade la TR de `t`.
  2. Si llega un Displacement, debe ser de este timeframe y de esta vela; si no, anomalía y se ignora.
  3. Con al menos dos velas entregadas antes (`t−2`, `t−1`):
     - alcista si `pts(Low_t) > pts(High_{t−2})`;
     - bajista si `pts(High_t) < pts(Low_{t−2})`;
     - las dos a la vez son imposibles.
     El evento lleva:
     - la zona, el tamaño y el punto medio;
     - el ATR de la vela `t−1` (su suma de 14 TR anteriores, la misma que usa la §6);
     - el Displacement de `t−1` si es de la misma dirección, y su vínculo copiado tal cual;
     - `in_warmup`.
  4. Desplaza la ventana de velas (`t−1` → vela 1, `t` → vela 2).
- `pts(x) = round(x / punto)`. Historial sin recorte (`ArrayResize` con reserva de 4 096).
- `barIndex` = índice de la vela 3 contando el cebado: el mismo índice que la §6, así que la vela 2 es `barIndex − 1` en `_displacements.csv`.

## Feed (`CFvgFeed`)

- Recibe del `CDisplacementFeed` las 15 velas de cebado y cada vela entregada, en la misma llamada que la estructura, el CHOCH y el Displacement, después de ellos (orden §7.4).
- Si el motor rechaza una vela entregada, devuelve `false` y fuerza la reconstrucción completa. Si rechaza una de cebado, cuenta una «alerta del cebado» (debe ser 0).
- Reinicio de la estructura → reinicio del motor y exportación desde cero.

## Exportación (`InpExportFvg = true`)

Activa también las exportaciones de estructura, CHOCH y Displacement, que Python necesita. Mismo prefijo `v<versión>_<tester|live>_<símbolo>_<TF>`:

| Archivo | Columnas |
|---|---|
| `_fvgs.csv` | `direction,bar1_time,bar2_time,bar3_time,confirmed_at,bar_index,top,bottom,top_points,bottom_points,size_points,size,midpoint,atr_valid,tr_sum_points,atr,size_atr,displacement,disp_body_atr,choch_linked,choch_bar_time,choch_direction,choch_confirmed_at,ordinal,bars_since_choch,in_warmup` |
| `_fvg_meta.csv` | `symbol,timeframe,digits,point,bars,primed_bars,fvgs,with_displacement,choch_linked,anomalies` |

Las velas son las de `_disp_bars.csv`.

```
python -I Python/validation/fvg_oracle.py "%APPDATA%\MetaQuotes\Terminal\Common\Files\SmartMoneyEA"
```

El oráculo:
- recalcula CHOCH y Displacements desde OHLC;
- recorre los tríos por índice y recalcula cada suma de TR desde cero;
- compara todos los campos enteros;
- comprueba zona, tamaño, punto medio, ATR y tamaño/ATR;
- comprueba que `confirmedAt` sea el cierre de la vela 3, el orden y que no haya duplicados;
- comprueba que el Displacement marcado exista en `_displacements.csv` del EA con el mismo vínculo, y que ninguno de la misma dirección quede sin marcar;
- comprueba el resumen.

## Tests (`TestFvgRules`)

- **Especificación (18).** Cada caso pasa por los motores reales de la §6 y la §7, como el EA. Se comparan los esperados escritos a mano, los invariantes y una **referencia de fuerza bruta**. Los esperados se contrastaron con `fvg_oracle.py --case`.
- **Robustez (11).**
  - Los 6 timeframes.
  - Displacement de otra vela o de otro timeframe.
  - Cebado tardío.
  - R2.
  - Hueco de fin de semana.
  - Anti-lookahead por prefijos.
  - Inmutabilidad.
  - Reset.
  - Propiedad motor = referencia en 30 series aleatorias con aperturas con hueco, más una comprobación de cobertura (ambas direcciones, con y sin Displacement, CHOCH, ordinal ≥ 2, Displacement contrario, 1 punto).
  - 300 000 FVG sin recorte.
- **Mutación.** 25 de 25 mutaciones detectadas.
