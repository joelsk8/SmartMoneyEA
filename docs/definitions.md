# Definiciones — SmartMoneyEA

Fuente de verdad de cada regla. El código debe implementar exactamente lo escrito aquí.
Toda definición nueva o modificada se registra en `changelog.md` con su versión.

## 1. Swing High / Swing Low (v0.1.0)

**Parámetro:** `N = SwingStrength` (entero ≥ 1, uno por timeframe). **Experimental**: el valor 2 es solo el valor inicial y no es definitivo.

Sobre las velas **cerradas** de un timeframe, con `i` como índice de la vela candidata:

- **Swing High** en `i` ⇔ `High[i] > High[i-k]` **y** `High[i] > High[i+k]` para todo `k = 1..N`
- **Swing Low** en `i` ⇔ `Low[i] < Low[i-k]` **y** `Low[i] < Low[i+k]` para todo `k = 1..N`

| Decisión | Valor | Origen |
|---|---|---|
| Precio | Mechas (High / Low) | Usuario, 2026-12-01 |
| Empates | **Estricto** a ambos lados: cualquier igualdad invalida el swing | Usuario, 2026-12-01 |
| Simetría | N velas a la izquierda = N velas a la derecha | Usuario, 2026-12-01 |
| SwingStrength | Un input independiente por timeframe | Usuario, 2026-12-01 |
| Confirmación | El swing solo existe cuando cerraron sus N velas derechas (sin repintado) | Técnica (reproducibilidad) |
| `confirmedAt` | Instante de cierre de la N-ésima vela derecha (= apertura de la siguiente) | Técnica (evitar lookahead) |
| Outside bar | Una vela puede ser swing high y swing low a la vez; se registran ambos | Técnica (sin filtro) |
| Alternancia | **No** se filtra en los swings brutos (pueden existir dos swing highs seguidos). La alternancia se aplica en la secuencia estructural (§2.1) | Usuario, 2026-12-02 |

**Consecuencia del modo estricto:** en equal highs / equal lows ninguna de las velas es swing. Detectar esos niveles le corresponde a Liquidity (Fase 3), no a MarketStructure.

**Regla para módulos consumidores:** un swing solo puede usarse en una decisión tomada en un instante `t ≥ confirmedAt`.

## 2. Estructura de mercado: HH / HL / LH / LL y BOS (aprobado 2026-12-02, implementado en v0.2.0)

Se aplica a cada timeframe por separado, sobre los swings confirmados de la §1 (swings brutos).
Todas las decisiones de esta sección son del usuario (2026-12-02), salvo las marcadas como *Técnica*.

### 2.1 Secuencia estructural (alternancia)

La secuencia estructural **siempre alterna**: … SH → SL → SH → SL …

Cuando llega un swing bruto nuevo:

| Situación | Acción |
|---|---|
| La secuencia está vacía | Se añade |
| El último swing de la secuencia es del tipo **opuesto** | Se añade |
| El último es SH y llega un SH | Si el nuevo es **estrictamente más alto** (`>`), **reemplaza** al vigente; si es más bajo **o igual**, se ignora |
| El último es SL y llega un SL | Si el nuevo es **estrictamente más bajo** (`<`), **reemplaza** al vigente; si es más alto **o igual**, se ignora |

En caso de empate en el reemplazo se conserva el **primero**.

### 2.2 Clasificación HH / HL / LH / LL

`SH_prev` y `SL_prev` son el swing estructural **anterior del mismo tipo** en la secuencia (el que quedó antes del último swing opuesto).

| Swing | Condición | Etiqueta |
|---|---|---|
| SH | `SH > SH_prev` | **HH** |
| SH | `SH ≤ SH_prev` | **LH** (igualar no es romper) |
| SL | `SL < SL_prev` | **LL** |
| SL | `SL ≥ SL_prev` | **HL** (igualar no es perforar) |

- El primer SH y el primer SL de la secuencia no tienen anterior: etiqueta `NONE`.
- Si un swing vigente se reemplaza (§2.1), el nuevo se clasifica frente al **mismo** `SH_prev` / `SL_prev`.
- No existen etiquetas EH / EL.

Ejemplo:

| Secuencia | SL0 | SH1 | SL2 | SH3 | SL4 |
|---|---|---|---|---|---|
| Precio | 2600 | 2650 | 2620 | 2670 | 2630 |
| Etiqueta | NONE | NONE | HL | HH | HL |

### 2.3 Rupturas, BOS y tendencia

**Tendencia** de cada timeframe: `UP`, `DOWN` o `UNDEFINED`. Empieza en `UNDEFINED` y después es la **dirección de la última ruptura**, sea cual sea su tipo.

**Niveles:**
- Nivel alcista = el **último SH estructural** (el SH vigente más reciente de la secuencia, sea HH o LH).
- Nivel bajista = el **último SL estructural** (sea HL o LL).

**Ruptura:** una vela **cerrada** del mismo timeframe con:
- `Close > nivel alcista` (estricto) → ruptura alcista;
- `Close < nivel bajista` (estricto) → ruptura bajista.

Una mecha que supera el nivel sin cerrar más allá, o un cierre exactamente igual al nivel, **no** es ruptura.

**Tipo de ruptura** según la tendencia previa:

| Ruptura | Tendencia previa | Evento | Tendencia después |
|---|---|---|---|
| Alcista | UP | **BOS↑** | UP |
| Alcista | DOWN | **Ruptura contraria↑** | UP |
| Alcista | UNDEFINED | **Ruptura inicial↑** | UP |
| Bajista | DOWN | **BOS↓** | DOWN |
| Bajista | UP | **Ruptura contraria↓** | DOWN |
| Bajista | UNDEFINED | **Ruptura inicial↓** | DOWN |

- Un BOS **exige** que la tendencia previa ya vaya en su dirección.
- La ruptura contraria **invierte** la tendencia. Cada ruptura contraria es un CHOCH (§5, C1). Esta regla no cambia por ello.

**Consumo de niveles:** cada SH o SL estructural genera **como mucho una ruptura**. Después de romperse, los cierres posteriores más allá de ese mismo nivel no generan eventos. La siguiente ruptura en esa dirección necesita un swing estructural **posterior que todavía no esté roto**. Puede ser uno que reemplace al anterior (§2.1); no se exige retroceso entre dos BOS de la misma dirección.

**Doble ruptura en el mismo cierre (definido 2026-12-02).** Si una misma vela cerrada cumple a la vez `Close > último SH estructural` y `Close < último SL estructural` (solo posible si el último SL está por encima del último SH):

1. Se evalúa **primero** la ruptura del último SH.
2. Se aplica completa la lógica de esa ruptura: tipo de evento según la tendencia previa, consumo del nivel y nueva tendencia.
3. **Después** se evalúa la ruptura del último SL con el **estado resultante**, es decir, con la tendencia tras la ruptura del SH.
4. Es un orden estructural determinista **SH → SL**. No se infiere ningún orden intrabar, porque con OHLC no se puede conocer.
5. Ambos eventos tienen la misma vela y el mismo `confirmedAt`. Los niveles son los conocidos antes del cierre (R4), porque entre las dos evaluaciones no se incorpora ningún swing.

Ejemplos con la secuencia `… SH = 2650 → SL = 2660` y una vela que cierra en 2655:

| Tendencia previa | 1.º (SH 2650) | 2.º (SL 2660) | Tendencia final |
|---|---|---|---|
| UNDEFINED | Ruptura inicial↑ (fin del calentamiento) | Ruptura contraria↓ | DOWN |
| UP | BOS↑ | Ruptura contraria↓ | DOWN |
| DOWN | Ruptura contraria↑ | Ruptura contraria↓ | DOWN |

**Confirmación:** una ruptura (BOS, contraria o inicial) queda confirmada **al cierre de la vela que rompe**, sin condiciones adicionales. Su `confirmedAt` es la apertura de la vela siguiente.

### 2.4 Sin información futura ni repainting (R1–R5)

- **R1.** Un swing entra en la secuencia estructural solo en su `confirmedAt` (§1).
- **R2.** Las rupturas se evalúan solo con velas cerradas; el evento se confirma en la apertura de la vela siguiente.
- **R3.** Los eventos emitidos **nunca se reescriben**. Un reemplazo de swing (§2.1) se registra como un evento nuevo con su propia hora; el swing reemplazado y su etiqueta quedan en el historial.
- **R4.** Orden de procesamiento en cada cierre de vela: **(1)** se evalúan las rupturas contra los niveles conocidos **antes** de ese cierre, primero la del SH y después la del SL (§2.3, doble ruptura); **(2)** después se incorporan a la secuencia los swings confirmados en ese mismo cierre.
- **R5.** Un módulo que se ejecuta en un timeframe menor (p. ej., M1) solo ve el estado de un timeframe mayor (p. ej., H4/H1) hasta la **última vela cerrada** de ese timeframe mayor.

