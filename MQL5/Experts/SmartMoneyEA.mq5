//+------------------------------------------------------------------+
//|                                                 SmartMoneyEA.mq5 |
//|                                              SmartMoneyEA v0.13.0 |
//|                                                                  |
//|  FASE 9 - Entry & Management + Risk Management (§10–§14): vincula |
//|  Sweep -> CHOCH M1, sigue cada setup y, con el Engulfing M5 de     |
//|  ordinal 1 sobre un FVG M1 del setup, abre UNA operación a mercado |
//|  con SL en el extremo del Sweep, TP fijo (2 R) o por liquidez y    |
//|  lote por % de riesgo (CEntryFeed). Opera solo con                 |
//|  InpEnableTrading = true.                                         |
//|  Fases anteriores: Swings (MarketStructure) + estructura HH/HL/LH/LL y BOS |
//|  (StructureEngine) por timeframe + formación de Liquidity         |
//|  (SWING_HIGH/LOW, EQH/EQL) en H1, M30 y M15 (LiquidityEngine) +   |
//|  Sweep de esas unidades en su propio timeframe (SweepEngine) +    |
//|  CHOCH en cada timeframe de la estructura (ChochEngine) +         |
//|  Displacement en esos mismos timeframes (DisplacementEngine) +    |
//|  FVG en esos mismos timeframes (FvgEngine) + Mitigation de todos  |
//|  los FVG con velas M1 (MitigationEngine) + Engulfing M5 que        |
//|  confirma cada mitigación (EngulfingEngine).                       |
//|                                                                  |
//|  Rol del EA: orquestador. Lee inputs, crea por timeframe un       |
//|  CMarketStructure (swings), un CStructureFeed (estructura) con su |
//|  CChochFeed (CHOCH), CDisplacementFeed y CFvgFeed, y en H1/M30/M15 un CLiquidityFeed (liquidez) |
//|  con su CSweepFeed (Sweep); los actualiza y registra en el        |
//|  diario. No contiene reglas.                                      |
//+------------------------------------------------------------------+
#property copyright   "SmartMoneyEA"
#property version     "0.130"
#property description "SmartMoneyEA v0.13.0 - estructura + liquidez + Sweep + CHOCH + Displacement + FVG + Mitigation + Engulfing M5 + Entry y riesgo + Research + cuentas pequeñas, paneles y diagnóstico visual."
#property description "Abre operaciones solo con InpEnableTrading = true."

#include <SmartMoneyEA\StructureFeed.mqh>
#include <SmartMoneyEA\SweepFeed.mqh>
#include <SmartMoneyEA\ConfirmationFeed.mqh>
#include <SmartMoneyEA\EntryFeed.mqh>
#include <SmartMoneyEA\Panel.mqh>
#include <SmartMoneyEA\ConfigPanel.mqh>
#include <SmartMoneyEA\VisualDiagnostics.mqh>

#define SMARTMONEYEA_VERSION "0.13.0"

//+------------------------------------------------------------------+
//| Inputs                                                           |
//+------------------------------------------------------------------+
input group "Símbolo"
input string InpSymbol = "";                 // Símbolo del oro en el broker (vacío = símbolo del gráfico)

input group "Market Structure - SwingStrength por timeframe (EXPERIMENTAL, no definitivo)"
input int    InpSwingStrengthH4  = 2;        // SwingStrength H4
input int    InpSwingStrengthH1  = 2;        // SwingStrength H1
input int    InpSwingStrengthM30 = 2;        // SwingStrength M30
input int    InpSwingStrengthM15 = 2;        // SwingStrength M15
input int    InpSwingStrengthM5  = 2;        // SwingStrength M5
input int    InpSwingStrengthM1  = 2;        // SwingStrength M1

input group "Market Structure - Memoria"
input int    InpSwingLookbackBars = 500;     // Velas cerradas analizadas al iniciar (por timeframe)
input int    InpMaxStoredSwings   = 200;     // Máximo de swings / swings estructurales / eventos guardados por timeframe

input group "Liquidity - tolerancia k_TF (tol = k x ATR(14), EXPERIMENTAL)"
input double InpLiqK_H1  = 0.10;             // k H1
input double InpLiqK_M30 = 0.10;             // k M30
input double InpLiqK_M15 = 0.10;             // k M15

input group "Liquidity - horizonte H_TF en velas (EXPERIMENTAL)"
input int    InpLiqHorizonH1  = 500;         // H H1
input int    InpLiqHorizonM30 = 500;         // H M30
input int    InpLiqHorizonM15 = 500;         // H M15

input group "Displacement - k por timeframe (|Close-Open| >= k x ATR(14) anterior, EXPERIMENTAL)"
input double InpDispK_H4  = 1.0;             // k H4
input double InpDispK_H1  = 1.0;             // k H1
input double InpDispK_M30 = 1.0;             // k M30
input double InpDispK_M15 = 1.0;             // k M15
input double InpDispK_M5  = 1.0;             // k M5
input double InpDispK_M1  = 1.0;             // k M1

input group "Entry & Risk (§10–§14)"
input bool          InpEnableTrading     = false;          // Abrir operaciones reales (false = solo señales y registro)
input ENUM_HTF_MODE InpHtfMode           = HTF_H4_AND_H1;  // Contexto HTF exigido (tendencia §2.3)
input int           InpSlBufferPoints    = 0;              // Buffer del SL más allá del extremo del Sweep (puntos)
input int           InpMaxSlPoints       = 0;              // Distancia máxima del SL (puntos, 0 = sin máximo)
input ENUM_TP_MODE  InpTpMode            = TP_FIXED_RR;    // Modo del Take Profit
input double        InpTpRR              = 2.0;            // R del TP fijo (EXPERIMENTAL)
input double        InpLiqMinRR          = 1.0;            // R mínimo del TP por liquidez
input double        InpRiskPercent       = 1.0;            // Riesgo por operación (% del balance)
input int           InpMaxDeviationPoints = 50;            // Desviación máxima de la orden a mercado (puntos)
input int           InpSignalMaxDelaySec = 60;             // Retraso máximo entre la señal y la orden (segundos)
input long          InpMagic             = 20261205;       // Magic number
input ENUM_LOT_MODE InpLotMode           = LOT_RISK_PERCENT; // Modo de lote (§13.3; riesgo % = comportamiento de v0.10.0)
input double        InpFixedLot          = 0.01;           // Lote fijo (solo LOT_FIXED; múltiplo del paso, entre mín y máx)
input double        InpMaxRiskPercent    = 2.0;            // Tope del riesgo real con lote fijo (% del balance, 0 < x <= 10)

input group "Panel (§14.6, §14.7)"
input bool   InpShowPanel    = true;         // Mostrar los paneles (nunca en el tester no visual)
input ENUM_CONFIG_SOURCE InpConfigSource = CONFIG_PANEL; // Origen de lote, riesgo, SL, TP y orden

