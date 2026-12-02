# SmartMoneyEA

Plataforma de investigación y backtesting SMC para MetaTrader 5, exclusivamente para XAUUSD.

- Versión actual: **0.2.0** (Fase 2: swings + estructura HH/HL/LH/LL y BOS). El EA **no abre operaciones**.
- Reglas: [`docs/definitions.md`](docs/definitions.md) · Historial: [`docs/changelog.md`](docs/changelog.md)

## Integración con MT5

El repositorio es la **única fuente** del código. MT5 lo ve mediante *junctions* (enlaces de directorio de Windows):
no se copia nada, y cualquier cambio en el repositorio se refleja al instante en MetaEditor y en el terminal.

| Carpeta en MT5 (`<DATA_FOLDER>\MQL5\`) | → Carpeta del repositorio | Aparece en MT5 como |
|---|---|---|
| `Experts\SmartMoneyEA` | `MQL5\Experts` | Asesores Expertos → SmartMoneyEA |
| `Scripts\SmartMoneyEA` | `MQL5\Tests` | Scripts → SmartMoneyEA |
| `Include\SmartMoneyEA` | `MQL5\Include\SmartMoneyEA` | Include → SmartMoneyEA |

Los programas incluyen los módulos con la forma estándar de MQL5, que busca en `MQL5\Include`:

```mql5
#include <SmartMoneyEA\MarketStructure.mqh>
```

Por eso, **para compilar hacen falta los tres junctions**. Los `.ex5` se generan junto a cada `.mq5`, dentro del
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
```

Si alguna de esas carpetas ya existe en MT5, revísala y retírala antes. Nunca dejes copias manuales del código en MT5:
quedarían desincronizadas con Git.

> ⚠️ Para quitar un junction usa `(Get-Item <ruta>).Delete()` o `cmd /c rmdir <ruta>`.
> **No** uses `Remove-Item -Recurse`: podría borrar el contenido del repositorio a través del enlace.

## Uso

- **Tests:** en MT5, Navegador → *Scripts → SmartMoneyEA* → `TestMarketStructure` y `TestStructureRules`; arrástralos a cualquier gráfico.
  El resultado aparece en Caja de herramientas → *Expertos*: `TestMarketStructure: 16 OK, 0 FAIL`,
  `TestStructureRules framework: 33 OK, 0 FAIL` y `TestStructureRules especificación: 24 OK, 0 FAIL, 0 PENDIENTE de 24 casos`.
- **EA:** Probador de estrategias → Experto `SmartMoneyEA\SmartMoneyEA.ex5`, símbolo del oro, timeframe **M1**.