Ejemplo de R4. SH vigente = 2650. Al cerrar la vela k, esa vela cierra en 2655 y además se confirma un SH nuevo = 2660 que reemplaza a 2650.
Primero se evalúa la ruptura: 2655 > 2650 genera la ruptura alcista sobre 2650. Después se incorpora el reemplazo, y el nuevo nivel alcista es 2660, que todavía no está roto.

### 2.5 Período de calentamiento (*Técnica*, no cambia ninguna regla)

La estructura empieza en `UNDEFINED`, y su historia depende de dónde empieza el escaneo (`InpSwingLookbackBars` y la fecha de inicio del backtest). Por eso, dos backtests con distinto inicio pueden tener una tendencia distinta durante sus primeras velas, aunque cada uno sea reproducible.

- Se **registra**, para cada timeframe, la vela (hora) en la que la tendencia sale de `UNDEFINED`, es decir, la de la primera ruptura inicial.
- Este registro **no cambia** ninguna regla de las secciones 2.1–2.4.
- El dato quedará disponible en los resultados exportados para que el análisis en Python pueda **excluir el período de calentamiento**.

### 2.6 Una misma vela confirma SH y SL (definido 2026-12-02)

Una misma vela puede confirmarse a la vez como Swing High y Swing Low (outside bar, §1).

No se intenta determinar cuál ocurrió primero dentro de la vela: con datos OHLC no conocemos el orden intrabar.

Para mantener la secuencia estructural estrictamente alternada:

- Si el último swing estructural es `SL`, el siguiente tipo esperado es `SH`. Si la misma vela confirma `SH + SL`, se incorpora **únicamente el `SH`**.
- Si el último swing estructural es `SH`, el siguiente tipo esperado es `SL`. Si la misma vela confirma `SH + SL`, se incorpora **únicamente el `SL`**.
- El swing del tipo que no corresponde al siguiente paso de la secuencia **no entra** en la estructura.
- La secuencia estructural sigue siendo siempre `SH → SL → SH → SL …`
- No se inventa ningún orden intrabar: el resultado no depende del orden en que se reciban los dos swings.
- La regla respeta R1–R5 y no introduce información futura ni repainting. En particular, por R4, las rupturas de ese cierre se evalúan antes contra los niveles previos.

Ejemplo: `SH1 → SL1` y después una vela que confirma `SH2 + SL2`. Resultado estructural: `SH1 → SL1 → SH2`. El `SL2` simultáneo no se incorpora.

**Estructura vacía.** Si la estructura está completamente vacía y una misma vela confirma `SH + SL`:

- Se incorporan **ambos** swings, en el orden estructural determinista **`SH → SL`**.
- Este orden **no** afirma que el precio formara primero el SH dentro de la vela. Solo fija un orden reproducible, porque con OHLC el orden intrabar no se puede conocer.
- El resultado no depende del orden en que se reciban los dos swings.
- Después de incorporarlos, la estructura queda `SH → SL` y el **siguiente tipo esperado es `SH`**.
- Ambos swings quedan sin etiqueta (`NONE`), porque no tienen anterior del mismo tipo (§2.2).
- La regla es compatible con R1–R5 y no introduce información futura ni repainting.

Con esto, la §2.6 queda cerrada: cubre la estructura vacía y la estructura con un último swing SH o SL.

## 3. Liquidity: formación de unidades de liquidez (aprobado 2026-12-02, implementado en v0.3.0)

Se aplica a cada timeframe por separado: **H1, M30 y M15**. Todas las decisiones de esta sección son del usuario (2026-12-02), salvo las marcadas como *Técnica*.
Esta sección define **solo la formación**. El ciclo de vida (toma, invalidación, caducidad) **no está definido**. El Sweep se define en la §4 (v0.4.0) y no modifica esta sección.

### 3.0 Lado de la liquidez y alcance (Decisión 1)

| Unidad | Lado |
|---|---|
| `SWING_HIGH` | buy-side liquidity |
| `SWING_LOW` | sell-side liquidity |
| `EQH` | buy-side liquidity |
| `EQL` | sell-side liquidity |

- **Fuente:** swings confirmados de H1, M30 y M15.
- **Fuera de v0.3.0:** session highs/lows, PDH/PDL, PWH/PWL, consolidation ranges y trendline liquidity.
- **Internal/external liquidity:** queda para una futura extensión.

### 3.1 Fuente y unidades (Decisión 2)

- La fuente son los **swings brutos** de la §1 (`CMarketStructure`), no la secuencia estructural de la §2. No dependen de reemplazos estructurales. **No se modifican** las Fases 1 y 2.
- Cada swing bruto confirmado genera, en su `confirmedAt`, una unidad **`SWING_HIGH`** o **`SWING_LOW`**.
- **EQH** (grupo de Swing Highs) y **EQL** (grupo de Swing Lows) se construyen también a partir de swings brutos.
- El ruido se tratará después, con el ciclo de vida y el análisis estadístico.

### 3.2 Tolerancia (Decisiones 3 y 7)

`tol = k_TF × ATR(14)` del **mismo timeframe** del swing.

| Elemento | Valor |
|---|---|
| `k_TF` | Un input independiente para H1, M30 y M15. Valor inicial **0,10, experimental** |
| `TR` | `max(High − Low, |High − Close_prev|, |Low − Close_prev|)` |
| `ATR(14)` | **Media aritmética simple** de los 14 últimos TR (definición del `iATR` nativo de MT5) |
| Vela de referencia | La última vela cerrada en `confirmedAt(S)`, que es la N-ésima vela derecha del swing S. Nunca la vela 0 ni información posterior |
| Sin datos | Si no existen las **15 velas cerradas** necesarias, S no se evalúa contra candidatos y queda suelto |

Se guarda el ATR y la `tol` usados en cada evento.

### 3.3 Grupo válido y nivel intacto (Decisión 3)

Un swing S entra en un grupo, o forma uno con un swing suelto, si se cumplen las dos condiciones:

1. **Rango total:** `max(grupo resultante) − min(grupo resultante) ≤ tol` (inclusivo). Se compara contra **todo** el grupo, así que no hay cadenas con deriva.
2. **Nivel intacto:** ninguna vela cerrada situada **estrictamente entre** la vela del último miembro del grupo (o del swing suelto) y la vela de S tiene `High > max(grupo resultante)` (EQH) o `Low < min(grupo resultante)` (EQL). **Igualar el extremo no excluye.**

- La condición se evalúa **solo** en `confirmedAt(S)`, con velas ya cerradas.
- Si no se cumple, S no entra en ese grupo. El grupo histórico no se modifica y S puede formar un pool posterior.
- Esta condición **no** significa que el pool haya sido tomado, invalidado ni barrido.

**Precio representativo:** EQH = **máximo** de sus miembros; EQL = **mínimo**. También se guardan la zona `[min, max]`, los miembros, el ATR y la `tol`.

**Nacimiento:** un pool nace en el `confirmedAt` del **segundo** swing. Cada ampliación genera un evento nuevo e inmutable `POOL_EXTENDED`; ningún evento anterior se reescribe.

### 3.4 Asignación (Decisión 4)

- Cada swing bruto pertenece **como máximo a un pool**.
- En `confirmedAt(S)` se calculan los candidatos elegibles del **mismo tipo y timeframe** (§3.3 y §3.6):
  1. Si hay **pools** elegibles, S entra en el **más reciente** según el `confirmedAt` de su último miembro.
  2. Si no hay pools elegibles pero sí **swings sueltos** elegibles, S forma un pool nuevo con el **más reciente**.
  3. Si no hay candidatos, S queda suelto y disponible para pools futuros.
- **No hay fusiones** de pools. Una asignación **nunca se revisa** ni se cambia.

### 3.5 Relación swing ↔ pool (Decisión 5)

1. El registro `SWING_HIGH`/`SWING_LOW` de cada swing es inmutable y nunca se elimina.
2. Mientras un swing está suelto, él mismo es una unidad de liquidez.
3. Cuando entra en un pool, desde el `confirmedAt` de ese evento su unidad de liquidez pasa a ser el pool. El evento del pool lista sus miembros; no se emiten eventos por cada miembro.
4. En cada instante, un swing pertenece a una sola unidad: individual o pool, nunca ambas.
5. Un swing que forma o amplía un pool en su propio `confirmedAt` tiene un periodo individual **vacío**.
6. La pertenencia es **permanente**. Una ampliación no modifica los swings anteriores.
7. No se define si una unidad fue tomada, invalidada o barrida (lifecycle y Sweep). No hay reglas retroactivas.

### 3.6 Horizonte de candidatos (Decisión 6)

