//+------------------------------------------------------------------+
//|                                              LiquidityEngine.mqh |
//|                                               SmartMoneyEA v0.3.0 |
//|                                                                  |
//|  Formación de liquidez de UN timeframe (docs/definitions.md §3):  |
//|    §3.1 unidad SWING_HIGH / SWING_LOW por cada swing bruto        |
//|    §3.2 tol = k × ATR(14) (media simple de 14 TR)                 |
//|    §3.3 grupo: max - min <= tol y nivel intacto; nivel = extremo  |
//|    §3.4 asignación: pool más reciente > suelto más reciente       |
//|    §3.5 pertenencia única y permanente                            |
//|    §3.6 horizonte H en velas                                      |
//|    §3.7 normalización, orden SH -> SL, calentamiento              |
//|                                                                  |
//|  NO implementa ciclo de vida ni Sweep (Sweep: SweepEngine.mqh).   |
//|                                                                  |
//|  Máquina de estados PURA: no lee datos de mercado. Recibe, vela   |
//|  cerrada a vela cerrada, el OHLC y los swings brutos confirmados  |
//|  en ese cierre. Testeable con datos sintéticos                    |
//|  (MQL5/Tests/TestLiquidityRules.mq5).                             |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_LIQUIDITYENGINE_MQH
#define SMARTMONEYEA_LIQUIDITYENGINE_MQH

#include "Types.mqh"

#define LIQ_ATR_PERIOD 14            // §3.2: ATR(14) -> 15 velas cerradas (14 TR + un cierre previo)

class CLiquidityEngine
  {
private:
   ENUM_TIMEFRAMES   m_timeframe;
   int               m_strength;        // N de la §1 (solo para el calentamiento, §3.7)
   double            m_k;               // k_TF
   int               m_horizon;         // H_TF
   int               m_digits;
   double            m_point;
   bool              m_initialized;

   //--- Velas recientes (ventana deslizante). Índice absoluto = m_barBase + posición.
   long              m_barBase;
   long              m_barCount;        // velas procesadas desde Reset
   int               m_barCapacity;     // mínimo que debe conservarse (horizonte + ATR + N)
   datetime          m_barTime[];
   double            m_high[];
   double            m_low[];
   double            m_close[];
   double            m_tr[];            // TR normalizado; 0 en la primera vela (sin cierre previo)
   datetime          m_lastCloseTime;

   //--- Liquidez (sin recorte: el horizonte no hace caducar unidades, §3.6)
   LiquiditySwing    m_swings[];        // orden de confirmación (= orden de vela)
   LiquidityPool     m_pools[];         // orden de formación; m_pools[id-1]
   LiquidityEvent    m_events[];        // append-only
   long              m_totalEvents;

   datetime          m_warmupBarTime;   // §3.7: vela con la que termina el calentamiento
   datetime          m_warmupEndTime;   //       y su cierre (0 = sigue en calentamiento)

   int               PosOf(const long absIndex) const { return((int)(absIndex - m_barBase)); }
   long              FindBarIndex(const datetime time) const;
   void              PushBar(const datetime barTime, const double high, const double low, const double close);
   bool              CurrentAtr(double &atr) const;
   bool              Greater(const double a, const double b) const { return(a - b >  0.5 * m_point); }
   bool              Less(const double a, const double b)    const { return(b - a >  0.5 * m_point); }
   bool              RangeWithin(const double hi, const double lo, const double tol) const;
   bool              Eligible(const ENUM_SWING_TYPE type, const double zoneHigh, const double zoneLow,
                              const long lastIndex, const double price, const long swingIndex,
                              const double tol, double &newHigh, double &newLow, int &between) const;
   void              ProcessSwing(const SwingPoint &swing, const datetime barTime, const datetime closeTime,
                                  const bool hasAtr, const double atr);
   void              PushEvent(const LiquidityEvent &ev);
   void              FillPoolEvent(LiquidityEvent &ev, const LiquidityPool &pool) const;

public:
                     CLiquidityEngine(void);

   bool              Init(const ENUM_TIMEFRAMES timeframe, const int strength, const double k,
                          const int horizon, const int digits, const double point);
   void              Reset(void);

   //--- Procesa el cierre de UNA vela. 'swings' = swings brutos con confirmedAt == closeTime.
   //    Retorna el nº de eventos nuevos, o -1 si la vela no es posterior a la anterior.
   int               OnBarClose(const datetime barTime, const datetime closeTime,
                                const double high, const double low, const double close,
                                const SwingPoint &swings[], const int swingCount);

   //--- Consultas. Índice 0 = más reciente en swings y eventos.
   ENUM_TIMEFRAMES   Timeframe(void)       const { return(m_timeframe); }
   double            K(void)               const { return(m_k); }
   int               Horizon(void)         const { return(m_horizon); }
   int               PriceDigits(void)     const { return(m_digits); }
   double            PricePoint(void)      const { return(m_point); }
   long              BarsProcessed(void)   const { return(m_barCount); }
   long              WarmupBars(void)      const { return((long)m_horizon + 2 * m_strength + 2); }
   datetime          WarmupBarTime(void)   const { return(m_warmupBarTime); }
   datetime          WarmupEndTime(void)   const { return(m_warmupEndTime); }
   long              TotalEvents(void)     const { return(m_totalEvents); }
   int               SwingCount(void)      const { return(ArraySize(m_swings)); }
   int               PoolCount(void)       const { return(ArraySize(m_pools)); }
   int               EventCount(void)      const { return(ArraySize(m_events)); }
   bool              GetSwing(const int index, LiquiditySwing &out) const;
   bool              GetPool(const int index, LiquidityPool &out) const;      // 0 = más reciente
   bool              GetPoolById(const int id, LiquidityPool &out) const;
   bool              GetEvent(const int index, LiquidityEvent &out) const;
   int               GetPoolMembers(const int id, LiquiditySwing &out[]) const; // cronológico

   //--- Capacidad que debe tener un buffer de swings brutos para no perder ninguno en
   //    'bars' velas con SwingStrength N: dos swings del mismo tipo distan >= N+1 velas.
   static int        RequiredSwingCapacity(const int bars, const int strength)
     {
      if(bars <= 0 || strength < 1)
         return(0);
      return(2 * ((bars + strength) / (strength + 1)));            // 2 * ceil(bars / (N+1))
     }
  };