input group "Diagnóstico visual (§14.8): solo dibuja, no cambia la estrategia"
input bool   InpEnableVisualDiagnostics = true;  // Activar el diagnóstico visual (nunca en el tester no visual)
input bool   InpShowHTF          = true;     // Estructura y tendencia H4 / H1
input bool   InpShowLiquidity    = true;     // Liquidez vigente H1 / M30 / M15
input bool   InpShowSweeps       = true;     // Sweeps
input bool   InpShowCHOCH        = true;     // CHOCH
input bool   InpShowDisplacement = true;     // Displacement
input bool   InpShowFVG          = true;     // FVG y su estado
input bool   InpShowMitigation   = true;     // Mitigaciones
input bool   InpShowEngulfing    = true;     // Engulfing M5
input bool   InpShowEntries      = true;     // Señales, entradas, SL, TP y unión de la cadena
input bool   InpShowOnlyCurrentVisualTF = true;  // true = lo propio del timeframe del gráfico; false = todos
input bool   InpVisualTesterTabs = true;     // Tester visual: una pestaña por timeframe (false = test más rápido)
input int    InpMaxVisualEvents  = 8;        // Eventos recientes que se dibujan por tipo y timeframe (1-100)
input int    InpMaxVisualLevels  = 3;        // Niveles de liquidez por lado y timeframe, los más cercanos (1-20)

input group "Depuración"
input bool   InpLogSwings    = false;        // Imprimir cada swing nuevo en el diario
input bool   InpLogStructure = false;        // Imprimir cada evento de estructura (BOS, rupturas, reemplazos)
input bool   InpLogLiquidity = false;        // Imprimir cada evento de liquidez (SWING, EQH/EQL formado/ampliado)
input bool   InpExportLiquidity = false;     // Exportar velas y eventos de liquidez a CSV (Common\Files\SmartMoneyEA)
input bool   InpLogSweep     = false;        // Imprimir cada Sweep en el diario
input bool   InpExportSweep  = false;        // Exportar Sweeps y unidades a CSV (también exporta las velas de Liquidity)
input bool   InpLogChoch     = false;        // Imprimir cada CHOCH en el diario
input bool   InpExportChoch  = false;        // Exportar velas, eventos de estructura y CHOCH a CSV (los 6 timeframes)
input bool   InpLogDisplacement    = false;  // Imprimir cada Displacement en el diario
input bool   InpExportDisplacement = false;  // Exportar Displacements a CSV (también exporta la estructura y el CHOCH)
input bool   InpLogFvg             = false;  // Imprimir cada FVG en el diario
input bool   InpExportFvg          = false;  // Exportar FVG a CSV (también exporta estructura, CHOCH y Displacement)
input bool   InpLogMitigation      = false;  // Imprimir cada Mitigation en el diario
input bool   InpLogEngulfing       = false;  // Imprimir cada confirmación por Engulfing M5 en el diario
input bool   InpExportConfirmation = false;  // Exportar Mitigation y Engulfing a CSV (también exporta FVG y anteriores)
input bool   InpLogEntry           = false;  // Imprimir cada señal y cada operación en el diario
input bool   InpExportEntry        = false;  // Exportar setups, señales y operaciones a CSV (también exporta todo lo anterior)
input string InpExportTag          = "";     // Prefijo de las exportaciones (vacío = v<versión>_<tester|live>); en vivo se añade la fecha de arranque

//+------------------------------------------------------------------+
//| Timeframes del sistema (orden fijo = orden de actualización)     |
//+------------------------------------------------------------------+
enum ENUM_TF_INDEX
  {
   TF_H4 = 0,
   TF_H1,
   TF_M30,
   TF_M15,
   TF_M5,
   TF_M1,
   TF_COUNT
  };

const ENUM_TIMEFRAMES g_timeframes[TF_COUNT] =
  {
   PERIOD_H4, PERIOD_H1, PERIOD_M30, PERIOD_M15, PERIOD_M5, PERIOD_M1
  };

//+------------------------------------------------------------------+
//| Estado                                                           |
//+------------------------------------------------------------------+
string           g_symbol = "";
int              g_digits = 0;
CMarketStructure g_structure[TF_COUNT];      // swings brutos (§1)
CStructureFeed   g_feed[TF_COUNT];           // estructura (§2)
CChochFeed       g_choch[TF_COUNT];          // CHOCH (§5): uno por timeframe de la estructura (C2)
CDisplacementFeed g_disp[TF_COUNT];          // Displacement (§6): uno por timeframe (C2)
CFvgFeed         g_fvg[TF_COUNT];            // FVG (§7): uno por timeframe
CConfirmationFeed g_confirm;                 // Mitigation (§8) + Engulfing M5 (§9): uno para todos los timeframes
CEntryFeed       g_entry;                    // Entry y riesgo (§10–§14): uno para el símbolo
bool             g_warmupLogged[TF_COUNT];
string           g_exportTag = "";

//--- Liquidity (§3): H1, M30 y M15
#define LIQ_TF_COUNT 3
const int        g_liqTf[LIQ_TF_COUNT] = { TF_H1, TF_M30, TF_M15 };
CLiquidityFeed   g_liq[LIQ_TF_COUNT];
bool             g_liqWarmupLogged[LIQ_TF_COUNT];

//--- Sweep (§4): uno por cada feed de Liquidity, en su mismo timeframe (S2)
CSweepFeed       g_sweep[LIQ_TF_COUNT];

//--- v0.11.0: panel y pausa (§14.6)
CSmartPanel      g_panel;
string           g_pauseVar = "";

//--- v0.12.0: panel de configuración de la entrada (§14.7)
CConfigPanel     g_config;
bool             g_configFromPanel = false;
bool             g_configHold = false;       // tester visual: esperar a APLICAR antes de avanzar
ulong            g_configPoll = 0;           // último sondeo del panel en el tester (reloj real, µs)

//--- v0.13.0: diagnóstico visual (§14.8) y cambio de timeframe del gráfico
CVisualDiagnostics g_visual;
bool             g_chartChange = false;      // OnDeinit por cambio de gráfico: el estado sigue vivo