- Un swing suelto o un pool es candidato para S solo si el número de velas cerradas del timeframe **estrictamente entre** la vela de su último miembro (o la del swing suelto) y la vela de S es **≤ `H_TF`**.
- `H_TF` es un input independiente para H1, M30 y M15. Valor inicial **experimental: 500 velas**.
- Se mide en `confirmedAt(S)`, solo con velas cerradas.
- El horizonte **solo** limita la formación y la ampliación. **No** elimina ni hace caducar unidades existentes.
- Cada evento de pool guarda la **edad en velas** entre el swing nuevo y el miembro anterior.
- El almacenamiento debe cubrir como mínimo todo `H_TF`: ningún buffer puede imponer otro límite.

### 3.7 Detalles técnicos (*Técnica*, no cambian ninguna regla)

- **Índice de vela:** posición en la serie de velas cerradas del timeframe en el historial del broker. Los huecos (fines de semana, festivos) no son velas. "Velas entre A y B" = `índice(B) − índice(A) − 1`.
- **Normalización (Decisión 7):** los precios y los TR se normalizan a los dígitos del símbolo. El rango se compara como `NormalizeDouble(max − min) ≤ tol` con un margen de 10⁻⁶ puntos que solo absorbe error de coma flotante. "Mayor que" entre precios significa una diferencia de más de medio punto.
- **Orden dentro de un cierre:** un cierre confirma como mucho un SH y un SL por timeframe. Si confirma ambos (outside bar, §1), se procesan en el orden determinista SH → SL. Son de tipo distinto y no interactúan. Por cada swing se emite primero su `SWING_*` y después, si procede, `POOL_FORMED` o `POOL_EXTENDED`.
- **Calentamiento:** hasta que se han procesado `H_TF + 2N + 2` velas del timeframe desde el inicio del escaneo, un swing puede tener candidatos que no se pudieron detectar (faltan sus N velas izquierdas o el horizonte completo). Se registra el cierre en que termina el calentamiento para que Python pueda excluir lo anterior. Las 15 velas del ATR quedan dentro de este periodo.
- **Reproducibilidad:** con las velas OHLC y los parámetros (`N`, `k_TF`, `H_TF`, dígitos) se reproducen exactamente todos los eventos.

## 4. Sweep (aprobado 2026-12-03, implementado en v0.4.0)

Se aplica a cada timeframe por separado (**H1, M30 y M15**) sobre las unidades de liquidez de la §3, sin modificarla. Las decisiones S1–S5 son del usuario (2026-12-03). Lo marcado como *Derivada* o *Técnica* se deduce de reglas ya aprobadas y no es una regla nueva.
Esta sección define **solo el Sweep**. Ciclo de vida, entradas y gestión de riesgo **no están definidos**. El CHOCH está en la §5 y no depende del Sweep.

**Lado y nivel** (§3.0, §3.3): las unidades buy-side son `SWING_HIGH` y `EQH`; las sell-side, `SWING_LOW` y `EQL`. El nivel de un swing es su precio; el de un EQH, el máximo de sus miembros; el de un EQL, el mínimo. La zona `[min, max]` se guarda como dato.

### 4.1 Condición de precio (S1)

Sobre una vela **cerrada**:

| Lado | Sweep ⇔ |
|---|---|
| Buy-side | `High > nivel` **y** `Close ≤ nivel` |
| Sell-side | `Low < nivel` **y** `Close ≥ nivel` |

- `High = nivel` (o `Low = nivel`) **no** es Sweep: igualar no es superar.
- `Close = nivel` **sí** cuenta como cierre dentro y puede confirmar el Sweep.
- El Sweep queda confirmado al cierre de la vela; su `confirmedAt` es la apertura de la vela siguiente.
- Datos del evento: la **penetración** (`High − nivel` en buy-side, `nivel − Low` en sell-side) y el **ATR(14)** disponible en esa vela. El ATR es **solo informativo**: no es un filtro.
- No hay ventana de X velas ni penetración mínima. Esas variantes podrán estudiarse estadísticamente más adelante sin cambiar esta definición.

### 4.2 Timeframe (S2)

- Una unidad de H1 solo puede barrerla una vela cerrada de **H1**; una de M30, una de **M30**; una de M15, una de **M15**.
- No se mezclan timeframes para definir el Sweep.
- Un timeframe menor solo ve el Sweep de uno mayor desde su `confirmedAt` (R5).

### 4.3 Orden en cada cierre (S3)

En el cierre de cada vela k:

1. El Sweep se evalúa **primero**, contra las unidades y niveles vigentes **antes** de ese cierre.
2. **Después** se incorporan los eventos de Liquidity confirmados en ese cierre: `SWING_*`, `POOL_FORMED` y `POOL_EXTENDED`.
3. Esos cambios solo están disponibles para las velas siguientes: una unidad es elegible desde la vela que abre en su `confirmedAt`.
4. Una vela nunca se evalúa contra un nivel creado o modificado con información confirmada en su propio cierre.
5. Cada Sweep conserva la versión exacta de la unidad contra la que se evaluó: nivel, zona, miembros, `tol` y ATR de esa versión.

Es el mismo principio que la R4.

*Nota (Derivada, verificada al implementar):* por la §1, la vela que confirma un swing es su N-ésima vela derecha, así que su High es menor que el del swing (en sell-side, su Low es mayor). Por la §3.3, si un pool sube su nivel, la vela del swing nuevo ya superó el nivel anterior. Esa vela es anterior y por tanto ya produjo el primer cruce de la versión anterior. En consecuencia, la vela del cierre k nunca puede cruzar una unidad creada o modificada en ese mismo cierre. El conflicto de orden que motivó S3 no llega a darse con datos OHLC, y el ejemplo numérico de la sesión de decisión no es realizable. La regla S3 no cambia, y el motor la aplica y la comprueba igualmente.

### 4.4 Primer cruce (S4)

- Desde el `confirmedAt` de la unidad se busca la **primera** vela con `High > nivel` (buy-side) o `Low < nivel` (sell-side). Igualar el nivel no es cruce.
- Si esa vela cumple la §4.1, genera el Sweep. Si cierra más allá del nivel, no genera Sweep.
- Después de ese primer cruce, la unidad **no genera más Sweeps**.
- Esto **no** hace desaparecer la unidad ni define su ciclo de vida: solo limita sus eventos de Sweep.

### 4.5 Versiones de pool (S5)

- Cada `POOL_FORMED` o `POOL_EXTENDED` crea una **versión nueva** de la unidad, con su propio primer cruce (§4.4) contado desde el `confirmedAt` de ese evento.
- Una versión anterior que ya fue cruzada **no se reabre**.
- Si un pool se amplía, la versión nueva puede generar su propio Sweep. Su nivel está intacto por construcción (§3.3): un pool ya cruzado solo puede ampliarse subiendo su nivel (en EQL, bajándolo) más allá del cruce.
- El Sweep siempre referencia la versión concreta (pool y número de versión). El **linaje** (id del pool) se conserva para el análisis, pero no limita la generación de Sweeps.
- Si una versión sin cruzar se amplía, la nueva la sustituye desde ese evento: no hay doble conteo.

### 4.6 Resoluciones derivadas (*Derivada* / *Técnica*, no son reglas nuevas)

| Cuestión | Resolución | Origen |
|---|---|---|
| Swing que pertenece a un pool | No se evalúa por separado: solo se evalúa la unidad vigente, el pool | §3.5 |
| Una vela cruza varias unidades | Cada unidad se evalúa de forma independiente: un Sweep por cada una que cumpla la §4.1 en su primer cruce | S4 |
| Outside bar | Buy-side y sell-side se evalúan de forma independiente; puede haber Sweep en ambos lados | S1, S4 |
| Unidad sin cruzar | No caduca: el horizonte `H_TF` solo limita la formación | §3.6 |
| ATR del evento | ATR(14) del timeframe en la vela del Sweep, con la definición de la §3.2. Sin 15 velas cerradas, el evento lo registra como ausente | S1, §3.2 |
| `tol` del evento | La de la versión barrida, es decir, la del evento de Liquidity que la creó | S3, §3.2 |
| Comparaciones | "Mayor que" entre precios = diferencia de más de medio punto; la penetración se normaliza a los dígitos del símbolo | §3.7 |
| Orden de varios Sweeps en una vela | Buy-side antes que sell-side; dentro de cada lado, por orden de creación de la unidad. Solo fija un orden reproducible | *Técnica*, como la §3.7 |
| Cruce sin Sweep | Se guarda como **estado** de la unidad (cruzada, sin Sweep), para el análisis. No es un evento y no lo consume ningún módulo | *Técnica*, S4 |
| Calentamiento | El de Liquidity (`H_TF + 2N + 2` velas, §3.7). Cada Sweep lleva la bandera `in_warmup` (`confirmedAt` < fin del calentamiento), para que Python lo excluya | §2.5, §3.7 |
| Unidades anteriores al escaneo | Las unidades no caducan, así que una unidad nacida antes del inicio del escaneo puede seguir viva. El escaneo no la ve, y su Sweep **falta**; los Sweeps emitidos son correctos. Solo puede afectar a velas que superen el máximo (o mínimo) de todo lo escaneado hasta ese momento. Python puede identificarlas desde `_bars.csv` | *Técnica*, reproducibilidad |
| Reproducibilidad | Con las velas OHLC y los parámetros (`N`, `k_TF`, `H_TF`, dígitos) se reproducen exactamente todas las unidades, cruces y Sweeps | *Técnica* |