//+------------------------------------------------------------------+
CLiquidityEngine::CLiquidityEngine(void)
   : m_timeframe(PERIOD_CURRENT), m_strength(0), m_k(0.0), m_horizon(0), m_digits(0), m_point(0.0),
     m_initialized(false), m_barBase(0), m_barCount(0), m_barCapacity(0), m_lastCloseTime(0),
     m_totalEvents(0), m_warmupBarTime(0), m_warmupEndTime(0)
  {
  }

//+------------------------------------------------------------------+
bool CLiquidityEngine::Init(const ENUM_TIMEFRAMES timeframe, const int strength, const double k,
                            const int horizon, const int digits, const double point)
  {
   m_initialized = false;
   if(strength < 1 || k < 0.0 || horizon < 0 || digits < 0 || point <= 0.0)
     {
      PrintFormat("CLiquidityEngine::Init [%s] - parámetros inválidos (N=%d k=%g H=%d digits=%d point=%g)",
                  EnumToString(timeframe), strength, k, horizon, digits, point);
      return(false);
     }
   m_timeframe   = timeframe;
   m_strength    = strength;
   m_k           = k;
   m_horizon     = horizon;
   m_digits      = digits;
   m_point       = point;
   //--- Velas que deben seguir en memoria: las H entre el último miembro y S, el propio
   //    miembro, S y sus N velas derechas, más la ventana del ATR. Margen holgado.
   m_barCapacity = horizon + 2 * strength + LIQ_ATR_PERIOD + 8;
   Reset();
   m_initialized = true;
   return(true);
  }

//+------------------------------------------------------------------+
void CLiquidityEngine::Reset(void)
  {
   ArrayFree(m_barTime);
   ArrayFree(m_high);
   ArrayFree(m_low);
   ArrayFree(m_close);
   ArrayFree(m_tr);
   ArrayFree(m_swings);
   ArrayFree(m_pools);
   ArrayFree(m_events);
   m_barBase       = 0;
   m_barCount      = 0;
   m_lastCloseTime = 0;
   m_totalEvents   = 0;
   m_warmupBarTime = 0;
   m_warmupEndTime = 0;
  }

