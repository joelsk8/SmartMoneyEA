//+------------------------------------------------------------------+
//|                                              StructureEngine.mqh |
//|                                               SmartMoneyEA v0.2.0 |
//|                                                                  |
//|  Motor de estructura de mercado de UN timeframe.                  |
//|  Implementa docs/definitions.md §2:                               |
//|    §2.1 secuencia estructural alternada (reemplazo estricto)      |
//|    §2.2 clasificación HH / HL / LH / LL                           |
//|    §2.3 rupturas por cierre: BOS / contraria / inicial, tendencia |
//|         y consumo de niveles                                      |
//|    §2.4 R1–R4 (R5 corresponde al consumidor multi-timeframe)      |
//|    §2.5 registro de salida de UNDEFINED (calentamiento)           |
//|    §2.6 misma vela confirma SH + SL                               |
//|                                                                  |
//|  Es una máquina de estados PURA: no lee datos de mercado, no      |
//|  opera, no dibuja. Recibe, vela cerrada a vela cerrada, el Close  |
//|  y los swings brutos confirmados en ese cierre. Testeable con     |
//|  datos sintéticos (MQL5/Tests/TestStructureRules.mq5).            |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_STRUCTUREENGINE_MQH
#define SMARTMONEYEA_STRUCTUREENGINE_MQH

#include "Types.mqh"

#define STRUCTURE_MIN_CAPACITY 4   // la lógica necesita como mucho los 3 últimos swings

//+------------------------------------------------------------------+
class CStructureEngine
  {
private:
   ENUM_TIMEFRAMES      m_timeframe;
   int                  m_maxSequence;
   int                  m_maxEvents;
   bool                 m_initialized;

   StructureSwing       m_sequence[];       // cronológica: [0] = más antiguo
   StructureEvent       m_events[];         // cronológica: [0] = más antiguo (append-only, R3)
   long                 m_totalEvents;      // eventos emitidos desde Reset (no se recorta)

   ENUM_STRUCTURE_TREND m_trend;
   datetime             m_lastCloseTime;    // cierre de la última vela procesada
   datetime             m_warmupBarTime;    // vela de la ruptura inicial (§2.5); 0 = sigue UNDEFINED
   datetime             m_warmupConfirmedAt;

   int                  LastIndexOfType(const ENUM_SWING_TYPE type) const;
   ENUM_STRUCTURE_LABEL Classify(const ENUM_SWING_TYPE type, const double price, const int prevIndex) const;
   void                 PushSequence(const StructureSwing &item);
   void                 PushEvent(const StructureEvent &ev);
   void                 CheckBreak(const ENUM_SWING_TYPE levelType, const datetime barTime,
                                   const datetime closeTime, const double close);
   void                 ApplySwing(const SwingPoint &swing, const datetime barTime, const datetime closeTime);

public:
                        CStructureEngine(void);

   bool                 Init(const ENUM_TIMEFRAMES timeframe, const int maxSequence, const int maxEvents);
   void                 Reset(void);

   //--- Procesa el cierre de UNA vela (R2). 'swings' = swings brutos con confirmedAt == closeTime (R1).
   //    Retorna el nº de eventos nuevos, o -1 si la entrada viola R1/R2 (vela no posterior a la anterior).
   int                  OnBarClose(const datetime barTime, const datetime closeTime, const double close,
                                   const SwingPoint &swings[], const int swingCount);

   //--- Consultas (solo lectura). Índice 0 = más reciente.
   ENUM_TIMEFRAMES      Timeframe(void)         const { return(m_timeframe); }
   ENUM_STRUCTURE_TREND Trend(void)             const { return(m_trend); }
   datetime             LastCloseTime(void)     const { return(m_lastCloseTime); }
   datetime             WarmupBarTime(void)     const { return(m_warmupBarTime); }
   datetime             WarmupConfirmedAt(void) const { return(m_warmupConfirmedAt); }
   long                 TotalEvents(void)       const { return(m_totalEvents); }
   int                  SequenceCount(void)     const { return(ArraySize(m_sequence)); }
   int                  EventCount(void)        const { return(ArraySize(m_events)); }
   bool                 GetSequenceSwing(const int index, StructureSwing &out) const;
   bool                 GetEvent(const int index, StructureEvent &out) const;
   bool                 GetLastStructuralSwing(const ENUM_SWING_TYPE type, StructureSwing &out) const;
  };

