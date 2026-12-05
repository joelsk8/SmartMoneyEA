//+------------------------------------------------------------------+
//|                                                StructureFeed.mqh |
//|                                               SmartMoneyEA v0.5.0 |
//|                                                                  |
//|  Conecta la detección de swings (CMarketStructure) con el motor   |
//|  de estructura (CStructureEngine) para UN símbolo y timeframe.    |
//|                                                                  |
//|  Recorre las velas CERRADAS en orden cronológico y, por cada una, |
//|  entrega al motor su Close y los swings cuyo confirmedAt coincide |
//|  con ese cierre (R1, R2). No contiene reglas de estructura: solo  |
//|  datos y orden.                                                   |
//|                                                                  |
//|  Arranque: el motor se reproduce desde la vela en que se confirmó |
//|  el swing más antiguo disponible. Antes de ese punto la estructura|
//|  está vacía y no puede haber rupturas, así que el resultado es el |
//|  mismo que reproducir todo el lookback de CMarketStructure.       |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_STRUCTUREFEED_MQH
#define SMARTMONEYEA_STRUCTUREFEED_MQH

#include "MarketStructure.mqh"
#include "StructureEngine.mqh"

#define FEED_NOT_READY (-1)

//+------------------------------------------------------------------+
//| Oyente opcional (v0.5.0, CHOCH): recibe cada vela cerrada justo  |
//| después de que el motor de estructura la procese, con los        |
//| eventos de ese cierre. No altera nada de la estructura (§2).     |
//+------------------------------------------------------------------+
class CStructureBarListener
  {
public:
   //--- 'newEvents' = eventos de estructura emitidos en este cierre (los más recientes del motor).
   //    Devolver false fuerza la reconstrucción completa (como una pérdida de referencia).
   virtual bool      OnStructureBar(const datetime barTime, const datetime closeTime, const double close,
                                    CStructureEngine *engine, const int newEvents) { return(true); }
   //--- El feed se reinicia y volverá a entregar las velas desde el inicio
   virtual void      OnStructureReset(void) {}
  };

class CStructureFeed
  {
private:
   CMarketStructure *m_swings;
   CStructureEngine  m_engine;
   bool              m_initialized;
   datetime          m_lastCurrentBarTime;   // apertura de la vela en formación en el último Update
   datetime          m_lastFedBarTime;       // apertura de la última vela cerrada entregada al motor
   CStructureBarListener *m_listener;

   int               CollectSwings(const datetime fromClose, const datetime toClose, SwingPoint &out[]) const;

public:
                     CStructureFeed(void) : m_swings(NULL), m_initialized(false),
                                            m_lastCurrentBarTime(0), m_lastFedBarTime(0), m_listener(NULL) {}

   bool              Init(CMarketStructure *swings, const int maxSequence, const int maxEvents);

   //--- Precondición: swings.Update() ya devolvió >= 0 en este tick (swings al día).
   //    Retorna el nº de eventos nuevos, o FEED_NOT_READY (reintentar en el próximo tick).
   int               Update(void);

   CStructureEngine *Engine(void) { return(GetPointer(m_engine)); }
   CMarketStructure *Swings(void) { return(m_swings); }
   void              SetListener(CStructureBarListener *listener) { m_listener = listener; }
  };

//+------------------------------------------------------------------+
bool CStructureFeed::Init(CMarketStructure *swings, const int maxSequence, const int maxEvents)
  {
   m_initialized = false;
   if(CheckPointer(swings) == POINTER_INVALID)
     {
      Print("CStructureFeed::Init - CMarketStructure inválido");
      return(false);
     }
   if(!m_engine.Init(swings.Timeframe(), maxSequence, maxEvents))
      return(false);
   m_swings             = swings;
   m_lastCurrentBarTime = 0;
   m_lastFedBarTime     = 0;
   m_initialized        = true;
   return(true);
  }

