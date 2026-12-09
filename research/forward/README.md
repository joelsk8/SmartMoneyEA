# Forward test en SIGNAL_ONLY (D-19)

Único test realmente fuera de muestra para cualquier hipótesis nacida tras mirar D o noviembre de 2026.
Puede empezar **en cualquier momento**: el primer arranque válido fija el inicio real por su prefijo (`PROTOCOL.md` §2) y queda **separado estadísticamente** del histórico (D, T y noviembre): nunca se mezcla
con ellos.

## Puesta en marcha (cuenta demo de Pepperstone, sin operaciones reales)
0. Cuenta demo Pepperstone Standard con 10 000 USD y 1:200 (como el baseline).
1. Copia `SmartMoneyEA_SIGNAL_ONLY.set` a `MQL5\Presets` del terminal.
2. Abre un gráfico XAUUSD M1 en la cuenta **demo** y arrastra SmartMoneyEA.
3. En *Inputs* pulsa *Load* y elige el preset. Comprueba `InpEnableTrading=false` (el EA no envía órdenes: cada señal
   válida queda como `SIGNAL_ONLY`, con plan completo y operaciones virtuales en los dos modos de TP).
4. Deja el terminal abierto. Las exportaciones van a `Common\Files\SmartMoneyEA\FWD_<fecha de arranque>_XAUUSD_*.csv`;
   cada arranque escribe su propio juego de archivos (no se sobrescriben).

## Análisis (protocolo: `PROTOCOL.md`)
1. Recolectar (copia, nunca borra los originales): `cd Python && python -m research.forward collect`
   → `research/forward/runs/<arranque>/exports/` + `collect.json` (hashes; `closed` si el arranque se detuvo limpiamente).
2. Capa 1 por arranque cerrado: `python -I Python/validation/run_all.py research/forward/runs/<arranque>/exports
   --out research/forward/runs/<arranque>/validation.json`.
3. Capa 2: `cd Python && python -m research.forward analyze` → `research/reports/FWD/` (virtuales TP 2R de las señales
   `SIGNAL_ONLY`, una posición a la vez, R a precio, comparación con la referencia congelada de B-D).
   `report.py analyze` no sirve aquí: en SIGNAL_ONLY no hay operaciones reales.
- Una hipótesis (`hypotheses.md`) solo se considera confirmada con datos del forward.

## Qué no hacer
- No cambiar parámetros ni reglas durante el forward.
- No operar en real como parte de esta fase.
