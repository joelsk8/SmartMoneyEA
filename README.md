# SmartMoneyEA

Plataforma de investigación y backtesting SMC para MetaTrader 5, exclusivamente para XAUUSD.

- **Probar en el Strategy Tester** con el panel visual de configuración (lote, riesgo, SL y TP): [`docs/strategy-tester.md`](docs/strategy-tester.md).
- **Diagnóstico visual por timeframes** (H4 a M1) en el gráfico y en el Tester visual: [`docs/visual-diagnostics.md`](docs/visual-diagnostics.md).
- Versión actual: **0.13.0** (diagnóstico visual multi-timeframe; v0.12.0: panel visual de configuración de la entrada; v0.11.1: informe del Strategy Tester; v0.11.0: cuentas pequeñas y panel: `InpLotMode` riesgo % por defecto o lote fijo con tope `InpMaxRiskPercent`, riesgo real registrado y panel de solo lectura con pausa segura; ver `definitions.md` §13.3 y §14.6 y [`docs/risk-management.md`](docs/risk-management.md)). El forward SIGNAL_ONLY usa el binario v0.10.0 congelado en `C:\MT5_FWD` (D-028). Base: (Fase 9: swings + estructura HH/HL/LH/LL y BOS + formación de liquidez SWING_HIGH/LOW y EQH/EQL en H1, M30 y M15 + Sweep de esas unidades + CHOCH, Displacement y FVG en H4, H1, M30, M15, M5 y M1 + Mitigation de esos FVG con velas M1 + Engulfing M5 que confirma cada mitigación + Entry: vínculo Sweep → CHOCH M1, setup, disparo por Engulfing, filtro HTF H4/H1, SL en el extremo del Sweep, TP 2 R o siguiente liquidez y lote por riesgo del 1 %). El EA **solo envía órdenes con `InpEnableTrading=true`** (por defecto `false`: registra las señales como `SIGNAL_ONLY`).
- Reglas: [`docs/definitions.md`](docs/definitions.md) · Historial: [`docs/changelog.md`](docs/changelog.md) · Liquidity (técnico): [`docs/liquidity-implementation.md`](docs/liquidity-implementation.md) · Sweep (técnico): [`docs/sweep-implementation.md`](docs/sweep-implementation.md) · CHOCH (técnico): [`docs/choch-implementation.md`](docs/choch-implementation.md) · Displacement (técnico): [`docs/displacement-implementation.md`](docs/displacement-implementation.md) · FVG (técnico): [`docs/fvg-implementation.md`](docs/fvg-implementation.md) · Mitigation y Engulfing (técnico): [`docs/confirmation-implementation.md`](docs/confirmation-implementation.md) · Entry y riesgo (técnico): [`docs/entry-implementation.md`](docs/entry-implementation.md)

## Integración con MT5

El repositorio es la **única fuente** del código. MT5 lo ve mediante *junctions* (enlaces de directorio de Windows):
no se copia nada, y cualquier cambio en el repositorio se refleja al instante en MetaEditor y en el terminal.

