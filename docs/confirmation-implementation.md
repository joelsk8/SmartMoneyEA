# Mitigation y Engulfing M5 v0.8.0: especificación técnica

Cómo se implementan las reglas de `definitions.md` §8 y §9. Este documento **no define reglas**; si algo de aquí contradice la §8 o la §9, mandan ellas.

## Componentes

| Archivo | Papel |
|---|---|
| `Include/SmartMoneyEA/MitigationEngine.mqh` (`CMitigationEngine`) | Motor **puro**: recibe FVG de cualquier timeframe y velas M1 cerradas. Emite `MitigationEvent` e `InvalidationEvent` |
| `Include/SmartMoneyEA/EngulfingEngine.mqh` (`CEngulfingEngine`) | Motor **puro**: recibe velas M5 cerradas, CHOCH y FVG (solo sus instantes). Emite `EngulfingEvent` (base) y `EngulfingLink` (confirmaciones) |
| `Include/SmartMoneyEA/ConfirmationFeed.mqh` (`CConfirmationFeed`) | Recoge los FVG y CHOCH de los 6 timeframes, lee del historial las velas M1 y M5, las procesa en orden con una compuerta anti-lookahead y exporta CSV |
| `Include/SmartMoneyEA/Types.mqh` | Los cuatro tipos de evento |
| `Include/SmartMoneyEA/FvgEngine.mqh` | Getter `LastCloseTime()` (aditivo, para la compuerta) |
| `Experts/SmartMoneyEA.mq5` | Un `CConfirmationFeed` para el símbolo, inputs `InpLogMitigation`, `InpLogEngulfing`, `InpExportConfirmation` |
| `Tests/TestConfirmationRules.mq5` + `ConfirmationTestFramework.mqh` | Casos de especificación, referencia de fuerza bruta, robustez y capacidad |
| `Python/validation/confirmation_oracle.py` | Oráculo independiente: §1–§7 de cada timeframe con los oráculos anteriores, y §8–§9 desde las velas M1/M5 |

Las fases §1–§7 no cambian: sus 72 exportaciones de v0.7.0 son idénticas byte a byte en v0.8.0.

## Mitigation (`CMitigationEngine`)

- `AddFvg` registra el FVG en una lista activa ordenada canónicamente: `confirmedAt`, timeframe mayor primero, vela 3. Es una **anomalía** (y se rechaza):
  - un FVG repetido o fuera de orden dentro de su timeframe;
  - uno de un timeframe fuera del sistema;
  - uno que llega después de procesar una vela M1 que ya debía evaluarlo (abierta en o después de su `confirmedAt`).
- `OnM1Bar` (R2: velas cerradas, sin solaparse, en orden). Para cada FVG activo con `confirmedAt ≤ apertura de la vela`:
  1. cuenta la vela (antigüedad en velas M1);
  2. si no está mitigado y la mecha toca el borde cercano, emite la mitigación con sus datos;
  3. si está mitigado y el cierre queda más allá del borde lejano, emite la invalidación y lo retira de la lista activa.
- Los FVG mitigados y no invalidados son las **ventanas** que consulta el Engulfing.

## Engulfing (`CEngulfingEngine`)

- `OnM5Bar`:
  - aplica la E1 con la vela anterior (P) y emite el evento base;
  - recorre las ventanas abiertas en orden canónico. Si el Engulfing es de la misma dirección, emite la confirmación con `ordinal = ++ordinal de la mitigación` y `m5BarsSinceMitigation` = velas M5 ya contadas en esa ventana;
  - después cuenta esta vela en todas las ventanas abiertas.
- CHOCH contrario y FVG nuevo en `(mitigación, A]`: búsqueda binaria sobre las listas de instantes por timeframe (y por dirección, en el caso del CHOCH). Un CHOCH o FVG que llega después de procesar su instante es una anomalía.
- La vela de cebado (`primed`) solo actualiza P.

## Feed (`CConfirmationFeed`)

