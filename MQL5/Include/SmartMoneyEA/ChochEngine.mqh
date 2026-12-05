//+------------------------------------------------------------------+
//|                                                  ChochEngine.mqh |
//|                                               SmartMoneyEA v0.5.0 |
//|                                                                  |
//|  CHOCH de UN timeframe (docs/definitions.md §5):                  |
//|    C1 CHOCH = toda ruptura contraria de la §2.3. Sin condiciones  |
//|       adicionales. La ruptura inicial (desde UNDEFINED) NO es     |
//|       CHOCH. Se reutilizan exactamente la vela, el nivel, la      |
//|       dirección y el confirmedAt de la ruptura contraria.         |
//|    C2 Se evalúa en cada timeframe de la §2, por separado: un      |
//|       CHOCH solo nace de una ruptura contraria de su timeframe.   |
//|                                                                  |
//|  NO decide rupturas ni tendencia: eso es la §2 (StructureEngine), |
//|  que no se modifica. Este motor solo ESCUCHA los eventos que la   |
//|  §2 ya emitió. NO implementa Sweep, ciclo de vida ni entradas.    |
//|                                                                  |
//|  Máquina de estados PURA: no lee datos de mercado. Recibe, vela   |
//|  cerrada a vela cerrada, los eventos de estructura emitidos en    |
//|  ese cierre, en su orden de emisión (SH -> SL, §2.3). Testeable   |
//|  con datos sintéticos (MQL5/Tests/TestChochRules.mq5).            |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_CHOCHENGINE_MQH
#define SMARTMONEYEA_CHOCHENGINE_MQH

#include "Types.mqh"
#include "StructureEngine.mqh"   // solo StructureLabelToString (texto); la lógica de la §2 no se usa aquí

class CChochEngine
  {
private:
   ENUM_TIMEFRAMES   m_timeframe;
   bool              m_initialized;

   long              m_barCount;
   datetime          m_lastCloseTime;
   datetime          m_warmupBarTime;     // vela de la ruptura inicial (§2.5); 0 = sigue UNDEFINED
   datetime          m_warmupEndTime;     // su confirmedAt
   int               m_warmupDirection;   // dirección de la ruptura inicial (0 = sigue UNDEFINED; v0.9.0, dato)

   ChochEvent        m_events[];          // cronológico, append-only y SIN recorte (R3)
   long              m_contraryIn;        // rupturas contrarias recibidas
   long              m_initialIn;         // rupturas iniciales recibidas (nunca son CHOCH)
   long              m_bosIn;
   long              m_replaceIn;
   long              m_anomalies;         // entradas incoherentes de la §2 (debe ser 0)

   void              Anomaly(const string what);
   void              Emit(const StructureEvent &ev);

public:
                     CChochEngine(void);

   bool              Init(const ENUM_TIMEFRAMES timeframe);
   void              Reset(void);

   //--- Procesa el cierre de UNA vela. 'events' = eventos de estructura de ese cierre en el orden
   //    en que los emitió CStructureEngine. Retorna el nº de CHOCH nuevos, o -1 si la vela no es
   //    posterior a la anterior (R2).
   int               OnStructureBar(const datetime barTime, const datetime closeTime,
                                    const StructureEvent &events[], const int eventCount);

   //--- Consultas. Eventos: índice 0 = más reciente.
   ENUM_TIMEFRAMES   Timeframe(void)       const { return(m_timeframe); }
   long              BarsProcessed(void)   const { return(m_barCount); }
   datetime          WarmupBarTime(void)   const { return(m_warmupBarTime); }
   datetime          WarmupEndTime(void)   const { return(m_warmupEndTime); }
   int               WarmupDirection(void) const { return(m_warmupDirection); }
   long              ContraryReceived(void) const { return(m_contraryIn); }
   long              InitialReceived(void) const { return(m_initialIn); }
   long              BosReceived(void)     const { return(m_bosIn); }
   long              ReplaceReceived(void) const { return(m_replaceIn); }
   long              Anomalies(void)       const { return(m_anomalies); }
   long              TotalEvents(void)     const { return((long)ArraySize(m_events)); }
   int               EventCount(void)      const { return(ArraySize(m_events)); }
   bool              GetEvent(const int index, ChochEvent &out) const;
  };

//+------------------------------------------------------------------+
CChochEngine::CChochEngine(void)
   : m_timeframe(PERIOD_CURRENT), m_initialized(false), m_barCount(0), m_lastCloseTime(0),
     m_warmupBarTime(0), m_warmupEndTime(0), m_warmupDirection(0), m_contraryIn(0), m_initialIn(0), m_bosIn(0),
     m_replaceIn(0), m_anomalies(0)
  {
  }

//+------------------------------------------------------------------+
bool CChochEngine::Init(const ENUM_TIMEFRAMES timeframe)
  {
   m_timeframe   = timeframe;
   Reset();
   m_initialized = true;
   return(true);
  }

//+------------------------------------------------------------------+
void CChochEngine::Reset(void)
  {
   ArrayFree(m_events);
   m_barCount      = 0;
   m_lastCloseTime = 0;
   m_warmupBarTime = 0;
   m_warmupEndTime = 0;
   m_warmupDirection = 0;
   m_contraryIn    = 0;
   m_initialIn     = 0;
   m_bosIn         = 0;
   m_replaceIn     = 0;
   m_anomalies     = 0;
  }

