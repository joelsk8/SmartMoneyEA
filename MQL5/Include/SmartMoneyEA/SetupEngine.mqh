//+------------------------------------------------------------------+
//|                                                  SetupEngine.mqh |
//|                                               SmartMoneyEA v0.10.0|
//|                                                                  |
//|  Motor PURO de setups (definitions.md §10 y §11): vincula Sweeps   |
//|  (H1/M30/M15) con el CHOCH M1, sigue la vida del setup y emite el  |
//|  disparo de entrada cuando un FVG M1 del setup recibe su Engulfing |
//|  M5 de ordinal 1. Aplica calentamiento y contexto HTF.             |
//|  No conoce precios de mercado, órdenes ni cuentas.                 |
//|                                                                  |
//|  Orden de llamada en cada instante C (lo garantiza el feed):       |
//|    eventos con confirmedAt < C, OnM1Bar (vela que cierra en C),    |
//|    AddSweep, AddChoch, AddFvg, AddInvalidation (en C), AddLink.    |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_SETUPENGINE_MQH
#define SMARTMONEYEA_SETUPENGINE_MQH

#include "Types.mqh"

#define SETUP_BAR_KEEP 400          // velas M1 guardadas (la vela de un Sweep dura como mucho 60)

struct SetupCandidate
  {
   datetime             bar3Time;
   datetime             confirmedAt;
   long                 topPoints;
   long                 bottomPoints;
   bool                 inWarmup;
   int                  status;     // 0 activo, 1 invalidado, 2 gastado
   int                  logIndex;   // posición en m_candLog (observación)
  };

//--- Lista cronológica de (instante, dirección): CHOCH de un timeframe HTF
class CTimeDirList
  {
private:
   datetime          m_t[];
   int               m_d[];
public:
   void              Clear(void) { ArrayFree(m_t); ArrayFree(m_d); }
   int               Count(void) const { return(ArraySize(m_t)); }
   datetime          LastTime(void) const { const int n = ArraySize(m_t); return(n > 0 ? m_t[n - 1] : 0); }
   void              Add(const datetime t, const int d)
                       {
                        const int n = ArraySize(m_t);
                        ArrayResize(m_t, n + 1, 256);
                        ArrayResize(m_d, n + 1, 256);
                        m_t[n] = t;
                        m_d[n] = d;
                       }
   //--- dirección del último elemento con instante <= t (0 si no hay)
   int               LastAtOrBefore(const datetime t) const
                       {
                        int lo = 0, hi = ArraySize(m_t);
                        while(lo < hi)
                          {
                           const int mid = (lo + hi) / 2;
                           if(m_t[mid] <= t)
                              lo = mid + 1;
                           else
                              hi = mid;
                          }
                        return(lo > 0 ? m_d[lo - 1] : 0);
                       }
  };