## 5. CHOCH (aprobado 2026-12-04, implementado en v0.5.0)

Se aplica a cada timeframe de la §2 por separado, sobre los eventos que la §2 ya emite, **sin modificarla**. Las decisiones C1 y C2 son del usuario (2026-12-04). Lo marcado como *Derivada* o *Técnica* se deduce de reglas ya aprobadas y no es una regla nueva.
Esta sección define **solo el CHOCH**. Ciclo de vida, entradas y gestión de riesgo **no están definidos**.

### 5.1 Definición (C1)

- **CHOCH = toda ruptura contraria de la §2.3.**
- No requiere Sweep ni ninguna otra condición adicional.
- La **ruptura inicial** desde `UNDEFINED` **no** es CHOCH. El BOS y el reemplazo de swing tampoco.
- El CHOCH reutiliza **exactamente** la vela, el nivel, la dirección y el `confirmedAt` de la ruptura contraria. Se confirma al cierre de la vela que rompe y su `confirmedAt` es la apertura de la vela siguiente (§2.3, R2).
- La tendencia sigue siendo responsabilidad exclusiva de la §2.3. El CHOCH no la modifica ni crea otra noción de tendencia.
- La **doble ruptura** en un mismo cierre se conserva exactamente como la define la §2.3, incluido el caso de **dos rupturas contrarias en el mismo cierre**, que da **dos CHOCH** con la misma vela y el mismo `confirmedAt`, en el orden estructural SH → SL. Con la tabla de la §2.3:

| Tendencia previa | 1.º (SH) | 2.º (SL) | CHOCH |
|---|---|---|---|
| UNDEFINED | Ruptura inicial↑ | Ruptura contraria↓ | 1 (↓) |
| UP | BOS↑ | Ruptura contraria↓ | 1 (↓) |
| DOWN | Ruptura contraria↑ | Ruptura contraria↓ | 2 (↑ y ↓) |

- La secuencia Sweep → CHOCH **no** forma parte de la definición. Si se estudia, será una capa o relación independiente.

### 5.2 Timeframes (C2)

- El CHOCH se evalúa en **todos los timeframes de la §2: H4, H1, M30, M15, M5 y M1**.
- Cada timeframe es independiente: un CHOCH solo puede originarse de una ruptura contraria de **ese mismo** timeframe. No se mezclan timeframes.
- No hay filtro de timeframe ni input configurable. Qué CHOCH usa una estrategia se decidirá en capas posteriores.
- Un timeframe menor solo ve el CHOCH de uno mayor desde su `confirmedAt` (R5).

### 5.3 Datos del evento (*Técnica*)

Se copian de la ruptura contraria solo estos datos: **timeframe**, **dirección** (+1 rompe el último SH, −1 el último SL), **vela** que rompe, **nivel** roto, **swing roto** (vela del swing estructural), su **etiqueta** estructural (HH, HL, LH, LL o NONE, §2.2), **`confirmedAt`** y la bandera de **calentamiento**.

### 5.4 Resoluciones derivadas (*Derivada* / *Técnica*, no son reglas nuevas)

| Tema | Resolución | Base |
|---|---|---|
| Calentamiento | `in_warmup` = `confirmedAt` < fin del calentamiento de la §2.5 de su timeframe (el `confirmedAt` de la ruptura inicial). Mismo criterio que la §4.6. **Por construcción vale siempre 0**: una ruptura contraria exige una tendencia previa, que solo existe tras la ruptura inicial; en la doble ruptura con `UNDEFINED` el CHOCH comparte cierre con la ruptura inicial y tampoco está antes. Se conserva el campo y se exporta el fin del calentamiento para que Python pueda excluir el periodo con el criterio de la §2.5 | §2.5, C1 |
| Orden en un cierre | El de emisión de la §2.3: SH → SL. Varios CHOCH de un cierre comparten vela y `confirmedAt` | §2.3, R4 |
| Nivel con reemplazo en el mismo cierre | El CHOCH lleva el nivel conocido **antes** del cierre, porque la ruptura se evalúa antes de incorporar los swings (R4) | R4 |
| Inmutabilidad | Un CHOCH emitido nunca se reescribe ni se borra | R3 |
| Historial | Sin recorte: se guardan todos los CHOCH desde el inicio del escaneo, en todos los timeframes. El buffer de eventos de la §2 (`InpMaxStoredSwings`) no lo limita | *Técnica* |
| Inicio del escaneo | La §2 empieza en `UNDEFINED` en el inicio del escaneo (§2.5); el CHOCH hereda esa dependencia y no añade otra | §2.5 |
| Reproducibilidad | Con las velas OHLC y `N` se reproducen exactamente todos los eventos de la §2 y todos los CHOCH | *Técnica* |

## 6. Confirmation: Displacement (aprobado 2026-12-04, implementado en v0.6.0)

Se aplica a cada timeframe por separado, sobre las velas cerradas y los CHOCH de la §5, **sin modificarlos**. Las decisiones C1–C5 de esta sección son del usuario (2026-12-04). Lo marcado como *Derivada* o *Técnica* se deduce de reglas ya aprobadas.
Esta sección define **solo el Displacement**. FVG, mitigación, engulfing, entradas y gestión de riesgo **no están definidos**.

### 6.1 Definición (C1)

- Una vela **cerrada** es Displacement ⇔ `|Close − Open| ≥ k × ATR(14)`.
- **ATR(14)** = media simple de las **14 TR anteriores**: la vela evaluada **no** forma parte de su propio ATR. TR con la fórmula de la §3.2 (incluye el hueco con el Close anterior; la primera vela no tiene TR).
- `Close > Open` → alcista; `Close < Open` → bajista; `Close = Open` → **nunca** es Displacement.
- `confirmedAt` = apertura de la vela siguiente.
- `k` > 0, un input por timeframe. Valor inicial **experimental: 1,0**.
- Sin filtros de mechas, ratio cuerpo/rango, varias velas ni z-score.

### 6.2 Timeframes (C2)

- H4, H1, M30, M15, M5 y M1, cada uno por separado, con su propio ATR y su propio `k`. Sin filtro ni input de timeframe.
- Un timeframe menor solo ve el Displacement de uno mayor desde su `confirmedAt` (R5).

### 6.3 Relación con el CHOCH (C3 + C5)

- El Displacement de la vela `t` se **liga** al **CHOCH vigente de su timeframe tras procesar el cierre `t`**, es decir, al último CHOCH emitido hasta `t` inclusive, **solo si es de su misma dirección**. Si no hay CHOCH vigente o la dirección no coincide, queda sin vínculo.
- Por tanto, la propia vela del CHOCH entra en su ventana, y la ventana termina, sin incluirla, en la vela del CHOCH siguiente. En una vela con dos CHOCH (§2.3) el vigente es el último emitido en ese cierre. Sin excepciones.
- El vínculo se fija en el `confirmedAt` del Displacement y **no se reescribe** (R3).

### 6.4 Multiplicidad (C4)

- Se registran **todos** los Displacements, ligados o no.
- Cada Displacement ligado lleva su **ordinal** dentro de la ventana de su CHOCH (1, 2, 3, …) y `barsSinceChoch` (velas desde la del CHOCH; 0 = misma vela).
- Definición estadística: **CHOCH confirmado por Displacement ⇔ existe un Displacement ligado con ordinal 1**. Los ordinales posteriores se conservan.

### 6.5 Resoluciones derivadas y técnicas (no son reglas nuevas)

| Tema | Resolución | Base |
|---|---|---|
| Orden en cada cierre | (1) §2, (2) §5 (CHOCH), (3) Displacement, (4) vínculo con el CHOCH vigente. Todo con el mismo `confirmedAt`; no se infiere orden intrabar | R4, C5 |
| Sin look-ahead | El ATR solo usa velas anteriores; el CHOCH ligado es de la misma vela o anterior. El resultado hasta la vela `t` no depende de velas posteriores | C1, C3 |
| ATR insuficiente | Sin 14 TR anteriores (15 velas cerradas) la vela no se evalúa. Se ceban con las 15 velas del historial anteriores a la primera vela de la estructura, para que esa vela ya sea evaluable | C1 |
| Aritmética | Cuerpo y TR en **puntos enteros** (precio / punto, redondeado). Condición: `cuerpo_pts × 14 ≥ k × ΣTR_pts × (1 − 1e-9)`; la tolerancia relativa solo absorbe el redondeo binario de `k` (p. ej., 1,1 × 14 000 = 15 400,000000000002). Idéntica en MQL5 y Python | *Técnica* |
| ATR = 0 | 14 velas planas: cualquier cuerpo ≥ 1 punto cumple `≥ k × 0`; el Doji sigue sin serlo. `body/ATR` se exporta como 0 | C1 |
| Calentamiento | `in_warmup` = `confirmedAt` < fin del calentamiento de la §2.5 de su timeframe (antes no puede existir ningún CHOCH). Mismo criterio que la §4.6 y la §5.4 | §2.5 |
| Datos del evento | Timeframe, dirección, vela, `confirmedAt`, Open, Close, cuerpo, ATR, `k`, `body/ATR`; CHOCH ligado (vela, dirección, `confirmedAt`), ordinal, `barsSinceChoch` y calentamiento | *Técnica* |
| Historial | Sin recorte en ningún timeframe | *Técnica* |
| Reproducibilidad | Con las velas OHLC, `N`, `k` y los dígitos se reproducen exactamente CHOCH y Displacements | *Técnica* |

