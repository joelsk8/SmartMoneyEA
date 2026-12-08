# Forward test en SIGNAL_ONLY (D-19)

Único test realmente fuera de muestra para cualquier hipótesis nacida tras mirar D o noviembre de 2026.
Empieza en **diciembre de 2026** y queda **separado estadísticamente** del histórico (D, T y noviembre): nunca se mezcla
con ellos.

## Puesta en marcha (cuenta demo de Pepperstone, sin operaciones reales)
1. Copia `SmartMoneyEA_SIGNAL_ONLY.set` a `MQL5\Presets` del terminal.
2. Abre un gráfico XAUUSD M1 en la cuenta **demo** y arrastra SmartMoneyEA.
3. En *Inputs* pulsa *Load* y elige el preset. Comprueba `InpEnableTrading=false` (el EA no envía órdenes: cada señal
   válida queda como `SIGNAL_ONLY`, con plan completo y operaciones virtuales en los dos modos de TP).
4. Deja el terminal abierto. Las exportaciones van a `Common\Files\SmartMoneyEA\FWD_<fecha de arranque>_XAUUSD_*.csv`;
   cada arranque escribe su propio juego de archivos (no se sobrescriben).

## Análisis
- Capa 1: `python -I Python/validation/run_all.py <carpeta con un solo arranque>` → `validation.json`.
- Capa 2 (solo con validación en OK): `cd Python && python -m research.report analyze <carpeta> --out research/reports/FWD_<fecha>`.
- El forward mide además el deslizamiento: precio de la señal frente al de una ejecución real (cuando la haya). El tester
  no lo simula.
- Una hipótesis (`hypotheses.md`) solo se considera confirmada con datos del forward.

## Qué no hacer
- No cambiar parámetros ni reglas durante el forward.
- No operar en real como parte de esta fase.