class CSetupEngine
  {
private:
   int               m_digits;
   double            m_point;
   ENUM_HTF_MODE     m_htfMode;
   bool              m_initialized;

   //--- velas M1 recientes
   datetime          m_barT[];
   long              m_barH[];
   long              m_barL[];
   long              m_barCount;
   datetime          m_firstBarTime;
   datetime          m_lastBarTime;
   datetime          m_lastClose;
   datetime          m_now;              // último instante procesado

   //--- HTF: H4 (0) y H1 (1)
   CTimeDirList      m_htfCh[2];
   datetime          m_m1WarmEnd;        // fin del calentamiento de la estructura M1 (§2.5)
   datetime          m_htfWarmEnd[2];
   int               m_htfWarmDir[2];

   SetupSweep        m_sweeps[];
   int               m_alive[];          // índices de Sweeps vivos sin consumir
   SetupRecord       m_recs[];
   int               m_cur;              // setup abierto (como mucho uno: el último CHOCH M1)
   SetupCandidate    m_cands[];          // candidatos del setup abierto
   EntrySignal       m_signals[];
   CandidateLog      m_candLog[];        // v0.10.0: historia de todos los candidatos (solo observación)
   long              m_anomalies;
   long              m_chochsUnlinked;

   long              ToPts(const double price) const { return((long)MathRound(price / m_point)); }
   void              Anomaly(const string what);
   bool              Late(const datetime t, const string what);
   int               HtfIndex(const ENUM_TIMEFRAMES tf) const { return(tf == PERIOD_H4 ? 0 : (tf == PERIOD_H1 ? 1 : -1)); }
   int               TfRank(const ENUM_TIMEFRAMES tf) const;
   bool              Beyond(const int dir, const long highPts, const long lowPts, const long extreme) const
                       { return(dir > 0 ? (lowPts < extreme) : (highPts > extreme)); }
   void              EndCurrent(const ENUM_SETUP_END reason, const datetime t);
   void              Link(const int s, const datetime t);
   int               FirstMatchingRecord(const int dir, const datetime fromBar) const;

public:
                     CSetupEngine(void);
   bool              Init(const int digits, const double point, const ENUM_HTF_MODE htfMode);
   void              Reset(void);

   //--- Contexto HTF (H4/H1): CHOCH en orden y fin del calentamiento con la dirección de la ruptura inicial
   bool              AddHtfChoch(const ENUM_TIMEFRAMES tf, const int direction, const datetime confirmedAt);
   void              SetHtfWarmup(const ENUM_TIMEFRAMES tf, const datetime endTime, const int direction);
   int               Trend(const ENUM_TIMEFRAMES tf, const datetime t) const;   // +1 UP, -1 DOWN, 0 UNDEFINED
   //--- §10.6: antes del fin del calentamiento M1 no hay CHOCH M1 posible; un Sweep con el extremo anterior no se evalúa
   void              SetM1WarmupEnd(const datetime t) { m_m1WarmEnd = t; }

   int               OnM1Bar(const datetime barTime, const datetime closeTime, const double high, const double low);
   bool              AddSweep(const SweepEvent &ev);
   bool              AddChoch(const ChochEvent &ev);
   bool              AddFvg(const FvgEvent &ev);
   bool              AddInvalidation(const InvalidationEvent &ev);
   //--- Devuelve true si este vínculo dispara (se añade una señal)
   bool              AddLink(const EngulfingLink &k, const double signalPrice);
   //--- v0.10.0, solo observación (funnel de Research): no cambian ninguna decisión ni el instante procesado
   bool              ObserveDisplacement(const DisplacementEvent &ev);
   bool              ObserveMitigation(const MitigationEvent &ev);
   int               CandidateLogCount(void) const { return(ArraySize(m_candLog)); }
   bool              GetCandidateLog(const int i, CandidateLog &out) const;

   int               SweepCount(void)  const { return(ArraySize(m_sweeps)); }
   int               SetupCount(void)  const { return(ArraySize(m_recs)); }
   int               SignalCount(void) const { return(ArraySize(m_signals)); }
   bool              GetSweep(const int i, SetupSweep &out) const;
   bool              GetSetup(const int i, SetupRecord &out) const;
   bool              GetSignal(const int i, EntrySignal &out) const;
   int               OpenSetup(void) const { return(m_cur); }
   long              BarsProcessed(void) const { return(m_barCount); }
   datetime          FirstBarTime(void) const { return(m_firstBarTime); }
   datetime          Now(void) const { return(m_now); }
   long              Anomalies(void) const { return(m_anomalies); }
   long              ChochsUnlinked(void) const { return(m_chochsUnlinked); }
   ENUM_HTF_MODE     HtfMode(void) const { return(m_htfMode); }
  };

//+------------------------------------------------------------------+
CSetupEngine::CSetupEngine(void)
   : m_digits(0), m_point(0.0), m_htfMode(HTF_H4_AND_H1), m_initialized(false), m_barCount(0), m_firstBarTime(0),
     m_lastBarTime(0), m_lastClose(0), m_now(0), m_m1WarmEnd(0), m_cur(-1), m_anomalies(0), m_chochsUnlinked(0)
  {
   m_htfWarmEnd[0] = m_htfWarmEnd[1] = 0;
   m_htfWarmDir[0] = m_htfWarmDir[1] = 0;
  }

bool CSetupEngine::Init(const int digits, const double point, const ENUM_HTF_MODE htfMode)
  {
   m_initialized = false;
   if(digits < 0 || point <= 0.0 || htfMode < HTF_H4_AND_H1 || htfMode > HTF_OFF)
     {
      PrintFormat("CSetupEngine::Init - parámetros inválidos (digits=%d, point=%g, htf=%d)", digits, point, (int)htfMode);
      return(false);
     }
   m_digits  = digits;
   m_point   = point;
   m_htfMode = htfMode;
   Reset();
   m_initialized = true;
   return(true);
  }

