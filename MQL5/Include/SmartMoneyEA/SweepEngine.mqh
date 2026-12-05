//+------------------------------------------------------------------+
//|                                                  SweepEngine.mqh |
//|                                               SmartMoneyEA v0.4.0 |
//|                                                                  |
//|  Sweep de UN timeframe (docs/definitions.md §4):                  |
//|    S1 buy-side: High > nivel y Close <= nivel                     |
//|       sell-side: Low < nivel y Close >= nivel                     |
//|    S2 solo velas cerradas del timeframe de la unidad              |
//|    S3 en cada cierre: (1) Sweep contra las unidades vigentes      |
//|       antes del cierre; (2) se incorporan los eventos de          |
//|       Liquidity de ese cierre (cuentan desde la vela siguiente)   |
//|    S4 un solo primer cruce por unidad: Sweep o cruce sin Sweep    |
//|    S5 cada POOL_FORMED / POOL_EXTENDED crea una versión nueva     |
//|       con su propio primer cruce                                  |
//|                                                                  |
//|  NO implementa ciclo de vida, CHOCH ni entradas.                  |
//|                                                                  |
//|  Máquina de estados PURA: no lee datos de mercado. Recibe, vela   |
//|  cerrada a vela cerrada, el OHLC y los eventos de Liquidity       |
//|  emitidos en ese cierre (CLiquidityEngine). Testeable con datos   |
//|  sintéticos (MQL5/Tests/TestSweepRules.mq5).                      |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_SWEEPENGINE_MQH
#define SMARTMONEYEA_SWEEPENGINE_MQH

#include "Types.mqh"

#define SWEEP_ATR_PERIOD 14          // ATR(14) informativo, misma definición que la §3.2

class CSweepEngine
  {
private:
   ENUM_TIMEFRAMES   m_timeframe;
   int               m_digits;
   double            m_point;
   long              m_warmupBars;
   bool              m_initialized;

   //--- Velas
   long              m_barCount;
   datetime          m_lastBarTime;
   datetime          m_lastCloseTime;
   bool              m_hasPrevClose;
   double            m_prevClose;
   double            m_tr[];             // últimos TR (como mucho SWEEP_ATR_PERIOD), cronológicos
   datetime          m_warmupBarTime;
   datetime          m_warmupEndTime;

   //--- Unidades (todas las versiones, sin recorte: no caducan, §3.6)
   SweepUnit         m_units[];          // m_units[id-1]
   int               m_open[];           // índices de unidades vigentes y sin cruzar, en orden de creación
   int               m_poolCurrent[];    // m_poolCurrent[poolId] = índice de la versión vigente (-1 = ninguna)

   //--- Eventos
   SweepEvent        m_events[];         // append-only
   long              m_totalEvents;
   long              m_crossings;        // primeros cruces (con y sin Sweep)
   long              m_anomalies;        // eventos de Liquidity incoherentes (debe ser 0)

   bool              Greater(const double a, const double b) const { return(a - b >  0.5 * m_point); }
   bool              Less(const double a, const double b)    const { return(b - a >  0.5 * m_point); }
   void              PushTr(const double high, const double low, const double close);
   bool              CurrentAtr(double &atr) const;
   void              Evaluate(const datetime barTime, const datetime closeTime, const double high,
                              const double low, const double close, const bool hasAtr, const double atr);
   bool              ApplyEvent(const LiquidityEvent &ev, const datetime closeTime);
   int               AddUnit(const SweepUnit &unit);
   void              Retire(const int index, const datetime closeTime);
   int               FindLooseSwing(const ENUM_SWING_TYPE side, const datetime swingTime) const;
   void              Anomaly(const string what);

public:
                     CSweepEngine(void);

   bool              Init(const ENUM_TIMEFRAMES timeframe, const int digits, const double point,
                          const long warmupBars);
   void              Reset(void);

   //--- Procesa el cierre de UNA vela. 'events' = eventos de Liquidity con confirmedAt == closeTime,
   //    en el orden en que los emitió CLiquidityEngine. Retorna el nº de Sweeps nuevos, o -1 si la
   //    vela no es posterior a la anterior.
   int               OnBarClose(const datetime barTime, const datetime closeTime,
                                const double high, const double low, const double close,
                                const LiquidityEvent &events[], const int eventCount);

   //--- Consultas. Eventos: índice 0 = más reciente. Unidades: por id (1..UnitCount).
   ENUM_TIMEFRAMES   Timeframe(void)       const { return(m_timeframe); }
   long              BarsProcessed(void)   const { return(m_barCount); }
   long              WarmupBars(void)      const { return(m_warmupBars); }
   datetime          WarmupBarTime(void)   const { return(m_warmupBarTime); }
   datetime          WarmupEndTime(void)   const { return(m_warmupEndTime); }
   long              TotalEvents(void)     const { return(m_totalEvents); }
   datetime          LastCloseTime(void)   const { return(m_lastCloseTime); }
   long              Crossings(void)       const { return(m_crossings); }
   long              Anomalies(void)       const { return(m_anomalies); }
   int               UnitCount(void)       const { return(ArraySize(m_units)); }
   int               OpenUnitCount(void)   const { return(ArraySize(m_open)); }
   int               EventCount(void)      const { return(ArraySize(m_events)); }
   bool              GetUnitById(const int id, SweepUnit &out) const;
   bool              GetEvent(const int index, SweepEvent &out) const;
  };

