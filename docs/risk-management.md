# Gestión del riesgo

Las reglas vigentes están en [`definitions.md`](definitions.md) §12 (SL en el extremo del Sweep, TP 2R o siguiente
liquidez), §13 (lote por riesgo del 1 % del balance, con redondeo hacia abajo al paso de volumen; §13.3 modo de lote fijo
con tope duro y riesgo real) y §14 (una posición a la vez, señales tardías, estados de ejecución; §14.6 panel y pausa).
En Research la unidad es la R (D-04); los costes (spread, comisión del tester y swap) entran en la R neta y se estresan
según `research/PREREGISTRATION.md` §6.

## Cuentas pequeñas (v0.11.0)

En XAUUSD (Pepperstone) 1 lote pierde 1 USD por punto: con el lote mínimo 0,01, cada operación arriesga
`distancia del SL × 0,01` USD. En B-D el SL fue de 61 a 4 260 puntos (mediana 398), es decir, de 0,61 a 42,60 USD con 0,01.

| Balance | Operaciones de B-D ejecutables al 1 % | Riesgo real con 0,01 (p50 / p95 / máx.) |
|---|---|---|
| 50 | 0 % | 8 % / 36 % / 85 % |
| 100 | 1,8 % | 4 % / 18 % / 43 % |
| 200 | 18 % | 2 % / 9 % / 21 % |
| 500 | 62 % | 0,8 % / 3,6 % / 8,5 % |
| 1 000 | 83 % | 0,4 % / 1,8 % / 4,3 % |
| 10 000 | 100 % | ≤ 0,4 % |

- Con riesgo % el EA **no** sube el lote: por debajo del mínimo la señal queda en `LOT_BELOW_MIN`. Con 50–200 USD casi no opera.
- `LOT_FIXED` permite operar con 0,01 de forma explícita, limitado por `InpMaxRiskPercent` (2 % por defecto, 10 % máx.).
- **Sesgo de selección:** con poco balance solo se ejecutan las señales de SL corto, que no son la distribución validada
  de D/T. Es un dato descriptivo, no un filtro (sería data snooping). El panel lo advierte con balance < 10 000.
- El panel muestra el SL máximo ejecutable con el balance actual y el riesgo real (dinero y %) de cada señal.
