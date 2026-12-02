//+------------------------------------------------------------------+
//|                                                 SmartMoneyEA.mq5 |
//|                                               SmartMoneyEA v0.2.0 |
//|                                                                  |
//|  FASE 2 - Swings (MarketStructure) + estructura HH/HL/LH/LL y BOS |
//|  (StructureEngine) por timeframe.                                 |
//|  ESTE EA NO ABRE NI GESTIONA OPERACIONES.                         |
//|                                                                  |
//|  Rol del EA: orquestador. Lee inputs, crea por timeframe un       |
//|  CMarketStructure (swings) y un CStructureFeed (estructura), los  |
//|  actualiza y registra en el diario. No contiene reglas.           |
//+------------------------------------------------------------------+
#property copyright   "SmartMoneyEA"
#property version     "0.20"
#property description "SmartMoneyEA v0.2.0 - Fase 2: swings + estructura HH/HL/LH/LL y BOS multi-timeframe."
#property description "No abre operaciones."

#include <SmartMoneyEA\StructureFeed.mqh>

#define SMARTMONEYEA_VERSION "0.2.0"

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

input group "Depuración"
input bool   InpLogSwings    = false;        // Imprimir cada swing nuevo en el diario
input bool   InpLogStructure = false;        // Imprimir cada evento de estructura (BOS, rupturas, reemplazos)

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
bool             g_warmupLogged[TF_COUNT];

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

   const int strengths[TF_COUNT] =
     {
      InpSwingStrengthH4, InpSwingStrengthH1, InpSwingStrengthM30,
      InpSwingStrengthM15, InpSwingStrengthM5, InpSwingStrengthM1
     };

   for(int i = 0; i < TF_COUNT; i++)
     {
      if(!g_structure[i].Init(g_symbol, g_timeframes[i], strengths[i],
                              InpSwingLookbackBars, InpMaxStoredSwings))
         return(INIT_PARAMETERS_INCORRECT);
      if(!g_feed[i].Init(GetPointer(g_structure[i]), InpMaxStoredSwings, InpMaxStoredSwings))
         return(INIT_PARAMETERS_INCORRECT);
      g_warmupLogged[i] = false;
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

      const int events = g_feed[i].Update();
      if(events > 0 && InpLogStructure)
         LogNewEvents(g_feed[i].Engine(), events);

      LogWarmupOnce(i);
     }

   //--- Fases siguientes (Liquidity, Sweep, CHOCH, ...) leerán g_structure[] y g_feed[] aquí.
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
