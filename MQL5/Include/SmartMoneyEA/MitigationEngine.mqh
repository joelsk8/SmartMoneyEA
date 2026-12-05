//+------------------------------------------------------------------+
//|                                             MitigationEngine.mqh |
//|                                               SmartMoneyEA v0.8.0 |
//|                                                                  |
//|  Mitigation e invalidación de FVG (docs/definitions.md §8):       |
//|    D1 mitigación = primer toque con mecha del borde cercano por   |
//|       una vela M1 cerrada (alcista Low <= top, bajista            |
//|       High >= bottom; el toque exacto cuenta). Profundidad,       |
//|       punto medio, borde lejano y cierre dentro son datos.        |
//|    D2 invalidación = primer cierre M1 más allá del borde lejano   |
//|       (alcista Close < bottom, bajista Close > top). Puede caer   |
//|       en la misma vela que la mitigación.                         |
//|    D3 una sola mitigación por FVG.                                |
//|    D4 velas M1 para los FVG de los 6 timeframes. Solo velas que   |
//|       abren a partir del confirmedAt del FVG.                     |
//|    D5 sin caducidad; la antigüedad es dato.                       |
//|                                                                  |
//|  Máquina de estados PURA: recibe los FVG (de cualquier timeframe) |
//|  y las velas M1 cerradas en orden. Los FVG de una vela M1 deben   |
//|  llegar antes de procesarla (si no: anomalía). Orden canónico de  |
//|  los FVG: (confirmedAt, timeframe mayor primero, vela 3).         |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_MITIGATIONENGINE_MQH
#define SMARTMONEYEA_MITIGATIONENGINE_MQH

#include "Types.mqh"

#define CF_TF_COUNT 6

//--- Rango del timeframe en el orden del sistema (H4 = 0 … M1 = 5); -1 si no es del sistema
int CfTfRank(const ENUM_TIMEFRAMES tf)
  {
   switch(tf)
     {
      case PERIOD_H4:  return(0);
      case PERIOD_H1:  return(1);
      case PERIOD_M30: return(2);
      case PERIOD_M15: return(3);
      case PERIOD_M5:  return(4);
      case PERIOD_M1:  return(5);
     }
   return(-1);
  }

//--- Fin del calentamiento de la §2.5 por timeframe (0 = aún no)
class CCfWarmups
  {
private:
   datetime          m_end[CF_TF_COUNT];
public:
                     CCfWarmups(void) { Reset(); }
   void              Reset(void) { ArrayInitialize(m_end, 0); }
   void              Set(const ENUM_TIMEFRAMES tf, const datetime end) { const int r = CfTfRank(tf); if(r >= 0) m_end[r] = end; }
   bool              InWarmup(const ENUM_TIMEFRAMES tf, const datetime t) const
     {
      const int r = CfTfRank(tf);
      return(r < 0 || m_end[r] == 0 || t < m_end[r]);
     }
  };

struct MitFvgRecord
  {
   FvgEvent          fvg;
   bool              mitigated;
   bool              done;                  // invalidado: ya no se evalúa
   long              mitId;
   datetime          mitConfirmedAt;
   long              m1Bars;
  };