//+------------------------------------------------------------------+
CSweepEngine::CSweepEngine(void)
   : m_timeframe(PERIOD_CURRENT), m_digits(0), m_point(0.0), m_warmupBars(0), m_initialized(false),
     m_barCount(0), m_lastBarTime(0), m_lastCloseTime(0), m_hasPrevClose(false), m_prevClose(0.0),
     m_warmupBarTime(0), m_warmupEndTime(0), m_totalEvents(0), m_crossings(0), m_anomalies(0)
  {
  }

//+------------------------------------------------------------------+
bool CSweepEngine::Init(const ENUM_TIMEFRAMES timeframe, const int digits, const double point,
                        const long warmupBars)
  {
   m_initialized = false;
   if(digits < 0 || point <= 0.0 || warmupBars < 0)
     {
      PrintFormat("CSweepEngine::Init [%s] - parámetros inválidos (digits=%d point=%g warmup=%I64d)",
                  EnumToString(timeframe), digits, point, warmupBars);
      return(false);
     }
   m_timeframe  = timeframe;
   m_digits     = digits;
   m_point      = point;
   m_warmupBars = warmupBars;
   Reset();
   m_initialized = true;
   return(true);
  }

//+------------------------------------------------------------------+
void CSweepEngine::Reset(void)
  {
   ArrayFree(m_tr);
   ArrayFree(m_units);
   ArrayFree(m_open);
   ArrayFree(m_poolCurrent);
   ArrayFree(m_events);
   m_barCount      = 0;
   m_lastBarTime   = 0;
   m_lastCloseTime = 0;
   m_hasPrevClose  = false;
   m_prevClose     = 0.0;
   m_warmupBarTime = 0;
   m_warmupEndTime = 0;
   m_totalEvents   = 0;
   m_crossings     = 0;
   m_anomalies     = 0;
  }

//+------------------------------------------------------------------+
int CSweepEngine::OnBarClose(const datetime barTime, const datetime closeTime,
                             const double high, const double low, const double close,
                             const LiquidityEvent &events[], const int eventCount)
  {
   if(!m_initialized)
      return(-1);
   if(closeTime <= barTime || closeTime <= m_lastCloseTime || (m_barCount > 0 && barTime <= m_lastBarTime))
     {
      PrintFormat("CSweepEngine [%s] - vela rechazada (vela %s, cierre %s, cierre anterior %s)",
                  EnumToString(m_timeframe), TimeToString(barTime), TimeToString(closeTime),
                  TimeToString(m_lastCloseTime));
      return(-1);
     }

   const long eventsBefore = m_totalEvents;

   PushTr(high, low, close);
   m_barCount++;
   m_lastBarTime   = barTime;
   m_lastCloseTime = closeTime;

   //--- Calentamiento: el mismo que Liquidity (§3.7), porque las unidades salen de ella
   if(m_warmupEndTime == 0 && m_barCount >= m_warmupBars)
     {
      m_warmupBarTime = barTime;
      m_warmupEndTime = closeTime;
     }

   double atr = 0.0;
   const bool hasAtr = CurrentAtr(atr);

   //--- S3 (1): Sweep contra las unidades vigentes ANTES de este cierre
   Evaluate(barTime, closeTime, high, low, close, hasAtr, atr);

   //--- S3 (2): eventos de Liquidity confirmados en este cierre (cuentan desde la vela siguiente)
   const int n = MathMin(eventCount, ArraySize(events));
   for(int i = 0; i < n; i++)
      ApplyEvent(events[i], closeTime);

   return((int)(m_totalEvents - eventsBefore));
  }