void CSetupEngine::Reset(void)
  {
   ArrayFree(m_barT);
   ArrayFree(m_barH);
   ArrayFree(m_barL);
   for(int i = 0; i < 2; i++)
     {
      m_htfCh[i].Clear();
      m_htfWarmEnd[i] = 0;
      m_htfWarmDir[i] = 0;
     }
   ArrayFree(m_sweeps);
   ArrayFree(m_alive);
   ArrayFree(m_recs);
   ArrayFree(m_cands);
   ArrayFree(m_signals);
   ArrayFree(m_candLog);
   m_barCount = 0;
   m_firstBarTime = m_lastBarTime = m_lastClose = m_now = 0;
   m_cur = -1;
   m_anomalies = 0;
   m_chochsUnlinked = 0;
   m_m1WarmEnd = 0;
  }

void CSetupEngine::Anomaly(const string what)
  {
   m_anomalies++;
   PrintFormat("CSetupEngine - ANOMALÍA: %s", what);
  }

bool CSetupEngine::Late(const datetime t, const string what)
  {
   if(t < m_now)
     {
      Anomaly(StringFormat("%s tardío (%s, ya procesado hasta %s)", what, TimeToString(t), TimeToString(m_now)));
      return(true);
     }
   m_now = t;
   return(false);
  }

int CSetupEngine::TfRank(const ENUM_TIMEFRAMES tf) const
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

//+------------------------------------------------------------------+
//| HTF                                                              |
//+------------------------------------------------------------------+
bool CSetupEngine::AddHtfChoch(const ENUM_TIMEFRAMES tf, const int direction, const datetime confirmedAt)
  {
   const int i = HtfIndex(tf);
   if(i < 0 || (direction != 1 && direction != -1))
      return(false);
   if(m_htfCh[i].Count() > 0 && confirmedAt < m_htfCh[i].LastTime())
     {
      Anomaly(StringFormat("CHOCH %s fuera de orden", EnumToString(tf)));
      return(false);
     }
   m_htfCh[i].Add(confirmedAt, direction);
   return(true);
  }

void CSetupEngine::SetHtfWarmup(const ENUM_TIMEFRAMES tf, const datetime endTime, const int direction)
  {
   const int i = HtfIndex(tf);
   if(i < 0)
      return;
   m_htfWarmEnd[i] = endTime;
   m_htfWarmDir[i] = direction;
  }

//--- Tendencia de la §2.3 visible en t: dirección del último CHOCH con confirmedAt <= t; si no hay, la de la
//    ruptura inicial; antes del fin del calentamiento, UNDEFINED
int CSetupEngine::Trend(const ENUM_TIMEFRAMES tf, const datetime t) const
  {
   const int i = HtfIndex(tf);
   if(i < 0 || m_htfWarmEnd[i] == 0 || t < m_htfWarmEnd[i])
      return(0);
   const int d = m_htfCh[i].LastAtOrBefore(t);
   return(d != 0 ? d : m_htfWarmDir[i]);
  }

//+------------------------------------------------------------------+
//| Velas M1: invalidación por mecha de Sweeps vivos y del setup      |
//+------------------------------------------------------------------+
int CSetupEngine::OnM1Bar(const datetime barTime, const datetime closeTime, const double high, const double low)
  {
   if(!m_initialized)
      return(-1);
   if(closeTime <= barTime || barTime < m_lastClose || closeTime <= m_lastClose || closeTime < m_now)
     {
      Anomaly(StringFormat("vela M1 rechazada (%s)", TimeToString(barTime)));
      return(-1);
     }
   const long h = ToPts(high), l = ToPts(low);
   int n = ArraySize(m_barT);
   if(n >= SETUP_BAR_KEEP)
     {
      const int drop = n - SETUP_BAR_KEEP / 2;
      ArrayRemove(m_barT, 0, drop);
      ArrayRemove(m_barH, 0, drop);
      ArrayRemove(m_barL, 0, drop);
      n -= drop;
     }
   ArrayResize(m_barT, n + 1, SETUP_BAR_KEEP);
   ArrayResize(m_barH, n + 1, SETUP_BAR_KEEP);
   ArrayResize(m_barL, n + 1, SETUP_BAR_KEEP);
   m_barT[n] = barTime;
   m_barH[n] = h;
   m_barL[n] = l;
   if(m_barCount == 0)
      m_firstBarTime = barTime;
   m_barCount++;
   m_lastBarTime = barTime;
   m_lastClose   = closeTime;
   m_now         = closeTime;

   //--- §10.3: Sweep vivo invalidado por una mecha más allá de su extremo
   for(int a = ArraySize(m_alive) - 1; a >= 0; a--)
     {
      const int s = m_alive[a];
      if(barTime > m_sweeps[s].extremeBarTime && Beyond(m_sweeps[s].direction, h, l, m_sweeps[s].extremePoints))
        {
         m_sweeps[s].status     = SSW_INVALIDATED;
         m_sweeps[s].statusTime = closeTime;
         ArrayRemove(m_alive, a, 1);
        }
     }
   //--- §11.3: setup vinculado invalidado por una mecha más allá del extremo de referencia
   if(m_cur >= 0 && m_recs[m_cur].linked && Beyond(m_recs[m_cur].direction, h, l, m_recs[m_cur].refExtremePoints))
      EndCurrent(SETUP_SWEEP_INVALIDATED, closeTime);
   return(0);
  }