//+------------------------------------------------------------------+
int CChochEngine::OnStructureBar(const datetime barTime, const datetime closeTime,
                                 const StructureEvent &events[], const int eventCount)
  {
   if(!m_initialized)
      return(-1);
   //--- R2: solo velas cerradas, en orden estrictamente creciente
   if(closeTime <= barTime || closeTime <= m_lastCloseTime)
     {
      PrintFormat("CChochEngine [%s] - vela rechazada (cierre %s no posterior al anterior %s)",
                  EnumToString(m_timeframe), TimeToString(closeTime), TimeToString(m_lastCloseTime));
      return(-1);
     }

   const int before = ArraySize(m_events);
   const int n      = MathMax(0, MathMin(eventCount, ArraySize(events)));
   for(int i = 0; i < n; i++)
     {
      //--- C2: solo eventos de este timeframe y de este cierre (R1, R2)
      if(events[i].timeframe != m_timeframe)
        {
         Anomaly(StringFormat("evento de otro timeframe (%s)", EnumToString(events[i].timeframe)));
         continue;
        }
      if(events[i].barTime != barTime || events[i].confirmedAt != closeTime)
        {
         Anomaly(StringFormat("evento de otra vela (bar %s, confirmedAt %s)",
                              TimeToString(events[i].barTime), TimeToString(events[i].confirmedAt)));
         continue;
        }

      switch(events[i].type)
        {
         case STRUCT_EVENT_INITIAL:
            //--- C1: la ruptura inicial nunca es CHOCH. Marca el fin del calentamiento (§2.5).
            m_initialIn++;
            if(m_warmupEndTime == 0)
              {
               m_warmupBarTime = barTime;
               m_warmupEndTime = closeTime;
               m_warmupDirection = events[i].direction;
              }
            else
               Anomaly("segunda ruptura inicial sin Reset");
            break;
         case STRUCT_EVENT_CONTRARY:
            //--- C1: toda ruptura contraria es CHOCH, sin condiciones adicionales
            m_contraryIn++;
            Emit(events[i]);
            break;
         case STRUCT_EVENT_BOS:
            m_bosIn++;
            break;
         default:
            m_replaceIn++;
            break;
        }
     }

   m_barCount++;
   m_lastCloseTime = closeTime;
   return(ArraySize(m_events) - before);
  }

//+------------------------------------------------------------------+
//| Copia de la ruptura contraria solo los datos del CHOCH (§5.3)    |
//+------------------------------------------------------------------+
void CChochEngine::Emit(const StructureEvent &ev)
  {
   //--- Coherencia de la §2 (no son reglas del CHOCH): una ruptura contraria exige una
   //    tendencia previa (ya hubo ruptura inicial) y deja la tendencia en su dirección.
   if(m_warmupEndTime == 0)
      Anomaly("ruptura contraria sin ruptura inicial previa");
   if(ev.direction != +1 && ev.direction != -1)
      Anomaly(StringFormat("dirección inválida (%d)", ev.direction));
   else if(ev.trendAfter != (ev.direction > 0 ? STRUCT_TREND_UP : STRUCT_TREND_DOWN))
      Anomaly("tendencia tras la ruptura contraria incoherente con su dirección");

   ChochEvent c;
   c.timeframe        = ev.timeframe;
   c.direction        = ev.direction;
   c.barTime          = ev.barTime;
   c.confirmedAt      = ev.confirmedAt;
   c.level            = ev.level;
   c.brokenSwingTime  = ev.levelTime;
   c.brokenSwingLabel = ev.levelLabel;
   c.inWarmup         = (m_warmupEndTime == 0 || ev.confirmedAt < m_warmupEndTime);

   const int size = ArraySize(m_events);
   if(ArrayResize(m_events, size + 1, 1024) != size + 1)
     {
      PrintFormat("CChochEngine [%s] - ArrayResize falló (err %d)", EnumToString(m_timeframe), GetLastError());
      Anomaly("sin memoria para guardar el CHOCH");
      return;
     }
   m_events[size] = c;
  }

//+------------------------------------------------------------------+
void CChochEngine::Anomaly(const string what)
  {
   m_anomalies++;
   PrintFormat("CChochEngine [%s] - ANOMALÍA: %s", EnumToString(m_timeframe), what);
  }

//+------------------------------------------------------------------+
bool CChochEngine::GetEvent(const int index, ChochEvent &out) const
  {
   const int size = ArraySize(m_events);
   if(index < 0 || index >= size)
      return(false);
   out = m_events[size - 1 - index];
   return(true);
  }

//+------------------------------------------------------------------+
//| Helper de texto (logging)                                        |
//+------------------------------------------------------------------+
string ChochEventToString(const ChochEvent &ev, const int digits)
  {
   return(StringFormat("[%s] CHOCH_%s bar=%s confirmedAt=%s level=%s(%s %s)%s",
                       EnumToString(ev.timeframe), ev.direction > 0 ? "UP" : "DOWN",
                       TimeToString(ev.barTime, TIME_DATE | TIME_MINUTES),
                       TimeToString(ev.confirmedAt, TIME_DATE | TIME_MINUTES),
                       DoubleToString(ev.level, digits), StructureLabelToString(ev.brokenSwingLabel),
                       TimeToString(ev.brokenSwingTime, TIME_DATE | TIME_MINUTES),
                       ev.inWarmup ? " (calentamiento)" : ""));
  }

#endif // SMARTMONEYEA_CHOCHENGINE_MQH
//+------------------------------------------------------------------+
