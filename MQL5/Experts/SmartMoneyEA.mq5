//+------------------------------------------------------------------+
//|                                                 SmartMoneyEA.mq5 |
//|                                               SmartMoneyEA v0.8.0 |
//|                                                                  |
//|  FASE 8 - Swings (MarketStructure) + estructura HH/HL/LH/LL y BOS |
//|  (StructureEngine) por timeframe + formación de Liquidity         |
//|  (SWING_HIGH/LOW, EQH/EQL) en H1, M30 y M15 (LiquidityEngine) +   |
//|  Sweep de esas unidades en su propio timeframe (SweepEngine) +    |
//|  CHOCH en cada timeframe de la estructura (ChochEngine) +         |
//|  Displacement en esos mismos timeframes (DisplacementEngine) +    |
//|  FVG en esos mismos timeframes (FvgEngine) + Mitigation de todos  |
//|  los FVG con velas M1 (MitigationEngine) + Engulfing M5 que        |
//|  confirma cada mitigación (EngulfingEngine). Sin entradas.         |
//|  ESTE EA NO ABRE NI GESTIONA OPERACIONES.                         |
//|                                                                  |
//|  Rol del EA: orquestador. Lee inputs, crea por timeframe un       |
//|  CMarketStructure (swings), un CStructureFeed (estructura) con su |
//|  CChochFeed (CHOCH), CDisplacementFeed y CFvgFeed, y en H1/M30/M15 un CLiquidityFeed (liquidez) |
//|  con su CSweepFeed (Sweep); los actualiza y registra en el        |
//|  diario. No contiene reglas.                                      |
//+------------------------------------------------------------------+
#property copyright   "SmartMoneyEA"
#property version     "0.80"
#property description "SmartMoneyEA v0.8.0 - Fase 8: estructura + liquidez + Sweep + CHOCH + Displacement + FVG + Mitigation + Engulfing M5."
#property description "No abre operaciones."

#include <SmartMoneyEA\StructureFeed.mqh>
#include <SmartMoneyEA\SweepFeed.mqh>
#include <SmartMoneyEA\ConfirmationFeed.mqh>

#define SMARTMONEYEA_VERSION "0.8.0"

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
bool             g_warmupLogged[TF_COUNT];

//--- Liquidity (§3): H1, M30 y M15
#define LIQ_TF_COUNT 3
const int        g_liqTf[LIQ_TF_COUNT] = { TF_H1, TF_M30, TF_M15 };
CLiquidityFeed   g_liq[LIQ_TF_COUNT];
bool             g_liqWarmupLogged[LIQ_TF_COUNT];

//--- Sweep (§4): uno por cada feed de Liquidity, en su mismo timeframe (S2)
CSweepFeed       g_sweep[LIQ_TF_COUNT];

//+------------------------------------------------------------------+
int OnInit(void)
  {
   g_symbol = (InpSymbol == "") ? _Symbol : InpSymbol;

   if(!SymbolSelect(g_symbol, true))
     {
      PrintFormat("SmartMoneyEA - el símbolo '%s' no existe en este broker", g_symbol);
      return(INIT_PARAMETERS_INCORRECT);
     }
   g_digits = (int)SymbolInfoInteger(g_symbol, SYMBOL_DIGITS);

   if(_Period != PERIOD_M1)
      PrintFormat("SmartMoneyEA - AVISO: el EA está diseñado para ejecutarse en M1 (gráfico actual: %s)",
                  EnumToString(_Period));

   //--- §5: el CHOCH lee los eventos de cada cierre del buffer de la §2, que debe poder guardar
   //    todos los de un mismo cierre (como mucho 2 rupturas + 2 reemplazos)
   if(InpMaxStoredSwings < 4)
     {
      PrintFormat("SmartMoneyEA - InpMaxStoredSwings=%d: debe ser >= 4", InpMaxStoredSwings);
      return(INIT_PARAMETERS_INCORRECT);
     }

   const string exportTag = StringFormat("v%s_%s", SMARTMONEYEA_VERSION,
                                         MQLInfoInteger(MQL_TESTER) ? "tester" : "live");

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
      if(!g_choch[i].Init(GetPointer(g_feed[i]), g_digits, InpExportChoch || InpExportDisplacement || InpExportFvg || InpExportConfirmation,
                          exportTag))
         return(INIT_PARAMETERS_INCORRECT);
      if(!g_disp[i].Init(GetPointer(g_choch[i]), dispK[i], InpExportDisplacement || InpExportFvg || InpExportConfirmation))
         return(INIT_PARAMETERS_INCORRECT);
      if(!g_fvg[i].Init(GetPointer(g_disp[i]), InpExportFvg || InpExportConfirmation))
         return(INIT_PARAMETERS_INCORRECT);
      g_warmupLogged[i] = false;
     }
   //--- Mitigation + Engulfing M5 (§8, §9): recibe los FVG y CHOCH de los 6 timeframes
   if(!g_confirm.Init(g_symbol, g_digits, InpExportConfirmation, exportTag))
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
                        InpSwingLookbackBars, InpExportLiquidity || InpExportSweep, exportTag))
         return(INIT_PARAMETERS_INCORRECT);
      g_liqWarmupLogged[j] = false;
      if(!g_sweep[j].Init(GetPointer(g_liq[j]), InpExportSweep))
         return(INIT_PARAMETERS_INCORRECT);
      //--- §3.6: el buffer compartido de la Fase 1 (InpMaxStoredSwings) no limita a Liquidity
      const int needed = CLiquidityEngine::RequiredSwingCapacity(g_liq[j].Lookback(), strengths[i]);
      PrintFormat("SmartMoneyEA - Liquidity %s: k=%.2f H=%d | escaneo=%d velas, buffer propio de swings=%d (peor caso %d)%s",
                  EnumToString(g_timeframes[i]), liqK[j], liqH[j], g_liq[j].Lookback(), g_liq[j].SwingCapacity(), needed,
                  needed > InpMaxStoredSwings ? StringFormat(" | InpMaxStoredSwings=%d no bastaría", InpMaxStoredSwings) : "");
     }

   PrintFormat("SmartMoneyEA v%s iniciado | símbolo=%s | N[H4,H1,M30,M15,M5,M1]=[%d,%d,%d,%d,%d,%d] | lookback=%d maxSwings=%d",
               SMARTMONEYEA_VERSION, g_symbol,
               strengths[TF_H4], strengths[TF_H1], strengths[TF_M30],
               strengths[TF_M15], strengths[TF_M5], strengths[TF_M1],
               InpSwingLookbackBars, InpMaxStoredSwings);
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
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
  }

//+------------------------------------------------------------------+
void OnTick(void)
  {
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

   //--- Mitigation (§8) y Engulfing M5 (§9), después de todos los timeframes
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

   //--- Fases siguientes leerán g_structure[], g_feed[], g_choch[], g_disp[], g_fvg[], g_liq[] y g_sweep[] aquí.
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