//+------------------------------------------------------------------+
int OnInit(void)
  {
   //--- copia propia: MT5 reescribe el texto de _Symbol al cambiar el símbolo del gráfico, y una asignación lo comparte
   const string symbol = StringFormat("%s", InpSymbol == "" ? _Symbol : InpSymbol);
   if(g_chartChange)
     {
      g_chartChange = false;
      if(symbol == g_symbol)
        {
         ResumeChart();
         return(INIT_SUCCEEDED);
        }
      Shutdown();                                     // otro símbolo: se cierra el anterior y se empieza de cero
     }
   g_symbol = symbol;

   if(!SymbolSelect(g_symbol, true))
     {
      PrintFormat("SmartMoneyEA - el símbolo '%s' no existe en este broker", g_symbol);
      return(INIT_PARAMETERS_INCORRECT);
     }
   g_digits = (int)SymbolInfoInteger(g_symbol, SYMBOL_DIGITS);

   if(_Period != PERIOD_M1)
      PrintFormat("SmartMoneyEA - gráfico en %s: solo cambia lo que se ve; la estrategia lee siempre H4, H1, M30, M15, M5 y M1",
                  EnumToString(_Period));

   //--- §5: el CHOCH lee los eventos de cada cierre del buffer de la §2, que debe poder guardar
   //    todos los de un mismo cierre (como mucho 2 rupturas + 2 reemplazos)
   if(InpMaxStoredSwings < 4)
     {
      PrintFormat("SmartMoneyEA - InpMaxStoredSwings=%d: debe ser >= 4", InpMaxStoredSwings);
      return(INIT_PARAMETERS_INCORRECT);
     }

   //--- §14.7: de dónde salen los parámetros de ejecución. La validación es la de CEntryFeed (§13.3):
   //    un valor inválido no se corrige en silencio, el EA no arranca
   ExecConfig exec;
   ResolveExecConfig(exec);
   const bool trading = InpEnableTrading || (g_configFromPanel && MQLInfoInteger(MQL_TESTER));

   const bool exportConfirm = InpExportConfirmation || InpExportEntry;
   const bool exportSweep   = InpExportSweep || InpExportEntry;
   string exportTag = (InpExportTag != "") ? InpExportTag
                      : StringFormat("v%s_%s", SMARTMONEYEA_VERSION, MQLInfoInteger(MQL_TESTER) ? "tester" : "live");
   if(!MQLInfoInteger(MQL_TESTER))                  // en vivo, cada arranque escribe sus propios archivos
     {
      string stamp = TimeToString(TimeCurrent(), TIME_DATE | TIME_MINUTES);
      StringReplace(stamp, ".", "");
      StringReplace(stamp, ":", "");
      StringReplace(stamp, " ", "_");
      exportTag += "_" + stamp;
     }
   g_exportTag = exportTag;

   const int strengths[TF_COUNT] =
     {
      InpSwingStrengthH4, InpSwingStrengthH1, InpSwingStrengthM30,
      InpSwingStrengthM15, InpSwingStrengthM5, InpSwingStrengthM1
     };

   const double dispK[TF_COUNT] =
     {
      InpDispK_H4, InpDispK_H1, InpDispK_M30, InpDispK_M15, InpDispK_M5, InpDispK_M1
     };

   for(int i = 0; i < TF_COUNT; i++)
     {
      if(!g_structure[i].Init(g_symbol, g_timeframes[i], strengths[i],
                              InpSwingLookbackBars, InpMaxStoredSwings))
         return(INIT_PARAMETERS_INCORRECT);
      if(!g_feed[i].Init(GetPointer(g_structure[i]), InpMaxStoredSwings, InpMaxStoredSwings))
         return(INIT_PARAMETERS_INCORRECT);
      if(!g_choch[i].Init(GetPointer(g_feed[i]), g_digits, InpExportChoch || InpExportDisplacement || InpExportFvg || exportConfirm,
                          exportTag))
         return(INIT_PARAMETERS_INCORRECT);
      if(!g_disp[i].Init(GetPointer(g_choch[i]), dispK[i], InpExportDisplacement || InpExportFvg || exportConfirm))
         return(INIT_PARAMETERS_INCORRECT);
      if(!g_fvg[i].Init(GetPointer(g_disp[i]), InpExportFvg || exportConfirm))
         return(INIT_PARAMETERS_INCORRECT);
      g_warmupLogged[i] = false;
     }
   //--- Mitigation + Engulfing M5 (§8, §9): recibe los FVG y CHOCH de los 6 timeframes
   if(!g_confirm.Init(g_symbol, g_digits, exportConfirm, exportTag))
      return(INIT_PARAMETERS_INCORRECT);
   for(int i = 0; i < TF_COUNT; i++)
      if(!g_confirm.AddSource(GetPointer(g_choch[i]), GetPointer(g_fvg[i])))
         return(INIT_PARAMETERS_INCORRECT);

   const double liqK[LIQ_TF_COUNT] = { InpLiqK_H1, InpLiqK_M30, InpLiqK_M15 };
   const int    liqH[LIQ_TF_COUNT] = { InpLiqHorizonH1, InpLiqHorizonM30, InpLiqHorizonM15 };
   for(int j = 0; j < LIQ_TF_COUNT; j++)
     {
      const int i = g_liqTf[j];
      if(!g_liq[j].Init(g_symbol, g_timeframes[i], strengths[i], liqK[j], liqH[j],
                        InpSwingLookbackBars, InpExportLiquidity || exportSweep, exportTag))
         return(INIT_PARAMETERS_INCORRECT);
      g_liqWarmupLogged[j] = false;
      if(!g_sweep[j].Init(GetPointer(g_liq[j]), exportSweep))
         return(INIT_PARAMETERS_INCORRECT);
      //--- §3.6: el buffer compartido de la Fase 1 (InpMaxStoredSwings) no limita a Liquidity
      const int needed = CLiquidityEngine::RequiredSwingCapacity(g_liq[j].Lookback(), strengths[i]);
      PrintFormat("SmartMoneyEA - Liquidity %s: k=%.2f H=%d | escaneo=%d velas, buffer propio de swings=%d (peor caso %d)%s",
                  EnumToString(g_timeframes[i]), liqK[j], liqH[j], g_liq[j].Lookback(), g_liq[j].SwingCapacity(), needed,
                  needed > InpMaxStoredSwings ? StringFormat(" | InpMaxStoredSwings=%d no bastaría", InpMaxStoredSwings) : "");
     }

   //--- Entry y riesgo (§10–§14): se cuelga del flujo M1/M5 de g_confirm
   EntryConfig ec;
   ec.trading         = trading;
   ec.htfMode         = InpHtfMode;
   ec.magic           = InpMagic;
   ec.log             = InpLogEntry;
   ec.bufferPoints    = exec.bufferPoints;
   ec.maxSlPoints     = exec.maxSlPoints;
   ec.tpMode          = exec.tpMode;
   ec.rr              = exec.rr;
   ec.liqMinRR        = exec.liqMinRR;
   ec.riskPercent     = exec.riskPercent;
   ec.deviationPoints = exec.deviationPoints;
   ec.maxDelaySeconds = exec.maxDelaySeconds;
   ec.lotMode         = exec.lotMode;
   ec.fixedLot        = exec.fixedLot;
   ec.maxRiskPercent  = exec.maxRiskPercent;
   g_entry.SetConfigFromPanel(g_configFromPanel);
   if(!g_entry.Init(g_symbol, g_digits, ec, InpExportEntry, exportTag, GetPointer(g_confirm)) ||
      !g_entry.SetSources(GetPointer(g_choch[TF_M1]), GetPointer(g_fvg[TF_M1]), GetPointer(g_choch[TF_H4]), GetPointer(g_choch[TF_H1])) ||
      !g_entry.SetDisplacementSource(GetPointer(g_disp[TF_M1])))
      return(INIT_PARAMETERS_INCORRECT);
   for(int j = 0; j < LIQ_TF_COUNT; j++)
      if(!g_entry.AddSweepSource(GetPointer(g_sweep[j])))
         return(INIT_PARAMETERS_INCORRECT);
   PrintFormat("SmartMoneyEA - Entry: trading=%s, HTF=%s, SL buffer=%I64d, SL máx=%I64d, TP=%s (%.2f R / liquidez mín %.2f R), riesgo=%.2f%%",
               trading ? "sí" : "no", EnumToString(InpHtfMode), exec.bufferPoints, exec.maxSlPoints, EnumToString(exec.tpMode),
               exec.rr, exec.liqMinRR, exec.riskPercent);
   if(exec.lotMode == LOT_FIXED)
      PrintFormat("SmartMoneyEA - Lote: FIJO %.2f con tope de riesgo real %.2f%% del balance (sin entrada si lo supera)",
                  exec.fixedLot, exec.maxRiskPercent);
   else
      PrintFormat("SmartMoneyEA - Lote: riesgo %.2f%% del balance (hacia abajo al paso; sin entrada bajo el lote mínimo)", exec.riskPercent);

   if(MQLInfoInteger(MQL_TESTER) && !trading)
      Print("SmartMoneyEA - ATENCIÓN: InpEnableTrading=false: el backtest solo registra señales, no abrirá operaciones");

   //--- §14.6: pausa persistente por magic y símbolo (fuera del tester). Un reinicio nunca reanuda solo.
   g_pauseVar = StringFormat("SMEA_PAUSED_%I64d_%s", InpMagic, g_symbol);
   if(!MQLInfoInteger(MQL_TESTER) && GlobalVariableCheck(g_pauseVar) && GlobalVariableGet(g_pauseVar) != 0.0)
     {
      g_entry.SetPaused(true);
      PrintFormat("SmartMoneyEA - AVISO: pausa activa recuperada (%s): no se abrirán operaciones nuevas hasta reanudar desde el panel%s",
                  g_pauseVar, InpEnableTrading ? "" : " (sin efecto: InpEnableTrading = false)");
     }
   if(InpShowPanel && (!MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_VISUAL_MODE)))
     {
      if(g_panel.Create(ChartID(), StringFormat("SmartMoneyEA v%s  %s", SMARTMONEYEA_VERSION, g_symbol)))
         UpdatePanel();
      else
         Print("SmartMoneyEA - no se pudo crear el panel (el EA sigue sin él)");
     }
   CreateConfigPanel(exec);
   CreateVisuals();
   StartTimer();

   PrintFormat("SmartMoneyEA v%s iniciado | símbolo=%s | N[H4,H1,M30,M15,M5,M1]=[%d,%d,%d,%d,%d,%d] | lookback=%d maxSwings=%d",
               SMARTMONEYEA_VERSION, g_symbol,
               strengths[TF_H4], strengths[TF_H1], strengths[TF_M30],
               strengths[TF_M15], strengths[TF_M5], strengths[TF_M1],
               InpSwingLookbackBars, InpMaxStoredSwings);
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
//| v0.10.0: inputs y calentamientos para los metadatos de Research   |
//+------------------------------------------------------------------+
string RunInfo(void)
  {
   string s = StringFormat("ea_version,%s\nexport_tag,%s\n", SMARTMONEYEA_VERSION, g_exportTag);
   s += StringFormat("InpSwingStrengthH4,%d\nInpSwingStrengthH1,%d\nInpSwingStrengthM30,%d\nInpSwingStrengthM15,%d\n"
                     "InpSwingStrengthM5,%d\nInpSwingStrengthM1,%d\nInpSwingLookbackBars,%d\nInpMaxStoredSwings,%d\n",
                     InpSwingStrengthH4, InpSwingStrengthH1, InpSwingStrengthM30, InpSwingStrengthM15, InpSwingStrengthM5,
                     InpSwingStrengthM1, InpSwingLookbackBars, InpMaxStoredSwings);
   s += StringFormat("InpLiqK_H1,%.17g\nInpLiqK_M30,%.17g\nInpLiqK_M15,%.17g\nInpLiqHorizonH1,%d\nInpLiqHorizonM30,%d\n"
                     "InpLiqHorizonM15,%d\n", InpLiqK_H1, InpLiqK_M30, InpLiqK_M15, InpLiqHorizonH1, InpLiqHorizonM30, InpLiqHorizonM15);
   s += StringFormat("InpDispK_H4,%.17g\nInpDispK_H1,%.17g\nInpDispK_M30,%.17g\nInpDispK_M15,%.17g\nInpDispK_M5,%.17g\n"
                     "InpDispK_M1,%.17g\n", InpDispK_H4, InpDispK_H1, InpDispK_M30, InpDispK_M15, InpDispK_M5, InpDispK_M1);
   s += StringFormat("InpEnableTrading,%d\nInpHtfMode,%d\nInpSlBufferPoints,%d\nInpMaxSlPoints,%d\nInpTpMode,%d\nInpTpRR,%.17g\n"
                     "InpLiqMinRR,%.17g\nInpRiskPercent,%.17g\nInpMaxDeviationPoints,%d\nInpSignalMaxDelaySec,%d\nInpMagic,%I64d\n",
                     InpEnableTrading ? 1 : 0, (int)InpHtfMode, InpSlBufferPoints, InpMaxSlPoints, (int)InpTpMode, InpTpRR, InpLiqMinRR,
                     InpRiskPercent, InpMaxDeviationPoints, InpSignalMaxDelaySec, InpMagic);
   s += StringFormat("InpLotMode,%d\nInpFixedLot,%.17g\nInpMaxRiskPercent,%.17g\nInpShowPanel,%d\n", (int)InpLotMode, InpFixedLot,
                     InpMaxRiskPercent, InpShowPanel ? 1 : 0);
   for(int i = 0; i < TF_COUNT; i++)
      s += StringFormat("structure_warmup_%s,%I64d\n", EnumToString(g_timeframes[i]), (long)g_feed[i].Engine().WarmupBarTime());
   for(int j = 0; j < LIQ_TF_COUNT; j++)
      s += StringFormat("liquidity_warmup_%s,%I64d\n", EnumToString(g_timeframes[g_liqTf[j]]), (long)g_liq[j].Engine().WarmupEndTime());
   return(s);
  }

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   EventKillTimer();
   //--- v0.13.0: al cambiar el timeframe del gráfico MT5 llama a OnDeinit y OnInit pero conserva las variables.
   //    Motores, señales, posición, exportaciones y objetos siguen como están; OnInit solo reanuda.
   if(reason == REASON_CHARTCHANGE)
     {
      g_chartChange = true;
      return;
     }
   Shutdown();
  }