class CMitigationEngine
  {
private:
   int               m_digits;
   double            m_point;
   bool              m_initialized;
   CCfWarmups        m_warm;

   MitFvgRecord      m_recs[];
   int               m_active[];            // índices de m_recs no invalidados, en orden canónico
   datetime          m_lastBar3[CF_TF_COUNT];

   long              m_barCount;
   datetime          m_lastBarTime;
   datetime          m_lastCloseTime;
   datetime          m_firstBarTime;

   MitigationEvent   m_mits[];
   InvalidationEvent m_invs[];
   long              m_anomalies;

   long              ToPoints(const double price) const { return((long)MathRound(price / m_point)); }
   void              Anomaly(const string what);
   bool              Before(const FvgEvent &a, const FvgEvent &b) const;

public:
                     CMitigationEngine(void);

   bool              Init(const int digits, const double point);
   void              Reset(void);
   void              SetWarmupEnd(const ENUM_TIMEFRAMES tf, const datetime end) { m_warm.Set(tf, end); }

   //--- Registra un FVG (cualquier timeframe). false si llega tarde, duplicado o de otro timeframe.
   bool              AddFvg(const FvgEvent &fvg);
   //--- Procesa una vela M1 cerrada. Retorna eventos emitidos (mitigaciones + invalidaciones) o -1 (R2).
   int               OnM1Bar(const datetime barTime, const datetime closeTime, const double open,
                             const double high, const double low, const double close);

   //--- Ventanas para el Engulfing: FVG mitigados y no invalidados, en orden canónico
   int               ActiveCount(void) const { return(ArraySize(m_active)); }
   bool              ActiveWindow(const int i, MitFvgRecord &out) const;

   long              BarsProcessed(void)  const { return(m_barCount); }
   datetime          FirstBarTime(void)   const { return(m_firstBarTime); }
   datetime          LastCloseTime(void)  const { return(m_lastCloseTime); }
   long              FvgsRegistered(void) const { return((long)ArraySize(m_recs)); }
   long              Anomalies(void)      const { return(m_anomalies); }
   int               MitigationCount(void)   const { return(ArraySize(m_mits)); }
   int               InvalidationCount(void) const { return(ArraySize(m_invs)); }
   bool              GetMitigation(const int i, MitigationEvent &out) const;     // por orden (0 = la primera)
   bool              GetInvalidation(const int i, InvalidationEvent &out) const; // por orden
  };

//+------------------------------------------------------------------+
CMitigationEngine::CMitigationEngine(void)
   : m_digits(0), m_point(0.0), m_initialized(false), m_barCount(0), m_lastBarTime(0), m_lastCloseTime(0),
     m_firstBarTime(0), m_anomalies(0)
  {
   ArrayInitialize(m_lastBar3, 0);
  }

bool CMitigationEngine::Init(const int digits, const double point)
  {
   m_initialized = false;
   if(digits < 0 || !(point > 0.0))
     {
      PrintFormat("CMitigationEngine::Init - parámetros inválidos (digits=%d, point=%g)", digits, point);
      return(false);
     }
   m_digits = digits;
   m_point  = point;
   Reset();
   m_initialized = true;
   return(true);
  }

void CMitigationEngine::Reset(void)
  {
   ArrayFree(m_recs);
   ArrayFree(m_active);
   ArrayFree(m_mits);
   ArrayFree(m_invs);
   ArrayInitialize(m_lastBar3, 0);
   m_warm.Reset();
   m_barCount      = 0;
   m_lastBarTime   = 0;
   m_lastCloseTime = 0;
   m_firstBarTime  = 0;
   m_anomalies     = 0;
  }

//--- Orden canónico: confirmedAt, timeframe mayor primero, vela 3
bool CMitigationEngine::Before(const FvgEvent &a, const FvgEvent &b) const
  {
   if(a.confirmedAt != b.confirmedAt)
      return(a.confirmedAt < b.confirmedAt);
   const int ra = CfTfRank(a.timeframe), rb = CfTfRank(b.timeframe);
   if(ra != rb)
      return(ra < rb);
   return(a.bar3Time < b.bar3Time);
  }

bool CMitigationEngine::AddFvg(const FvgEvent &fvg)
  {
   if(!m_initialized)
      return(false);
   const int r = CfTfRank(fvg.timeframe);
   if(r < 0)
     {
      Anomaly(StringFormat("FVG de un timeframe fuera del sistema (%s)", EnumToString(fvg.timeframe)));
      return(false);
     }
   if(fvg.bar3Time <= m_lastBar3[r])
     {
      Anomaly(StringFormat("FVG %s %s repetido o fuera de orden", EnumToString(fvg.timeframe), TimeToString(fvg.bar3Time)));
      return(false);
     }
   if(m_barCount > 0 && fvg.confirmedAt <= m_lastBarTime)
     {
      Anomaly(StringFormat("FVG %s confirmado en %s llega después de procesar la vela M1 %s",
                           EnumToString(fvg.timeframe), TimeToString(fvg.confirmedAt), TimeToString(m_lastBarTime)));
      return(false);
     }
   m_lastBar3[r] = fvg.bar3Time;
   const int n = ArraySize(m_recs);
   if(ArrayResize(m_recs, n + 1, 4096) != n + 1)
     {
      Anomaly("sin memoria para el FVG");
      return(false);
     }
   m_recs[n].fvg            = fvg;
   m_recs[n].mitigated      = false;
   m_recs[n].done           = false;
   m_recs[n].mitId          = -1;
   m_recs[n].mitConfirmedAt = 0;
   m_recs[n].m1Bars         = 0;
   //--- inserción ordenada en la lista activa
   const int na = ArraySize(m_active);
   int pos = na;
   while(pos > 0 && Before(fvg, m_recs[m_active[pos - 1]].fvg))
      pos--;
   ArrayResize(m_active, na + 1, 4096);
   for(int i = na; i > pos; i--)
      m_active[i] = m_active[i - 1];
   m_active[pos] = n;
   return(true);
  }

