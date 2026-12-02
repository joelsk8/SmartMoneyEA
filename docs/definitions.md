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
| Alternancia | **No** se filtra (pueden existir dos swing highs seguidos) | Pendiente: Fase 2 |

**Consecuencia del modo estricto:** en equal highs / equal lows ninguna de las velas es swing. Detectar esos niveles le corresponde a Liquidity (Fase 3), no a MarketStructure.

**Regla para módulos consumidores:** un swing solo puede usarse en una decisión tomada en un instante `t ≥ confirmedAt`.

## 2. HH / HL / LH / LL — PENDIENTE (Fase 2)

Decisiones abiertas antes de implementar:
- ¿Con qué swing anterior se compara cada swing (el último del mismo tipo, o el último después de alternar)?
- ¿Cómo se tratan dos swings consecutivos del mismo tipo sin swing opuesto entre ellos?
- ¿Cómo se clasifica un swing igual al anterior (equal high / equal low)?
- ¿Cómo se definen la tendencia y su cambio (BOS) a partir de la secuencia?
