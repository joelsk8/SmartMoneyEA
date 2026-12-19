# Forward test en SIGNAL_ONLY (D-19)

Único test realmente fuera de muestra para cualquier hipótesis nacida tras mirar D o noviembre de 2026.
Puede empezar **en cualquier momento**: el primer arranque válido fija el inicio real por su prefijo (`PROTOCOL.md` §2) y queda **separado estadísticamente** del histórico (D, T y noviembre): nunca se mezcla
con ellos.

## Puesta en marcha (cuenta demo de Pepperstone, sin operaciones reales)
El forward usa **solo** el terminal portable `C:\MT5_FWD` (D-028), nunca el de desarrollo:
- `C:\MT5_FWD\MQL5\Experts\SmartMoneyEA.ex5` es el binario v0.10.0 congelado (solo lectura),
  SHA-256 `d32f5c1029712fea65686494462d2186daea1a8d851a727609938d3d411c2c1c`; el preset ya está en `MQL5\Presets`.
- No tiene MetaEditor ni fuentes: no compilar ni copiar ahí ningún otro `.ex5` (v0.11.0+ no sirve para el forward).
- Comprobar el hash antes de cada arranque: `Get-FileHash C:\MT5_FWD\MQL5\Experts\SmartMoneyEA.ex5`.

0. Cuenta demo Pepperstone Standard con 10 000 USD y 1:200 (como el baseline).
1. Abre el terminal con `C:\MT5_FWD\START_FORWARD.cmd` (modo `/portable`) e inicia sesión en la demo.
2. Abre un gráfico XAUUSD M1 en la cuenta **demo** y arrastra SmartMoneyEA.
3. En *Inputs* pulsa *Load* y elige el preset. Comprueba `InpEnableTrading=false` (el EA no envía órdenes: cada señal
   válida queda como `SIGNAL_ONLY`, con plan completo y operaciones virtuales en los dos modos de TP).
4. Deja el terminal abierto. Las exportaciones van a `Common\Files\SmartMoneyEA\FWD_<fecha de arranque>_XAUUSD_*.csv`;
   cada arranque escribe su propio juego de archivos (no se sobrescriben).

## Análisis (protocolo: `PROTOCOL.md`)
1. Recolectar (copia, nunca borra los originales; antes verifica el hash del binario del forward):
   `cd Python && python -m research.forward collect`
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