//+------------------------------------------------------------------+
CStructureEngine::CStructureEngine(void)
   : m_timeframe(PERIOD_CURRENT),
     m_maxSequence(0),
     m_maxEvents(0),
     m_initialized(false),
     m_totalEvents(0),
     m_trend(STRUCT_TREND_UNDEFINED),
     m_lastCloseTime(0),
     m_warmupBarTime(0),
     m_warmupConfirmedAt(0)
  {
  }

//+------------------------------------------------------------------+
bool CStructureEngine::Init(const ENUM_TIMEFRAMES timeframe, const int maxSequence, const int maxEvents)
  {
   m_initialized = false;
   if(maxSequence < STRUCTURE_MIN_CAPACITY || maxEvents < 1)
     {
      PrintFormat("CStructureEngine::Init [%s] - capacidad inválida (secuencia >= %d, eventos >= 1)",
                  EnumToString(timeframe), STRUCTURE_MIN_CAPACITY);
      return(false);
     }
   m_timeframe   = timeframe;
   m_maxSequence = maxSequence;
   m_maxEvents   = maxEvents;
   Reset();
   m_initialized = true;
   return(true);
  }

//+------------------------------------------------------------------+
void CStructureEngine::Reset(void)
  {
   ArrayFree(m_sequence);
   ArrayFree(m_events);
   m_totalEvents       = 0;
   m_trend             = STRUCT_TREND_UNDEFINED;
   m_lastCloseTime     = 0;
   m_warmupBarTime     = 0;
   m_warmupConfirmedAt = 0;
  }

//+------------------------------------------------------------------+
int CStructureEngine::OnBarClose(const datetime barTime, const datetime closeTime, const double close,
                                 const SwingPoint &swings[], const int swingCount)
  {
   if(!m_initialized)
      return(-1);
   //--- R2: solo velas cerradas, en orden estrictamente creciente
   if(closeTime <= barTime || closeTime <= m_lastCloseTime)
     {
      PrintFormat("CStructureEngine [%s] - vela rechazada (cierre %s no posterior al anterior %s)",
                  EnumToString(m_timeframe), TimeToString(closeTime), TimeToString(m_lastCloseTime));
      return(-1);
     }

   const long eventsBefore = m_totalEvents;

   //--- R4 (1): rupturas contra los niveles conocidos ANTES de este cierre.
   //    §2.3 doble ruptura: orden determinista SH -> SL. La ruptura del SH se aplica
   //    completa (evento, consumo y tendencia) y la del SL se evalúa con ese estado
   //    resultante. No se infiere orden intrabar.
   CheckBreak(SWING_HIGH, barTime, closeTime, close);
   CheckBreak(SWING_LOW,  barTime, closeTime, close);

   //--- R4 (2): swings confirmados en este cierre
   const int n = MathMin(swingCount, ArraySize(swings));
   int hi = -1, lo = -1;
   for(int i = 0; i < n; i++)
     {
      if(swings[i].type == SWING_HIGH && hi < 0)
         hi = i;
      else if(swings[i].type == SWING_LOW && lo < 0)
         lo = i;
     }

   if(n == 2 && hi >= 0 && lo >= 0 && swings[hi].time == swings[lo].time)
     {
      //--- §2.6: la misma vela confirma SH + SL. Sin supuestos sobre el orden intrabar:
      //    el resultado no depende del orden en que lleguen.
      const int size = ArraySize(m_sequence);
      if(size == 0)
        {
         ApplySwing(swings[hi], barTime, closeTime);    // orden estructural determinista SH -> SL
         ApplySwing(swings[lo], barTime, closeTime);
        }
      else if(m_sequence[size - 1].swing.type == SWING_LOW)
         ApplySwing(swings[hi], barTime, closeTime);    // tipo esperado: SH
      else
         ApplySwing(swings[lo], barTime, closeTime);    // tipo esperado: SL
     }
   else
     {
      for(int i = 0; i < n; i++)
         ApplySwing(swings[i], barTime, closeTime);
     }

   m_lastCloseTime = closeTime;
   return((int)(m_totalEvents - eventsBefore));
  }