## 7. FVG: Fair Value Gap (aprobado 2026-12-04, implementado en v0.7.0)

Se aplica a cada timeframe por separado, sobre las velas cerradas y los Displacements de la §6, **sin modificarlos**. Las decisiones F1–F3 de esta sección son del usuario (2026-12-04). Lo marcado como *Derivada* o *Técnica* se deduce de reglas ya aprobadas; las derivadas también fueron confirmadas por el usuario.
Esta sección define **solo la formación del FVG**. Relleno, invalidación, mitigación, engulfing, entradas y gestión de riesgo **no están definidos**.

### 7.1 Definición (F1)

- Tres velas **cerradas consecutivas** de la serie del timeframe: 1, 2 y 3.
- **FVG alcista** ⇔ `Low₃ > High₁`. Zona: de `High₁` (abajo) a `Low₃` (arriba).
- **FVG bajista** ⇔ `High₃ < Low₁`. Zona: de `High₃` (abajo) a `Low₁` (arriba).
- Por **mechas**, sin condición sobre el color, el cuerpo o el tamaño de la vela 2.
- `confirmedAt` = cierre de la vela 3 (R1).

### 7.2 Tamaño (F2)

- **Sin tamaño mínimo**: basta un hueco de 1 punto. Un hueco de 0 puntos (`Low₃ = High₁` o `High₃ = Low₁`) no es FVG.
- Se registran como **datos** el tamaño en puntos y `tamaño / ATR(14)`. El ATR es el de la vela 2 con la definición de la §6.1 (media de las 14 TR anteriores a la vela 2). No se usa como filtro.

### 7.3 Relación con Displacement y CHOCH (F3)

- Se registran **todos** los FVG.
- Si la vela 2 es un Displacement de la §6 **de la misma dirección** que el FVG, el FVG lo indica y **hereda** su vínculo tal cual: CHOCH (vela, dirección, `confirmedAt`), ordinal y `barsSinceChoch` (contado hasta la vela 2).
- Un Displacement en la vela 1 o en la 3, o uno de dirección contraria en la vela 2, no se asocia.
- Los FVG sin Displacement se conservan para investigación.

### 7.4 Resoluciones derivadas y técnicas (no son reglas nuevas)

| Tema | Resolución | Base |
|---|---|---|
| Timeframes | H4, H1, M30, M15, M5 y M1, cada uno por separado. R5 entre timeframes | *Derivada* (como §5 y §6) |
| Orden en cada cierre | §2 → §5 → §6 → §7, todo con el mismo `confirmedAt` | R4 |
| Sin look-ahead | Solo velas 1–3; el Displacement heredado es de la vela 2 (anterior a la confirmación) | F1, F3 |
| Tríos solapados | Cada trío es un FVG independiente; no se fusionan (fusionar reescribiría eventos) | R3 |
| Huecos de tiempo | Velas consecutivas de la serie, sin lógica de calendario: un hueco de fin de semana puede formar FVG | *Derivada* (como la TR de la §3.2) |
| Velas de cebado | Las 15 velas anteriores a la primera vela entregada (§6.5) solo alimentan el ATR; nunca son vela 1, 2 o 3 | *Técnica* |
| ATR no disponible | Si la vela 2 no tiene 14 TR anteriores, el FVG se registra igual con `atr_valid = 0` y tamaño/ATR = 0 | F2 |
| Aritmética | Puntos enteros (precio / punto, redondeado), como en la §6 | *Técnica* |
| Calentamiento | `in_warmup` = `confirmedAt` < fin del calentamiento de la §2.5 | §2.5 |
| Datos del evento | Timeframe, dirección, velas 1–3, `confirmedAt`, zona (arriba/abajo, en precio y puntos), tamaño, punto medio (informativo), ATR de la vela 2, tamaño/ATR, Displacement de la vela 2 (y su body/ATR), vínculo heredado, calentamiento | *Técnica* |
| Ciclo de vida | El FVG no cambia después de formarse. Relleno, invalidación y mitigación quedan para la fase de mitigación | Usuario |
| Historial | Sin recorte en ningún timeframe | *Técnica* |

## 8. Mitigation (aprobado 2026-12-04, implementado en v0.8.0)

Se aplica a **todos** los FVG de la §7 (los 6 timeframes, con o sin Displacement), **sin modificarlos**. Las decisiones D1–D5 son del usuario (2026-12-04); las derivadas también fueron confirmadas por el usuario.

### 8.1 Mitigación (D1, D3)

- Un FVG queda **mitigado** en la **primera** vela M1 cerrada que toca con su mecha el **borde cercano** de la zona:
  - FVG alcista: `Low ≤ top`;
  - FVG bajista: `High ≥ bottom`.
- El toque exacto cuenta. Una apertura con hueco dentro de la zona o más allá también es un toque (la mecha la alcanza).
- **Una sola mitigación por FVG**; los toques posteriores no generan eventos.
- Datos (no reglas): puntos penetrados desde el borde cercano hasta el extremo de la vela (pueden superar el tamaño), porcentaje de penetración (`100 × penetración / tamaño`, puede superar 100), si llegó al punto medio (`2 × Low ≤ top + bottom` / `2 × High ≥ top + bottom`), si llegó al borde lejano («fill»), si cerró dentro (`bottom ≤ Close ≤ top`) y si la misma vela invalida.

### 8.2 Invalidación (D2)

- Un FVG queda **invalidado** en el **primer cierre M1 más allá del borde lejano**:
  - FVG alcista: `Close < bottom`;
  - FVG bajista: `Close > top`.
- Cerrar exactamente en el borde lejano no invalida.
- Toda invalidación implica un toque, así que siempre ocurre en la vela de la mitigación o después. Si una vela atraviesa la zona, cuenta como mitigación **y** como invalidación (dos eventos en la misma vela).
- El «fill» (la mecha alcanza el borde lejano) es un dato de la mitigación, no un evento.

### 8.3 Velas y tiempo (D4, D5)

- Mitigación e invalidación se miden con **velas M1 cerradas** para los FVG de H4, H1, M30, M15, M5 y M1.
- Solo cuentan las velas M1 que **abren a partir del `confirmedAt` del FVG** (R1, R5): la vela 3 del FVG nunca lo mitiga.
- `confirmedAt` = cierre de la vela M1.
- **Sin caducidad**: un FVG sigue pendiente hasta mitigarse e invalidarse. La antigüedad es dato: segundos desde el `confirmedAt` del FVG, velas M1 evaluadas (incluida la que mitiga) y periodos nominales del timeframe del FVG (`segundos / periodo`, sin descontar el mercado cerrado).

### 8.4 Resoluciones derivadas y técnicas

| Tema | Resolución | Base |
|---|---|---|
| FVG que participan | Todos, de los 6 timeframes, con o sin Displacement | §7.3 |
| FVG solapados | Independientes: cada uno tiene su mitigación y su invalidación | R3 |
| Inmutabilidad | El FVG no cambia; mitigación e invalidación son eventos nuevos que lo referencian | R3 |
| Orden en cada cierre | Structure → CHOCH → Displacement → FVG → Mitigation → Engulfing | R4 |
| Orden de los eventos | Por vela M1; dentro de la misma vela, orden canónico del FVG: `confirmedAt`, timeframe mayor primero, vela 3 | *Técnica* |
| Inicio | Velas M1 desde el `confirmedAt` del primer FVG registrado | *Técnica* |
| Aritmética | Puntos enteros (precio / punto, redondeado) | *Técnica* |
| Calentamiento | `in_warmup` = `confirmedAt` < fin del calentamiento de la §2.5 del timeframe del FVG | §2.5 |
| Historial | Sin recorte | *Técnica* |

## 9. M5 Engulfing (aprobado 2026-12-04, implementado en v0.8.0)

Confirmación de una mitigación (§8) antes de Entry. Las decisiones E1–E4 son del usuario (2026-12-04). Entry, gestión y riesgo **no están definidos**.

