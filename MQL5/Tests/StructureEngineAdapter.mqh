//+------------------------------------------------------------------+
//|                                       StructureEngineAdapter.mqh |
//|                                                     SmartMoneyEA |
//|  Puente entre los tests de la Fase 2 y CStructureEngine.          |
//|                                                                  |
//|  Traduce un caso de test (pasos = cierres de vela) a llamadas     |
//|  OnBarClose del motor real, y su estado final al formato del      |
//|  framework. Cada paso k se modela como una vela M1:               |
//|    barTime   = BASE + k·60 s                                     |
//|    closeTime = barTime + 60 s                                    |
//|  Los swings del paso k llegan con confirmedAt = closeTime (R1) y  |
//|  la misma hora de vela, como haría un outside bar real (§2.6).    |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_STRUCTURE_ENGINE_ADAPTER_MQH
#define SMARTMONEYEA_STRUCTURE_ENGINE_ADAPTER_MQH

#include "StructureTestFramework.mqh"
#include <SmartMoneyEA\StructureEngine.mqh>

#define ADAPTER_BASE_TIME D'2026.01.05 00:00'
#define ADAPTER_BAR_SECS  60

int AdapterStepOfClose(const datetime closeTime) { return((int)((closeTime - ADAPTER_BASE_TIME) / ADAPTER_BAR_SECS) - 1); }
int AdapterStepOfBar(const datetime barTime)     { return((int)((barTime - ADAPTER_BASE_TIME) / ADAPTER_BAR_SECS)); }

ENUM_TEST_EVENT AdapterEvent(const ENUM_STRUCTURE_EVENT e)
  {
   switch(e)
     {
      case STRUCT_EVENT_BOS:      return(TEST_EVENT_BOS);
      case STRUCT_EVENT_CONTRARY: return(TEST_EVENT_CONTRARY);
      case STRUCT_EVENT_INITIAL:  return(TEST_EVENT_INITIAL);
      default:                    return(TEST_EVENT_REPLACE);
     }
  }

ENUM_TEST_TREND AdapterTrend(const ENUM_STRUCTURE_TREND t)
  {
   switch(t)
     {
      case STRUCT_TREND_UP:   return(TEST_TREND_UP);
      case STRUCT_TREND_DOWN: return(TEST_TREND_DOWN);
      default:                return(TEST_TREND_UNDEFINED);
     }
  }

bool RunStructureEngine(CStructureCase *tc, CStructureResult *out)
  {
   CStructureEngine engine;
   if(!engine.Init(PERIOD_M1, 100000, 100000))
      return(false);

   for(int k = 0; k < tc.StepCount(); k++)
     {
      const datetime barTime   = ADAPTER_BASE_TIME + k * ADAPTER_BAR_SECS;
      const datetime closeTime = barTime + ADAPTER_BAR_SECS;

      SwingPoint batch[];
      int n = 0;
      for(int i = 0; i < ArraySize(tc.swings); i++)
        {
         if(tc.swings[i].step != k)
            continue;
         ArrayResize(batch, n + 1);
         batch[n].type        = tc.swings[i].type;
         batch[n].timeframe   = PERIOD_M1;
         batch[n].time        = barTime;
         batch[n].price       = tc.swings[i].price;
         batch[n].strength    = 0;
         batch[n].confirmedAt = closeTime;
         batch[n].label       = STRUCTURE_NONE;
         n++;
        }
      if(engine.OnBarClose(barTime, closeTime, tc.closes[k], batch, n) < 0)
         return(false);
     }

   for(int i = engine.SequenceCount() - 1; i >= 0; i--)          // del más antiguo al más reciente
     {
      StructureSwing s;
      engine.GetSequenceSwing(i, s);
      out.AddSwing(s.swing.type, s.swing.price, s.swing.label, AdapterStepOfClose(s.swing.confirmedAt));
     }
   for(int i = engine.EventCount() - 1; i >= 0; i--)
     {
      StructureEvent e;
      engine.GetEvent(i, e);
      out.AddEvent(AdapterStepOfBar(e.barTime), AdapterEvent(e.type), e.direction, e.level, e.replacedLevel);
     }
   out.trend      = AdapterTrend(engine.Trend());
   out.warmupStep = (engine.WarmupBarTime() == 0) ? -1 : AdapterStepOfBar(engine.WarmupBarTime());
   return(true);
  }

#endif // SMARTMONEYEA_STRUCTURE_ENGINE_ADAPTER_MQH
//+------------------------------------------------------------------+