void CSetupEngine::EndCurrent(const ENUM_SETUP_END reason, const datetime t)
  {
   if(m_cur < 0)
      return;
   m_recs[m_cur].endReason = reason;
   m_recs[m_cur].endTime   = t;
   if(!m_recs[m_cur].linked)
      m_chochsUnlinked++;
   m_cur = -1;
   ArrayFree(m_cands);
  }

//--- Primer setup (CHOCH M1) de dirección dir cuya vela es >= fromBar; -1 si no hay
int CSetupEngine::FirstMatchingRecord(const int dir, const datetime fromBar) const
  {
   int lo = 0, hi = ArraySize(m_recs);
   while(lo < hi)
     {
      const int mid = (lo + hi) / 2;
      if(m_recs[mid].chochBarTime < fromBar)
         lo = mid + 1;
      else
         hi = mid;
     }
   for(int i = lo; i < ArraySize(m_recs); i++)
      if(m_recs[i].direction == dir)
         return(i);
   return(-1);
  }

void CSetupEngine::Link(const int s, const datetime t)
  {
   SetupRecord rec = m_recs[m_cur];
   m_sweeps[s].status     = SSW_LINKED;
   m_sweeps[s].statusTime = t;
   m_sweeps[s].setupId    = rec.id;
   bool replace = !rec.linked;
   if(rec.linked)
     {
      const long e = m_sweeps[s].extremePoints, r = rec.refExtremePoints;
      const bool deeper = (rec.direction > 0) ? (e < r) : (e > r);
      replace = deeper || (e == r && TfRank(m_sweeps[s].timeframe) < TfRank(rec.refTimeframe));
     }
   if(!rec.linked)
     {
      rec.linked   = true;
      rec.linkedAt = t;
     }
   rec.sweepCount++;
   if(replace)
     {
      rec.refSweepSeq      = m_sweeps[s].seq;
      rec.refTimeframe     = m_sweeps[s].timeframe;
      rec.refExtremePoints = m_sweeps[s].extremePoints;
     }
   m_recs[m_cur] = rec;
  }

