# Protocolo pre-registrado del forward SIGNAL_ONLY (D-19, D-026)

Escrito el 2026-12-09, **antes** del primer arranque, con D cerrado (`08c350d`), T sellado y FINAL = ROBUSTO (`f51878d`) y
B-NOV registrado como diagnóstico (`4a4cb79`). Nada de lo que sigue cambia una regla de `docs/definitions.md` §1–§14.

## 1. Objeto
Comprobar fuera de muestra, en tiempo real, que la expectancy de la estrategia congelada sigue siendo compatible con D.
Es el único test válido para cualquier hipótesis de `hypotheses.md`. No se optimiza nada.

## 2. Inicio y duración
- **Inicio:** primer arranque **no antes del lunes 2026-12-14, 01:00 (hora del servidor)**, en una cuenta demo de Pepperstone
  Standard con **10 000 USD y 1:200** (como el baseline: margen y lote mínimo no deben filtrar señales distintas a D).
  La fecha efectiva es la del prefijo del primer arranque (`FWD_<AAAAMMDD_HHMM>`).
- Sin fecha de fin: se evalúa en los puntos de la §6.

## 3. Separación respecto a D, T y B-NOV
- Prefijo propio `FWD_<arranque>`; datos en `research/forward/runs/<arranque>/` y reportes en `research/reports/FWD/`.
- El forward **nunca** se suma a D, T ni noviembre, ni modifica `reports/D_CLOSE/`, `reports/FINAL/` ni ningún reporte de
  D/T/B-NOV. Su resultado no cambia el veredicto FINAL: se reporta aparte.

## 4. Baseline congelado
- EA v0.10.0 tal como está en `08c350d` (fuentes MQL5 idénticas a B-D) y `research/forward/SmartMoneyEA_SIGNAL_ONLY.set`:
  todos los inputs de `research/configs/baseline.json` salvo `InpEnableTrading=false` (sin órdenes) e `InpExportTag=FWD`.
- **Prohibido modificar parámetros, reglas, código del EA o el preset durante el forward.** Un arranque con cualquier
  parámetro distinto del baseline queda excluido automáticamente (`research/forward.py`, comprobación de `_entry_meta.csv`).
- Referencia congelada de D (R a precio de las 281 operaciones de B-D, bootstrap 10 000, semilla 20261207):
  **E = 0,2278 R, IC 95 % [0,0569; 0,3986]**. `forward.py` la recalcula desde `reports/B-D/trades.csv` y se niega a
  comparar si no coincide. T (sellado, R neta): E = 0,100 R, solo como referencia descriptiva.

## 5. Métrica y regla de comparación
- **Métrica:** expectancy en **R a precio** de las operaciones virtuales **TP 2R** (`FIXED_RR`) de las señales `SIGNAL_ONLY`,
  aplicando **una posición a la vez** (§14.3: una virtual se descarta si abre antes de la salida de la última aceptada;
  las censuradas `END` también ocupan). IC 95 % bootstrap (10 000, semilla 20261207). La R a precio se usa porque las
  virtuales no tienen costes ni deslizamiento.
- **Mínimo para evaluar: 35 operaciones cerradas** (con menos, el semiancho del IC supera 0,5 R). Antes: `INSUFICIENTE`.
- **Regla (n ≥ 35):**
  - **CONTRADICE:** límite superior del IC del forward < 0.
  - **CONFIRMA:** expectancy del forward > 0 **y** dentro del IC de D [0,0569; 0,3986].
  - **NO CONCLUYENTE:** cualquier otro caso.
- Una sola evaluación formal por punto de la §6; ninguna decisión de la estrategia se toma con datos parciales.

## 6. Calendario
- Primer mes: revisión operativa semanal (archivos completos, cierres limpios, `trading=0`, cero posiciones con magic
  20261205). Sin métricas.
- Reportes mensuales `python -m research.forward analyze`: descriptivos mientras n < 35.
- Evaluación formal: el primer cierre de mes con n ≥ 35 (estimado ~julio de 2027 a ~5 operaciones/mes).

## 7. Validez de los datos
- Solo cuentan los arranques **cerrados limpiamente** (con `_entry_meta.csv`) y con **validación capa 1 OK**
  (`run_all.py` sobre `research/forward/runs/<arranque>/exports/`). Los demás se listan como excluidos con su motivo.
- Cada arranque debe tener `trading=0`, `tester=0`, `account_trade_mode=0` (demo) y `_trades.csv` vacío.
- El EA se detiene solo con el mercado cerrado (fin de semana o pausa de la 01:00); un corte inesperado excluye ese arranque.