### 9.1 Engulfing (E1)

- Dos velas **M5 cerradas consecutivas**: P (anterior) y A (actual). Se comparan **cuerpos** (Open/Close), no High/Low.
- **Alcista**: P bajista (`C_P < O_P`), A alcista (`C_A > O_A`), `O_A ≤ C_P` y `C_A > O_P`.
- **Bajista**: P alcista (`C_P > O_P`), A bajista (`C_A < O_A`), `O_A ≥ C_P` y `C_A < O_P`.
- Igualdad permitida en el lado de la apertura; el cierre tiene que quedar **estrictamente** más allá del Open de P.
- Si P es un Doji, no hay Engulfing.
- `confirmedAt` = cierre de A.
- Todos los Engulfings M5 se registran como **eventos base**, haya o no mitigación.

### 9.2 Ventana y confirmación (E2)

- Un Engulfing **confirma** una mitigación si:
  - su dirección coincide con la del FVG mitigado;
  - `confirmedAt(A) ≥ confirmedAt(mitigación)`, aunque A haya abierto antes del toque;
  - y el FVG no está invalidado. La ventana termina **solo** con la invalidación; si invalidación y Engulfing se confirman en el mismo instante, la invalidación cierra antes la ventana.
- Un mismo Engulfing puede confirmar varias mitigaciones (de distintos FVG o timeframes); cada par es un registro.
- Datos (no reglas): velas M5 cerradas desde la mitigación antes de A (0 = la primera), si la mitigación ocurrió dentro de A (A abrió antes del `confirmedAt` de la mitigación), si hubo un CHOCH contrario del timeframe del FVG y si hubo un FVG nuevo del timeframe del FVG en `(confirmedAt de la mitigación, confirmedAt de A]`.

### 9.3 Multiplicidad (E3)

- Se registran **todos** los Engulfings de la ventana, con **ordinal** 1, 2, 3…
- **Mitigación confirmada ⇔ existe la confirmación con ordinal 1.**

### 9.4 Relación espacial (E4)

- Sin condición espacial: basta con estar en la ventana.
- Dato: si P o A alcanzan la zona (alcista: `min(Low_P, Low_A) ≤ top`; bajista: `max(High_P, High_A) ≥ bottom`).

### 9.5 Resoluciones derivadas y técnicas

| Tema | Resolución | Base |
|---|---|---|
| Sin look-ahead | Solo velas M5 cerradas; la confirmación se emite al cierre de A, nunca antes de la mitigación | R1, E2 |
| Mismo instante | Se procesa primero la vela M1 (Mitigation e invalidación) y después la vela M5 (Engulfing) | R4 |
| Vela de cebado | La vela M5 anterior al inicio solo puede ser P | *Técnica* |
| Velas consecutivas | Consecutivas en la serie M5, sin lógica de calendario | *Derivada* |
| Orden de las confirmaciones | Por Engulfing; dentro del mismo Engulfing, orden canónico del FVG | *Técnica* |
| Calentamiento | Engulfing base: calentamiento de M5. Confirmación: calentamiento del timeframe del FVG | §2.5 |
| Inmutabilidad e historial | Eventos inmutables, sin recorte | R3 |

## 10. Entry: vínculo Sweep → CHOCH M1 (aprobado 2026-12-05, implementado en v0.9.0)

Flujo completo: **Sweep → CHOCH M1 → Displacement → FVG → Mitigation → Engulfing M5 → Entry**. Esta sección cierra el primer eslabón, que la §5.1 había dejado como capa independiente. No modifica ninguna regla de la §1 a la §9.
Las decisiones A1–A7 del usuario (2026-12-05) se aprobaron como se recomendaron; la invalidación del Sweep (A3) se fijó como aquí se describe.

### 10.1 Lado (A1)

- Un Sweep **sell-side** (SWING_LOW / EQL) solo sirve para **BUY**.
- Un Sweep **buy-side** (SWING_HIGH / EQH) solo sirve para **SELL**.
- Sweeps elegibles: los de H1, M30 y M15 (§4.2). CHOCH: el de M1 (§5).

### 10.2 Orden temporal (A2)

- **Extremo del Sweep:** el Low (sell-side) o el High (buy-side) de la vela que barre.
- **Vela M1 del extremo:** la primera vela M1 dentro de la vela del Sweep que alcanza ese extremo. Si ninguna lo alcanza (datos M1 distintos de los del timeframe), la de extremo más profundo; si hay varias, la primera.
- Un CHOCH M1 solo puede vincularse si **su vela es igual o posterior a la vela M1 del extremo**. Puede romper dentro de la vela del Sweep, antes de que el Sweep se confirme.
- El vínculo se establece cuando **ambos** están confirmados (el más tardío de los dos `confirmedAt`). Ninguna decisión usa información posterior a ese instante.

### 10.3 Invalidación del Sweep (A3)

- Un Sweep queda **invalidado** si, después de su vela M1 del extremo, una vela M1 tiene su **mecha más allá del extremo**: `Low < extremo` (sell-side) o `High > extremo` (buy-side).
- Igualar el extremo no invalida (igualar no es superar).
- Se comprueba en cada vela M1 cerrada mientras el Sweep espera su CHOCH, incluidas las velas de la propia vela del Sweep posteriores al extremo.
- Coherencia con la §12: si la mecha supera el extremo, el SL de la operación ya habría saltado.

### 10.4 Varios Sweeps antes de un CHOCH (A4)

- El CHOCH se vincula con **todos** los Sweeps vivos de su lado. Todos quedan consumidos.
- **Sweep de referencia** (base del SL): el de **extremo más profundo** (Low más bajo en BUY, High más alto en SELL). Si empatan, el de timeframe mayor; si siguen empatados, el primero que se vinculó.
- Un Sweep que se confirma después del CHOCH, pero cuyo extremo es anterior a él, también se vincula si el setup sigue abierto, y puede cambiar la referencia.

### 10.5 Consumo (A5–A7)

- Un Sweep lo consume el **primer CHOCH M1 de la dirección correspondiente** con vela igual o posterior a su vela M1 del extremo.
- Si ese CHOCH ya no está abierto (§11.3), el Sweep queda consumido **sin setup**. No pasa al CHOCH siguiente.
- Los CHOCH posteriores de la misma dirección no se vinculan con ese Sweep.
- **CHOCH sin Sweep:** no hay operación. Se cuenta como dato.
- **Sweep sin CHOCH:** caduca por la §10.3. Se registra con su estado final.
- No hay límite de tiempo: la tendencia M1 alterna, así que siempre llega un CHOCH de la dirección o una invalidación.

### 10.6 Resoluciones derivadas y técnicas

| Tema | Resolución | Base |
|---|---|---|
| Disponibilidad del CHOCH M1 | Un Sweep cuyo extremo es anterior al fin del calentamiento de la estructura M1 (§2.5), o cuya vela empieza antes de la primera vela M1 del flujo, no se evalúa (estado `BEFORE_START`): no se puede saber cuál fue su primer CHOCH | §2.5 |
| Orden en un instante | Vela M1 que cierra en ese instante (invalidaciones), después Sweeps (timeframe mayor primero), CHOCH M1, FVG M1, invalidaciones de FVG y, por último, Engulfing M5 | R4, §9.5 |
| Aritmética | Puntos enteros | *Técnica* |
| Inmutabilidad | Sweeps vinculados y setups no se reescriben una vez cerrados | R3 |

## 11. Entry: setup y disparo (aprobado 2026-12-05, implementado en v0.9.0)

### 11.1 Condiciones (B1, B2)

| Condición | Papel |
|---|---|
| Sweep vinculado (§10) | Obligatoria |
| CHOCH M1 de la dirección de entrada | Obligatoria |
| FVG **M1** de la misma dirección con Displacement en la vela 2 **ligado a ese CHOCH** (§6.3, §7.3), con cualquier ordinal | Obligatoria |
| Mitigación de ese FVG (§8) | Obligatoria |
| Engulfing M5 de **ordinal 1** sobre esa mitigación (§9) | Obligatoria |
| Contexto HTF (§11.5) | Obligatoria, configurable |
| Sin calentamiento en la cadena (§11.6) | Obligatoria |
| Penetración, fill, punto medio, toque de zona, ordinales ≥ 2, FVG de otros timeframes, edades, liquidez siguiente | Solo informativas |

- Un **setup** es un CHOCH M1 vinculado con al menos un Sweep.
- Los FVG M1 que cumplen la tercera condición son sus **candidatos**.

### 11.2 Disparo (B3, B6)

- Un candidato **dispara** cuando recibe su Engulfing M5 de **ordinal 1** y el setup ya está vinculado y abierto.
- Si el ordinal 1 llega antes del vínculo (por ejemplo, antes de que se confirme el Sweep), ese candidato queda **gastado**: los ordinales posteriores no disparan.
- **Momento de entrada:** el `confirmedAt` del Engulfing, es decir, el cierre de la vela M5 A, que coincide con la apertura de la siguiente vela M1/M5.
- **Orden:** a mercado. BUY a Ask, SELL a Bid. El Close de A se registra como precio de señal.
- No se usan órdenes pendientes.

