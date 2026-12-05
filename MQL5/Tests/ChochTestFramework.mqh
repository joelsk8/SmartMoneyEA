//+------------------------------------------------------------------+
//|                                           ChochTestFramework.mqh |
//|                                                     SmartMoneyEA |
//|  Infraestructura de tests del CHOCH (Fase 5).                     |
//|  Especificación: docs/definitions.md §5.                          |
//|                                                                  |
//|  Reutiliza la notación de los casos de la §2 (un paso = cierre de |
//|  una vela: Close + swings brutos confirmados en ese cierre) y los |
//|  pasa por la cadena REAL: CStructureEngine (§2) -> CChochEngine.  |
//|  Además del resultado esperado, cada ejecución comprueba los      |
//|  invariantes de la §5:                                            |
//|    - CHOCH 1:1 con las rupturas contrarias emitidas por la §2     |
//|      (vela, nivel, dirección, confirmedAt, swing roto, etiqueta), |
//|      en el mismo orden;                                           |
//|    - ninguna ruptura inicial es CHOCH;                            |
//|    - confirmedAt = cierre de la vela que rompe (sin look-ahead);  |
//|    - sin anomalías y sin recorte del historial.                   |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_CHOCH_TEST_FRAMEWORK_MQH
#define SMARTMONEYEA_CHOCH_TEST_FRAMEWORK_MQH

#include "StructureTestFramework.mqh"
#include <SmartMoneyEA\StructureEngine.mqh>
#include <SmartMoneyEA\ChochEngine.mqh>

#define CHOCH_TEST_BASE_TIME D'2026.01.05 00:00'
#define CHOCH_TEST_BAR_SECS  60

int ChochStepOfBar(const datetime barTime) { return((int)((barTime - CHOCH_TEST_BASE_TIME) / CHOCH_TEST_BAR_SECS)); }

//--- CHOCH esperado / obtenido, en pasos
struct TestChoch
  {
   int                  step;          // vela que rompe
   int                  direction;     // +1 / -1
   double               level;
   int                  swingStep;     // paso en que se confirmó el swing roto
   ENUM_STRUCTURE_LABEL label;         // etiqueta del swing roto
   bool                 inWarmup;
  };

class CChochResult
  {
public:
   TestChoch         chochs[];

   void              Add(const int step, const int direction, const double level, const int swingStep,
                         const ENUM_STRUCTURE_LABEL label, const bool inWarmup)
     {
      const int n = ArraySize(chochs);
      ArrayResize(chochs, n + 1);
      chochs[n].step      = step;
      chochs[n].direction = direction;
      chochs[n].level     = level;
      chochs[n].swingStep = swingStep;
      chochs[n].label     = label;
      chochs[n].inWarmup  = inWarmup;
     }
  };

//+------------------------------------------------------------------+
//| Caso: entradas de la §2 + CHOCH esperados                        |
//+------------------------------------------------------------------+
class CChochCase : public CStructureCase
  {
public:
   CChochResult      expectedChoch;

                     CChochCase(const string caseName, const string caseRule) : CStructureCase(caseName, caseRule) {}

   void              ExpectChoch(const int step, const int direction, const double level, const int swingStep,
                                 const ENUM_STRUCTURE_LABEL label)
     { expectedChoch.Add(step, direction, level, swingStep, label, false); }
  };

string TestChochToStr(const TestChoch &c)
  {
   return(StringFormat("paso=%d dir=%+d nivel=%.2f swing=paso %d %s%s", c.step, c.direction, c.level, c.swingStep,
                       EnumToString(c.label), c.inWarmup ? " (calentamiento)" : ""));
  }

bool CompareChochResult(CChochResult *exp, CChochResult *got, string &why)
  {
   const int n = ArraySize(exp.chochs);
   if(ArraySize(got.chochs) != n)
     {
      why = StringFormat("CHOCH: esperados %d, obtenidos %d", n, ArraySize(got.chochs));
      return(false);
     }
   for(int i = 0; i < n; i++)
     {
      if(exp.chochs[i].step != got.chochs[i].step || exp.chochs[i].direction != got.chochs[i].direction ||
         !TestPriceEq(exp.chochs[i].level, got.chochs[i].level) || exp.chochs[i].swingStep != got.chochs[i].swingStep ||
         exp.chochs[i].label != got.chochs[i].label || exp.chochs[i].inWarmup != got.chochs[i].inWarmup)
        {
         why = StringFormat("CHOCH #%d: esperado [%s], obtenido [%s]", i, TestChochToStr(exp.chochs[i]),
                            TestChochToStr(got.chochs[i]));
         return(false);
        }
     }
   return(true);
  }

