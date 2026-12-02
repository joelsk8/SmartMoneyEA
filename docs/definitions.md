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
- La ruptura contraria **invierte** la tendencia. Se decidirá en la Fase 5 si este evento es el CHOCH o solo un candidato. Esta regla no cambia por ello.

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
