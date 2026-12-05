//+------------------------------------------------------------------+
//|                                           DisplacementEngine.mqh |
//|                                               SmartMoneyEA v0.6.0 |
//|                                                                  |
//|  Displacement de UN timeframe (docs/definitions.md §6):           |
//|    C1 vela cerrada con |Close - Open| >= k x ATR(14), donde el    |
//|       ATR es la media simple de las 14 TR ANTERIORES (sin la      |
//|       vela evaluada). Close > Open alcista, Close < Open bajista, |
//|       Close = Open nunca. Se confirma al cierre de la vela.       |
//|    C2 cada timeframe por separado, con su ATR y su k.             |
//|    C3 + C5 se liga al CHOCH vigente de su timeframe tras procesar |
//|       el cierre de su vela (el último emitido hasta esa vela      |
//|       inclusive), si es de su misma dirección.                    |
//|    C4 se registran todos; los ligados llevan su ordinal dentro de |
//|       la ventana del CHOCH y las velas desde el CHOCH.            |
//|                                                                  |
//|  Aritmética en puntos enteros (cuerpo y TR) para que MQL5 y       |
//|  Python den exactamente lo mismo:                                 |
//|      cuerpo_pts x 14 >= k x SumTR_pts x (1 - 1e-9)                |
//|  (la tolerancia relativa solo absorbe el redondeo de k).          |
//|                                                                  |
//|  NO implementa FVG, mitigación, engulfing ni entradas.            |
//|                                                                  |
//|  Máquina de estados PURA: no lee datos de mercado. Recibe, vela   |
//|  cerrada a vela cerrada, el OHLC, los CHOCH emitidos en ese       |
//|  cierre y el fin del calentamiento de la §2.5. Testeable con      |
//|  datos sintéticos (MQL5/Tests/TestDisplacementRules.mq5).         |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_DISPLACEMENTENGINE_MQH
#define SMARTMONEYEA_DISPLACEMENTENGINE_MQH

#include "Types.mqh"

#define DISP_ATR_PERIOD    14
#define DISP_K_REL_TOL     1e-9

class CDisplacementEngine
  {
private:
   ENUM_TIMEFRAMES   m_timeframe;
   double            m_k;
   int               m_digits;
   double            m_point;
   bool              m_initialized;

   //--- Velas
   long              m_barCount;
   datetime          m_lastCloseTime;
   bool              m_hasPrevClose;
   double            m_prevClose;
   long              m_tr[DISP_ATR_PERIOD];   // anillo con las últimas TR en puntos
   int               m_trCount;               // TR disponibles (<= DISP_ATR_PERIOD)
   int               m_trHead;                // posición de la próxima TR
   long              m_trSum;                 // suma de las TR del anillo
   datetime          m_firstEvaluatedBar;     // primera vela con 14 TR anteriores (0 = ninguna)

   //--- CHOCH vigente (C3/C5)
   bool              m_hasChoch;
   ChochEvent        m_choch;
   long              m_chochBarIndex;
   int               m_ordinal;               // Displacements ya ligados en su ventana

   //--- Eventos (append-only, sin recorte)
   DisplacementEvent m_events[];
   long              m_linked;
   long              m_chochsSeen;
   long              m_anomalies;

   long              ToPoints(const double price) const { return((long)MathRound(price / m_point)); }
   void              Anomaly(const string what);

public:
                     CDisplacementEngine(void);

   bool              Init(const ENUM_TIMEFRAMES timeframe, const double k, const int digits, const double point);
   void              Reset(void);

   //--- Procesa el cierre de UNA vela. 'chochs' = CHOCH de este timeframe confirmados en este cierre,
   //    en su orden de emisión (§5). 'structureWarmupEnd' = fin del calentamiento de la §2.5 (0 = aún no).
   //    Retorna 1 si la vela es Displacement, 0 si no, o -1 si la vela no es posterior a la anterior (R2).
   int               OnBarClose(const datetime barTime, const datetime closeTime, const double open,
                                const double high, const double low, const double close,
                                const ChochEvent &chochs[], const int chochCount, const datetime structureWarmupEnd);

   //--- Consultas. Eventos: índice 0 = más reciente.
   ENUM_TIMEFRAMES   Timeframe(void)         const { return(m_timeframe); }
   double            K(void)                 const { return(m_k); }
   int               Digits(void)            const { return(m_digits); }
   double            Point(void)             const { return(m_point); }
   long              BarsProcessed(void)     const { return(m_barCount); }
   datetime          FirstEvaluatedBar(void) const { return(m_firstEvaluatedBar); }
   long              Linked(void)            const { return(m_linked); }
   long              ChochsSeen(void)        const { return(m_chochsSeen); }
   long              Anomalies(void)         const { return(m_anomalies); }
   long              TotalEvents(void)       const { return((long)ArraySize(m_events)); }
   int               EventCount(void)        const { return(ArraySize(m_events)); }
   bool              GetEvent(const int index, DisplacementEvent &out) const;
  };