//+------------------------------------------------------------------+
int CLiquidityEngine::OnBarClose(const datetime barTime, const datetime closeTime,
                                 const double high, const double low, const double close,
                                 const SwingPoint &swings[], const int swingCount)
  {
   if(!m_initialized)
      return(-1);
   if(closeTime <= barTime || closeTime <= m_lastCloseTime ||
      (ArraySize(m_barTime) > 0 && barTime <= m_barTime[ArraySize(m_barTime) - 1]))
     {
      PrintFormat("CLiquidityEngine [%s] - vela rechazada (vela %s, cierre %s, cierre anterior %s)",
                  EnumToString(m_timeframe), TimeToString(barTime), TimeToString(closeTime),
                  TimeToString(m_lastCloseTime));
      return(-1);
     }

   const long eventsBefore = m_totalEvents;

   PushBar(barTime, high, low, close);
   m_lastCloseTime = closeTime;

   //--- §3.7 calentamiento: desde este cierre todo swing tiene su horizonte completo detectable
   if(m_warmupEndTime == 0 && m_barCount >= WarmupBars())
     {
      m_warmupBarTime = barTime;
      m_warmupEndTime = closeTime;
     }

   //--- §3.2: ATR de la última vela cerrada en este cierre (= confirmedAt de los swings del lote)
   double atr = 0.0;
   const bool hasAtr = CurrentAtr(atr);

   //--- §3.7: orden determinista SH -> SL (tipos distintos, no interactúan)
   const int n = MathMin(swingCount, ArraySize(swings));
   for(int pass = 0; pass < 2; pass++)
     {
      const ENUM_SWING_TYPE wanted = (pass == 0) ? SWING_HIGH : SWING_LOW;
      for(int i = 0; i < n; i++)
         if(swings[i].type == wanted)
            ProcessSwing(swings[i], barTime, closeTime, hasAtr, atr);
     }

   return((int)(m_totalEvents - eventsBefore));
  }

//+------------------------------------------------------------------+
void CLiquidityEngine::PushBar(const datetime barTime, const double high, const double low, const double close)
  {
   int size = ArraySize(m_barTime);
   double tr = 0.0;
   if(size > 0)
     {
      const double pc = m_close[size - 1];
      tr = NormalizeDouble(MathMax(high - low, MathMax(MathAbs(high - pc), MathAbs(low - pc))), m_digits);
     }

   ArrayResize(m_barTime, size + 1, 512);
   ArrayResize(m_high,    size + 1, 512);
   ArrayResize(m_low,     size + 1, 512);
   ArrayResize(m_close,   size + 1, 512);
   ArrayResize(m_tr,      size + 1, 512);
   m_barTime[size] = barTime;
   m_high[size]    = high;
   m_low[size]     = low;
   m_close[size]   = close;
   m_tr[size]      = tr;
   m_barCount++;

   //--- Recorte amortizado: se conservan siempre al menos m_barCapacity velas
   size++;
   if(size > 2 * m_barCapacity)
     {
      const int drop = size - m_barCapacity;
      ArrayRemove(m_barTime, 0, drop);
      ArrayRemove(m_high,    0, drop);
      ArrayRemove(m_low,     0, drop);
      ArrayRemove(m_close,   0, drop);
      ArrayRemove(m_tr,      0, drop);
      m_barBase += drop;
     }
  }

//+------------------------------------------------------------------+
//| §3.2: media simple de los 14 últimos TR (la vela actual incluida)|
//+------------------------------------------------------------------+
bool CLiquidityEngine::CurrentAtr(double &atr) const
  {
   atr = 0.0;
   const int size = ArraySize(m_barTime);
   if(m_barCount < LIQ_ATR_PERIOD + 1 || size < LIQ_ATR_PERIOD + 1)
      return(false);
   double sum = 0.0;
   for(int j = size - LIQ_ATR_PERIOD; j < size; j++)      // orden cronológico (reproducible en Python)
      sum += m_tr[j];
   atr = sum / LIQ_ATR_PERIOD;
   return(true);
  }

//+------------------------------------------------------------------+
long CLiquidityEngine::FindBarIndex(const datetime time) const
  {
   int lo = 0, hi = ArraySize(m_barTime) - 1;
   while(lo <= hi)
     {
      const int mid = (lo + hi) / 2;
      if(m_barTime[mid] == time)
         return(m_barBase + mid);
      if(m_barTime[mid] < time)
         lo = mid + 1;
      else
         hi = mid - 1;
     }
   return(-1);
  }

//+------------------------------------------------------------------+
//| §3.3 / §3.7: NormalizeDouble(max - min) <= tol (margen 1e-6 pt)  |
//+------------------------------------------------------------------+
bool CLiquidityEngine::RangeWithin(const double hi, const double lo, const double tol) const
  {
   return(NormalizeDouble(hi - lo, m_digits) <= tol + 1e-6 * m_point);
  }