//+------------------------------------------------------------------+
int CMitigationEngine::OnM1Bar(const datetime barTime, const datetime closeTime, const double open,
                               const double high, const double low, const double close)
  {
   if(!m_initialized)
      return(-1);
   if(closeTime <= barTime || barTime < m_lastCloseTime || closeTime <= m_lastCloseTime)
     {
      PrintFormat("CMitigationEngine - vela M1 rechazada (%s, cierre %s; anterior %s)", TimeToString(barTime),
                  TimeToString(closeTime), TimeToString(m_lastCloseTime));
      return(-1);
     }
   if(m_barCount == 0)
      m_firstBarTime = barTime;
   const long h = ToPoints(high), l = ToPoints(low), c = ToPoints(close);
   int emitted = 0;
   bool anyDone = false;
   const int na = ArraySize(m_active);
   for(int a = 0; a < na; a++)
     {
      const int idx = m_active[a];
      if(m_recs[idx].fvg.confirmedAt > barTime)           // D4: solo velas que abren desde su confirmedAt
         continue;
      m_recs[idx].m1Bars++;
      const int  d = m_recs[idx].fvg.direction;
      const long T = m_recs[idx].fvg.topPoints, B = m_recs[idx].fvg.bottomPoints;
      const bool beyond = (d > 0) ? (c < B) : (c > T);

      //--- D1 + D3: primer toque del borde cercano
      if(!m_recs[idx].mitigated && ((d > 0) ? (l <= T) : (h >= B)))
        {
         const int n = ArraySize(m_mits);
         if(ArrayResize(m_mits, n + 1, 4096) != n + 1)
           {
            Anomaly("sin memoria para la mitigación");
            return(-1);
           }
         MitigationEvent e;
         const FvgEvent f = m_recs[idx].fvg;
         e.id                 = n;
         e.fvgTimeframe       = f.timeframe;
         e.fvgDirection       = d;
         e.fvgBar3Time        = f.bar3Time;
         e.fvgConfirmedAt     = f.confirmedAt;
         e.fvgTopPoints       = T;
         e.fvgBottomPoints    = B;
         e.fvgDisplacement    = f.displacement;
         e.fvgChochLinked     = f.chochLinked;
         e.fvgOrdinal         = f.ordinal;
         e.barTime            = barTime;
         e.confirmedAt        = closeTime;
         e.open               = open;
         e.high               = high;
         e.low                = low;
         e.close              = close;
         e.penetrationPoints  = (d > 0) ? T - l : h - B;
         e.penetrationPct     = 100.0 * (double)e.penetrationPoints / (double)(T - B);
         e.reachedMidpoint    = (d > 0) ? (2 * l <= T + B) : (2 * h >= T + B);
         e.reachedFarEdge     = (d > 0) ? (l <= B) : (h >= T);
         e.closedInside       = (c >= B && c <= T);
         e.invalidatedSameBar = beyond;
         e.ageSeconds         = (long)(closeTime - f.confirmedAt);
         e.ageM1Bars          = m_recs[idx].m1Bars;
         e.ageTfPeriods       = e.ageSeconds / PeriodSeconds(f.timeframe);
         e.inWarmup           = m_warm.InWarmup(f.timeframe, closeTime);
         m_mits[n] = e;
         m_recs[idx].mitigated      = true;
         m_recs[idx].mitId          = n;
         m_recs[idx].mitConfirmedAt = closeTime;
         emitted++;
        }

      //--- D2: primer cierre más allá del borde lejano (implica toque: siempre hay mitigación previa o en esta vela)
      if(m_recs[idx].mitigated && beyond)
        {
         const int n = ArraySize(m_invs);
         if(ArrayResize(m_invs, n + 1, 4096) != n + 1)
           {
            Anomaly("sin memoria para la invalidación");
            return(-1);
           }
         InvalidationEvent v;
         v.mitigationId          = m_recs[idx].mitId;
         v.fvgTimeframe          = m_recs[idx].fvg.timeframe;
         v.fvgDirection          = d;
         v.fvgBar3Time           = m_recs[idx].fvg.bar3Time;
         v.fvgConfirmedAt        = m_recs[idx].fvg.confirmedAt;
         v.mitigationConfirmedAt = m_recs[idx].mitConfirmedAt;
         v.barTime               = barTime;
         v.confirmedAt           = closeTime;
         v.close                 = close;
         v.sameBarAsMitigation   = (m_recs[idx].mitConfirmedAt == closeTime);
         v.ageSeconds            = (long)(closeTime - m_recs[idx].fvg.confirmedAt);
         v.inWarmup              = m_warm.InWarmup(m_recs[idx].fvg.timeframe, closeTime);
         m_invs[n] = v;
         m_recs[idx].done = true;
         anyDone = true;
         emitted++;
        }
     }
   if(anyDone)
     {
      int w = 0;
      for(int a = 0; a < na; a++)
         if(!m_recs[m_active[a]].done)
            m_active[w++] = m_active[a];
      ArrayResize(m_active, w, 4096);
     }
   m_barCount++;
   m_lastBarTime   = barTime;
   m_lastCloseTime = closeTime;
   return(emitted);
  }

