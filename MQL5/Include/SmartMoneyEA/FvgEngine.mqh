//+------------------------------------------------------------------+
//|                                                    FvgEngine.mqh |
//|                                               SmartMoneyEA v0.7.0 |
//|                                                                  |
//|  Fair Value Gap de UN timeframe (docs/definitions.md §7):         |
//|    F1 tres velas cerradas consecutivas (1, 2, 3), por mechas:     |
//|         alcista  Low3 > High1   (zona High1 .. Low3)              |
//|         bajista  High3 < Low1   (zona High3 .. Low1)              |
//|       sin condición sobre el color de la vela 2. Se confirma al   |
//|       cierre de la vela 3.                                        |
//|    F2 sin tamaño mínimo: basta un hueco de 1 punto. El tamaño en  |
//|       puntos y tamaño / ATR(14) de la vela 2 (el mismo ATR de la  |
//|       §6: 14 TR anteriores a la vela 2) son solo datos.           |
//|    F3 se registran todos. Si la vela 2 es un Displacement (§6) de |
//|       la misma dirección, el FVG lo indica y hereda su vínculo    |
//|       (CHOCH, ordinal y barsSinceChoch).                          |
//|                                                                  |
//|  Aritmética en puntos enteros (precio / punto, redondeado).       |
//|  Cada trío es independiente: no se fusionan FVG (R3).             |
//|                                                                  |
//|  NO implementa relleno, invalidación, mitigación ni entradas.     |
//|                                                                  |
//|  Máquina de estados PURA: no lee datos de mercado. Recibe, vela   |
//|  cerrada a vela cerrada, el OHLC, el Displacement de esa vela (si |
//|  lo hubo) y el fin del calentamiento de la §2.5. Las velas de     |
//|  cebado (anteriores a la primera vela entregada a la estructura)  |
//|  solo alimentan el ATR: nunca forman parte de un FVG.             |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_FVGENGINE_MQH
#define SMARTMONEYEA_FVGENGINE_MQH

#include "Types.mqh"

#define FVG_ATR_PERIOD 14

//--- Vela entregada que puede ser vela 1 o 2 de un FVG futuro
struct FvgBarInfo
  {
   datetime          time;
   long              index;
   long              high;                  // puntos
   long              low;                   // puntos
   long              trSumBefore;           // suma de las 14 TR anteriores (-1 = no hay 14)
   bool              isDisplacement;
   DisplacementEvent disp;
  };

class CFvgEngine
  {
private:
   ENUM_TIMEFRAMES   m_timeframe;
   int               m_digits;
   double            m_point;
   bool              m_initialized;

   //--- Velas
   long              m_barCount;            // todas (cebado incluido): índice compatible con la §6
   long              m_delivered;           // velas entregadas (sin cebado)
   long              m_primed;
   datetime          m_lastCloseTime;
   bool              m_hasPrevClose;
   long              m_prevClose;
   long              m_tr[FVG_ATR_PERIOD];
   int               m_trCount;
   int               m_trHead;
   long              m_trSum;
   FvgBarInfo        m_b1;                  // vela entregada t-2
   FvgBarInfo        m_b2;                  // vela entregada t-1

   //--- Eventos (append-only, sin recorte)
   FvgEvent          m_events[];
   long              m_withDisp;
   long              m_chochLinked;
   long              m_anomalies;

   long              ToPoints(const double price) const { return((long)MathRound(price / m_point)); }
   void              Anomaly(const string what);
   bool              Advance(const datetime barTime, const datetime closeTime, const double high, const double low,
                             const double close, long &trSumBefore);

public:
                     CFvgEngine(void);

   bool              Init(const ENUM_TIMEFRAMES timeframe, const int digits, const double point);
   void              Reset(void);

   //--- Vela de cebado: solo ATR. Debe llegar antes de la primera vela entregada. false = rechazada.
   bool              OnPrimeBar(const datetime barTime, const datetime closeTime, const double open,
                                const double high, const double low, const double close);
   //--- Vela entregada. 'isDisplacement' + 'disp' = Displacement de la §6 de ESTA vela.
   //    Retorna 1 si se formó un FVG, 0 si no, -1 si la vela se rechaza (R2).
   int               OnBarClose(const datetime barTime, const datetime closeTime, const double open,
                                const double high, const double low, const double close,
                                const bool isDisplacement, const DisplacementEvent &disp,
                                const datetime structureWarmupEnd);

   ENUM_TIMEFRAMES   Timeframe(void)     const { return(m_timeframe); }
   int               Digits(void)        const { return(m_digits); }
   double            Point(void)         const { return(m_point); }
   long              BarsProcessed(void) const { return(m_barCount); }
   datetime          LastCloseTime(void) const { return(m_lastCloseTime); }
   long              PrimedBars(void)    const { return(m_primed); }
   long              WithDisplacement(void) const { return(m_withDisp); }
   long              ChochLinked(void)   const { return(m_chochLinked); }
   long              Anomalies(void)     const { return(m_anomalies); }
   long              TotalEvents(void)   const { return((long)ArraySize(m_events)); }
   int               EventCount(void)    const { return(ArraySize(m_events)); }
   bool              GetEvent(const int index, FvgEvent &out) const;   // 0 = más reciente
  };