//+------------------------------------------------------------------+
//| §10: Sweep                                                       |
//+------------------------------------------------------------------+
bool CSetupEngine::AddSweep(const SweepEvent &ev)
  {
   if(!m_initialized || TfRank(ev.timeframe) < 1 || TfRank(ev.timeframe) > 3)
     {
      Anomaly("Sweep de un timeframe fuera de H1/M30/M15");
      return(false);
     }
   if(Late(ev.confirmedAt, "Sweep"))
      return(false);
   SetupSweep w;
   ZeroMemory(w);
   w.seq           = ArraySize(m_sweeps) + 1;
   w.timeframe     = ev.timeframe;
   w.unitId        = ev.unitId;
   w.side          = (int)ev.side;
   w.direction     = (ev.side == SWING_LOW) ? +1 : -1;
   w.barTime       = ev.barTime;
   w.confirmedAt   = ev.confirmedAt;
   w.levelPoints   = ToPts(ev.level);
   w.extremePoints = ToPts(w.direction > 0 ? ev.low : ev.high);
   w.inWarmup      = ev.inWarmup;
   w.htfH4         = Trend(PERIOD_H4, ev.confirmedAt);
   w.htfH1         = Trend(PERIOD_H1, ev.confirmedAt);
   w.statusTime    = ev.confirmedAt;
   w.setupId       = 0;
   w.extremeBarTime = ev.barTime;

   if(m_barCount == 0 || ev.barTime < m_firstBarTime)
      w.status = SSW_BEFORE_START;
   else
     {
      //--- §10.2: vela M1 del extremo = primera vela de la vela del Sweep que lo alcanza; si las M1 no lo
      //    alcanzan (datos distintos), la de extremo más profundo (la primera)
      int best = -1, exact = -1;
      for(int i = 0; i < ArraySize(m_barT); i++)
        {
         if(m_barT[i] < ev.barTime || m_barT[i] >= ev.confirmedAt)
            continue;
         const long v = (w.direction > 0) ? m_barL[i] : m_barH[i];
         if(exact < 0 && ((w.direction > 0) ? (v <= w.extremePoints) : (v >= w.extremePoints)))
            exact = i;
         const long vb = (best < 0) ? 0 : ((w.direction > 0) ? m_barL[best] : m_barH[best]);
         if(best < 0 || ((w.direction > 0) ? (v < vb) : (v > vb)))
            best = i;
        }
      const int at = (exact >= 0) ? exact : best;
      w.extremeExact = (exact >= 0);
      if(at >= 0)
         w.extremeBarTime = m_barT[at];
     }
   if(w.status != SSW_BEFORE_START && (m_m1WarmEnd == 0 || w.extremeBarTime < m_m1WarmEnd))
      w.status = SSW_BEFORE_START;
   if(w.status != SSW_BEFORE_START)
     {
      //--- §10.3: mecha más allá del extremo entre la vela del extremo y la confirmación
      bool invalid = false;
      for(int i = 0; i < ArraySize(m_barT) && !invalid; i++)
         if(m_barT[i] > w.extremeBarTime && m_barT[i] < ev.confirmedAt && Beyond(w.direction, m_barH[i], m_barL[i], w.extremePoints))
            invalid = true;
      if(invalid)
         w.status = SSW_INVALIDATED;
      else
        {
         //--- §10.5: el primer CHOCH M1 de su dirección con vela >= la del extremo lo consume
         const int r = FirstMatchingRecord(w.direction, w.extremeBarTime);
         if(r < 0)
            w.status = SSW_ALIVE;
         else if(r == m_cur)
            w.status = SSW_LINKED;              // se aplica abajo con Link
         else
           {
            w.status  = SSW_CONSUMED_DEAD;
            w.setupId = m_recs[r].id;
           }
        }
     }
   const int n = ArraySize(m_sweeps);
   ArrayResize(m_sweeps, n + 1, 256);
   m_sweeps[n] = w;
   if(w.status == SSW_LINKED)
      Link(n, ev.confirmedAt);
   else if(w.status == SSW_ALIVE)
     {
      const int a = ArraySize(m_alive);
      ArrayResize(m_alive, a + 1, 64);
      m_alive[a] = n;
     }
   return(true);
  }

//+------------------------------------------------------------------+
//| §11: CHOCH M1 = nuevo setup; cierra el anterior                    |
//+------------------------------------------------------------------+
bool CSetupEngine::AddChoch(const ChochEvent &ev)
  {
   if(!m_initialized || ev.timeframe != PERIOD_M1)
     {
      Anomaly("CHOCH que no es de M1");
      return(false);
     }
   if(Late(ev.confirmedAt, "CHOCH M1"))
      return(false);
   const int n = ArraySize(m_recs);
   if(n > 0 && ev.barTime < m_recs[n - 1].chochBarTime)
     {
      Anomaly("CHOCH M1 fuera de orden");
      return(false);
     }
   EndCurrent(SETUP_SUPERSEDED, ev.confirmedAt);
   SetupRecord r;
   ZeroMemory(r);
   r.id               = n + 1;
   r.direction        = ev.direction;
   r.chochBarTime     = ev.barTime;
   r.chochConfirmedAt = ev.confirmedAt;
   r.chochLevel       = ev.level;
   r.chochInWarmup    = ev.inWarmup;
   r.htfH4AtChoch     = Trend(PERIOD_H4, ev.confirmedAt);
   r.htfH1AtChoch     = Trend(PERIOD_H1, ev.confirmedAt);
   r.refTimeframe     = PERIOD_CURRENT;
   r.endReason        = SETUP_OPEN;
   ArrayResize(m_recs, n + 1, 256);
   m_recs[n] = r;
   m_cur = n;
   //--- §10.5: Sweeps vivos de su dirección cuyo extremo es anterior o igual a su vela
   for(int a = 0; a < ArraySize(m_alive); a++)
     {
      const int s = m_alive[a];
      if(m_sweeps[s].direction == ev.direction && ev.barTime >= m_sweeps[s].extremeBarTime)
        {
         Link(s, ev.confirmedAt);
         ArrayRemove(m_alive, a, 1);
         a--;
        }
     }
   return(true);
  }