//+------------------------------------------------------------------+
int CStructureFeed::Update(void)
  {
   if(!m_initialized)
      return(FEED_NOT_READY);

   const string          symbol    = m_swings.Symbol();
   const ENUM_TIMEFRAMES timeframe = m_swings.Timeframe();

   const datetime currentBarTime = iTime(symbol, timeframe, 0);
   if(currentBarTime == 0)
      return(FEED_NOT_READY);
   if(currentBarTime == m_lastCurrentBarTime)
      return(0);                                            // ninguna vela nueva cerrada

   //--- Primera vela cerrada a entregar (shift)
   int startShift;
   if(m_lastFedBarTime == 0)
     {
      if(m_swings.Count() == 0)
        {
         m_lastCurrentBarTime = currentBarTime;             // sin swings: estructura vacía, nada que reproducir
         return(0);
        }
      SwingPoint oldest;
      m_swings.GetSwing(m_swings.Count() - 1, oldest);
      const int confirmShift = iBarShift(symbol, timeframe, oldest.confirmedAt, true);
      if(confirmShift < 0)
         return(FEED_NOT_READY);
      startShift = confirmShift + 1;                        // vela cuyo cierre confirmó ese swing
     }
   else
     {
      const int lastShift = iBarShift(symbol, timeframe, m_lastFedBarTime, true);
      if(lastShift < 0)
        {
         PrintFormat("CStructureFeed [%s %s] - referencia perdida (%s); reiniciando la estructura",
                     symbol, EnumToString(timeframe), TimeToString(m_lastFedBarTime));
         m_engine.Reset();
         m_lastFedBarTime     = 0;
         m_lastCurrentBarTime = 0;
         if(m_listener != NULL)
            m_listener.OnStructureReset();
         return(FEED_NOT_READY);                            // se reconstruye en el próximo tick
        }
      startShift = lastShift - 1;
     }

   if(startShift < 1)
     {
      m_lastCurrentBarTime = currentBarTime;
      return(0);
     }

   //--- Datos de las velas cerradas shift startShift..1 (índice as-series)
   const int count = startShift;
   double   closes[];
   datetime times[];
   ArraySetAsSeries(closes, true);
   ArraySetAsSeries(times, true);
   if(CopyClose(symbol, timeframe, 1, count, closes) != count)        // closes[i] = shift i+1
      return(FEED_NOT_READY);
   if(CopyTime(symbol, timeframe, 0, count + 1, times) != count + 1)  // times[i]  = shift i
      return(FEED_NOT_READY);

   //--- Swings confirmados en los cierres a procesar, en orden cronológico
   SwingPoint pending[];
   const int pendingCount = CollectSwings(times[count - 1], times[0], pending);

   int newEvents = 0;
   int p = 0;
   for(int shift = count; shift >= 1; shift--)
     {
      const datetime barTime   = times[shift];
      const datetime closeTime = times[shift - 1];          // cierre = apertura de la vela siguiente

      SwingPoint batch[];
      int n = 0;
      while(p < pendingCount && pending[p].confirmedAt <= closeTime)
        {
         if(pending[p].confirmedAt == closeTime)
           {
            ArrayResize(batch, n + 1);
            batch[n++] = pending[p];
           }
         else
            PrintFormat("CStructureFeed [%s] - swing %s sin vela de cierre correspondiente (confirmedAt %s)",
                        EnumToString(timeframe), TimeToString(pending[p].time), TimeToString(pending[p].confirmedAt));
         p++;
        }

      const int r = m_engine.OnBarClose(barTime, closeTime, closes[shift - 1], batch, n);
      if(r > 0)
         newEvents += r;
      if(r >= 0 && m_listener != NULL &&
         !m_listener.OnStructureBar(barTime, closeTime, closes[shift - 1], GetPointer(m_engine), r))
        {
         m_engine.Reset();
         m_lastFedBarTime     = 0;
         m_lastCurrentBarTime = 0;
         m_listener.OnStructureReset();
         return(FEED_NOT_READY);                            // se reconstruye en el próximo tick
        }
      m_lastFedBarTime = barTime;
     }

   m_lastCurrentBarTime = currentBarTime;
   return(newEvents);
  }

//+------------------------------------------------------------------+
//| Swings con fromClose <= confirmedAt <= toClose, cronológicos.    |
//| CMarketStructure los guarda ordenados por vela, y confirmedAt es |
//| no decreciente en ese orden.                                     |
//+------------------------------------------------------------------+
int CStructureFeed::CollectSwings(const datetime fromClose, const datetime toClose, SwingPoint &out[]) const
  {
   ArrayResize(out, 0);
   SwingPoint reversed[];
   int n = 0;
   for(int i = 0; i < m_swings.Count(); i++)                // 0 = más reciente
     {
      SwingPoint s;
      if(!m_swings.GetSwing(i, s))
         break;
      if(s.confirmedAt < fromClose)
         break;
      if(s.confirmedAt <= toClose)
        {
         ArrayResize(reversed, n + 1);
         reversed[n++] = s;
        }
     }
   ArrayResize(out, n);
   for(int i = 0; i < n; i++)
      out[i] = reversed[n - 1 - i];
   return(n);
  }

#endif // SMARTMONEYEA_STRUCTUREFEED_MQH
//+------------------------------------------------------------------+