void StartTimer(void)
  {
   if(g_panel.Created() || g_config.Created() || g_visual.Created())
      EventSetTimer(1);
  }

void ResumeChart(void)
  {
   StartTimer();
   UpdatePanel();
   g_config.Place();
   g_visual.Update(true);
   PrintFormat("SmartMoneyEA - gráfico en %s: el EA continúa sin reiniciarse (%d señales, %d elementos y %d objetos visuales)",
               EnumToString(_Period), g_entry.Engine().SignalCount(), g_visual.Items(), g_visual.Objects());
  }

//+------------------------------------------------------------------+
//| v0.13.0 (§14.8): diagnóstico visual. Solo lee los motores          |
//+------------------------------------------------------------------+
void CreateVisuals(void)
  {
   if(!InpEnableVisualDiagnostics || (MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE)))
      return;
   DiagConfig c;
   c.htf           = InpShowHTF;
   c.liquidity     = InpShowLiquidity;
   c.sweeps        = InpShowSweeps;
   c.choch         = InpShowCHOCH;
   c.disp          = InpShowDisplacement;
   c.fvg           = InpShowFVG;
   c.mitigation    = InpShowMitigation;
   c.engulfing     = InpShowEngulfing;
   c.entries       = InpShowEntries;
   c.panel         = InpShowPanel;
   c.onlyCurrentTf = InpShowOnlyCurrentVisualTF;
   c.testerTabs    = InpVisualTesterTabs;
   c.maxEvents     = MathMax(1, MathMin(100, InpMaxVisualEvents));
   c.maxLevels     = MathMax(1, MathMin(20, InpMaxVisualLevels));
   CDiagModel *m = g_visual.Model();
   m.Setup(g_symbol, g_digits, c);
   for(int i = 0; i < TF_COUNT; i++)
      m.SetTimeframe(g_timeframes[i], GetPointer(g_feed[i]), g_choch[i].Engine(), g_disp[i].Engine(), g_fvg[i].Engine());
   for(int j = 0; j < LIQ_TF_COUNT; j++)
      m.SetSweep(g_sweep[j].Engine());
   m.SetChain(GetPointer(g_confirm), GetPointer(g_entry));
   if(!g_visual.Create(ChartID(), g_symbol, g_digits, c))
      Print("SmartMoneyEA - no se pudo crear el diagnóstico visual (el EA sigue sin él)");
  }