//+------------------------------------------------------------------+
//| TR normalizado (misma fórmula que la §3.2); la primera vela no   |
//| tiene TR                                                         |
//+------------------------------------------------------------------+
void CSweepEngine::PushTr(const double high, const double low, const double close)
  {
   if(m_hasPrevClose)
     {
      const double pc = m_prevClose;
      const double tr = NormalizeDouble(MathMax(high - low, MathMax(MathAbs(high - pc), MathAbs(low - pc))), m_digits);
      int size = ArraySize(m_tr);
      if(size == SWEEP_ATR_PERIOD)
        {
         ArrayRemove(m_tr, 0, 1);
         size--;
        }
      ArrayResize(m_tr, size + 1, SWEEP_ATR_PERIOD);
      m_tr[size] = tr;
     }
   m_prevClose    = close;
   m_hasPrevClose = true;
  }

//+------------------------------------------------------------------+
//| Media simple de los 14 últimos TR (la vela actual incluida).     |
//| Requiere 15 velas cerradas, como la §3.2.                        |
//+------------------------------------------------------------------+
bool CSweepEngine::CurrentAtr(double &atr) const
  {
   atr = 0.0;
   if(ArraySize(m_tr) < SWEEP_ATR_PERIOD)
      return(false);
   double sum = 0.0;
   for(int j = 0; j < SWEEP_ATR_PERIOD; j++)                 // orden cronológico (reproducible en Python)
      sum += m_tr[j];
   atr = sum / SWEEP_ATR_PERIOD;
   return(true);
  }

//+------------------------------------------------------------------+
//| S1 + S4 sobre cada unidad vigente sin cruzar. Orden determinista:|
//| buy-side antes que sell-side; dentro de cada lado, por creación. |
//+------------------------------------------------------------------+
void CSweepEngine::Evaluate(const datetime barTime, const datetime closeTime, const double high,
                            const double low, const double close, const bool hasAtr, const double atr)
  {
   int crossedIdx[];
   int nc = 0;
   for(int pass = 0; pass < 2; pass++)
     {
      const ENUM_SWING_TYPE side = (pass == 0) ? SWING_HIGH : SWING_LOW;
      for(int o = 0; o < ArraySize(m_open); o++)
        {
         const int u = m_open[o];
         if(m_units[u].side != side)
            continue;
         if(m_units[u].activeFrom > barTime)
           {
            //--- No debería ocurrir: S3 aplica los eventos después de evaluar
            Anomaly(StringFormat("unidad #%d elegible desde %s evaluada con la vela %s", m_units[u].id,
                                 TimeToString(m_units[u].activeFrom), TimeToString(barTime)));
            continue;
           }
         const double level = m_units[u].level;
         //--- S4: cruce = High > nivel (buy) / Low < nivel (sell). Igualar no es cruzar.
         const bool cross = (side == SWING_HIGH) ? Greater(high, level) : Less(low, level);
         if(!cross)
            continue;
         //--- S1: el cierre vuelve dentro (Close = nivel cuenta como dentro)
         const bool sweep = (side == SWING_HIGH) ? !Greater(close, level) : !Less(close, level);

         m_units[u].crossed      = true;
         m_units[u].swept        = sweep;
         m_units[u].crossBarTime = barTime;
         m_crossings++;
         ArrayResize(crossedIdx, nc + 1, 16);
         crossedIdx[nc++] = u;

         if(!sweep)
            continue;

         SweepEvent ev;
         ev.timeframe      = m_timeframe;
         ev.side           = side;
         ev.unitId         = m_units[u].id;
         ev.unitKind       = m_units[u].kind;
         ev.poolId         = m_units[u].poolId;
         ev.version        = m_units[u].version;
         ev.level          = level;
         ev.zoneLow        = m_units[u].zoneLow;
         ev.zoneHigh       = m_units[u].zoneHigh;
         ev.memberCount    = m_units[u].memberCount;
         ev.members        = m_units[u].members;
         ev.unitHasAtr     = m_units[u].hasAtr;
         ev.unitAtr        = m_units[u].atr;
         ev.tol            = m_units[u].tol;
         ev.unitActiveFrom = m_units[u].activeFrom;
         ev.barTime        = barTime;
         ev.confirmedAt    = closeTime;
         ev.barIndex       = m_barCount - 1;
         ev.high           = high;
         ev.low            = low;
         ev.close          = close;
         ev.penetration    = NormalizeDouble((side == SWING_HIGH) ? high - level : level - low, m_digits);
         ev.hasAtr         = hasAtr;
         ev.atr            = hasAtr ? atr : 0.0;
         ev.inWarmup       = (m_warmupEndTime == 0 || closeTime < m_warmupEndTime);

         const int size = ArraySize(m_events);
         if(ArrayResize(m_events, size + 1, 256) != size + 1)
           {
            PrintFormat("CSweepEngine [%s] - ArrayResize falló (err %d)", EnumToString(m_timeframe), GetLastError());
            continue;
           }
         m_events[size] = ev;
         m_totalEvents++;
        }
     }

   //--- S4: las unidades cruzadas ya no se evalúan más
   for(int c = 0; c < nc; c++)
      for(int o = ArraySize(m_open) - 1; o >= 0; o--)
         if(m_open[o] == crossedIdx[c])
           {
            ArrayRemove(m_open, o, 1);
            break;
           }
  }

