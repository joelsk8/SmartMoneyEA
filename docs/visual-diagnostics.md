# Diagnóstico visual multi-timeframe

Dibuja en el gráfico lo que los motores del EA ya han detectado y explica en un panel por qué hay o no hay entrada. **No es
lógica de trading:** solo lee. Con el diagnóstico activado, desactivado o en cualquier timeframe, las señales y las operaciones son las mismas.
Definición formal: `definitions.md` §14.8.

## Panel (arriba a la derecha)
Siempre resume los 6 timeframes; el del gráfico aparece resaltado.

| Fila | Qué muestra |
|---|---|
| H4 TENDENCIA | Tendencia de la estructura H4 |
| H1 CONTEXTO | Tendencia H1 y si coincide con H4 |
| M30 / M15 LIQUIDEZ | Niveles vigentes por encima (`sup`) y por debajo (`inf`), o el Sweep de la cadena si está en curso |
| M5 ENGULFING, M1 ENTRADA | Estado de ese paso en la cadena mostrada |

Debajo: símbolo, timeframe del gráfico, hora, precio, filtro HTF, último evento (con precio, dirección y hora) y la **cadena**
Liquidez → Sweep → CHOCH → Displacement → FVG → Mitigación → Engulfing → Entrada. `✓` cumplido, `WAIT` pendiente, `✗` fallido. La última línea dice
qué falta o por qué terminó. Se muestra la cadena abierta; si no hay ninguna, la más reciente.

| Estado | Significado |
|---|---|
| ESPERANDO | Todavía no ha ocurrido |
| DETECTADO | El motor lo ha detectado, pero aún no forma parte de una cadena completa |
| CONFIRMADO | Confirmado por su motor y usado en la cadena |
| MITIGADO | El precio volvió a la FVG |
| INVALIDADO | La cadena terminó sin señal, o la FVG o el Sweep dejaron de valer |
| EJECUTADO | Se abrió la orden |
| SOLO SEÑAL | Cadena completa sin orden: `InpEnableTrading=false`, o señal anterior al arranque |
| RECHAZADO | Cadena completa, pero sin orden: HTF, riesgo, SL/TP, margen, pausa… |

## Qué se ve en cada timeframe
| Gráfico | Elementos |
|---|---|
| H4 | Estructura (HH/HL/LH/LL, BOS, último SH/SL), CHOCH, Displacement, FVG y mitigaciones de H4 |
| H1 | Lo mismo de H1, su liquidez y sus Sweeps |
| M30, M15 | Liquidez y Sweeps propios, CHOCH, Displacement, FVG y mitigaciones de ese timeframe. En M15, también las entradas |
| M5 | Engulfing BUY/SELL, lo propio de M5, la cadena en curso (Sweep, CHOCH, FVG M1) y las entradas |
| M1 | Todos los Sweeps, CHOCH, Displacement, FVG, mitigaciones, Engulfing, unión de cada cadena, entradas, SL y TP |

- **Colores:** liquidez superior naranja e inferior azul; Sweep amarillo; alcista verde y bajista rojo; gris = invalidado o rechazado.
- **FVG:** rellena = ACTIVA, contorno = MITIGADA, punteada = INVALIDADA. Lo resaltado pertenece a la cadena del panel.
- La flecha del Sweep es la dirección de entrada que habilita: barrer liquidez inferior es `SWEEP ↑`.
- Al pasar el ratón por un elemento se ve el detalle (hora, precio, setup, motivo).
- Un gráfico de otro timeframe (M2, D1…) muestra lo del más cercano por debajo.

## Cambiar de timeframe
Cambia el timeframe del gráfico con normalidad. El EA sigue en marcha con el mismo estado, posición y exportaciones: solo cambia lo que se
dibuja. El diario lo registra (`el EA continúa sin reiniciarse`). Cambiar de **símbolo** sí reinicia el EA para el símbolo nuevo.

## Inputs
| Input | Por defecto | Efecto |
|---|---|---|
| `InpEnableVisualDiagnostics` | `true` | Todo el diagnóstico |
| `InpShowPanel` | `true` | Los paneles del EA, incluido este |
| `InpShowHTF`, `InpShowLiquidity`, `InpShowSweeps`, `InpShowCHOCH`, `InpShowDisplacement`, `InpShowFVG`, `InpShowMitigation`, `InpShowEngulfing`, `InpShowEntries` | `true` | Cada tipo de dibujo (el panel no cambia) |
| `InpShowOnlyCurrentVisualTF` | `true` | `true`: lo propio del timeframe del gráfico. `false`: todos a la vez |
| `InpVisualTesterTabs` | `true` | Pestañas por timeframe en el Tester visual |
| `InpMaxVisualEvents` | 8 | Eventos recientes por tipo y timeframe |
| `InpMaxVisualLevels` | 3 | Niveles de liquidez por lado y timeframe, los más cercanos al precio |

## En el Strategy Tester
1. Marca **modo visual** e inicia (con el panel de configuración, pulsa APLICAR E INICIAR; ver `strategy-tester.md`).
2. MT5 **no permite cambiar el timeframe** del gráfico del Tester. En su lugar, el EA abre una **pestaña por timeframe** (abajo). La
   pestaña principal tiene los paneles y los textos; las demás, los mismos niveles, zonas y marcas con sus colores, sin textos.
3. Para ver textos y panel en otro timeframe, elige ese timeframe en la configuración del test: el resultado no cambia.
4. Al terminar, el dibujo se queda en el gráfico para revisarlo.

Las pestañas necesitan `Indicators\SmartMoneyEA\SmartMoneyDiag.mq5` compilado (ver `README.md`).
En el Tester no visual y en optimización no se dibuja nada.

## Limitaciones
- Los motores se actualizan con cada tick: al abrir el EA con el mercado cerrado, el panel indica que espera el primer tick.
- Las pestañas hacen más lento el Tester visual a velocidad máxima, porque MT5 envía sus datos vela a vela (3 meses: 10 s sin diagnóstico, 24 s con el
  gráfico en M1 y unos 60 s en otro timeframe). `InpVisualTesterTabs=false` lo evita. El Tester no visual no cambia.
- A velocidad máxima, las pestañas van 1 s real o más por detrás, que pueden ser horas simuladas, y pueden quedar atrasadas
  al terminar. Baja la velocidad para inspeccionarlas. La pestaña principal queda siempre al día al terminar.
- Tras reiniciar el terminal, las señales anteriores al arranque aparecen como históricas, sin SL ni TP: el EA no guarda esos planes.
- Una señal sin orden no tiene cierre real: sus líneas de SL y TP se dibujan durante una hora.