//+------------------------------------------------------------------+
CDisplacementEngine::CDisplacementEngine(void)
   : m_timeframe(PERIOD_CURRENT), m_k(0.0), m_digits(0), m_point(0.0), m_initialized(false),
     m_barCount(0), m_lastCloseTime(0), m_hasPrevClose(false), m_prevClose(0.0), m_trCount(0), m_trHead(0),
     m_trSum(0), m_firstEvaluatedBar(0), m_hasChoch(false), m_chochBarIndex(-1), m_ordinal(0), m_linked(0),
     m_chochsSeen(0), m_anomalies(0)
  {
  }

//+------------------------------------------------------------------+
bool CDisplacementEngine::Init(const ENUM_TIMEFRAMES timeframe, const double k, const int digits, const double point)
  {
   m_initialized = false;
   if(!(k > 0.0) || digits < 0 || !(point > 0.0))
     {
      PrintFormat("CDisplacementEngine::Init [%s] - parámetros inválidos (k=%g debe ser > 0, digits=%d, point=%g)",
                  EnumToString(timeframe), k, digits, point);
      return(false);
     }
   m_timeframe = timeframe;
   m_k         = k;
   m_digits    = digits;
   m_point     = point;
   Reset();
   m_initialized = true;
   return(true);
  }

//+------------------------------------------------------------------+
void CDisplacementEngine::Reset(void)
  {
   ArrayFree(m_events);
   m_barCount          = 0;
   m_lastCloseTime     = 0;
   m_hasPrevClose      = false;
   m_prevClose         = 0.0;
   m_trCount           = 0;
   m_trHead            = 0;
   m_trSum             = 0;
   m_firstEvaluatedBar = 0;
   m_hasChoch          = false;
   m_chochBarIndex     = -1;
   m_ordinal           = 0;
   m_linked            = 0;
   m_chochsSeen        = 0;
   m_anomalies         = 0;
   ArrayInitialize(m_tr, 0);
  }