//+------------------------------------------------------------------+
//| Candidato (pool o swing suelto) con zona [zoneLow, zoneHigh] y   |
//| último miembro en lastIndex, frente al swing nuevo (price, en la |
//| vela swingIndex). §3.6 horizonte, §3.3 rango y nivel intacto.    |
//+------------------------------------------------------------------+
bool CLiquidityEngine::Eligible(const ENUM_SWING_TYPE type, const double zoneHigh, const double zoneLow,
                                const long lastIndex, const double price, const long swingIndex,
                                const double tol, double &newHigh, double &newLow, int &between) const
  {
   between = (int)(swingIndex - lastIndex - 1);
   if(between < 0 || between > m_horizon)
      return(false);

   newHigh = MathMax(zoneHigh, price);
   newLow  = MathMin(zoneLow, price);
   if(!RangeWithin(newHigh, newLow, tol))
      return(false);

   //--- Nivel intacto: velas estrictamente entre el último miembro y el swing nuevo
   const int from = PosOf(lastIndex + 1);
   const int to   = PosOf(swingIndex - 1);
   if(between > 0 && from < 0)
     {
      //--- No debería ocurrir: m_barCapacity cubre el horizonte (§3.6)
      PrintFormat("CLiquidityEngine [%s] - ERROR: velas del horizonte fuera de memoria", EnumToString(m_timeframe));
      return(false);
     }
   for(int j = from; j <= to; j++)
     {
      if(type == SWING_HIGH ? Greater(m_high[j], newHigh) : Less(m_low[j], newLow))
         return(false);
     }
   return(true);
  }