| Carpeta en MT5 (`<DATA_FOLDER>\MQL5\`) | → Carpeta del repositorio | Aparece en MT5 como |
|---|---|---|
| `Experts\SmartMoneyEA` | `MQL5\Experts` | Asesores Expertos → SmartMoneyEA |
| `Scripts\SmartMoneyEA` | `MQL5\Tests` | Scripts → SmartMoneyEA |
| `Include\SmartMoneyEA` | `MQL5\Include\SmartMoneyEA` | Include → SmartMoneyEA |
| `Indicators\SmartMoneyEA` | `MQL5\Indicators` | Indicadores → SmartMoneyEA (pestañas del Tester visual) |

Los programas incluyen los módulos con la forma estándar de MQL5, que busca en `MQL5\Include`:

```mql5
#include <SmartMoneyEA\MarketStructure.mqh>
```

Por eso, **para compilar hacen falta los tres primeros junctions**; el de `Indicators` solo lo usa el Tester visual (compila `SmartMoneyDiag.mq5` antes de probar). Los `.ex5` se generan junto a cada `.mq5`, dentro del
repositorio, y `.gitignore` los excluye.

### Crear los junctions (una sola vez por instalación)

`<DATA_FOLDER>` se abre desde MetaEditor → *Archivo → Abrir carpeta de datos*.
Ejecuta en **PowerShell normal**: los junctions **no requieren permisos de administrador**.

```powershell
$mql  = "<DATA_FOLDER>\MQL5"
$repo = "C:\Users\usuario\Desktop\SmartMoneyEA\MQL5"
New-Item -ItemType Junction -Path "$mql\Experts\SmartMoneyEA" -Target "$repo\Experts"
New-Item -ItemType Junction -Path "$mql\Scripts\SmartMoneyEA" -Target "$repo\Tests"
New-Item -ItemType Junction -Path "$mql\Include\SmartMoneyEA" -Target "$repo\Include\SmartMoneyEA"
New-Item -ItemType Junction -Path "$mql\Indicators\SmartMoneyEA" -Target "$repo\Indicators"
```

Si alguna de esas carpetas ya existe en MT5, revísala y retírala antes. Nunca dejes copias manuales del código en MT5:
quedarían desincronizadas con Git.

>  Para quitar un junction usa `(Get-Item <ruta>).Delete()` o `cmd /c rmdir <ruta>`.
> **No** uses `Remove-Item -Recurse`: podría borrar el contenido del repositorio a través del enlace.

## Uso

- **Tests:** en MT5, Navegador → *Scripts → SmartMoneyEA* → `TestMarketStructure`, `TestStructureRules`, `TestLiquidityRules`, `TestSweepRules`, `TestChochRules`, `TestDisplacementRules`, `TestFvgRules`, `TestConfirmationRules` y `TestEntryRules`; arrástralos a cualquier gráfico.
  El resultado aparece en Caja de herramientas → *Expertos*: `TestMarketStructure: 16 OK, 0 FAIL`,
  `TestStructureRules framework: 33 OK, 0 FAIL`, `TestStructureRules especificación: 24 OK, 0 FAIL, 0 PENDIENTE de 24 casos`,
  `TestLiquidityRules framework: 38 OK, 0 FAIL`, `TestLiquidityRules capacidad: 7 OK, 0 FAIL`, `TestLiquidityRules especificación: 29 OK, 0 FAIL de 29 casos`,
  `TestSweepRules framework: 28 OK, 0 FAIL`, `TestSweepRules robustez: 10 OK, 0 FAIL`, `TestSweepRules especificación: 23 OK, 0 FAIL de 23 casos`,
  `TestChochRules framework: 35 OK, 0 FAIL`, `TestChochRules robustez: 13 OK, 0 FAIL`, `TestChochRules especificación: 14 OK, 0 FAIL de 14 casos`,
  `TestDisplacementRules framework: 29 OK, 0 FAIL`, `TestDisplacementRules robustez: 9 OK, 0 FAIL`, `TestDisplacementRules especificación: 17 OK, 0 FAIL de 17 casos`,
  `TestFvgRules framework: 33 OK, 0 FAIL`, `TestFvgRules robustez: 11 OK, 0 FAIL`, `TestFvgRules especificación: 18 OK, 0 FAIL de 18 casos`,
  `TestConfirmationRules framework: 34 OK, 0 FAIL`, `TestConfirmationRules robustez: 10 OK, 0 FAIL`, `TestConfirmationRules especificación: 28 OK, 0 FAIL de 28 casos`,
  `TestEntryRules especificación: 28 OK, 0 FAIL`, `TestEntryRules riesgo: 21 OK, 0 FAIL` y `TestEntryRules robustez: 7 OK, 0 FAIL`.
  v0.11.0: `TestRiskSizing` (riesgo %, lote fijo, validación y panel). v0.12.0: `TestConfigPanel`. v0.13.0: `TestVisualDiagnostics`. Regresión completa desde la línea de comandos: `python Python/backtesting/run_suites.py`.
- **EA:** Probador de estrategias → Experto `SmartMoneyEA\SmartMoneyEA.ex5`, símbolo del oro, timeframe **M1** (con otro, el resultado es el mismo y solo cambia la vista). Con `InpConfigSource=CONFIG_PANEL` (por defecto) la entrada se configura en el panel; con `CONFIG_INPUTS`, hace falta `InpEnableTrading=true` para operar.
- **Cuentas pequeñas y panel (v0.11.0):** `InpLotMode=LOT_RISK_PERCENT` (por defecto, idéntico a v0.10.0) o `LOT_FIXED` con `InpFixedLot` y el tope `InpMaxRiskPercent` (2 %, máx. 10 %). El EA nunca sube el riesgo para forzar una operación. `InpShowPanel=true` muestra en el gráfico balance, riesgo, lote, riesgo real, SL máximo ejecutable, la última señal y sus advertencias, con un botón para pausar o reanudar las entradas nuevas (no aparece en el tester no visual y nunca activa el trading).
- **Validación de Liquidity con Python:** ejecuta el EA con `InpExportLiquidity=true` y después
  `python -I Python/validation/liquidity_oracle.py "%APPDATA%\MetaQuotes\Terminal\Common\Files\SmartMoneyEA"`.
- **Validación de Sweep con Python:** ejecuta el EA con `InpExportSweep=true` (exporta también las velas) y después
  `python -I Python/validation/sweep_oracle.py "%APPDATA%\MetaQuotes\Terminal\Common\Files\SmartMoneyEA"`.
- **Validación de CHOCH con Python:** ejecuta el EA con `InpExportChoch=true` (exporta velas, eventos de estructura y CHOCH de los 6 timeframes) y después
  `python -I Python/validation/choch_oracle.py "%APPDATA%\MetaQuotes\Terminal\Common\Files\SmartMoneyEA"`.
- **Validación de Displacement con Python:** ejecuta el EA con `InpExportDisplacement=true` y después
  `python -I Python/validation/displacement_oracle.py "%APPDATA%\MetaQuotes\Terminal\Common\Files\SmartMoneyEA"`.
- **Validación de FVG con Python:** ejecuta el EA con `InpExportFvg=true` y después
  `python -I Python/validation/fvg_oracle.py "%APPDATA%\MetaQuotes\Terminal\Common\Files\SmartMoneyEA"`.
- **Validación de Mitigation y Engulfing M5 con Python:** ejecuta el EA con `InpExportConfirmation=true` y después
  `python -I Python/validation/confirmation_oracle.py "%APPDATA%\MetaQuotes\Terminal\Common\Files\SmartMoneyEA"`.
- **Validación de Entry y riesgo con Python:** ejecuta el EA con `InpExportEntry=true` (y `InpEnableTrading=true` para operar) y después
  `python -I Python/validation/entry_oracle.py "%APPDATA%\MetaQuotes\Terminal\Common\Files\SmartMoneyEA"`.
