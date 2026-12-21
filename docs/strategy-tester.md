# Probar SmartMoneyEA en el Strategy Tester

Guía para cambiar balance, riesgo y parámetros sin tocar código. No es Research: los estudios pre-registrados siguen usando
`research/configs/` y sus resultados no se mezclan con estas pruebas.

## Pasos
1. MT5 → *Ver → Probador de estrategias* → pestaña **Configuración**: experto `SmartMoneyEA\SmartMoneyEA.ex5`, **XAUUSD**, **M1**.
2. **Depósito** = balance inicial (50, 100, 200, 500, 1000…) y **Apalancamiento**. Son ajustes del Tester, no del EA: el EA lee el
   balance de la cuenta en cada señal.
3. Pestaña **Parámetros de entrada** → clic derecho → *Cargar* → `SmartMoneyEA_Tester_RiskPercent.set` (riesgo %) o
   `SmartMoneyEA_Tester_FixedLot.set` (lote fijo). Llevan `InpEnableTrading=true`; el valor por defecto del EA es `false` y con él
   el backtest solo registra señales.
4. Cambia los valores e inicia. Al final del **Diario** del Tester aparece `RESUMEN DEL BACKTEST`.

El Tester recuerda los últimos valores usados: recarga el preset para volver a los valores por defecto.
Los presets están en `MQL5/Presets/`; `python Python/backtesting/make_tester_presets.py --install` los regenera desde los inputs
del EA y los copia a la carpeta del Tester (`MQL5\Profiles\Tester`).

## Qué se puede cambiar
| Grupo | Inputs |
|---|---|
| Riesgo y lote | `InpLotMode`, `InpRiskPercent` (0 < x ≤ 100), `InpFixedLot`, `InpMaxRiskPercent` (0 < x ≤ 10, solo lote fijo) |
| SL / TP | `InpSlBufferPoints`, `InpMaxSlPoints` (0 = sin máximo), `InpTpMode`, `InpTpRR`, `InpLiqMinRR` |
| Contexto | `InpHtfMode`: H4 y H1, solo H4, solo H1 o sin filtro |
| Liquidez | `InpLiqK_*`, `InpLiqHorizon*` (H1, M30, M15) |
| Estructura y Displacement | `InpSwingStrength*`, `InpDispK_*` (H4 a M1) |
| Ejecución | `InpMaxDeviationPoints`, `InpSignalMaxDelaySec`, `InpMagic` |

En XAUUSD de Pepperstone, 100 puntos = 1 USD de precio y 0,01 lotes pierden 0,01 USD por punto.

**Fijo a propósito** (son reglas de `definitions.md`, no ajustes): ATR(14), los timeframes de cada fase, el Engulfing M5 de ordinal 1,
una sola posición a la vez y el techo del 10 % para el lote fijo.

## Cuentas pequeñas
- **El riesgo nunca se aumenta para forzar una operación.** Si el lote mínimo arriesga más que `InpRiskPercent`, la señal queda en
  `LOT_BELOW_MIN`; con lote fijo por encima de `InpMaxRiskPercent`, en `RISK_ABOVE_MAX`.
- Cada una deja una línea `[LOTE]` en el Diario con el importe, el % real y el límite. El resumen da el total y el rango.
- `NO_MARGIN` indica que el margen libre no alcanza: depende del apalancamiento elegido.
- `InpRiskPercent` admite valores altos para probar, pero no tiene el techo del 10 %: un riesgo grande puede vaciar la cuenta.
- Con poco balance solo se operan las señales de SL corto, un subconjunto no validado (`risk-management.md`).

## Optimización
Los presets traen rangos sugeridos, desactivados. Marca la casilla del parámetro (por ejemplo `InpRiskPercent`) y elige
*Optimización*. El depósito no se puede optimizar: hay que repetir la prueba con cada balance. El resumen y las líneas `[LOTE]` solo
salen en pruebas individuales. Elegir los mejores valores de una optimización no los valida: es sobreajuste.