//+------------------------------------------------------------------+
CFvgEngine::CFvgEngine(void)
   : m_timeframe(PERIOD_CURRENT), m_digits(0), m_point(0.0), m_initialized(false), m_barCount(0), m_delivered(0),
     m_primed(0), m_lastCloseTime(0), m_hasPrevClose(false), m_prevClose(0), m_trCount(0), m_trHead(0), m_trSum(0),
     m_withDisp(0), m_chochLinked(0), m_anomalies(0)
  {
  }

bool CFvgEngine::Init(const ENUM_TIMEFRAMES timeframe, const int digits, const double point)
  {
   m_initialized = false;
   if(digits < 0 || !(point > 0.0))
     {
      PrintFormat("CFvgEngine::Init [%s] - parámetros inválidos (digits=%d, point=%g)", EnumToString(timeframe), digits, point);
      return(false);
     }
   m_timeframe = timeframe;
   m_digits    = digits;
   m_point     = point;
   Reset();
   m_initialized = true;
   return(true);
  }

void CFvgEngine::Reset(void)
  {
   ArrayFree(m_events);
   m_barCount      = 0;
   m_delivered     = 0;
   m_primed        = 0;
   m_lastCloseTime = 0;
   m_hasPrevClose  = false;
   m_prevClose     = 0;
   m_trCount       = 0;
   m_trHead        = 0;
   m_trSum         = 0;
   m_withDisp      = 0;
   m_chochLinked   = 0;
   m_anomalies     = 0;
   ArrayInitialize(m_tr, 0);
  }

//--- R2 + ATR: valida el orden, guarda la suma de las 14 TR anteriores y añade la TR de esta vela
bool CFvgEngine::Advance(const datetime barTime, const datetime closeTime, const double high, const double low,
                         const double close, long &trSumBefore)
  {
   if(!m_initialized)
      return(false);
   if(closeTime <= barTime || closeTime <= m_lastCloseTime)
     {
      PrintFormat("CFvgEngine [%s] - vela rechazada (cierre %s no posterior al anterior %s)",
                  EnumToString(m_timeframe), TimeToString(closeTime), TimeToString(m_lastCloseTime));
      return(false);
     }
   trSumBefore = (m_trCount >= FVG_ATR_PERIOD) ? m_trSum : -1;
   const long h = ToPoints(high), l = ToPoints(low);
   if(m_hasPrevClose)
     {
      const long tr = MathMax(h - l, MathMax(MathAbs(h - m_prevClose), MathAbs(l - m_prevClose)));
      if(m_trCount == FVG_ATR_PERIOD)
         m_trSum -= m_tr[m_trHead];
      else
         m_trCount++;
      m_tr[m_trHead] = tr;
      m_trSum += tr;
      m_trHead = (m_trHead + 1) % FVG_ATR_PERIOD;
     }
   m_hasPrevClose  = true;
   m_prevClose     = ToPoints(close);
   m_lastCloseTime = closeTime;
   return(true);
  }

bool CFvgEngine::OnPrimeBar(const datetime barTime, const datetime closeTime, const double open,
                            const double high, const double low, const double close)
  {
   if(m_delivered > 0)
     {
      Anomaly("vela de cebado después de una vela entregada");
      return(false);
     }
   long trBefore;
   if(!Advance(barTime, closeTime, high, low, close, trBefore))
      return(false);
   m_barCount++;
   m_primed++;
   return(true);
  }