//+------------------------------------------------------------------+
//| §11.1: FVG M1 candidato del setup abierto                         |
//+------------------------------------------------------------------+
bool CSetupEngine::AddFvg(const FvgEvent &ev)
  {
   if(!m_initialized || ev.timeframe != PERIOD_M1)
      return(false);
   if(Late(ev.confirmedAt, "FVG M1"))
      return(false);
   if(m_cur < 0)
      return(false);
   const SetupRecord r = m_recs[m_cur];
   if(ev.chochLinked && ev.chochBarTime == r.chochBarTime && ev.chochDirection == r.direction && ev.direction == r.direction)
      m_recs[m_cur].fvgLinkedSeen++;            // observación
   if(!ev.displacement || !ev.chochLinked || ev.chochBarTime != r.chochBarTime || ev.chochDirection != r.direction ||
      ev.direction != r.direction)
      return(false);
   SetupCandidate c;
   c.bar3Time     = ev.bar3Time;
   c.confirmedAt  = ev.confirmedAt;
   c.topPoints    = ev.topPoints;
   c.bottomPoints = ev.bottomPoints;
   c.inWarmup     = ev.inWarmup;
   c.status       = 0;
   //--- observación
   CandidateLog lg;
   lg.setupId      = r.id;
   lg.bar3Time     = ev.bar3Time;
   lg.confirmedAt  = ev.confirmedAt;
   lg.topPoints    = ev.topPoints;
   lg.bottomPoints = ev.bottomPoints;
   lg.inWarmup     = ev.inWarmup;
   lg.mitigationId = -1;
   lg.mitigatedAt  = 0;
   lg.ordinal1At   = 0;
   lg.status       = CAND_ACTIVE;
   lg.statusTime   = 0;
   c.logIndex      = ArraySize(m_candLog);
   ArrayResize(m_candLog, c.logIndex + 1, 256);
   m_candLog[c.logIndex] = lg;
   const int n = ArraySize(m_cands);
   ArrayResize(m_cands, n + 1, 16);
   m_cands[n] = c;
   m_recs[m_cur].candidates++;
   return(true);
  }

bool CSetupEngine::AddInvalidation(const InvalidationEvent &ev)
  {
   if(!m_initialized || ev.fvgTimeframe != PERIOD_M1)
      return(false);
   if(Late(ev.confirmedAt, "invalidación"))
      return(false);
   if(m_cur < 0)
      return(false);
   for(int i = 0; i < ArraySize(m_cands); i++)
      if(m_cands[i].bar3Time == ev.fvgBar3Time && m_cands[i].status == 0)
        {
         m_cands[i].status = 1;
         m_recs[m_cur].candidatesInvalidated++;
         m_candLog[m_cands[i].logIndex].status     = CAND_INVALIDATED;
         m_candLog[m_cands[i].logIndex].statusTime = ev.confirmedAt;
         return(true);
        }
   return(false);
  }