### 11.3 Vida del setup (B4)

El setup termina con lo **primero** que ocurra de:

1. el **siguiente CHOCH M1** (necesariamente contrario; en una doble ruptura, el segundo CHOCH del mismo cierre);
2. una vela M1 con la **mecha más allá del extremo de referencia** (§10.3, §10.4);
3. su **primer disparo**, acabe o no en operación.

Además:
- La invalidación de un FVG candidato (§8.2) solo retira ese candidato.
- **Como máximo un disparo y una operación por setup.**
- En un mismo instante, las causas 1 y 2 se aplican antes que el Engulfing (orden de la §10.6).

### 11.4 Varios candidatos (B5)

- Dispara el primer candidato que recibe su ordinal 1.
- Si el mismo Engulfing confirma varios, se usa el primero en orden canónico (el más antiguo).

### 11.5 Contexto HTF (C1–C3)

- "Coincidir" significa que la tendencia de la §2.3 es `UP` para BUY o `DOWN` para SELL.
- Input `InpHtfMode`:
  - `H4_AND_H1` (por defecto): H4 **y** H1 deben coincidir;
  - `H4_ONLY`;
  - `H1_ONLY`;
  - `OFF`: solo informativo.
- `UNDEFINED`, o un conflicto entre los timeframes exigidos → sin entrada (`REJECTED_HTF`).
- Se evalúa **en el instante de entrada**, con el último estado confirmado (R5), y se congela en el registro. Como dato, también se guarda el estado en el momento del Sweep y del CHOCH.

### 11.6 Calentamiento

Si el Sweep de referencia, el CHOCH, el FVG o la confirmación del Engulfing tienen `in_warmup` → sin entrada (`REJECTED_WARMUP`). El setup termina igualmente (§11.3).

## 12. Stop Loss y Take Profit (aprobado 2026-12-05, implementado en v0.9.0)

Las velas son Bid. Una compra abre en Ask y cierra en Bid; una venta abre en Bid y cierra en Ask. Todo se calcula en puntos enteros; `spread = Ask − Bid` en el momento de la orden.

### 12.1 SL (D1, D2)

| | Entrada | SL |
|---|---|---|
| BUY | Ask | `extremo − buffer` |
| SELL | Bid | `extremo + spread + buffer` |

- El SL de una venta se ejecuta en Ask: sumar el spread hace que salte cuando el **Bid** (el gráfico) supera el extremo en `buffer` puntos. Es lo mismo que en una compra.
- `buffer` = input `InpSlBufferPoints`, **0 por defecto**.
- Distancia del SL: `|entrada − SL|`. Incluye el spread, así que 1 R es el riesgo real de la operación.

### 12.2 TP (E1)

- Input `InpTpMode`:
  - **RR fijo** (por defecto): `TP = entrada ± round(R × distancia del SL)`, con R = `InpTpRR` = **2,0** (valor experimental).
  - **Siguiente liquidez:** §12.3.
- Sin híbrido.

### 12.3 Validaciones (D3, D4, E2)

| Caso | Resultado |
|---|---|
| BUY: Bid ≤ SL · SELL: Ask ≥ SL | Sin entrada (`PRICE_BEYOND_SL`) |
| Distancia Bid–SL (BUY) o SL–Ask (SELL) < `SYMBOL_TRADE_STOPS_LEVEL` | Sin entrada (`SL_TOO_CLOSE`) |
| Distancia del SL > `InpMaxSlPoints` (0 = sin máximo) | Sin entrada (`SL_TOO_FAR`) |
| TP más cerca del precio que el mínimo del bróker (y al menos 1 punto) | Sin entrada (`TP_TOO_CLOSE`) |

- **Nunca se ajusta el SL ni el TP** para encajarlos: o la operación es válida, o no se hace.
- **Siguiente liquidez:**
  - Candidatas: las unidades de la §4 del lado contrario (buy-side en BUY), de H1, M30 y M15, activas y **sin cruzar en el instante de entrada**.
  - BUY: la de nivel más bajo por encima del Ask; `TP = nivel`.
  - SELL: la de nivel más alto con `nivel + spread < Bid`; `TP = nivel + spread`.
  - Si empatan, el timeframe mayor y después el id.
  - Sin unidad → `NO_LIQUIDITY`. A menos de `InpLiqMinRR` (1,0 R por defecto) → `LIQ_TOO_CLOSE`.
- Con cualquier modo se registra la siguiente liquidez respecto al precio de señal, y su distancia en R en cada operación.

### 12.4 Sin BE, parciales ni trailing (F, G, H, I1)

- El SL y el TP se fijan al abrir y **no se modifican**.
- Salida solo por SL o TP. Sin tiempo máximo, sin cierre de fin de semana y sin salida por evento contrario.
- Se registran como datos: MFE y MAE en R, duración, si la operación cruzó un fin de semana, si hubo un CHOCH M1 contrario y si se invalidó el FVG antes de cerrar.
- Si SL y TP caen en la misma vela, manda el tester o el bróker. El oráculo asume SL primero y marca esas velas.

## 13. Gestión del riesgo (aprobado 2026-12-05, implementado en v0.9.0)

### 13.1 Tamaño de la posición (J1)

- `riesgo = balance × InpRiskPercent / 100`, con **1,0 %** por defecto y el balance (no el equity) en el momento de la orden.
- `pérdida por lote` = pérdida de 1 lote entre la entrada y el SL (`OrderCalcProfit`, que incluye la conversión de divisa). Si no está disponible: `distancia / tick_size × tick_value`.
- `lote = floor(riesgo / pérdida por lote / paso) × paso`: **siempre hacia abajo**, así que el riesgo real nunca supera el permitido.
- Por debajo del lote mínimo → sin entrada (`LOT_BELOW_MIN`); nunca se sube el riesgo.
- Por encima del lote máximo → se limita al máximo y se marca (`lot_capped`).
- Margen libre insuficiente → sin entrada (`NO_MARGIN`).

### 13.2 Límites (J2, J3)

- Una sola posición del EA (magic) en el símbolo a la vez.
- Sin filtros de sesión, noticias o spread, ni límites diarios.
- Sin salidas forzadas.
- Se registran la hora, el spread y el balance de cada señal.

### 13.3 Modo de lote y riesgo real (aprobado 2026-12-19, implementado en v0.11.0)

Fase de cuentas pequeñas (D1–D13). **No cambia ninguna regla de §1–§12 ni la §13.1**: con los valores por defecto el EA se
comporta exactamente como v0.10.0 (equivalencia verificada sobre toda la ventana de D, D-029).

- `InpLotMode = LOT_RISK_PERCENT` (**por defecto**): §13.1 sin cambios (misma función `LotsForRisk` y misma expresión).
- `InpLotMode = LOT_FIXED` (solo si se elige de forma explícita): lote `InpFixedLot` (0,01 por defecto).
  - Debe ser un volumen válido del símbolo (mín ≤ lote ≤ máx y múltiplo del paso); si no, el EA no arranca
    (`INIT_PARAMETERS_INCORRECT`): no se redondea ni se limita en silencio.
  - Tope duro `InpMaxRiskPercent` (**2,0 %** por defecto; válido si 0 < x ≤ **10 %**, techo absoluto, D5).
  - `riesgo real = lote × pérdida por lote` (la misma pérdida por lote de la §13.1). Si supera `balance × tope / 100`
    → sin entrada (`RISK_ABOVE_MAX`); exactamente en el tope sí opera. Riesgo no medible (pérdida por lote o balance ≤ 0)
    → `RISK_ABOVE_MAX`.
  - `risk_money` registra el presupuesto (`balance × tope / 100`); el riesgo % (`InpRiskPercent`) no interviene.
- **Nunca se aumenta el riesgo automáticamente**: no existe un modo "lote mínimo si el riesgo % no llega" (D4). Con
  riesgo % y un lote por debajo del mínimo sigue siendo `LOT_BELOW_MIN`.
- **Riesgo real registrado** (los dos modos): `lot_mode`, `risk_real_money` y `risk_real_pct` al final de
  `_signals.csv`. Es la pérdida hasta el SL con el lote calculado (incluye el spread, como la §13.1); no incluye comisión,
  swap ni deslizamiento. En riesgo % siempre es ≤ el permitido por el redondeo hacia abajo.
- Orden de comprobación en cada disparo: plan (§12) → lote (`LOT_BELOW_MIN` / `RISK_ABOVE_MAX`) → margen (`NO_MARGIN`)
  → `InpEnableTrading` (`SIGNAL_ONLY`) → pausa (`PAUSED`, §14.6) → orden.
