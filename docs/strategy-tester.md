# Probar SmartMoneyEA en el Strategy Tester

En MT5 solo configuras la prueba (símbolo, M1, período, **depósito** y apalancamiento). El lote, el riesgo, el SL, el TP y la
orden se cambian en el **panel de configuración del EA**, dentro del gráfico. No es Research: los estudios pre-registrados
siguen usando `research/configs/` con los inputs.

## Uso con el panel
1. *Ver → Probador de estrategias* → experto `SmartMoneyEA\SmartMoneyEA.ex5`, **XAUUSD**, **M1**, período, depósito y
   apalancamiento. Marca **modo visual con los gráficos** e inicia.
2. El gráfico aparece con el panel **CONFIGURACIÓN DEL BACKTEST** y el test **en espera**: el tiempo simulado no avanza.
3. Cambia los valores:
   - `−` / `+`, o clic en el campo y escribir con el **teclado numérico que aparece al lado** (otro clic en el campo lo cierra);
   - los botones azules cambian el modo de lote y el modo de TP; **POR DEFECTO** recupera los valores de los inputs.
4. Pulsa **APLICAR E INICIAR**. El indicador pasa a verde (`APLICADO`) y la línea `EN USO` muestra lo que usa el motor.
5. Al terminar, el Diario muestra `RESUMEN DEL BACKTEST` con la configuración, los recuentos y los motivos de rechazo.

**Pruebas rápidas sin gráfico:** la última configuración aplicada queda guardada. Desmarca el modo visual e inicia: se usa la
misma. Para probar otro balance basta con cambiar el depósito.

**Desde un gráfico normal:** con el EA en un gráfico y `InpEnableTrading=false`, el mismo panel (con campos para escribir con el
teclado) deja preparada la configuración del próximo backtest.

El panel usa el valor por defecto de `InpConfigSource` (`CONFIG_PANEL`). Si antes cargaste un preset de inputs, carga
`SmartMoneyEA_Tester_Panel.set` para volver al panel.

**Ver la estrategia por timeframes:** en modo visual, el EA abre una pestaña por timeframe y un panel de diagnóstico (arriba a la derecha).
Ver [`visual-diagnostics.md`](visual-diagnostics.md).

## Controles
| Grupo | Controles |
|---|---|
| Lote y riesgo | Modo de lote (riesgo % / lote fijo), Riesgo % (0 < x ≤ 100), Lote fijo, Riesgo máximo % (0 < x ≤ 10, solo lote fijo) |
| Stop Loss y Take Profit | SL buffer, SL máximo (0 = sin máximo), Modo de TP (RR fijo / siguiente liquidez), RR fijo, RR mínimo del TP por liquidez |
| Orden | Desviación máxima (puntos), Retraso máximo de la señal (segundos) |

- Los campos apagados no intervienen con el modo elegido.
- Un valor no válido no se aplica: el campo queda en rojo, se indica el motivo y el motor sigue con los valores anteriores.
- El panel **no** contiene HTF, liquidez, swings, Displacement, CHOCH, FVG, Engulfing, ATR ni timeframes. *Siguiente liquidez* solo
  elige dónde va el TP; no cambia qué señales se detectan.
- Se puede volver a aplicar durante la prueba: vale para las señales siguientes, nunca para la posición abierta. El resumen
  avisa de que el resultado mezcla configuraciones.

En XAUUSD de Pepperstone, 100 puntos = 1 USD de precio y 0,01 lotes pierden 0,01 USD por punto.

## Cuentas pequeñas
- **El riesgo nunca se aumenta para forzar una operación.** Si el lote mínimo arriesga más que el riesgo %, la señal queda en
  `LOT_BELOW_MIN`; con lote fijo por encima del riesgo máximo, en `RISK_ABOVE_MAX`.
- El motivo de la última señal bloqueada se ve en el panel de estado (abajo a la izquierda) y cada una deja una línea `[LOTE]` en
  el Diario con el importe, el % real y el límite. El resumen da el total y el rango.
- `NO_MARGIN` indica que el margen libre no alcanza: depende del apalancamiento elegido.
- El riesgo % no tiene el techo del 10 %: un valor alto puede vaciar la cuenta.
- Con poco balance solo se operan las señales de SL corto, un subconjunto no validado (`risk-management.md`).

## Con los inputs de MT5 (alternativa)
`InpConfigSource=CONFIG_INPUTS` ignora el panel y usa los inputs, como hasta v0.11.1. Así funcionan
`SmartMoneyEA_Tester_RiskPercent.set` y `SmartMoneyEA_Tester_FixedLot.set` (*Parámetros de entrada* → clic derecho → *Cargar*). Con esta opción
hace falta `InpEnableTrading=true` para operar. Los parámetros de la estrategia (HTF, liquidez, swings, Displacement) siguen siendo inputs.
La **optimización** usa siempre los inputs. El depósito no se puede optimizar, y elegir los mejores valores de una optimización
no los valida: es sobreajuste.

Los presets están en `MQL5/Presets/`; `python Python/backtesting/make_tester_presets.py --install` los regenera desde los inputs del EA y los
copia a la carpeta del Tester (`MQL5\Profiles\Tester`).

## Detalles técnicos
- MT5 no permite cambiar inputs durante un backtest. El panel no los toca: pasa la configuración directamente al motor de entrada
  y la guarda en `Common\Files\SmartMoneyEA\panel\tester_<símbolo>.cfg`, que también leen los agentes locales del Tester.
- MT5 descarta lo que se escribe en un campo de texto dentro del Tester visual; de ahí el teclado en pantalla.
- Mientras el test espera, un núcleo del procesador está ocupado: en el Tester no hay una pausa real disponible para el EA.