//+------------------------------------------------------------------+
//| Invariantes de la §5 sobre una ejecución: eventos de la §2 y     |
//| CHOCH emitidos (ambos cronológicos).                             |
//+------------------------------------------------------------------+
bool CheckChochInvariants(const StructureEvent &structEvents[], const ChochEvent &chochs[],
                          const long anomalies, const long totalChochs, const int barSecs, string &why)
  {
   if(anomalies != 0)
     {
      why = StringFormat("%I64d anomalías", anomalies);
      return(false);
     }
   if(totalChochs != ArraySize(chochs))
     {
      why = StringFormat("historial recortado: %I64d CHOCH emitidos, %d guardados", totalChochs, ArraySize(chochs));
      return(false);
     }
   int k = 0;
   for(int i = 0; i < ArraySize(structEvents); i++)
     {
      if(structEvents[i].type == STRUCT_EVENT_INITIAL)
        {
         for(int j = 0; j < ArraySize(chochs); j++)
            if(chochs[j].barTime == structEvents[i].barTime && chochs[j].direction == structEvents[i].direction &&
               chochs[j].level == structEvents[i].level && chochs[j].brokenSwingTime == structEvents[i].levelTime)
              {
               why = StringFormat("la ruptura inicial de %s es CHOCH", TimeToString(structEvents[i].barTime));
               return(false);
              }
         continue;
        }
      if(structEvents[i].type != STRUCT_EVENT_CONTRARY)
         continue;
      if(k >= ArraySize(chochs))
        {
         why = StringFormat("ruptura contraria de %s sin CHOCH", TimeToString(structEvents[i].barTime));
         return(false);
        }
      const ChochEvent c = chochs[k];
      if(c.timeframe != structEvents[i].timeframe || c.direction != structEvents[i].direction ||
         c.barTime != structEvents[i].barTime || c.confirmedAt != structEvents[i].confirmedAt ||
         c.level != structEvents[i].level || c.brokenSwingTime != structEvents[i].levelTime ||
         c.brokenSwingLabel != structEvents[i].levelLabel)
        {
         why = StringFormat("CHOCH #%d no copia exactamente la ruptura contraria de %s", k,
                            TimeToString(structEvents[i].barTime));
         return(false);
        }
      if(c.confirmedAt != c.barTime + barSecs)
        {
         why = StringFormat("CHOCH #%d: confirmedAt no es el cierre de su vela", k);
         return(false);
        }
      if(c.brokenSwingTime >= c.barTime)
        {
         why = StringFormat("CHOCH #%d: el swing roto no es anterior a la vela que rompe", k);
         return(false);
        }
      k++;
     }
   if(k != ArraySize(chochs))
     {
      why = StringFormat("%d CHOCH sin ruptura contraria", ArraySize(chochs) - k);
      return(false);
     }
   return(true);
  }

//+------------------------------------------------------------------+
//| Ejecuta un caso por la cadena real §2 -> §5.                     |
//| maxStructEvents = buffer de eventos de la §2 (como el EA: el     |
//| CHOCH lee los eventos de cada cierre en el momento).             |
//+------------------------------------------------------------------+
bool RunChochChain(CStructureCase *tc, CChochResult *out, StructureEvent &structEvents[], ChochEvent &chochs[],
                   long &anomalies, long &totalChochs, const int maxStructEvents = 100000)
  {
   CStructureEngine se;
   CChochEngine     ce;
   if(!se.Init(PERIOD_M1, MathMax(4, maxStructEvents), maxStructEvents) || !ce.Init(PERIOD_M1))
      return(false);
   ArrayResize(structEvents, 0);
   ArrayResize(chochs, 0);

   for(int k = 0; k < tc.StepCount(); k++)
     {
      const datetime barTime   = CHOCH_TEST_BASE_TIME + k * CHOCH_TEST_BAR_SECS;
      const datetime closeTime = barTime + CHOCH_TEST_BAR_SECS;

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
      const int r = se.OnBarClose(barTime, closeTime, tc.closes[k], batch, n);
      if(r < 0)
         return(false);

      //--- Igual que CChochFeed: los r eventos más recientes, en orden de emisión
      const int m = MathMin(r, se.EventCount());
      StructureEvent bar[];
      ArrayResize(bar, m);
      for(int i = 0; i < m; i++)
         se.GetEvent(m - 1 - i, bar[i]);
      const int size = ArraySize(structEvents);
      ArrayResize(structEvents, size + m);
      for(int i = 0; i < m; i++)
         structEvents[size + i] = bar[i];

      if(ce.OnStructureBar(barTime, closeTime, bar, m) < 0)
         return(false);
     }

   ArrayResize(chochs, ce.EventCount());
   for(int i = 0; i < ce.EventCount(); i++)
      ce.GetEvent(ce.EventCount() - 1 - i, chochs[i]);
   anomalies   = ce.Anomalies();
   totalChochs = ce.TotalEvents();

   for(int i = 0; i < ArraySize(chochs); i++)
      out.Add(ChochStepOfBar(chochs[i].barTime), chochs[i].direction, chochs[i].level,
              ChochStepOfBar(chochs[i].brokenSwingTime), chochs[i].brokenSwingLabel, chochs[i].inWarmup);
   return(true);
  }

#endif // SMARTMONEYEA_CHOCH_TEST_FRAMEWORK_MQH
//+------------------------------------------------------------------+