//+------------------------------------------------------------------+
//| §2.3: ruptura por cierre estricto del último swing estructural   |
//| del tipo indicado, si todavía no está consumido.                 |
//+------------------------------------------------------------------+
void CStructureEngine::CheckBreak(const ENUM_SWING_TYPE levelType, const datetime barTime,
                                  const datetime closeTime, const double close)
  {
   const int idx = LastIndexOfType(levelType);
   if(idx < 0 || m_sequence[idx].broken)
      return;

   const bool   bullish = (levelType == SWING_HIGH);
   const double level   = m_sequence[idx].swing.price;
   if(bullish ? !(close > level) : !(close < level))
      return;                                           // cierre igual o sin cruzar: no rompe

   const ENUM_STRUCTURE_TREND direction = bullish ? STRUCT_TREND_UP : STRUCT_TREND_DOWN;
   ENUM_STRUCTURE_EVENT kind;
   if(m_trend == STRUCT_TREND_UNDEFINED)
      kind = STRUCT_EVENT_INITIAL;
   else if(m_trend == direction)
      kind = STRUCT_EVENT_BOS;
   else
      kind = STRUCT_EVENT_CONTRARY;

   if(kind == STRUCT_EVENT_INITIAL && m_warmupBarTime == 0)
     {
      m_warmupBarTime     = barTime;                    // §2.5
      m_warmupConfirmedAt = closeTime;
     }

   m_sequence[idx].broken = true;                       // consumo del nivel
   m_trend = direction;

   StructureEvent ev;
   ev.type          = kind;
   ev.direction     = bullish ? +1 : -1;
   ev.timeframe     = m_timeframe;
   ev.barTime       = barTime;
   ev.confirmedAt   = closeTime;
   ev.level         = level;
   ev.levelTime     = m_sequence[idx].swing.time;
   ev.levelLabel    = m_sequence[idx].swing.label;
   ev.replacedLevel = 0.0;
   ev.replacedTime  = 0;
   ev.replacedLabel = STRUCTURE_NONE;
   ev.trendAfter    = m_trend;
   PushEvent(ev);
  }

//+------------------------------------------------------------------+
//| §2.1 / §2.2: incorpora un swing bruto a la secuencia estructural |
//+------------------------------------------------------------------+
void CStructureEngine::ApplySwing(const SwingPoint &swing, const datetime barTime, const datetime closeTime)
  {
   //--- R1: un swing solo entra en su confirmedAt
   if(swing.confirmedAt != closeTime)
     {
      PrintFormat("CStructureEngine [%s] - swing rechazado: confirmedAt %s != cierre %s (R1)",
                  EnumToString(m_timeframe), TimeToString(swing.confirmedAt), TimeToString(closeTime));
      return;
     }

   const int size = ArraySize(m_sequence);

   if(size > 0 && m_sequence[size - 1].swing.type == swing.type)
     {
      //--- Mismo tipo que el vigente: reemplazo solo si es estrictamente más extremo
      const double current = m_sequence[size - 1].swing.price;
      const bool   better  = (swing.type == SWING_HIGH) ? (swing.price > current) : (swing.price < current);
      if(!better)
         return;                                        // más bajo/alto o igual: se ignora (empate: el primero)

      const StructureSwing replaced = m_sequence[size - 1];

      StructureSwing item;
      item.swing       = swing;
      item.swing.label = Classify(swing.type, swing.price, size - 3);   // mismo SH_prev / SL_prev
      item.broken      = false;
      m_sequence[size - 1] = item;

      StructureEvent ev;
      ev.type          = STRUCT_EVENT_REPLACE;
      ev.direction     = (swing.type == SWING_HIGH) ? +1 : -1;
      ev.timeframe     = m_timeframe;
      ev.barTime       = barTime;
      ev.confirmedAt   = closeTime;
      ev.level         = item.swing.price;
      ev.levelTime     = item.swing.time;
      ev.levelLabel    = item.swing.label;
      ev.replacedLevel = replaced.swing.price;
      ev.replacedTime  = replaced.swing.time;
      ev.replacedLabel = replaced.swing.label;
      ev.trendAfter    = m_trend;
      PushEvent(ev);
      return;
     }

   //--- Secuencia vacía o tipo opuesto: se añade
   StructureSwing item;
   item.swing       = swing;
   item.swing.label = Classify(swing.type, swing.price, size - 2);
   item.broken      = false;
   PushSequence(item);
  }

//+------------------------------------------------------------------+
//| §2.2. prevIndex = índice del swing anterior del mismo tipo       |
//+------------------------------------------------------------------+
ENUM_STRUCTURE_LABEL CStructureEngine::Classify(const ENUM_SWING_TYPE type, const double price,
                                                const int prevIndex) const
  {
   if(prevIndex < 0)
      return(STRUCTURE_NONE);
   const double prev = m_sequence[prevIndex].swing.price;
   if(type == SWING_HIGH)
      return(price > prev ? STRUCTURE_HH : STRUCTURE_LH);
   return(price < prev ? STRUCTURE_LL : STRUCTURE_HL);
  }

//+------------------------------------------------------------------+
int CStructureEngine::LastIndexOfType(const ENUM_SWING_TYPE type) const
  {
   for(int i = ArraySize(m_sequence) - 1; i >= 0; i--)
      if(m_sequence[i].swing.type == type)
         return(i);
   return(-1);
  }