//+------------------------------------------------------------------+
int CFvgEngine::OnBarClose(const datetime barTime, const datetime closeTime, const double open,
                           const double high, const double low, const double close,
                           const bool isDisplacement, const DisplacementEvent &disp,
                           const datetime structureWarmupEnd)
  {
   long trBefore;
   if(!Advance(barTime, closeTime, high, low, close, trBefore))
      return(-1);

   FvgBarInfo cur;
   cur.time           = barTime;
   cur.index          = m_barCount;
   cur.high           = ToPoints(high);
   cur.low            = ToPoints(low);
   cur.trSumBefore    = trBefore;
   cur.isDisplacement = isDisplacement;
   if(isDisplacement)
     {
      if(disp.timeframe != m_timeframe || disp.barTime != barTime || disp.confirmedAt != closeTime)
        {
         Anomaly(StringFormat("Displacement de otra vela o timeframe (bar %s)", TimeToString(disp.barTime)));
         cur.isDisplacement = false;
        }
      else
         cur.disp = disp;
     }

   //--- F1: trío (t-2, t-1, t) de velas entregadas consecutivas
   int result = 0;
   if(m_delivered >= 2)
     {
      int dir = 0;
      long top = 0, bottom = 0;
      if(cur.low > m_b1.high)
        {
         dir = +1; top = cur.low; bottom = m_b1.high;
        }
      else if(cur.high < m_b1.low)
        {
         dir = -1; top = m_b1.low; bottom = cur.high;
        }
      if(dir != 0)
        {
         FvgEvent e;
         e.timeframe   = m_timeframe;
         e.direction   = dir;
         e.bar1Time    = m_b1.time;
         e.bar2Time    = m_b2.time;
         e.bar3Time    = barTime;
         e.confirmedAt = closeTime;
         e.barIndex    = cur.index;
         e.top         = NormalizeDouble(top * m_point, m_digits);
         e.bottom      = NormalizeDouble(bottom * m_point, m_digits);
         e.topPoints   = top;
         e.bottomPoints = bottom;
         e.sizePoints  = top - bottom;
         e.size        = NormalizeDouble(e.sizePoints * m_point, m_digits);
         e.midpoint    = (double)(top + bottom) * m_point / 2.0;   // informativo
         //--- F2: ATR(14) de la vela 2 (14 TR anteriores a ella), solo como dato
         e.atrValid    = (m_b2.trSumBefore >= 0);
         e.trSumPoints = e.atrValid ? m_b2.trSumBefore : 0;
         e.atr         = (double)e.trSumPoints * m_point / FVG_ATR_PERIOD;
         e.sizeAtr     = (e.trSumPoints > 0) ? (double)e.sizePoints * FVG_ATR_PERIOD / (double)e.trSumPoints : 0.0;
         //--- F3: Displacement de la vela 2 en la misma dirección -> hereda su vínculo
         e.displacement     = (m_b2.isDisplacement && m_b2.disp.direction == dir);
         e.dispBodyAtr      = e.displacement ? m_b2.disp.bodyAtr : 0.0;
         e.chochLinked      = e.displacement && m_b2.disp.linked;
         e.chochBarTime     = e.chochLinked ? m_b2.disp.chochBarTime : 0;
         e.chochDirection   = e.chochLinked ? m_b2.disp.chochDirection : 0;
         e.chochConfirmedAt = e.chochLinked ? m_b2.disp.chochConfirmedAt : 0;
         e.ordinal          = e.chochLinked ? m_b2.disp.ordinal : 0;
         e.barsSinceChoch   = e.chochLinked ? m_b2.disp.barsSinceChoch : -1;
         e.inWarmup         = (structureWarmupEnd == 0 || closeTime < structureWarmupEnd);
         if(e.displacement)
            m_withDisp++;
         if(e.chochLinked)
            m_chochLinked++;

         const int size = ArraySize(m_events);
         if(ArrayResize(m_events, size + 1, 4096) != size + 1)
           {
            Anomaly("sin memoria para guardar el FVG");
            return(-1);
           }
         m_events[size] = e;
         result = 1;
        }
     }

   m_b1 = m_b2;
   m_b2 = cur;
   m_delivered++;
   m_barCount++;
   return(result);
  }

//+------------------------------------------------------------------+
void CFvgEngine::Anomaly(const string what)
  {
   m_anomalies++;
   PrintFormat("CFvgEngine [%s] - ANOMALÍA: %s", EnumToString(m_timeframe), what);
  }

bool CFvgEngine::GetEvent(const int index, FvgEvent &out) const
  {
   const int size = ArraySize(m_events);
   if(index < 0 || index >= size)
      return(false);
   out = m_events[size - 1 - index];
   return(true);
  }

//+------------------------------------------------------------------+
string FvgEventToString(const FvgEvent &ev, const int digits)
  {
   string link = "sin Displacement";
   if(ev.displacement)
      link = ev.chochLinked
             ? StringFormat("Displacement -> CHOCH_%s@%s #%d (+%d velas)", ev.chochDirection > 0 ? "UP" : "DOWN",
                            TimeToString(ev.chochBarTime, TIME_DATE | TIME_MINUTES), ev.ordinal, ev.barsSinceChoch)
             : "Displacement sin CHOCH";
   return(StringFormat("[%s] FVG_%s velas=%s..%s confirmedAt=%s zona=%s-%s tamaño=%s tamaño/atr=%.3f %s%s",
                       EnumToString(ev.timeframe), ev.direction > 0 ? "UP" : "DOWN",
                       TimeToString(ev.bar1Time, TIME_DATE | TIME_MINUTES),
                       TimeToString(ev.bar3Time, TIME_DATE | TIME_MINUTES),
                       TimeToString(ev.confirmedAt, TIME_DATE | TIME_MINUTES),
                       DoubleToString(ev.bottom, digits), DoubleToString(ev.top, digits),
                       DoubleToString(ev.size, digits), ev.sizeAtr, link, ev.inWarmup ? " (calentamiento)" : ""));
  }

#endif // SMARTMONEYEA_FVGENGINE_MQH
//+------------------------------------------------------------------+
