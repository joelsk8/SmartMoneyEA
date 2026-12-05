//+------------------------------------------------------------------+
//|                                              EngulfingEngine.mqh |
//|                                               SmartMoneyEA v0.8.0 |
//|                                                                  |
//|  Engulfing M5 y confirmación de mitigaciones                      |
//|  (docs/definitions.md §9):                                        |
//|    E1 dos velas M5 cerradas consecutivas P y A, por cuerpos:      |
//|         alcista  C_P < O_P, C_A > O_A, O_A <= C_P, C_A > O_P      |
//|         bajista  C_P > O_P, C_A < O_A, O_A >= C_P, C_A < O_P      |
//|       confirmedAt = cierre de A. Todos se registran (evento base).|
//|    E2 confirma una mitigación de su misma dirección si           |
//|       confirmedAt(A) >= confirmedAt(mitigación) y la invalidación |
//|       del FVG no ha ocurrido (en el mismo instante, cierra antes).|
//|    E3 todos los Engulfings de la ventana, con ordinal 1, 2, 3…    |
//|    E4 sin condición espacial; tocar la zona es dato.              |
//|                                                                  |
//|  Máquina de estados PURA. En cada instante se procesa antes la    |
//|  vela M1 (Mitigation) y después la vela M5 (Engulfing).           |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_ENGULFINGENGINE_MQH
#define SMARTMONEYEA_ENGULFINGENGINE_MQH

#include "MitigationEngine.mqh"

//--- Lista de instantes en orden no decreciente
class CCfTimeList
  {
private:
   datetime          m_t[];
public:
   void              Clear(void) { ArrayFree(m_t); }
   bool              Add(const datetime t)
     {
      const int n = ArraySize(m_t);
      if(n > 0 && t < m_t[n - 1])
         return(false);
      ArrayResize(m_t, n + 1, 1024);
      m_t[n] = t;
      return(true);
     }
   //--- ¿Algún instante en (from, to]?
   bool              AnyIn(const datetime from, const datetime to) const
     {
      int lo = 0, hi = ArraySize(m_t);                       // primer índice con t > from
      while(lo < hi)
        {
         const int mid = (lo + hi) / 2;
         if(m_t[mid] > from)
            hi = mid;
         else
            lo = mid + 1;
        }
      return(lo < ArraySize(m_t) && m_t[lo] <= to);
     }
  };

class CEngulfingEngine
  {
private:
   int               m_digits;
   double            m_point;
   bool              m_initialized;
   CCfWarmups        m_warm;

   bool              m_hasPrev;
   datetime          m_prevTime;
   double            m_prevO, m_prevH, m_prevL, m_prevC;
   datetime          m_lastCloseTime;
   long              m_barCount;
   long              m_primed;

   CCfTimeList       m_chochTimes[CF_TF_COUNT * 2];   // [rango*2 + (dir > 0 ? 1 : 0)]
   CCfTimeList       m_fvgTimes[CF_TF_COUNT];
   int               m_ordinal[];                    // por id de mitigación
   int               m_since[];                      // velas M5 desde la mitigación

   EngulfingEvent    m_engs[];
   EngulfingLink     m_links[];
   long              m_anomalies;

   long              ToPoints(const double price) const { return((long)MathRound(price / m_point)); }
   void              Anomaly(const string what);

public:
                     CEngulfingEngine(void);

   bool              Init(const int digits, const double point);
   void              Reset(void);
   void              SetWarmupEnd(const ENUM_TIMEFRAMES tf, const datetime end) { m_warm.Set(tf, end); }

   //--- Datos para E2 (deben llegar en orden de confirmedAt por timeframe)
   bool              AddChoch(const ChochEvent &ch);
   bool              AddFvgTime(const ENUM_TIMEFRAMES tf, const datetime confirmedAt);

   //--- Vela M5 cerrada. 'primed' = solo sirve como P (anterior al inicio). Retorna 1 si es Engulfing,
   //    0 si no, -1 si se rechaza (R2). 'mit' debe haber procesado ya la vela M1 que cierra en este instante.
   int               OnM5Bar(const datetime barTime, const datetime closeTime, const double open, const double high,
                             const double low, const double close, const bool primed, CMitigationEngine *mit);

   long              BarsProcessed(void)  const { return(m_barCount); }
   long              PrimedBars(void)     const { return(m_primed); }
   long              Anomalies(void)      const { return(m_anomalies); }
   int               EngulfingCount(void) const { return(ArraySize(m_engs)); }
   int               LinkCount(void)      const { return(ArraySize(m_links)); }
   bool              GetEngulfing(const int i, EngulfingEvent &out) const;   // por orden
   bool              GetLink(const int i, EngulfingLink &out) const;         // por orden
  };