//--- cierre definitivo: resúmenes del diario, exportaciones y objetos
void Shutdown(void)
  {
   if(MQLInfoInteger(MQL_TESTER))
      g_visual.Update(true);                          // último estado del test, que se queda dibujado
   g_visual.Destroy();
   g_panel.Destroy();
   g_config.Destroy();
   for(int i = 0; i < TF_COUNT; i++)
     {
      CStructureEngine *engine = g_feed[i].Engine();
      const datetime warmup = engine.WarmupBarTime();
      PrintFormat("SmartMoneyEA - %s: %d swings en memoria | estructura: %d swings, %I64d eventos, tendencia=%s, salida de UNDEFINED=%s",
                  EnumToString(g_timeframes[i]), g_structure[i].Count(),
                  engine.SequenceCount(), engine.TotalEvents(),
                  StructureTrendToString(engine.Trend()),
                  warmup == 0 ? "no" : TimeToString(warmup, TIME_DATE | TIME_MINUTES));

      CChochEngine *ch = g_choch[i].Engine();
      PrintFormat("SmartMoneyEA - CHOCH %s: %I64d CHOCH | rupturas recibidas: %I64d contrarias, %I64d iniciales, %I64d BOS | "
                  "anomalías=%I64d, alertas de capacidad=%I64d, desajustes de calentamiento=%I64d, alertas de exportación=%I64d",
                  EnumToString(ch.Timeframe()), ch.TotalEvents(), ch.ContraryReceived(), ch.InitialReceived(),
                  ch.BosReceived(), ch.Anomalies(), g_choch[i].CapacityAlerts(), g_choch[i].WarmupMismatches(),
                  g_choch[i].ExportAlerts());
      g_choch[i].Finish();

      CDisplacementEngine *de = g_disp[i].Engine();
      PrintFormat("SmartMoneyEA - Displacement %s: k=%.2f | %I64d velas (%I64d de cebado), %I64d displacements, %I64d ligados a un CHOCH | "
                  "anomalías=%I64d, alertas de datos=%I64d",
                  EnumToString(de.Timeframe()), de.K(), de.BarsProcessed(), g_disp[i].PrimedBars(), de.TotalEvents(),
                  de.Linked(), de.Anomalies(), g_disp[i].DataAlerts());
      g_disp[i].Finish();

      CFvgEngine *fe = g_fvg[i].Engine();
      PrintFormat("SmartMoneyEA - FVG %s: %I64d velas (%I64d de cebado), %I64d FVG, %I64d con Displacement en la vela 2, "
                  "%I64d ligados a un CHOCH | anomalías=%I64d, alertas del cebado=%I64d",
                  EnumToString(fe.Timeframe()), fe.BarsProcessed(), fe.PrimedBars(), fe.TotalEvents(),
                  fe.WithDisplacement(), fe.ChochLinked(), fe.Anomalies(), g_disp[i].ListenerAlerts());
      g_fvg[i].Finish();
     }
   g_confirm.Finish();                                // procesa lo pendiente antes del resumen
     {
      CMitigationEngine *me = g_confirm.Mitigation();
      CEngulfingEngine  *ee = g_confirm.Engulfing();
      PrintFormat("SmartMoneyEA - Mitigation: desde %s, %I64d velas M1, %I64d FVG registrados, %d mitigaciones, %d invalidaciones | "
                  "Engulfing M5: %I64d velas, %d engulfings, %d confirmaciones | anomalías=%I64d, alertas de datos=%I64d, reinicios de fuentes=%I64d",
                  g_confirm.StartTime() == 0 ? "-" : TimeToString(g_confirm.StartTime(), TIME_DATE | TIME_MINUTES),
                  me.BarsProcessed(), me.FvgsRegistered(), me.MitigationCount(), me.InvalidationCount(),
                  ee.BarsProcessed(), ee.EngulfingCount(), ee.LinkCount(), me.Anomalies() + ee.Anomalies(),
                  g_confirm.DataAlerts(), g_confirm.SourceResets());
     }
   g_entry.SetRunInfo(RunInfo());
   g_entry.Finish();
     {
      CSetupEngine *se = g_entry.Engine();
      PrintFormat("SmartMoneyEA - Entry: %d Sweeps, %d CHOCH M1, %d señales | operaciones: %I64d abiertas, %d cerradas (suma %.2f R) | "
                  "descartadas: calentamiento/HTF=%I64d, históricas=%I64d, posición abierta=%I64d, tardías=%I64d, SL/TP/lote/margen=%I64d, "
                  "fallo de orden=%I64d, solo señal=%I64d | anomalías=%I64d, alertas de datos=%I64d, reinicios de fuentes=%I64d",
                  se.SweepCount(), se.SetupCount(), se.SignalCount(), g_entry.ExecCount(EXEC_OPENED), g_entry.Trades(), g_entry.SumR(),
                  g_entry.ExecCount(EXEC_NOT_TRIGGERED), g_entry.ExecCount(EXEC_HISTORICAL), g_entry.ExecCount(EXEC_POSITION_OPEN),
                  g_entry.ExecCount(EXEC_STALE),
                  g_entry.ExecCount(EXEC_PRICE_BEYOND_SL) + g_entry.ExecCount(EXEC_SL_TOO_CLOSE) + g_entry.ExecCount(EXEC_SL_TOO_FAR) +
                  g_entry.ExecCount(EXEC_TP_TOO_CLOSE) + g_entry.ExecCount(EXEC_NO_LIQUIDITY) + g_entry.ExecCount(EXEC_LIQ_TOO_CLOSE) +
                  g_entry.ExecCount(EXEC_LOT_BELOW_MIN) + g_entry.ExecCount(EXEC_RISK_ABOVE_MAX) + g_entry.ExecCount(EXEC_NO_MARGIN),
                  g_entry.ExecCount(EXEC_ORDER_FAILED), g_entry.ExecCount(EXEC_SIGNAL_ONLY), se.Anomalies(), g_entry.DataAlerts(),
                  g_entry.SourceResets());
     }
   for(int j = 0; j < LIQ_TF_COUNT; j++)
     {
      CLiquidityEngine *liq = g_liq[j].Engine();
      const datetime end = liq.WarmupEndTime();
      PrintFormat("SmartMoneyEA - Liquidity %s: %I64d velas, %d swings, %d pools, %I64d eventos, fin de calentamiento=%s, alertas de capacidad=%I64d",
                  EnumToString(liq.Timeframe()), liq.BarsProcessed(), liq.SwingCount(), liq.PoolCount(),
                  liq.TotalEvents(), end == 0 ? "no" : TimeToString(end, TIME_DATE | TIME_MINUTES),
                  g_liq[j].CapacityAlerts());
      g_liq[j].Finish();

      CSweepEngine *sw = g_sweep[j].Engine();
      PrintFormat("SmartMoneyEA - Sweep %s: %d unidades (versiones), %I64d primeros cruces, %I64d sweeps, %d unidades sin cruzar vigentes, anomalías=%I64d",
                  EnumToString(sw.Timeframe()), sw.UnitCount(), sw.Crossings(), sw.TotalEvents(),
                  sw.OpenUnitCount(), sw.Anomalies());
      g_sweep[j].Finish();
     }
   g_entry.PrintTesterSummary();                      // v0.11.1: lo último del diario del tester
  }