//+------------------------------------------------------------------+
//| §11.2: Engulfing de ordinal 1 sobre un candidato = disparo         |
//+------------------------------------------------------------------+
bool CSetupEngine::AddLink(const EngulfingLink &k, const double signalPrice)
  {
   if(!m_initialized || k.fvgTimeframe != PERIOD_M1)
      return(false);
   if(Late(k.engulfingConfirmedAt, "Engulfing"))
      return(false);
   if(k.ordinal != 1 || m_cur < 0)
      return(false);
   int c = -1;
   for(int i = 0; i < ArraySize(m_cands); i++)
      if(m_cands[i].bar3Time == k.fvgBar3Time && m_cands[i].status == 0)
        {
         c = i;
         break;
        }
   if(c < 0)
      return(false);
   SetupRecord r = m_recs[m_cur];
   if(!r.linked)
     {
      m_cands[c].status = 2;                  // su ordinal 1 llegó antes del vínculo: ya no puede disparar
      m_recs[m_cur].candidatesSpent++;
      m_candLog[m_cands[c].logIndex].status     = CAND_SPENT;
      m_candLog[m_cands[c].logIndex].statusTime = k.engulfingConfirmedAt;
      m_candLog[m_cands[c].logIndex].ordinal1At = k.engulfingConfirmedAt;
      return(false);
     }
   int ref = r.refSweepSeq - 1;
   EntrySignal g;
   ZeroMemory(g);
   g.setupId               = r.id;
   g.direction             = r.direction;
   g.time                  = k.engulfingConfirmedAt;
   g.engulfingBarTime      = k.engulfingBarTime;
   g.signalPrice           = signalPrice;
   g.fvgBar3Time           = m_cands[c].bar3Time;
   g.fvgConfirmedAt        = m_cands[c].confirmedAt;
   g.fvgTopPoints          = m_cands[c].topPoints;
   g.fvgBottomPoints       = m_cands[c].bottomPoints;
   g.mitigationId          = k.mitigationId;
   g.mitigationConfirmedAt = k.mitigationConfirmedAt;
   g.chochBarTime          = r.chochBarTime;
   g.chochConfirmedAt      = r.chochConfirmedAt;
   g.sweepCount            = r.sweepCount;
   g.refSweepSeq           = r.refSweepSeq;
   g.sweepTimeframe        = m_sweeps[ref].timeframe;
   g.sweepUnitId           = m_sweeps[ref].unitId;
   g.sweepBarTime          = m_sweeps[ref].barTime;
   g.sweepConfirmedAt      = m_sweeps[ref].confirmedAt;
   g.extremePoints         = r.refExtremePoints;
   g.htfH4                 = Trend(PERIOD_H4, g.time);
   g.htfH1                 = Trend(PERIOD_H1, g.time);
   g.inWarmup              = m_sweeps[ref].inWarmup || r.chochInWarmup || m_cands[c].inWarmup || k.inWarmup;
   bool htfOk = true;
   if(m_htfMode == HTF_H4_AND_H1)
      htfOk = (g.htfH4 == g.direction && g.htfH1 == g.direction);
   else if(m_htfMode == HTF_H4_ONLY)
      htfOk = (g.htfH4 == g.direction);
   else if(m_htfMode == HTF_H1_ONLY)
      htfOk = (g.htfH1 == g.direction);
   g.status = g.inWarmup ? SIG_REJECTED_WARMUP : (htfOk ? SIG_TRIGGERED : SIG_REJECTED_HTF);
   const int n = ArraySize(m_signals);
   ArrayResize(m_signals, n + 1, 64);
   m_signals[n] = g;
   m_candLog[m_cands[c].logIndex].status     = CAND_TRIGGERED;
   m_candLog[m_cands[c].logIndex].statusTime = g.time;
   m_candLog[m_cands[c].logIndex].ordinal1At = g.time;
   EndCurrent(SETUP_TRIGGERED, g.time);
   return(true);
  }

//+------------------------------------------------------------------+
//| Observación (v0.10.0): Displacement M1 ligado al CHOCH del setup  |
//| abierto y mitigación de un candidato activo. No cambian nada de   |
//| §10–§11: solo cuentan para el funnel de Research.                  |
//+------------------------------------------------------------------+
bool CSetupEngine::ObserveDisplacement(const DisplacementEvent &ev)
  {
   if(!m_initialized || m_cur < 0 || ev.timeframe != PERIOD_M1 || !ev.linked)
      return(false);
   if(ev.chochBarTime != m_recs[m_cur].chochBarTime || ev.chochDirection != m_recs[m_cur].direction ||
      ev.direction != m_recs[m_cur].direction)
      return(false);
   m_recs[m_cur].dispSeen++;
   return(true);
  }

bool CSetupEngine::ObserveMitigation(const MitigationEvent &ev)
  {
   if(!m_initialized || m_cur < 0 || ev.fvgTimeframe != PERIOD_M1)
      return(false);
   for(int i = 0; i < ArraySize(m_cands); i++)
      if(m_cands[i].bar3Time == ev.fvgBar3Time && m_cands[i].status == 0 && m_candLog[m_cands[i].logIndex].mitigatedAt == 0)
        {
         m_candLog[m_cands[i].logIndex].mitigationId = ev.id;
         m_candLog[m_cands[i].logIndex].mitigatedAt  = ev.confirmedAt;
         m_recs[m_cur].candidatesMitigated++;
         return(true);
        }
   return(false);
  }