//+------------------------------------------------------------------+
void CLiquidityEngine::ProcessSwing(const SwingPoint &swing, const datetime barTime, const datetime closeTime,
                                    const bool hasAtr, const double atr)
  {
   if(swing.confirmedAt != closeTime)
     {
      PrintFormat("CLiquidityEngine [%s] - swing rechazado: confirmedAt %s != cierre %s",
                  EnumToString(m_timeframe), TimeToString(swing.confirmedAt), TimeToString(closeTime));
      return;
     }
   const long swingIndex = FindBarIndex(swing.time);
   if(swingIndex < 0)
     {
      PrintFormat("CLiquidityEngine [%s] - swing rechazado: su vela %s no se entregó al motor",
                  EnumToString(m_timeframe), TimeToString(swing.time));
      return;
     }
   const int pos = PosOf(swingIndex);
   const double barExtreme = (swing.type == SWING_HIGH) ? m_high[pos] : m_low[pos];
   if(Greater(swing.price, barExtreme) || Less(swing.price, barExtreme))
      PrintFormat("CLiquidityEngine [%s] - AVISO: precio del swing %s distinto del extremo de su vela %s",
                  EnumToString(m_timeframe), DoubleToString(swing.price, m_digits), DoubleToString(barExtreme, m_digits));

   const ENUM_SWING_TYPE type = swing.type;
   const double tol = hasAtr ? m_k * atr : 0.0;

   //--- §3.1 / §3.5: nace la unidad individual
   LiquiditySwing rec;
   rec.swing    = swing;
   rec.barIndex = swingIndex;
   rec.hasAtr   = hasAtr;
   rec.atr      = hasAtr ? atr : 0.0;
   rec.tol      = tol;
   rec.poolId   = -1;
   rec.joinedAt = 0;

   LiquidityEvent ev;
   ev.type               = LIQ_EVENT_SWING;
   ev.swingType          = type;
   ev.timeframe          = m_timeframe;
   ev.barTime            = barTime;
   ev.confirmedAt        = closeTime;
   ev.swingTime          = swing.time;
   ev.swingPrice         = swing.price;
   ev.swingBarIndex      = swingIndex;
   ev.poolId             = -1;
   ev.level              = 0.0;
   ev.levelBefore        = 0.0;
   ev.zoneLow            = 0.0;
   ev.zoneHigh           = 0.0;
   ev.memberCount        = 0;
   ev.prevMemberTime     = 0;
   ev.prevMemberBarIndex = -1;
   ev.ageBars            = -1;
   ev.hasAtr             = hasAtr;
   ev.atr                = rec.atr;
   ev.tol                = tol;
   PushEvent(ev);

   if(hasAtr)
     {
      //--- §3.4 (1): pools elegibles -> el de último miembro más reciente
      int    bestPool = -1;
      double bestHigh = 0.0, bestLow = 0.0;
      int    bestBetween = 0;
      for(int p = 0; p < ArraySize(m_pools); p++)
        {
         if(m_pools[p].type != type)
            continue;
         double nh, nl;
         int    between;
         if(!Eligible(type, m_pools[p].zoneHigh, m_pools[p].zoneLow, m_pools[p].lastMemberBarIndex,
                      swing.price, swingIndex, tol, nh, nl, between))
            continue;
         if(bestPool < 0 || m_pools[p].lastMemberConfirmedAt > m_pools[bestPool].lastMemberConfirmedAt)
           {
            bestPool    = p;
            bestHigh    = nh;
            bestLow     = nl;
            bestBetween = between;
           }
        }

      if(bestPool >= 0)
        {
         LiquidityPool pool = m_pools[bestPool];
         const datetime prevTime  = pool.lastMemberTime;
         const long     prevIndex = pool.lastMemberBarIndex;
         const double   before    = pool.level;
         pool.zoneHigh              = bestHigh;
         pool.zoneLow               = bestLow;
         pool.level                 = (type == SWING_HIGH) ? bestHigh : bestLow;
         pool.memberCount++;
         pool.lastMemberTime        = swing.time;
         pool.lastMemberBarIndex    = swingIndex;
         pool.lastMemberConfirmedAt = closeTime;
         pool.lastExtendedAt        = closeTime;
         m_pools[bestPool] = pool;

         rec.poolId   = pool.id;
         rec.joinedAt = closeTime;

         LiquidityEvent px = ev;
         px.type               = LIQ_EVENT_POOL_EXTENDED;
         px.levelBefore        = before;
         px.prevMemberTime     = prevTime;
         px.prevMemberBarIndex = prevIndex;
         px.ageBars            = bestBetween;
         FillPoolEvent(px, pool);
         PushEvent(px);
        }
      else
        {
         //--- §3.4 (2): swing suelto elegible más reciente
         for(int i = ArraySize(m_swings) - 1; i >= 0; i--)
           {
            if(swingIndex - m_swings[i].barIndex - 1 > m_horizon)
               break;                                        // orden de vela: los anteriores están más lejos
            if(m_swings[i].swing.type != type || m_swings[i].poolId >= 0)
               continue;
            double nh, nl;
            int    between;
            const double other = m_swings[i].swing.price;
            if(!Eligible(type, other, other, m_swings[i].barIndex, swing.price, swingIndex, tol, nh, nl, between))
               continue;

            LiquidityPool pool;
            pool.id                    = ArraySize(m_pools) + 1;
            pool.type                  = type;
            pool.timeframe             = m_timeframe;
            pool.zoneHigh              = nh;
            pool.zoneLow               = nl;
            pool.level                 = (type == SWING_HIGH) ? nh : nl;
            pool.memberCount           = 2;
            pool.firstMemberTime       = m_swings[i].swing.time;
            pool.lastMemberTime        = swing.time;
            pool.lastMemberBarIndex    = swingIndex;
            pool.lastMemberConfirmedAt = closeTime;
            pool.formedAt              = closeTime;
            pool.lastExtendedAt        = 0;
            const int np = ArraySize(m_pools);
            ArrayResize(m_pools, np + 1, 256);
            m_pools[np] = pool;

            m_swings[i].poolId   = pool.id;                  // su periodo individual termina aquí (§3.5)
            m_swings[i].joinedAt = closeTime;
            rec.poolId   = pool.id;
            rec.joinedAt = closeTime;

            LiquidityEvent pf = ev;
            pf.type               = LIQ_EVENT_POOL_FORMED;
            pf.prevMemberTime     = m_swings[i].swing.time;
            pf.prevMemberBarIndex = m_swings[i].barIndex;
            pf.ageBars            = between;
            FillPoolEvent(pf, pool);
            PushEvent(pf);
            break;
           }
        }
     }

   const int ns = ArraySize(m_swings);
   ArrayResize(m_swings, ns + 1, 512);
   m_swings[ns] = rec;
  }

//+------------------------------------------------------------------+
void CLiquidityEngine::FillPoolEvent(LiquidityEvent &ev, const LiquidityPool &pool) const
  {
   ev.poolId      = pool.id;
   ev.level       = pool.level;
   ev.zoneLow     = pool.zoneLow;
   ev.zoneHigh    = pool.zoneHigh;
   ev.memberCount = pool.memberCount;
  }