//+------------------------------------------------------------------+
//| v0.11.0 (§14.6): panel. Fuera de OnTick: no altera el flujo de     |
//| señales. Solo lee g_entry.GetStatus() y solo puede pausar/reanudar.|
//+------------------------------------------------------------------+
void UpdatePanel(void)
  {
   if(!g_panel.Created())
      return;
   EntryStatus st;
   g_entry.GetStatus(st);
   g_panel.Update(st);
  }

//+------------------------------------------------------------------+
//| v0.12.0 (§14.7): configuración de la entrada desde el panel        |
//+------------------------------------------------------------------+
void ExecFromInputs(ExecConfig &c)
  {
   c.lotMode         = InpLotMode;
   c.riskPercent     = InpRiskPercent;
   c.fixedLot        = InpFixedLot;
   c.maxRiskPercent  = InpMaxRiskPercent;
   c.bufferPoints    = InpSlBufferPoints;
   c.maxSlPoints     = InpMaxSlPoints;
   c.tpMode          = InpTpMode;
   c.rr              = InpTpRR;
   c.liqMinRR        = InpLiqMinRR;
   c.deviationPoints = InpMaxDeviationPoints;
   c.maxDelaySeconds = InpSignalMaxDelaySec;
  }

//--- una cuenta con trading activo guarda su propia configuración: la de los backtests nunca le llega
bool LiveTrading(void) { return(!MQLInfoInteger(MQL_TESTER) && InpEnableTrading); }

string ConfigFile(void)
  {
   if(!LiveTrading())
      return("tester_" + g_symbol + ".cfg");
   return(StringFormat("live_%I64d_%I64d_%s.cfg", AccountInfoInteger(ACCOUNT_LOGIN), InpMagic, g_symbol));
  }

//--- en una cuenta con trading, cambiar los inputs después de aplicar en el panel devuelve el mando a los inputs
string ConfigInputsKey(void)
  {
   if(!LiveTrading())
      return("");
   ExecConfig c;
   ExecFromInputs(c);
   return(ExecConfigText(c) + StringFormat(" | %s %s %s", ExecFieldText(XF_RISK, c.riskPercent), ExecFieldText(XF_FIXED_LOT, c.fixedLot),
                                           ExecFieldText(XF_MAX_RISK, c.maxRiskPercent)) +
          StringFormat(" %s %s", ExecFieldText(XF_RR, c.rr), ExecFieldText(XF_LIQ_MIN_RR, c.liqMinRR)));
  }

void ResolveExecConfig(ExecConfig &c)
  {
   ExecFromInputs(c);
   //--- en optimización mandan siempre los inputs: son lo que se optimiza
   g_configFromPanel = (InpConfigSource == CONFIG_PANEL && !MQLInfoInteger(MQL_OPTIMIZATION));
   if(!g_configFromPanel)
     {
      Print("SmartMoneyEA - Configuración de la entrada: INPUTS");
      return;
     }
   ExecConfig f;
   string key;
   bool exists;
   int field;
   if(!ExecConfigLoad(ConfigFile(), f, key, exists))
     {
      PrintFormat("SmartMoneyEA - Configuración de la entrada: PANEL, %s: valores de los inputs", exists ? "ARCHIVO ILEGIBLE" : "nada aplicado todavía");
      return;
     }
   const string e = ExecConfigError(f, SymbolInfoDouble(g_symbol, SYMBOL_VOLUME_STEP), SymbolInfoDouble(g_symbol, SYMBOL_VOLUME_MIN),
                                    SymbolInfoDouble(g_symbol, SYMBOL_VOLUME_MAX), field);
   if(e != "")
      PrintFormat("SmartMoneyEA - Configuración de la entrada: la guardada no es válida (%s: %s): valores de los inputs", ExecFieldLabel(field), e);
   else if(key != ConfigInputsKey())
      Print("SmartMoneyEA - Configuración de la entrada: los inputs cambiaron después de aplicar en el panel: valores de los inputs");
   else
     {
      c = f;
      Print("SmartMoneyEA - Configuración de la entrada: PANEL (última aplicada): " + ExecConfigText(c));
     }
  }