bool CSetupEngine::GetCandidateLog(const int i, CandidateLog &out) const
  {
   if(i < 0 || i >= ArraySize(m_candLog))
      return(false);
   out = m_candLog[i];
   return(true);
  }

//+------------------------------------------------------------------+
bool CSetupEngine::GetSweep(const int i, SetupSweep &out) const
  {
   if(i < 0 || i >= ArraySize(m_sweeps))
      return(false);
   out = m_sweeps[i];
   return(true);
  }

bool CSetupEngine::GetSetup(const int i, SetupRecord &out) const
  {
   if(i < 0 || i >= ArraySize(m_recs))
      return(false);
   out = m_recs[i];
   return(true);
  }

bool CSetupEngine::GetSignal(const int i, EntrySignal &out) const
  {
   if(i < 0 || i >= ArraySize(m_signals))
      return(false);
   out = m_signals[i];
   return(true);
  }

//+------------------------------------------------------------------+
string HtfToString(const int t) { return(t > 0 ? "UP" : (t < 0 ? "DOWN" : "UNDEFINED")); }

string SignalStatusToString(const ENUM_SIGNAL_STATUS s)
  {
   switch(s)
     {
      case SIG_TRIGGERED:       return("TRIGGERED");
      case SIG_REJECTED_WARMUP: return("REJECTED_WARMUP");
      case SIG_REJECTED_HTF:    return("REJECTED_HTF");
     }
   return("?");
  }

string SetupEndToString(const ENUM_SETUP_END e)
  {
   switch(e)
     {
      case SETUP_OPEN:              return("OPEN");
      case SETUP_SUPERSEDED:        return("SUPERSEDED");
      case SETUP_SWEEP_INVALIDATED: return("SWEEP_INVALIDATED");
      case SETUP_TRIGGERED:         return("TRIGGERED");
     }
   return("?");
  }

string CandidateStatusToString(const ENUM_CANDIDATE_STATUS s)
  {
   switch(s)
     {
      case CAND_ACTIVE:      return("ACTIVE");
      case CAND_INVALIDATED: return("INVALIDATED");
      case CAND_SPENT:       return("SPENT");
      case CAND_TRIGGERED:   return("TRIGGERED");
     }
   return("?");
  }

//--- Funnel (v0.10.0): etapa máxima de un setup vinculado. 1 vinculado, 2 Displacement visto, 3 FVG candidato,
//    4 candidato mitigado, 5 disparo. Las etapas 6+ (HTF/calentamiento, ejecución, salida) están en la señal.
int SetupMaxStage(const SetupRecord &r)
  {
   if(r.endReason == SETUP_TRIGGERED)
      return(5);
   if(r.candidatesMitigated > 0)
      return(4);
   if(r.candidates > 0)
      return(3);
   return(r.dispSeen > 0 ? 2 : 1);
  }

//--- Motivo de no entrada de un setup vinculado que no disparó (vacío si disparó)
string SetupNoEntryReason(const SetupRecord &r)
  {
   if(r.endReason == SETUP_TRIGGERED)
      return("");
   if(r.candidates == 0)
      return(r.dispSeen == 0 ? "NO_DISPLACEMENT" : (r.fvgLinkedSeen > 0 ? "FVG_WITHOUT_DISPLACEMENT" : "NO_FVG"));
   if(r.candidatesMitigated == 0)
      return(r.candidatesInvalidated == r.candidates ? "CANDIDATES_INVALIDATED" : "NOT_MITIGATED");
   return(r.candidatesMitigated > r.candidatesSpent ? "NO_ENGULFING" : "ENGULFING_BEFORE_LINK");
  }

string SweepStatusToString(const ENUM_SETUP_SWEEP_STATUS s)
  {
   switch(s)
     {
      case SSW_ALIVE:         return("ALIVE");
      case SSW_LINKED:        return("LINKED");
      case SSW_CONSUMED_DEAD: return("CONSUMED_DEAD");
      case SSW_INVALIDATED:   return("INVALIDATED");
      case SSW_BEFORE_START:  return("BEFORE_START");
     }
   return("?");
  }

#endif // SMARTMONEYEA_SETUPENGINE_MQH
//+------------------------------------------------------------------+