//+------------------------------------------------------------------+
void CLiquidityEngine::PushEvent(const LiquidityEvent &ev)
  {
   const int size = ArraySize(m_events);
   if(ArrayResize(m_events, size + 1, 512) != size + 1)
     {
      PrintFormat("CLiquidityEngine [%s] - ArrayResize falló (err %d)", EnumToString(m_timeframe), GetLastError());
      return;
     }
   m_events[size] = ev;
   m_totalEvents++;
  }

//+------------------------------------------------------------------+
bool CLiquidityEngine::GetSwing(const int index, LiquiditySwing &out) const
  {
   const int size = ArraySize(m_swings);
   if(index < 0 || index >= size)
      return(false);
   out = m_swings[size - 1 - index];
   return(true);
  }

bool CLiquidityEngine::GetPool(const int index, LiquidityPool &out) const
  {
   const int size = ArraySize(m_pools);
   if(index < 0 || index >= size)
      return(false);
   out = m_pools[size - 1 - index];
   return(true);
  }

bool CLiquidityEngine::GetPoolById(const int id, LiquidityPool &out) const
  {
   if(id < 1 || id > ArraySize(m_pools))
      return(false);
   out = m_pools[id - 1];
   return(true);
  }

bool CLiquidityEngine::GetEvent(const int index, LiquidityEvent &out) const
  {
   const int size = ArraySize(m_events);
   if(index < 0 || index >= size)
      return(false);
   out = m_events[size - 1 - index];
   return(true);
  }

int CLiquidityEngine::GetPoolMembers(const int id, LiquiditySwing &out[]) const
  {
   ArrayResize(out, 0);
   int n = 0;
   for(int i = 0; i < ArraySize(m_swings); i++)
     {
      if(m_swings[i].poolId != id)
         continue;
      ArrayResize(out, n + 1);
      out[n++] = m_swings[i];
     }
   return(n);
  }

//+------------------------------------------------------------------+
//| Helpers de texto (logging)                                       |
//+------------------------------------------------------------------+
string LiquidityEventToString(const LiquidityEvent &ev, const int digits)
  {
   const bool   high = (ev.swingType == SWING_HIGH);
   const string tf   = EnumToString(ev.timeframe);
   const string when = TimeToString(ev.confirmedAt, TIME_DATE | TIME_MINUTES);
   const string sw   = StringFormat("%s@%s", DoubleToString(ev.swingPrice, digits),
                                    TimeToString(ev.swingTime, TIME_DATE | TIME_MINUTES));
   const string atr  = ev.hasAtr ? StringFormat("atr=%s tol=%s", DoubleToString(ev.atr, digits + 2),
                                                DoubleToString(ev.tol, digits + 2))
                                 : "atr=n/a";
   switch(ev.type)
     {
      case LIQ_EVENT_SWING:
         return(StringFormat("[%s] LIQ %s %s confirmedAt=%s %s", tf, high ? "SWING_HIGH" : "SWING_LOW", sw, when, atr));
      case LIQ_EVENT_POOL_FORMED:
         return(StringFormat("[%s] LIQ %s_FORMED #%d level=%s zone=[%s,%s] n=%d swing=%s partner=%s age=%d confirmedAt=%s %s",
                             tf, high ? "EQH" : "EQL", ev.poolId, DoubleToString(ev.level, digits),
                             DoubleToString(ev.zoneLow, digits), DoubleToString(ev.zoneHigh, digits), ev.memberCount, sw,
                             TimeToString(ev.prevMemberTime, TIME_DATE | TIME_MINUTES), ev.ageBars, when, atr));
      default:
         return(StringFormat("[%s] LIQ %s_EXTENDED #%d level=%s (antes %s) zone=[%s,%s] n=%d swing=%s prev=%s age=%d confirmedAt=%s %s",
                             tf, high ? "EQH" : "EQL", ev.poolId, DoubleToString(ev.level, digits),
                             DoubleToString(ev.levelBefore, digits), DoubleToString(ev.zoneLow, digits),
                             DoubleToString(ev.zoneHigh, digits), ev.memberCount, sw,
                             TimeToString(ev.prevMemberTime, TIME_DATE | TIME_MINUTES), ev.ageBars, when, atr));
     }
  }

#endif // SMARTMONEYEA_LIQUIDITYENGINE_MQH
//+------------------------------------------------------------------+