//+------------------------------------------------------------------+
CEngulfingEngine::CEngulfingEngine(void)
   : m_digits(0), m_point(0.0), m_initialized(false), m_hasPrev(false), m_prevTime(0), m_prevO(0), m_prevH(0),
     m_prevL(0), m_prevC(0), m_lastCloseTime(0), m_barCount(0), m_primed(0), m_anomalies(0)
  {
  }

bool CEngulfingEngine::Init(const int digits, const double point)
  {
   m_initialized = false;
   if(digits < 0 || !(point > 0.0))
     {
      PrintFormat("CEngulfingEngine::Init - parámetros inválidos (digits=%d, point=%g)", digits, point);
      return(false);
     }
   m_digits = digits;
   m_point  = point;
   Reset();
   m_initialized = true;
   return(true);
  }

void CEngulfingEngine::Reset(void)
  {
   m_warm.Reset();
   m_hasPrev       = false;
   m_prevTime      = 0;
   m_lastCloseTime = 0;
   m_barCount      = 0;
   m_primed        = 0;
   m_anomalies     = 0;
   for(int i = 0; i < CF_TF_COUNT * 2; i++)
      m_chochTimes[i].Clear();
   for(int i = 0; i < CF_TF_COUNT; i++)
      m_fvgTimes[i].Clear();
   ArrayFree(m_ordinal);
   ArrayFree(m_since);
   ArrayFree(m_engs);
   ArrayFree(m_links);
  }

bool CEngulfingEngine::AddChoch(const ChochEvent &ch)
  {
   const int r = CfTfRank(ch.timeframe);
   if(r < 0 || (m_barCount > 0 && ch.confirmedAt <= m_lastCloseTime) ||
      !m_chochTimes[r * 2 + (ch.direction > 0 ? 1 : 0)].Add(ch.confirmedAt))
     {
      Anomaly(StringFormat("CHOCH %s %s fuera de orden o tardío", EnumToString(ch.timeframe), TimeToString(ch.confirmedAt)));
      return(false);
     }
   return(true);
  }

bool CEngulfingEngine::AddFvgTime(const ENUM_TIMEFRAMES tf, const datetime confirmedAt)
  {
   const int r = CfTfRank(tf);
   if(r < 0 || (m_barCount > 0 && confirmedAt <= m_lastCloseTime) || !m_fvgTimes[r].Add(confirmedAt))
     {
      Anomaly(StringFormat("FVG %s %s fuera de orden o tardío", EnumToString(tf), TimeToString(confirmedAt)));
      return(false);
     }
   return(true);
  }