//+------------------------------------------------------------------+
//| S3 (2) / S5: incorpora un evento de Liquidity del cierre actual  |
//+------------------------------------------------------------------+
bool CSweepEngine::ApplyEvent(const LiquidityEvent &ev, const datetime closeTime)
  {
   if(ev.confirmedAt != closeTime)
     {
      Anomaly(StringFormat("evento de Liquidity con confirmedAt %s en el cierre %s",
                           TimeToString(ev.confirmedAt), TimeToString(closeTime)));
      return(false);
     }
   if(ev.timeframe != m_timeframe)
     {
      //--- S2: una unidad solo la barre una vela de su propio timeframe
      Anomaly(StringFormat("evento de Liquidity de %s entregado al motor de %s",
                           EnumToString(ev.timeframe), EnumToString(m_timeframe)));
      return(false);
     }

   SweepUnit unit;
   unit.id           = 0;
   unit.side         = ev.swingType;
   unit.timeframe    = m_timeframe;
   unit.swingTime    = ev.swingTime;
   unit.hasAtr       = ev.hasAtr;
   unit.atr          = ev.atr;
   unit.tol          = ev.tol;
   unit.activeFrom   = closeTime;
   unit.activeUntil  = 0;
   unit.crossed      = false;
   unit.swept        = false;
   unit.crossBarTime = 0;

   if(ev.type == LIQ_EVENT_SWING)
     {
      //--- §3.5 (2): el swing suelto es su propia unidad
      unit.kind        = SWEEP_UNIT_SWING;
      unit.poolId      = -1;
      unit.version     = 0;
      unit.level       = ev.swingPrice;
      unit.zoneLow     = ev.swingPrice;
      unit.zoneHigh    = ev.swingPrice;
      unit.memberCount = 1;
      unit.members     = IntegerToString((long)ev.swingTime);
      AddUnit(unit);
      return(true);
     }

   if(ev.poolId < 1)
     {
      Anomaly(StringFormat("evento de pool sin id (swing %s)", TimeToString(ev.swingTime)));
      return(false);
     }

   //--- §3.5 (3)(5): el swing nuevo deja de ser unidad individual desde este evento
   //    (su periodo individual es vacío: se creó en este mismo cierre y nunca se evaluó)
   const int newSwing = FindLooseSwing(ev.swingType, ev.swingTime);
   if(newSwing < 0)
      Anomaly(StringFormat("pool #%d: el swing %s no es una unidad individual vigente", ev.poolId, TimeToString(ev.swingTime)));
   else
      Retire(newSwing, closeTime);

   string members = "";
   int    version = 1;
   if(ev.type == LIQ_EVENT_POOL_FORMED)
     {
      //--- El swing suelto emparejado también pasa al pool (§3.5)
      const int partner = FindLooseSwing(ev.swingType, ev.prevMemberTime);
      if(partner < 0)
         Anomaly(StringFormat("pool #%d: el swing emparejado %s no es una unidad individual vigente",
                              ev.poolId, TimeToString(ev.prevMemberTime)));
      else
         Retire(partner, closeTime);
      if(ev.poolId < ArraySize(m_poolCurrent) && m_poolCurrent[ev.poolId] >= 0)
         Anomaly(StringFormat("pool #%d formado dos veces", ev.poolId));
      members = IntegerToString((long)ev.prevMemberTime) + ";" + IntegerToString((long)ev.swingTime);
     }
   else
     {
      //--- S5: la versión vigente se sustituye por una nueva (no se reabre si ya se cruzó)
      const int prev = (ev.poolId < ArraySize(m_poolCurrent)) ? m_poolCurrent[ev.poolId] : -1;
      if(prev < 0)
        {
         Anomaly(StringFormat("ampliación del pool #%d, que no existe", ev.poolId));
         members = IntegerToString((long)ev.swingTime);
        }
      else
        {
         version = m_units[prev].version + 1;
         members = m_units[prev].members + ";" + IntegerToString((long)ev.swingTime);
         Retire(prev, closeTime);
        }
     }

   unit.kind        = SWEEP_UNIT_POOL;
   unit.poolId      = ev.poolId;
   unit.version     = version;
   unit.level       = ev.level;
   unit.zoneLow     = ev.zoneLow;
   unit.zoneHigh    = ev.zoneHigh;
   unit.memberCount = ev.memberCount;
   unit.members     = members;
   const int idx = AddUnit(unit);

   if(ArraySize(m_poolCurrent) <= ev.poolId)
     {
      const int old = ArraySize(m_poolCurrent);
      ArrayResize(m_poolCurrent, ev.poolId + 1, 64);
      for(int p = old; p <= ev.poolId; p++)
         m_poolCurrent[p] = -1;
     }
   m_poolCurrent[ev.poolId] = idx;
   return(true);
  }