//+------------------------------------------------------------------+
int CDisplacementEngine::OnBarClose(const datetime barTime, const datetime closeTime, const double open,
                                    const double high, const double low, const double close,
                                    const ChochEvent &chochs[], const int chochCount, const datetime structureWarmupEnd)
  {
   if(!m_initialized)
      return(-1);
   //--- R2: solo velas cerradas, en orden estrictamente creciente
   if(closeTime <= barTime || closeTime <= m_lastCloseTime)
     {
      PrintFormat("CDisplacementEngine [%s] - vela rechazada (cierre %s no posterior al anterior %s)",
                  EnumToString(m_timeframe), TimeToString(closeTime), TimeToString(m_lastCloseTime));
      return(-1);
     }
   const long barIndex = m_barCount;

   //--- 1-2. CHOCH de este cierre (ya procesados por la §2 y la §5). C5: el vigente tras el cierre es el
   //    último emitido hasta esta vela inclusive; cada CHOCH nuevo abre su ventana (ordinal desde 1).
   const int n = MathMax(0, MathMin(chochCount, ArraySize(chochs)));
   for(int i = 0; i < n; i++)
     {
      if(chochs[i].timeframe != m_timeframe)
        {
         Anomaly(StringFormat("CHOCH de otro timeframe (%s)", EnumToString(chochs[i].timeframe)));
         continue;
        }
      if(chochs[i].barTime != barTime || chochs[i].confirmedAt != closeTime)
        {
         Anomaly(StringFormat("CHOCH de otra vela (bar %s)", TimeToString(chochs[i].barTime)));
         continue;
        }
      m_hasChoch      = true;
      m_choch         = chochs[i];
      m_chochBarIndex = barIndex;
      m_ordinal       = 0;
      m_chochsSeen++;
     }

   //--- 3. C1 con las 14 TR ANTERIORES: la TR de esta vela aún no está en el anillo
   int result = 0;
   if(m_trCount >= DISP_ATR_PERIOD)
     {
      if(m_firstEvaluatedBar == 0)
         m_firstEvaluatedBar = barTime;
      const long bodyPts = MathAbs(ToPoints(close) - ToPoints(open));
      const int  dir     = (ToPoints(close) > ToPoints(open)) ? +1 : -1;
      if(bodyPts > 0 &&
         (double)bodyPts * DISP_ATR_PERIOD >= m_k * (double)m_trSum * (1.0 - DISP_K_REL_TOL))
        {
         DisplacementEvent e;
         e.timeframe   = m_timeframe;
         e.direction   = dir;
         e.barTime     = barTime;
         e.confirmedAt = closeTime;
         e.barIndex    = barIndex;
         e.open        = open;
         e.close       = close;
         e.bodyPoints  = bodyPts;
         e.trSumPoints = m_trSum;
         e.body        = NormalizeDouble(bodyPts * m_point, m_digits);
         e.atr         = (double)m_trSum * m_point / DISP_ATR_PERIOD;
         e.k           = m_k;
         e.bodyAtr     = (m_trSum > 0) ? (double)bodyPts * DISP_ATR_PERIOD / (double)m_trSum : 0.0;   // ATR = 0: informativo 0
         e.inWarmup    = (structureWarmupEnd == 0 || closeTime < structureWarmupEnd);

         //--- 4. Vínculo con el CHOCH vigente tras este cierre (C3/C5), misma dirección
         e.linked           = (m_hasChoch && m_choch.direction == dir);
         e.chochBarTime     = e.linked ? m_choch.barTime : 0;
         e.chochDirection   = e.linked ? m_choch.direction : 0;
         e.chochConfirmedAt = e.linked ? m_choch.confirmedAt : 0;
         e.ordinal          = e.linked ? ++m_ordinal : 0;
         e.barsSinceChoch   = e.linked ? (int)(barIndex - m_chochBarIndex) : -1;
         if(e.linked)
            m_linked++;

         const int size = ArraySize(m_events);
         if(ArrayResize(m_events, size + 1, 4096) != size + 1)
           {
            Anomaly("sin memoria para guardar el Displacement");
            return(-1);
           }
         m_events[size] = e;
         result = 1;
        }
     }

   //--- TR de esta vela (para las siguientes). La primera vela no tiene TR (§3.2).
   if(m_hasPrevClose)
     {
      const long h = ToPoints(high), l = ToPoints(low), pc = ToPoints(m_prevClose);
      const long tr = MathMax(h - l, MathMax(MathAbs(h - pc), MathAbs(l - pc)));
      if(m_trCount == DISP_ATR_PERIOD)
         m_trSum -= m_tr[m_trHead];
      else
         m_trCount++;
      m_tr[m_trHead] = tr;
      m_trSum += tr;
      m_trHead = (m_trHead + 1) % DISP_ATR_PERIOD;
     }
   m_hasPrevClose  = true;
   m_prevClose     = close;
   m_barCount++;
   m_lastCloseTime = closeTime;
   return(result);
  }

//+------------------------------------------------------------------+
void CDisplacementEngine::Anomaly(const string what)
  {
   m_anomalies++;
   PrintFormat("CDisplacementEngine [%s] - ANOMALÍA: %s", EnumToString(m_timeframe), what);
  }

//+------------------------------------------------------------------+
bool CDisplacementEngine::GetEvent(const int index, DisplacementEvent &out) const
  {
   const int size = ArraySize(m_events);
   if(index < 0 || index >= size)
      return(false);
   out = m_events[size - 1 - index];
   return(true);
  }

//+------------------------------------------------------------------+
string DisplacementEventToString(const DisplacementEvent &ev, const int digits)
  {
   string link = "sin CHOCH";
   if(ev.linked)
      link = StringFormat("CHOCH_%s@%s #%d (+%d velas)", ev.chochDirection > 0 ? "UP" : "DOWN",
                          TimeToString(ev.chochBarTime, TIME_DATE | TIME_MINUTES), ev.ordinal, ev.barsSinceChoch);
   return(StringFormat("[%s] DISPLACEMENT_%s bar=%s confirmedAt=%s body=%s atr=%s body/atr=%.3f k=%.2f %s%s",
                       EnumToString(ev.timeframe), ev.direction > 0 ? "UP" : "DOWN",
                       TimeToString(ev.barTime, TIME_DATE | TIME_MINUTES),
                       TimeToString(ev.confirmedAt, TIME_DATE | TIME_MINUTES),
                       DoubleToString(ev.body, digits), DoubleToString(ev.atr, digits + 2), ev.bodyAtr, ev.k, link,
                       ev.inWarmup ? " (calentamiento)" : ""));
  }

#endif // SMARTMONEYEA_DISPLACEMENTENGINE_MQH
//+------------------------------------------------------------------+
