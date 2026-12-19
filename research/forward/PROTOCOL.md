# Protocolo pre-registrado del forward SIGNAL_ONLY (D-19, D-026, D-027, D-028)

Escrito el 2026-12-09, **antes** del primer arranque (inicio corregido en D-027, también antes del primer arranque), con D cerrado (`08c350d`), T sellado y FINAL = ROBUSTO (`f51878d`) y
B-NOV registrado como diagnóstico (`4a4cb79`). Nada de lo que sigue cambia una regla de `docs/definitions.md` §1–§14.

## 1. Objeto
Comprobar fuera de muestra, en tiempo real, que la expectancy de la estrategia congelada sigue siendo compatible con D.
Es el único test válido para cualquier hipótesis de `hypotheses.md`. No se optimiza nada.

## 2. Inicio y duración
- **Inicio: en cualquier momento.** La estrategia busca oportunidades de forma continua y no tiene ninguna regla de día u
  hora de comienzo, así que el forward no impone una fecha mínima. El **inicio real del forward es el primer arranque
  válido** (§7), identificado por su prefijo `FWD_<AAAAMMDD_HHMM>`: hora del servidor del último tick conocido al cargar
  el EA. Si se carga con el mercado cerrado, el prefijo lleva la hora del último tick y los datos empiezan con el tick
  siguiente; el prefijo sigue siendo único.
- **Identificación inequívoca:** el primer arranque válido es el de prefijo más antiguo entre los arranques que pasan la §7.
  Su prefijo, el instante de su primera señal registrada y el SHA-256 de sus archivos (`collect.json`) se anotan en
  `research/decisions.md` en la primera revisión semanal. Un arranque que no pasa la §7 no cuenta y no fija el inicio.
- **Cuenta:** demo de Pepperstone Standard con **10 000 USD y 1:200** (como el baseline: margen y lote mínimo no deben
  filtrar señales distintas a D).
- Sin fecha de fin: se evalúa en los puntos de la §6.

## 3. Separación respecto a D, T y B-NOV
- Prefijo propio `FWD_<arranque>`; datos en `research/forward/runs/<arranque>/` y reportes en `research/reports/FWD/`.
- El forward **nunca** se suma a D, T ni noviembre, ni modifica `reports/D_CLOSE/`, `reports/FINAL/` ni ningún reporte de
  D/T/B-NOV. Su resultado no cambia el veredicto FINAL: se reporta aparte.

## 4. Baseline congelado
- EA v0.10.0 tal como está en `08c350d` (fuentes MQL5 idénticas a B-D) y `research/forward/SmartMoneyEA_SIGNAL_ONLY.set`:
  todos los inputs de `research/configs/baseline.json` salvo `InpEnableTrading=false` (sin órdenes) e `InpExportTag=FWD`.
- **Binario fijado (D-028, antes del primer arranque):** el forward corre solo en el terminal portable exclusivo
  `C:\MT5_FWD` (sin MetaEditor, sin enlaces al repositorio; nunca se compila ahí) con la copia de solo lectura
  `MQL5\Experts\SmartMoneyEA.ex5`, SHA-256 `d32f5c1029712fea65686494462d2186daea1a8d851a727609938d3d411c2c1c`
  (compilado de las fuentes de `08c350d`; mismo binario que B-NOV). `forward.py collect` se niega a recolectar si el
  hash no coincide, y `analyze` excluye todo arranque con `ea_version` ≠ 0.10.0. Las versiones posteriores del EA
  (v0.11.0+) no se usan en el forward.
- **Prohibido modificar parámetros, reglas, código del EA o el preset durante el forward.** Un arranque con cualquier
  parámetro distinto del baseline queda excluido automáticamente (`research/forward.py`, comprobación de `_entry_meta.csv`).
- **Dos referencias de B-D, mismas 281 operaciones** (`reports/B-D/trades.csv`, ordenadas por cierre, bootstrap 10 000,
  semilla 20261207). La diferencia entre ambas son solo los costes: comisión 0 (cuenta Standard) y swap −660,75 USD,
  ≈ −0,0192 R por operación (−5,4 R en total). Sin otros filtros ni redondeos.

  | Uso | Columna | E (R/op) | IC 95 % |
  |---|---|---|---|
  | **Comparación del forward** (esta fase) | `r_price` | **+0,227758** | **[+0,056940; +0,398577]** |
  | Veredicto oficial de D/T (no se modifica) | `r_net` | +0,208522 | [+0,036325; +0,382530] |

  - D y T usan `r_net` para el veredicto oficial porque incorpora los costes (`summary.json` de B-D, `D_CLOSE/d_closed.json`,
    condición de T en `FINAL/verdict.json`). Esa referencia y el veredicto FINAL **no cambian** con el forward.
  - El forward usa `r_price` porque las operaciones virtuales de SIGNAL_ONLY no incorporan costes (ni swap ni comisión
    ni deslizamiento); se compara con la misma medida de D. `forward.py` recalcula la referencia `r_price` desde
    `reports/B-D/trades.csv` y se niega a comparar si no coincide.
  - T (sellado, R neta): E = +0,100 R, solo como referencia descriptiva.

## 5. Métrica y regla de comparación
- **Métrica:** expectancy en **R a precio** de las operaciones virtuales **TP 2R** (`FIXED_RR`) de las señales `SIGNAL_ONLY`,
  aplicando **una posición a la vez** (§14.3: una virtual se descarta si abre antes de la salida de la última aceptada;
  las censuradas `END` también ocupan). IC 95 % bootstrap (10 000, semilla 20261207). La R a precio se usa porque las
  virtuales no tienen costes ni deslizamiento.
- **Mínimo para evaluar: 35 operaciones cerradas** (con menos, el semiancho del IC supera 0,5 R). Antes: `INSUFICIENTE`.
- **Regla (n ≥ 35):**
  - **CONTRADICE:** límite superior del IC del forward < 0.
  - **CONFIRMA:** expectancy del forward > 0 **y** dentro del IC de D en `r_price` [+0,056940; +0,398577].
  - **NO CONCLUYENTE:** cualquier otro caso.
- Una sola evaluación formal por punto de la §6; ninguna decisión de la estrategia se toma con datos parciales.

## 6. Calendario
- Primer mes: revisión operativa semanal (archivos completos, cierres limpios, `trading=0`, cero posiciones con magic
  20261205). Sin métricas.
- Reportes mensuales `python -m research.forward analyze`: descriptivos mientras n < 35.
- Evaluación formal: el primer cierre de mes con n ≥ 35 (estimado unos 7 meses después del inicio, a ~5 operaciones/mes).

## 7. Validez de los datos
- Solo cuentan los arranques **cerrados limpiamente** (con `_entry_meta.csv`) y con **validación capa 1 OK**
  (`run_all.py` sobre `research/forward/runs/<arranque>/exports/`). Los demás se listan como excluidos con su motivo.
- Cada arranque debe tener `trading=0`, `tester=0`, `account_trade_mode=0` (demo) y `_trades.csv` vacío.
- El EA se detiene solo con el mercado cerrado (fin de semana o pausa de la 01:00); un corte inesperado excluye ese arranque.
