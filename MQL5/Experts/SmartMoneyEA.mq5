//+------------------------------------------------------------------+
//|                                                 SmartMoneyEA.mq5 |
//|                                               SmartMoneyEA v0.1.0 |
//|                                                                  |
//|  FASE 1 - Infraestructura + detección de swings (MarketStructure).|
//|  ESTE EA NO ABRE NI GESTIONA OPERACIONES.                         |
//|                                                                  |
//|  Rol del EA: orquestador. Lee inputs, crea un CMarketStructure    |
//|  por timeframe y los actualiza. No contiene lógica de detección.  |
//+------------------------------------------------------------------+
#property copyright   "SmartMoneyEA"
#property version     "0.10"
#property description "SmartMoneyEA v0.1.0 - Fase 1: detección de Swing High / Swing Low multi-timeframe."
#property description "No abre operaciones."

#include <SmartMoneyEA\MarketStructure.mqh>

#define SMARTMONEYEA_VERSION "0.1.0"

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
input int    InpMaxStoredSwings   = 200;     // Máximo de swings guardados por timeframe

input group "Depuración"
input bool   InpLogSwings = false;           // Imprimir cada swing nuevo en el diario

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
CMarketStructure g_structure[TF_COUNT];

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
      PrintFormat("SmartMoneyEA - %s: %d swings en memoria",
                  EnumToString(g_timeframes[i]), g_structure[i].Count());
  }

//+------------------------------------------------------------------+
void OnTick(void)
  {
   for(int i = 0; i < TF_COUNT; i++)
     {
      const int added = g_structure[i].Update();
      if(added > 0 && InpLogSwings)
         LogNewSwings(g_structure[i], added);
     }

   //--- Fases siguientes (Liquidity, Sweep, CHOCH, ...) leerán g_structure[] aquí.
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