void CreateConfigPanel(const ExecConfig &exec)
  {
   const bool tester = (bool)MQLInfoInteger(MQL_TESTER);
   if(!g_configFromPanel || !InpShowPanel || (tester && !MQLInfoInteger(MQL_VISUAL_MODE)))
      return;
   ExecConfig def;
   ExecFromInputs(def);
   g_config.Setup(exec, def, SymbolInfoDouble(g_symbol, SYMBOL_VOLUME_STEP), tester, LiveTrading());
   g_configHold = tester;
   g_config.SetWaiting(tester);
   if(!g_config.Create(ChartID(), tester ? "CONFIGURACIÓN DEL BACKTEST" : (InpEnableTrading ? "ENTRADA · CUENTA ACTIVA" : "ENTRADA · PRÓXIMO BACKTEST"),
                       g_panel.Created() ? PANEL_H + 10 : 0, 10 + PANEL_W))
     {
      g_configHold = false;
      Print("SmartMoneyEA - no se pudo crear el panel de configuración (el EA sigue con la configuración indicada)");
     }
  }

//--- APLICAR: borrador -> motor de entrada -> archivo
bool ApplyConfig(const bool initial)
  {
   ExecConfig c;
   int field;
   string err;
   if(!g_config.Draft(c, field))
      g_config.Fail(field, "número no válido");
   else if(!g_entry.ApplyExec(c, initial, field, err))
      g_config.Fail(field, err);
   else
     {
      g_entry.GetExec(c);                             // lo que se muestra es lo que quedó en el motor
      const bool saved = ExecConfigSave(ConfigFile(), c, ConfigInputsKey());
      g_config.SetWaiting(false);
      g_config.Applied(c, (saved ? "APLICADO" : "APLICADO (sin guardar)") +
                       (MQLInfoInteger(MQL_TESTER) ? " " + TimeToString(TimeCurrent(), TIME_DATE | TIME_MINUTES) : " " + TimeToString(TimeLocal(), TIME_SECONDS)) +
                       (!MQLInfoInteger(MQL_TESTER) && !InpEnableTrading ? " para el próximo backtest" : ""));
      PrintFormat("SmartMoneyEA - PANEL: configuración aplicada%s: %s", saved ? "" : " (NO se pudo guardar)", ExecConfigText(c));
      g_config.Render();
      UpdatePanel();
      return(true);
     }
   Print("SmartMoneyEA - PANEL: " + g_config.StatusText());
   g_config.Render();
   return(false);
  }

//+------------------------------------------------------------------+
//| Tester visual. El primer evento espera a APLICAR: el reloj simulado|
//| no avanza y no se pierde ninguna señal. Sin Sleep(), que en el     |
//| tester adelanta el tiempo simulado. Después, sondeo cada 50 ms de  |
//| reloj real.                                                        |
//+------------------------------------------------------------------+
void ConfigPanelTick(void)
  {
   if(!g_config.Created() || !MQLInfoInteger(MQL_TESTER))
      return;
   if(g_configHold)
     {
      Print("SmartMoneyEA - PANEL: test en espera; configura la entrada y pulsa APLICAR E INICIAR");
      ChartRedraw();
     }
   do
     {
      const ulong now = GetMicrosecondCount();
      if(now - g_configPoll < 50000)
         continue;
      g_configPoll = now;
      if(g_config.Poll(GetTickCount()) && ApplyConfig(g_configHold))
         g_configHold = false;
     }
   while(g_configHold && !IsStopped());
  }

void OnTimer(void)
  {
   if(MQLInfoInteger(MQL_TESTER))
     {
      //--- el tester emite un evento por segundo SIMULADO (90 000 en un festivo): se dibuja por reloj real
      ConfigPanelTick();
      static ulong last = 0;
      const ulong now = GetMicrosecondCount();
      if(last != 0 && now - last < 200000)
         return;
      last = now;
     }
   UpdatePanel();
   g_visual.Update();
   g_config.Place();
   if(!MQLInfoInteger(MQL_TESTER))
      g_config.Tick(GetTickCount());
  }

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   if(g_config.Created() && !MQLInfoInteger(MQL_TESTER))      // en el tester se sondea (ConfigPanelTick)
     {
      if(id == CHARTEVENT_OBJECT_ENDEDIT && g_config.OnEndEdit(sparam))
         return;
      if(id == CHARTEVENT_OBJECT_CLICK && g_config.OnObjectClick(sparam, GetTickCount()))
        {
         ApplyConfig(false);
         return;
        }
     }
   if(id != CHARTEVENT_OBJECT_CLICK || !g_panel.Created() || !g_panel.IsButton(sparam))
      return;
   const ENUM_PANEL_ACTION a = g_panel.Click(g_entry.Trading(), g_entry.Paused(), GetTickCount());
   if(a == PANEL_PAUSE || a == PANEL_RESUME)
     {
      const bool paused = (a == PANEL_PAUSE);
      g_entry.SetPaused(paused);
      if(!MQLInfoInteger(MQL_TESTER))
        {
         if(paused)
            GlobalVariableSet(g_pauseVar, 1.0);
         else
            GlobalVariableDel(g_pauseVar);
        }
      PrintFormat("SmartMoneyEA - %s desde el panel", paused ? "PAUSA: no se abren operaciones nuevas (la posición abierta sigue con su SL/TP)"
                                                              : "REANUDADO: se vuelven a abrir operaciones nuevas");
     }
   UpdatePanel();
  }