//+------------------------------------------------------------------+
void CStructureEngine::PushSequence(const StructureSwing &item)
  {
   const int size = ArraySize(m_sequence);
   if(ArrayResize(m_sequence, size + 1, 256) != size + 1)
     {
      PrintFormat("CStructureEngine [%s] - ArrayResize falló (err %d)", EnumToString(m_timeframe), GetLastError());
      return;
     }
   m_sequence[size] = item;
   const int excess = ArraySize(m_sequence) - m_maxSequence;
   if(excess > 0)
      ArrayRemove(m_sequence, 0, excess);
  }

//+------------------------------------------------------------------+
void CStructureEngine::PushEvent(const StructureEvent &ev)
  {
   const int size = ArraySize(m_events);
   if(ArrayResize(m_events, size + 1, 256) != size + 1)
     {
      PrintFormat("CStructureEngine [%s] - ArrayResize falló (err %d)", EnumToString(m_timeframe), GetLastError());
      return;
     }
   m_events[size] = ev;
   m_totalEvents++;
   const int excess = ArraySize(m_events) - m_maxEvents;
   if(excess > 0)
      ArrayRemove(m_events, 0, excess);
  }

//+------------------------------------------------------------------+
bool CStructureEngine::GetSequenceSwing(const int index, StructureSwing &out) const
  {
   const int size = ArraySize(m_sequence);
   if(index < 0 || index >= size)
      return(false);
   out = m_sequence[size - 1 - index];
   return(true);
  }

//+------------------------------------------------------------------+
bool CStructureEngine::GetEvent(const int index, StructureEvent &out) const
  {
   const int size = ArraySize(m_events);
   if(index < 0 || index >= size)
      return(false);
   out = m_events[size - 1 - index];
   return(true);
  }

//+------------------------------------------------------------------+
bool CStructureEngine::GetLastStructuralSwing(const ENUM_SWING_TYPE type, StructureSwing &out) const
  {
   const int idx = LastIndexOfType(type);
   if(idx < 0)
      return(false);
   out = m_sequence[idx];
   return(true);
  }

//+------------------------------------------------------------------+
//| Helpers de texto (logging)                                       |
//+------------------------------------------------------------------+
string StructureTrendToString(const ENUM_STRUCTURE_TREND trend)
  {
   switch(trend)
     {
      case STRUCT_TREND_UP:   return("UP");
      case STRUCT_TREND_DOWN: return("DOWN");
      default:                return("UNDEFINED");
     }
  }

string StructureLabelToString(const ENUM_STRUCTURE_LABEL label)
  {
   switch(label)
     {
      case STRUCTURE_HH: return("HH");
      case STRUCTURE_HL: return("HL");
      case STRUCTURE_LH: return("LH");
      case STRUCTURE_LL: return("LL");
      default:           return("NONE");
     }
  }

string StructureEventToString(const StructureEvent &ev, const int digits)
  {
   const string arrow = (ev.direction > 0) ? "UP" : "DOWN";
   string kind;
   switch(ev.type)
     {
      case STRUCT_EVENT_BOS:      kind = "BOS_" + arrow;      break;
      case STRUCT_EVENT_CONTRARY: kind = "CONTRARY_" + arrow; break;
      case STRUCT_EVENT_INITIAL:  kind = "INITIAL_" + arrow;  break;
      default:                    kind = (ev.direction > 0) ? "REPLACE_SH" : "REPLACE_SL"; break;
     }
   string text = StringFormat("[%s] %s bar=%s confirmedAt=%s level=%s(%s %s)",
                              EnumToString(ev.timeframe), kind,
                              TimeToString(ev.barTime, TIME_DATE | TIME_MINUTES),
                              TimeToString(ev.confirmedAt, TIME_DATE | TIME_MINUTES),
                              DoubleToString(ev.level, digits), StructureLabelToString(ev.levelLabel),
                              TimeToString(ev.levelTime, TIME_DATE | TIME_MINUTES));
   if(ev.type == STRUCT_EVENT_REPLACE)
      text += StringFormat(" replaced=%s(%s %s)", DoubleToString(ev.replacedLevel, digits),
                           StructureLabelToString(ev.replacedLabel),
                           TimeToString(ev.replacedTime, TIME_DATE | TIME_MINUTES));
   return(text + " trend=" + StructureTrendToString(ev.trendAfter));
  }

#endif // SMARTMONEYEA_STRUCTUREENGINE_MQH
//+------------------------------------------------------------------+