- Estados nuevos añadidos **al final** (`RISK_ABOVE_MAX` = 15, `PAUSED` = 16): los códigos de v0.10.0 no cambian.
- Representatividad: con un balance menor que el de D/T (10 000) solo se ejecutan las señales cuyo SL cabe en el riesgo
  con el lote mínimo (o fijo); es un subconjunto **no validado** de la distribución de D (ver `risk-management.md`).

## 14. Ejecución, ciclo de vida y registro (aprobado 2026-12-05, implementado en v0.9.0)

### 14.1 Interruptor (K1)

- `InpEnableTrading = false` por defecto: el EA calcula el plan completo y lo registra como `SIGNAL_ONLY`, sin enviar órdenes.
- El tester de validación lo pone en `true`.

### 14.2 Arranque y reinicio (K2)

- Solo pueden operar las señales con `confirmedAt` ≥ momento de arranque del EA. Las anteriores (reconstruidas del historial) se registran como `HISTORICAL`.
- Una posición abierta con el magic del EA se recupera al arrancar y bloquea nuevas entradas.

### 14.3 Orden a mercado (B7, K3)

- Una señal procesada más de `InpSignalMaxDelaySec` (**60 s**) después de su instante no opera (`STALE`).
- Si la orden falla, se reintenta en cada tick dentro de esa ventana; pasada la ventana, `ORDER_FAILED`.
- Desviación máxima: `InpMaxDeviationPoints` (50 puntos).
- Con una posición abierta, las señales nuevas se descartan (`POSITION_OPEN`); no se guardan en cola.

### 14.4 Orden en cada tick

1. Gestión de la posición abierta (MFE/MAE, detección del cierre) y reintentos.
2. Fases §1–§7 por timeframe.
3. Liquidity y Sweep.
4. Mitigation y Engulfing, con el setup y la entrada dentro, vela a vela.

### 14.5 Resoluciones técnicas

| Tema | Resolución |
|---|---|
| Sin look-ahead | Las velas M1/M5 se procesan con la compuerta de la §9 ampliada: además, los Sweeps de H1/M30/M15 tienen que estar entregados hasta ese instante. Toda la cadena tiene `confirmedAt` ≤ instante de entrada, y la tendencia HTF y la liquidez se evalúan en ese instante |
| Duplicados | Un setup por CHOCH M1, un disparo por setup, una posición a la vez; el comentario de la orden lleva el id del setup |
| Registro | `_entry_sweeps.csv`, `_setups.csv`, `_signals.csv` (todas las señales, con su estado de ejecución), `_trades.csv` y `_entry_meta.csv` |
| Reproducibilidad | Con las exportaciones de la §1 a la §9 y los precios de mercado registrados en cada señal se reproducen exactamente setups, señales, SL, TP y lotes (`entry_oracle.py`) |

### 14.6 Panel y pausa (aprobado 2026-12-19, implementado en v0.11.0)

- `InpShowPanel = true`: panel en el gráfico (esquina inferior izquierda, para no tapar las velas recientes). **Nunca** se crea en el tester no visual, así
  que el tester de Research no cambia. Se refresca con `OnTimer` (1 s), fuera de `OnTick`: no altera el flujo de señales.
- **Solo lectura** (D2, D10): muestra un estado que rellena `CEntryFeed` (balance, equity, modo de lote, riesgo
  permitido, volumen mín/paso/máx, SL máximo ejecutable con el lote mínimo o fijo, última señal con entrada/SL/TP/R,
  lote, riesgo real en dinero y %, posición abierta y MFE, advertencias). No lee motores ni velas y no decide nada.
  Este panel no cambia parámetros; los de ejecución de la entrada se cambian con los inputs (F7) o con el panel de la §14.7.
- Advertencias: por qué la última señal no se ejecutó (`LOT_BELOW_MIN` con el riesgo real del lote mínimo,
  `RISK_ABOVE_MAX`, `NO_MARGIN` con el margen requerido y el libre, `PAUSED`, `ORDER_FAILED`), estado de solo señales o
  de pausa, y el aviso de subconjunto no validado con balance < 10 000.
- **Único control: pausar / reanudar las entradas nuevas** (D9, D11).
  - Pausar actúa al primer clic; reanudar exige un segundo clic en 5 s.
  - La pausa solo bloquea entradas nuevas (también un reintento pendiente → `PAUSED`); no cierra ni modifica la
    posición abierta, que sigue con su SL/TP (§12.4).
  - Se evalúa después de `InpEnableTrading`: con `false` el resultado es `SIGNAL_ONLY` haya o no pausa (D8), y el botón
    está desactivado. **El panel nunca puede activar el trading**: `InpEnableTrading=false` sigue siendo la barrera principal.
  - Persistente por magic y símbolo en la variable global del terminal `SMEA_PAUSED_<magic>_<símbolo>` (D12): un
    reinicio no reanuda solo, y el arranque lo avisa en el diario. En el tester no se guarda.

### 14.7 Panel de configuración de la entrada (pedido por el usuario 2026-12-21, implementado en v0.12.0)

- **Ninguna regla de §1–§13 cambia.** El panel solo da valor a parámetros que ya existían como inputs y con la misma validación.
- **Parámetros** (`ExecConfig`): `InpLotMode`, `InpRiskPercent`, `InpFixedLot`, `InpMaxRiskPercent`, `InpSlBufferPoints`, `InpMaxSlPoints`,
  `InpTpMode`, `InpTpRR`, `InpLiqMinRR`, `InpMaxDeviationPoints`, `InpSignalMaxDelaySec`. Los de detección de señales (§1–§11, HTF
  incluido) no están en la estructura: el panel no puede alterarlos.
- **Origen** (`InpConfigSource`): `CONFIG_PANEL` (por defecto) usa la última configuración aplicada y, si no hay ninguna válida, los inputs;
  `CONFIG_INPUTS` usa solo los inputs (idéntico a v0.11.1). La optimización y los scripts de Research usan siempre los inputs.
- **Aplicar** es todo o nada: borrador → validación → motor de entrada → archivo. Un valor no válido no se corrige: no se
  aplica nada. Vale para las señales siguientes; no toca la posición abierta ni las señales ya resueltas. Con una orden en
  reintento se rechaza y se pide repetir.
- **Tester visual:** el primer evento espera a APLICAR sin que avance el tiempo simulado, así que no se pierde ni se adelanta
  ninguna señal. **Tester no visual:** no hay panel ni espera; se usa la configuración guardada.
- **Trading:** en el tester, con origen `CONFIG_PANEL`, el EA opera aunque `InpEnableTrading=false` (son operaciones simuladas). **Fuera del
  tester el panel nunca activa el trading** (§14.6): `InpEnableTrading` sigue siendo la barrera.
- **Cuentas con trading activo:** APLICAR exige un segundo clic en 5 s; su configuración se guarda aparte, por cuenta, magic y
  símbolo (la de los backtests nunca le llega), y deja de usarse si después se cambian los inputs.
- Registro: cada aplicación queda en el Diario; con origen panel, `_entry_meta.csv` añade `config_source` y `config_changes` (cambios
  con la prueba ya en marcha: si no es 0, el resultado mezcla configuraciones).

### 14.8 Diagnóstico visual (pedido por el usuario 2026-12-24, implementado en v0.13.0)

- **Ninguna regla de §1–§13 cambia.** `CDiagModel` lee los eventos ya emitidos por los motores y `CVisualDiagnostics` los dibuja, al final de
  cada tick y en el timer. Nada de lo dibujado vuelve a la lógica de entrada.
- **Estados**, tomados de los motores: FVG ACTIVA / MITIGADA / INVALIDADA (§8); Sweep vivo, vinculado o invalidado (§10); cadena a partir del setup (§11) y de
  sus candidatos; entrada según el resultado de ejecución (§14). Los niveles de liquidez dibujados son los vigentes sin cruzar.
- **Cadena mostrada:** el setup vinculado abierto; si no hay, un Sweep vivo posterior al fin del último setup vinculado; si no, ese último setup.
- **Entrada, SL y TP** son los de la orden real o los del plan calculado para la señal. `CEntryFeed` guarda una copia de las últimas 200
  señales resueltas (`EntryView`) que solo se escribe: la entrada nunca la lee.
- **Cambio de timeframe del gráfico:** MT5 llama a `OnDeinit` / `OnInit` pero conserva las variables. El EA no reinicia los motores ni cierra las
  exportaciones: reanuda. Un cambio de símbolo, de inputs o de cuenta sí empieza de cero.
- **Objetos:** uno por evento (más su texto), con nombre único derivado del evento, prefijos `SMEA_DGO_` y `SMEA_DGP_`; se actualizan solo si cambian y
  como mucho 5 veces por segundo de reloj real (1 vez por segundo en las pestañas del Tester).
- En el Tester no visual no se crea nada. Los inputs visuales no se registran en `_entry_meta.csv`: no afectan al resultado.