//+------------------------------------------------------------------+
int CEngulfingEngine::OnM5Bar(const datetime barTime, const datetime closeTime, const double open, const double high,
                              const double low, const double close, const bool primed, CMitigationEngine *mit)
  {
   if(!m_initialized)
      return(-1);
   if(closeTime <= barTime || barTime < m_lastCloseTime || closeTime <= m_lastCloseTime ||
      (primed && m_barCount > m_primed))
     {
      PrintFormat("CEngulfingEngine - vela M5 rechazada (%s, cierre %s; anterior %s)", TimeToString(barTime),
                  TimeToString(closeTime), TimeToString(m_lastCloseTime));
      return(-1);
     }
   int result = 0;
   if(!primed)
     {
      //--- E1
      int dir = 0;
      if(m_hasPrev)
        {
         const long oP = ToPoints(m_prevO), cP = ToPoints(m_prevC), oA = ToPoints(open), cA = ToPoints(close);
         if(cP < oP && cA > oA && oA <= cP && cA > oP)
            dir = +1;
         else if(cP > oP && cA < oA && oA >= cP && cA < oP)
            dir = -1;
        }
      if(dir != 0)
        {
         const int n = ArraySize(m_engs);
         if(ArrayResize(m_engs, n + 1, 4096) != n + 1)
           {
            Anomaly("sin memoria para el Engulfing");
            return(-1);
           }
         m_engs[n].direction   = dir;
         m_engs[n].prevBarTime = m_prevTime;
         m_engs[n].barTime     = barTime;
         m_engs[n].confirmedAt = closeTime;
         m_engs[n].prevOpen    = m_prevO;
         m_engs[n].prevClose   = m_prevC;
         m_engs[n].prevHigh    = m_prevH;
         m_engs[n].prevLow     = m_prevL;
         m_engs[n].open        = open;
         m_engs[n].close       = close;
         m_engs[n].high        = high;
         m_engs[n].low         = low;
         m_engs[n].inWarmup    = m_warm.InWarmup(PERIOD_M5, closeTime);
         result = 1;
        }

      //--- E2 + E3: ventanas abiertas (mitigadas, no invalidadas), en orden canónico
      if(mit != NULL)
        {
         const int need = mit.MitigationCount();
         const int old  = ArraySize(m_ordinal);
         if(need > old)
           {
            ArrayResize(m_ordinal, need, 4096);
            ArrayResize(m_since, need, 4096);
            for(int i = old; i < need; i++)
              {
               m_ordinal[i] = 0;
               m_since[i]   = 0;
              }
           }
         const long minPts = MathMin(ToPoints(low), ToPoints(m_prevL));
         const long maxPts = MathMax(ToPoints(high), ToPoints(m_prevH));
         const int nw = mit.ActiveCount();
         for(int w = 0; w < nw; w++)
           {
            MitFvgRecord rec;
            if(!mit.ActiveWindow(w, rec) || !rec.mitigated)
               continue;
            if(rec.mitConfirmedAt > closeTime)
              {
               Anomaly("mitigación posterior a la vela M5 (orden de proceso)");
               continue;
              }
            const long id = rec.mitId;
            if(dir != 0 && dir == rec.fvg.direction)
              {
               const int n = ArraySize(m_links);
               if(ArrayResize(m_links, n + 1, 4096) != n + 1)
                 {
                  Anomaly("sin memoria para la confirmación");
                  return(-1);
                 }
               const int r = CfTfRank(rec.fvg.timeframe);
               EngulfingLink k;
               k.engulfingBarTime      = barTime;
               k.engulfingConfirmedAt  = closeTime;
               k.direction             = dir;
               k.mitigationId          = id;
               k.fvgTimeframe          = rec.fvg.timeframe;
               k.fvgBar3Time           = rec.fvg.bar3Time;
               k.fvgConfirmedAt        = rec.fvg.confirmedAt;
               k.mitigationConfirmedAt = rec.mitConfirmedAt;
               k.ordinal               = ++m_ordinal[id];
               k.m5BarsSinceMitigation = m_since[id];
               k.mitigationInsideA     = (barTime < rec.mitConfirmedAt);
               k.oppositeChochSince    = m_chochTimes[r * 2 + (dir > 0 ? 0 : 1)].AnyIn(rec.mitConfirmedAt, closeTime);
               k.newFvgSince           = m_fvgTimes[r].AnyIn(rec.mitConfirmedAt, closeTime);
               k.touchesZone           = (dir > 0) ? (minPts <= rec.fvg.topPoints) : (maxPts >= rec.fvg.bottomPoints);
               k.inWarmup              = m_warm.InWarmup(rec.fvg.timeframe, closeTime);
               m_links[n] = k;
              }
            m_since[id]++;
           }
        }
     }
   else
      m_primed++;

   m_hasPrev       = true;
   m_prevTime      = barTime;
   m_prevO         = open;
   m_prevH         = high;
   m_prevL         = low;
   m_prevC         = close;
   m_lastCloseTime = closeTime;
   m_barCount++;
   return(result);
  }

//+------------------------------------------------------------------+
bool CEngulfingEngine::GetEngulfing(const int i, EngulfingEvent &out) const
  {
   if(i < 0 || i >= ArraySize(m_engs))
      return(false);
   out = m_engs[i];
   return(true);
  }

bool CEngulfingEngine::GetLink(const int i, EngulfingLink &out) const
  {
   if(i < 0 || i >= ArraySize(m_links))
      return(false);
   out = m_links[i];
   return(true);
  }

void CEngulfingEngine::Anomaly(const string what)
  {
   m_anomalies++;
   PrintFormat("CEngulfingEngine - ANOMALÍA: %s", what);
  }

string EngulfingLinkToString(const EngulfingLink &k)
  {
   return(StringFormat("[%s] ENGULFING_M5_%s @%s confirma la mitigación #%I64d del FVG@%s (ordinal %d, +%d velas M5)%s%s",
                       EnumToString(k.fvgTimeframe), k.direction > 0 ? "UP" : "DOWN",
                       TimeToString(k.engulfingBarTime, TIME_DATE | TIME_MINUTES), k.mitigationId,
                       TimeToString(k.fvgBar3Time, TIME_DATE | TIME_MINUTES), k.ordinal, k.m5BarsSinceMitigation,
                       k.oppositeChochSince ? ", CHOCH contrario antes" : "", k.inWarmup ? " (calentamiento)" : ""));
  }

#endif // SMARTMONEYEA_ENGULFINGENGINE_MQH
//+------------------------------------------------------------------+