- **Fuentes.** En cada `Process()` (al final de `OnTick`, después de todos los timeframes) lee los CHOCH y FVG nuevos de cada timeframe y el fin de su calentamiento. Si una fuente se reinicia, sus eventos se deduplican por vela (contador «reinicios de fuentes»).
- **Compuerta anti-lookahead.**
  - Una vela que cierra en `C` solo se procesa si cada timeframe cumple una de estas dos condiciones:
    - está al día: su última vela entregada cierra en la apertura de su vela actual;
    - ya entregó velas hasta `C`.
  - Así, cuando se procesa `C` ya están registrados todos los FVG y CHOCH con `confirmedAt ≤ C`.
  - Si una estructura se retrasa (swings no al día), Mitigation y Engulfing esperan.
- **Velas.**
  - **Inicio:** el `confirmedAt` del primer FVG.
  - **M1:** todas las velas que abren desde ese inicio.
  - **M5:** la última vela que cierra antes del inicio, como cebado, y después todas las demás.
  - **Cierre de cada vela:** la apertura de la siguiente.
  - **Orden:** las dos series se procesan por cierre; en el mismo instante, primero M1 y después M5.

## Exportación (`InpExportConfirmation = true`)

Activa también las exportaciones de estructura, CHOCH, Displacement y FVG. Prefijo `v<versión>_<tester|live>_<símbolo>`:

| Archivo | Contenido |
|---|---|
| `_cf_m1_bars.csv` / `_cf_m5_bars.csv` | Velas procesadas (`primed` en M5) |
| `_mitigations.csv` | `id`, FVG (timeframe, dirección, vela 3, `confirmedAt`, zona en puntos, Displacement, CHOCH, ordinal), vela M1, OHLC, penetración (puntos y %), punto medio, borde lejano, cierre dentro, invalidada en la misma vela, antigüedad (segundos, velas M1, periodos), `in_warmup` |
| `_invalidations.csv` | `mitigation_id`, FVG, `confirmedAt` de la mitigación, vela M1, Close, misma vela, antigüedad, `in_warmup` |
| `_engulfings.csv` | Dirección, P, A, `confirmedAt`, cuerpos, `in_warmup` |
| `_engulf_links.csv` | Engulfing, `mitigation_id`, FVG, `confirmedAt` de la mitigación, ordinal, velas M5 desde la mitigación, dentro de A, CHOCH contrario, FVG nuevo, toca la zona, `in_warmup` |
| `_cf_meta.csv` | Resumen: inicio, velas, FVG registrados, eventos, anomalías, alertas de datos, reinicios de fuentes |

```
python -I Python/validation/confirmation_oracle.py "%APPDATA%\MetaQuotes\Terminal\Common\Files\SmartMoneyEA"
```

El oráculo:
- recalcula los FVG y CHOCH de cada timeframe desde OHLC;
- busca el primer toque y el primer cierre más allá con árboles de segmentos sobre la serie M1, y las ventanas con búsqueda binaria sobre los Engulfings;
- compara los cuatro tipos de evento campo a campo;
- comprueba el OHLC de la vela que mitiga, el porcentaje, que no haya look-ahead (la vela abre desde el FVG), que no haya duplicados, que invalidaciones y confirmaciones queden dentro de su ventana, que los ordinales sean consecutivos, y el resumen.

## Tests (`TestConfirmationRules`)

- **Especificación (28).** Cada caso pasa por los motores reales en el orden del feed. Se comparan los esperados escritos a mano y una **referencia de fuerza bruta** (búsquedas directas por caso). Los esperados de la ventana completa y de la confirmación múltiple se contrastaron con `confirmation_oracle.py --case`.
- **Robustez (10).**
  - FVG repetido, tardío o de otro timeframe.
  - CHOCH o FVG tardíos.
  - R2 en M1/M5 y cebado tardío.
  - Propiedad motores = referencia en 25 series aleatorias, con huecos de datos y una comprobación de cobertura de todos los datos.
  - Anti-lookahead: el resultado hasta `t` es prefijo del completo.
  - Inmutabilidad.
  - Normalización a puntos.
  - Reset.
  - 60 000 mitigaciones, confirmaciones e invalidaciones sin recorte.
- **Mutación.** 36 de 38 mutaciones detectadas. Las 2 restantes son **equivalentes**: quitar la condición de color de A (ya la implican `O_A ≤ C_P < O_P < C_A`) y `<` frente a `≤ −60 s` en «dentro de A» (con tiempos alineados al minuto coinciden).