//+------------------------------------------------------------------+
int CSweepEngine::AddUnit(const SweepUnit &unit)
  {
   const int idx = ArraySize(m_units);
   ArrayResize(m_units, idx + 1, 512);
   m_units[idx]    = unit;
   m_units[idx].id = idx + 1;
   const int no = ArraySize(m_open);
   ArrayResize(m_open, no + 1, 256);
   m_open[no] = idx;
   return(idx);
  }

//+------------------------------------------------------------------+
//| Fin de vigencia de una versión (§3.5, S5). Una versión cruzada   |
//| ya no estaba abierta; una sin cruzar deja de evaluarse.          |
//+------------------------------------------------------------------+
void CSweepEngine::Retire(const int index, const datetime closeTime)
  {
   m_units[index].activeUntil = closeTime;
   for(int o = ArraySize(m_open) - 1; o >= 0; o--)
      if(m_open[o] == index)
        {
         ArrayRemove(m_open, o, 1);
         break;
        }
  }

//+------------------------------------------------------------------+
int CSweepEngine::FindLooseSwing(const ENUM_SWING_TYPE side, const datetime swingTime) const
  {
   for(int i = ArraySize(m_units) - 1; i >= 0; i--)
      if(m_units[i].kind == SWEEP_UNIT_SWING && m_units[i].side == side &&
         m_units[i].swingTime == swingTime && m_units[i].activeUntil == 0)
         return(i);
   return(-1);
  }

//+------------------------------------------------------------------+
void CSweepEngine::Anomaly(const string what)
  {
   m_anomalies++;
   PrintFormat("CSweepEngine [%s] - ANOMALÍA: %s", EnumToString(m_timeframe), what);
  }

//+------------------------------------------------------------------+
bool CSweepEngine::GetUnitById(const int id, SweepUnit &out) const
  {
   if(id < 1 || id > ArraySize(m_units))
      return(false);
   out = m_units[id - 1];
   return(true);
  }

bool CSweepEngine::GetEvent(const int index, SweepEvent &out) const
  {
   const int size = ArraySize(m_events);
   if(index < 0 || index >= size)
      return(false);
   out = m_events[size - 1 - index];
   return(true);
  }

//+------------------------------------------------------------------+
//| Helpers de texto (logging)                                       |
//+------------------------------------------------------------------+
string SweepEventToString(const SweepEvent &ev, const int digits)
  {
   const string unit = (ev.unitKind == SWEEP_UNIT_SWING)
                       ? StringFormat("%s@%s", ev.side == SWING_HIGH ? "SWING_HIGH" : "SWING_LOW",
                                      TimeToString((datetime)StringToInteger(ev.members), TIME_DATE | TIME_MINUTES))
                       : StringFormat("%s#%d.v%d n=%d", ev.side == SWING_HIGH ? "EQH" : "EQL", ev.poolId, ev.version, ev.memberCount);
   return(StringFormat("[%s] SWEEP %s %s level=%s zone=[%s,%s] pen=%s %s=%s close=%s confirmedAt=%s atr=%s%s",
                       EnumToString(ev.timeframe), ev.side == SWING_HIGH ? "buy-side" : "sell-side", unit,
                       DoubleToString(ev.level, digits), DoubleToString(ev.zoneLow, digits),
                       DoubleToString(ev.zoneHigh, digits), DoubleToString(ev.penetration, digits),
                       ev.side == SWING_HIGH ? "high" : "low",
                       DoubleToString(ev.side == SWING_HIGH ? ev.high : ev.low, digits),
                       DoubleToString(ev.close, digits), TimeToString(ev.confirmedAt, TIME_DATE | TIME_MINUTES),
                       ev.hasAtr ? DoubleToString(ev.atr, digits + 2) : "n/a", ev.inWarmup ? " (calentamiento)" : ""));
  }

#endif // SMARTMONEYEA_SWEEPENGINE_MQH
//+------------------------------------------------------------------+