//+------------------------------------------------------------------+
void OnTick(void)
  {
   ConfigPanelTick();

   //--- §14.4: primero la posición abierta y los reintentos de orden
   g_entry.Manage();

   for(int i = 0; i < TF_COUNT; i++)
     {
      const int added = g_structure[i].Update();
      if(added < 0)
         continue;                                   // swings no al día: la estructura espera
      if(added > 0 && InpLogSwings)
         LogNewSwings(g_structure[i], added);

      const int events = g_feed[i].Update();         // CHOCH (§5) se evalúa dentro, vela a vela (g_choch[i])
      if(events > 0 && InpLogStructure)
         LogNewEvents(g_feed[i].Engine(), events);

      const int chochs = g_choch[i].TakeNewEvents();
      if(chochs > 0 && InpLogChoch)
         LogNewChochs(g_choch[i].Engine(), chochs);

      const int disps = g_disp[i].TakeNewEvents();     // Displacement (§6) también se evalúa dentro, vela a vela
      if(disps > 0 && InpLogDisplacement)
         LogNewDisplacements(g_disp[i].Engine(), disps);

      const int fvgs = g_fvg[i].TakeNewEvents();       // FVG (§7) también, después de la §6
      if(fvgs > 0 && InpLogFvg)
         LogNewFvgs(g_fvg[i].Engine(), fvgs);

      LogWarmupOnce(i);
     }

   //--- Liquidity (§3). Cada feed lee sus propios swings (§3.6) y no depende de g_structure[].
   //    Sweep (§4) se evalúa dentro de Update, vela a vela, a través de g_sweep[j] (S3).
   for(int j = 0; j < LIQ_TF_COUNT; j++)
     {
      const int events = g_liq[j].Update();
      if(events > 0 && InpLogLiquidity)
         LogNewLiquidityEvents(g_liq[j].Engine(), events);
      LogLiquidityWarmupOnce(j);

      const int sweeps = g_sweep[j].TakeNewEvents();
      if(sweeps > 0 && InpLogSweep)
         LogNewSweeps(g_sweep[j].Engine(), sweeps);
     }

   //--- Mitigation (§8) y Engulfing M5 (§9), después de todos los timeframes y de los Sweeps.
   //    Entry (§10–§14) se evalúa dentro, vela a vela, a través de g_entry.
   const int mitBefore = g_confirm.Mitigation().MitigationCount();
   const int linkBefore = g_confirm.Engulfing().LinkCount();
   g_confirm.Process();
   if(InpLogMitigation)
      for(int m = mitBefore; m < g_confirm.Mitigation().MitigationCount(); m++)
        {
         MitigationEvent ev;
         if(g_confirm.Mitigation().GetMitigation(m, ev))
            Print(MitigationEventToString(ev, SymbolInfoDouble(g_symbol, SYMBOL_POINT), g_digits));
        }
   if(InpLogEngulfing)
      for(int m = linkBefore; m < g_confirm.Engulfing().LinkCount(); m++)
        {
         EngulfingLink ev;
         if(g_confirm.Engulfing().GetLink(m, ev))
            Print(EngulfingLinkToString(ev));
        }

   g_visual.Update();                                 // §14.8: al final, con la estrategia ya resuelta; solo lee
  }

//+------------------------------------------------------------------+
//| Imprime los 'added' swings más recientes en orden cronológico    |
//+------------------------------------------------------------------+
void LogNewSwings(const CMarketStructure &structure, const int added)
  {
   const int n = MathMin(added, structure.Count());
   for(int k = n - 1; k >= 0; k--)
     {
      SwingPoint s;
      if(structure.GetSwing(k, s))
         Print(SwingToString(s, g_digits));
     }
  }

//+------------------------------------------------------------------+
//| Imprime los 'count' eventos más recientes en orden cronológico   |
//+------------------------------------------------------------------+
void LogNewEvents(CStructureEngine *engine, const int count)
  {
   const int n = MathMin(count, engine.EventCount());
   for(int k = n - 1; k >= 0; k--)
     {
      StructureEvent ev;
      if(engine.GetEvent(k, ev))
         Print(StructureEventToString(ev, g_digits));
     }
  }

//+------------------------------------------------------------------+
//| §2.5: registra una vez la vela en que el timeframe sale de       |
//| UNDEFINED (fin del calentamiento)                                |
//+------------------------------------------------------------------+
void LogWarmupOnce(const int i)
  {
   if(g_warmupLogged[i])
      return;
   CStructureEngine *engine = g_feed[i].Engine();
   if(engine.WarmupBarTime() == 0)
      return;
   g_warmupLogged[i] = true;
   PrintFormat("[%s] WARMUP_END bar=%s confirmedAt=%s trend=%s",
               EnumToString(g_timeframes[i]),
               TimeToString(engine.WarmupBarTime(), TIME_DATE | TIME_MINUTES),
               TimeToString(engine.WarmupConfirmedAt(), TIME_DATE | TIME_MINUTES),
               StructureTrendToString(engine.Trend()));
  }
//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| Imprime los 'count' eventos de liquidez más recientes            |
//+------------------------------------------------------------------+
void LogNewLiquidityEvents(CLiquidityEngine *engine, const int count)
  {
   const int n = MathMin(count, engine.EventCount());
   for(int k = n - 1; k >= 0; k--)
     {
      LiquidityEvent ev;
      if(engine.GetEvent(k, ev))
         Print(LiquidityEventToString(ev, g_digits));
     }
  }

//+------------------------------------------------------------------+
//| §3.7: registra una vez el fin del calentamiento de Liquidity     |
//+------------------------------------------------------------------+
void LogLiquidityWarmupOnce(const int j)
  {
   if(g_liqWarmupLogged[j])
      return;
   CLiquidityEngine *engine = g_liq[j].Engine();
   if(engine.WarmupEndTime() == 0)
      return;
   g_liqWarmupLogged[j] = true;
   PrintFormat("[%s] LIQ_WARMUP_END bar=%s confirmedAt=%s (%I64d velas)",
               EnumToString(engine.Timeframe()),
               TimeToString(engine.WarmupBarTime(), TIME_DATE | TIME_MINUTES),
               TimeToString(engine.WarmupEndTime(), TIME_DATE | TIME_MINUTES), engine.WarmupBars());
  }
//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| Imprime los 'count' Sweeps más recientes en orden cronológico    |
//+------------------------------------------------------------------+
void LogNewSweeps(CSweepEngine *engine, const int count)
  {
   const int n = MathMin(count, engine.EventCount());
   for(int k = n - 1; k >= 0; k--)
     {
      SweepEvent ev;
      if(engine.GetEvent(k, ev))
         Print(SweepEventToString(ev, g_digits));
     }
  }
//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| Imprime los 'count' CHOCH más recientes en orden cronológico     |
//+------------------------------------------------------------------+
void LogNewChochs(CChochEngine *engine, const int count)
  {
   const int n = MathMin(count, engine.EventCount());
   for(int k = n - 1; k >= 0; k--)
     {
      ChochEvent ev;
      if(engine.GetEvent(k, ev))
         Print(ChochEventToString(ev, g_digits));
     }
  }
//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| Imprime los 'count' Displacements más recientes en orden         |
//+------------------------------------------------------------------+
void LogNewDisplacements(CDisplacementEngine *engine, const int count)
  {
   const int n = MathMin(count, engine.EventCount());
   for(int k = n - 1; k >= 0; k--)
     {
      DisplacementEvent ev;
      if(engine.GetEvent(k, ev))
         Print(DisplacementEventToString(ev, g_digits));
     }
  }
//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| Imprime los 'count' FVG más recientes en orden                   |
//+------------------------------------------------------------------+
void LogNewFvgs(CFvgEngine *engine, const int count)
  {
   const int n = MathMin(count, engine.EventCount());
   for(int k = n - 1; k >= 0; k--)
     {
      FvgEvent ev;
      if(engine.GetEvent(k, ev))
         Print(FvgEventToString(ev, g_digits));
     }
  }
//+------------------------------------------------------------------+