//+------------------------------------------------------------------+
bool CMitigationEngine::ActiveWindow(const int i, MitFvgRecord &out) const
  {
   if(i < 0 || i >= ArraySize(m_active))
      return(false);
   out = m_recs[m_active[i]];
   return(true);
  }

bool CMitigationEngine::GetMitigation(const int i, MitigationEvent &out) const
  {
   if(i < 0 || i >= ArraySize(m_mits))
      return(false);
   out = m_mits[i];
   return(true);
  }

bool CMitigationEngine::GetInvalidation(const int i, InvalidationEvent &out) const
  {
   if(i < 0 || i >= ArraySize(m_invs))
      return(false);
   out = m_invs[i];
   return(true);
  }

void CMitigationEngine::Anomaly(const string what)
  {
   m_anomalies++;
   PrintFormat("CMitigationEngine - ANOMALÍA: %s", what);
  }

//+------------------------------------------------------------------+
string MitigationEventToString(const MitigationEvent &e, const double point, const int digits)
  {
   return(StringFormat("[%s] MITIGATION FVG_%s@%s zona=%s-%s por M1 %s: penetración %I64d pts (%.1f%%)%s%s%s, edad %I64d min%s",
                       EnumToString(e.fvgTimeframe), e.fvgDirection > 0 ? "UP" : "DOWN",
                       TimeToString(e.fvgBar3Time, TIME_DATE | TIME_MINUTES),
                       DoubleToString(e.fvgBottomPoints * point, digits), DoubleToString(e.fvgTopPoints * point, digits),
                       TimeToString(e.barTime, TIME_DATE | TIME_MINUTES), e.penetrationPoints, e.penetrationPct,
                       e.reachedMidpoint ? ", punto medio" : "", e.reachedFarEdge ? ", borde lejano" : "",
                       e.invalidatedSameBar ? ", INVALIDADO en la misma vela" : "", e.ageSeconds / 60,
                       e.inWarmup ? " (calentamiento)" : ""));
  }

#endif // SMARTMONEYEA_MITIGATIONENGINE_MQH
//+------------------------------------------------------------------+
