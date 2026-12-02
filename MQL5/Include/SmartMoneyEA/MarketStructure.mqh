//+------------------------------------------------------------------+
//|                                              MarketStructure.mqh |
//|                                               SmartMoneyEA v0.1.0 |
//|                                                                  |
//|  Responsabilidad ÚNICA (v0.1.0): detectar Swing High / Swing Low  |
//|  confirmados en UN símbolo y UN timeframe.                        |
//|                                                                  |
//|  Definición (docs/definitions.md §1), con N = SwingStrength:      |
//|    Swing High en i  <=>  High[i] >  High[i±k]  para k = 1..N      |
//|    Swing Low  en i  <=>  Low[i]  <  Low[i±k]   para k = 1..N      |
//|  - Comparación ESTRICTA: un empate invalida el swing.             |
//|  - Solo velas CERRADAS. Sin repintado: un swing solo existe       |
//|    cuando ya cerraron sus N velas derechas.                       |
//|  - Una misma vela puede ser swing high y swing low a la vez.      |
//|  - No hay filtro de alternancia (eso es estructura, Fase 2).      |
//|                                                                  |
//|  Este módulo NO opera, NO dibuja y NO conoce otros módulos.       |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_MARKETSTRUCTURE_MQH
#define SMARTMONEYEA_MARKETSTRUCTURE_MQH

#include "Types.mqh"

//+------------------------------------------------------------------+
//| Códigos de retorno de Update()                                   |
//+------------------------------------------------------------------+
#define MS_UPDATE_NOT_READY  (-1)   // datos no disponibles todavía: reintentar en el próximo tick

//+------------------------------------------------------------------+
//| CMarketStructure                                                 |
//+------------------------------------------------------------------+
class CMarketStructure
  {
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_timeframe;
   int               m_strength;          // N (SwingStrength)
   int               m_lookbackBars;      // velas cerradas analizadas en el escaneo inicial
   int               m_maxSwings;         // capacidad del buffer de swings
   bool              m_initialized;

   datetime          m_lastBarTime;       // apertura de la vela en formación (shift 0) en el último Update exitoso
   datetime          m_lastCandidateTime; // vela más reciente ya evaluada como candidata

   SwingPoint        m_swings[];          // orden cronológico: [0] = más antiguo

   void              Reset(void);
   void              AddSwing(const SwingPoint &swing);
   int               ScanClosedBars(const int count, const datetime currentBarTime);

public:
                     CMarketStructure(void);

   bool              Init(const string symbol,
                          const ENUM_TIMEFRAMES timeframe,
                          const int strength,
                          const int lookbackBars,
                          const int maxSwings);

   //--- Procesa velas cerradas nuevas. Barato si no hay vela nueva.
   //    Retorna: nº de swings añadidos (>= 0), o MS_UPDATE_NOT_READY.
   int               Update(void);

   //--- Consultas (solo lectura)
   int               Count(void) const { return(ArraySize(m_swings)); }
   bool              GetSwing(const int index, SwingPoint &out) const;   // 0 = más reciente
   bool              GetLastSwing(const ENUM_SWING_TYPE type, SwingPoint &out) const;

   string            Symbol(void)    const { return(m_symbol);    }
   ENUM_TIMEFRAMES   Timeframe(void) const { return(m_timeframe); }
   int               Strength(void)  const { return(m_strength);  }

   //--- Funciones puras: testeables sin datos de mercado (ver MQL5/Tests).
   //    La comparación es simétrica, así que el sentido de indexación del array
   //    (as-series o cronológico) es indiferente.
   //    Swing High estricto: High[index] > High[index±k], k = 1..N
   static bool       IsSwingHigh(const double &high[], const int index, const int strength)
     {
      if(strength < 1 || index - strength < 0 || index + strength >= ArraySize(high))
         return(false);
      const double pivot = high[index];
      for(int k = 1; k <= strength; k++)
        {
         if(high[index - k] >= pivot || high[index + k] >= pivot)
            return(false);
        }
      return(true);
     }

   //    Swing Low estricto: Low[index] < Low[index±k], k = 1..N
   static bool       IsSwingLow(const double &low[], const int index, const int strength)
     {
      if(strength < 1 || index - strength < 0 || index + strength >= ArraySize(low))
         return(false);
      const double pivot = low[index];
      for(int k = 1; k <= strength; k++)
        {
         if(low[index - k] <= pivot || low[index + k] <= pivot)
            return(false);
        }
      return(true);
     }
  };

//+------------------------------------------------------------------+
CMarketStructure::CMarketStructure(void)
   : m_symbol(""),
     m_timeframe(PERIOD_CURRENT),
     m_strength(0),
     m_lookbackBars(0),
     m_maxSwings(0),
     m_initialized(false),
     m_lastBarTime(0),
     m_lastCandidateTime(0)
  {
  }

//+------------------------------------------------------------------+
bool CMarketStructure::Init(const string symbol,
                            const ENUM_TIMEFRAMES timeframe,
                            const int strength,
                            const int lookbackBars,
                            const int maxSwings)
  {
   m_initialized = false;

   if(symbol == "")
     {
      Print("CMarketStructure::Init - símbolo vacío");
      return(false);
     }
   if(strength < 1)
     {
      PrintFormat("CMarketStructure::Init [%s] - SwingStrength debe ser >= 1 (recibido %d)",
                  EnumToString(timeframe), strength);
      return(false);
     }
   if(lookbackBars < 2 * strength + 1)
     {
      PrintFormat("CMarketStructure::Init [%s] - lookbackBars debe ser >= 2*SwingStrength+1 = %d (recibido %d)",
                  EnumToString(timeframe), 2 * strength + 1, lookbackBars);
      return(false);
     }
   if(maxSwings < 1)
     {
      PrintFormat("CMarketStructure::Init [%s] - maxSwings debe ser >= 1 (recibido %d)",
                  EnumToString(timeframe), maxSwings);
      return(false);
     }

   m_symbol       = symbol;
   m_timeframe    = timeframe;
   m_strength     = strength;
   m_lookbackBars = lookbackBars;
   m_maxSwings    = maxSwings;
   Reset();
   m_initialized  = true;
   return(true);
  }

//+------------------------------------------------------------------+
void CMarketStructure::Reset(void)
  {
   ArrayFree(m_swings);
   m_lastBarTime       = 0;
   m_lastCandidateTime = 0;
  }

//+------------------------------------------------------------------+
int CMarketStructure::Update(void)
  {
   if(!m_initialized)
      return(MS_UPDATE_NOT_READY);

   const datetime currentBarTime = iTime(m_symbol, m_timeframe, 0);
   if(currentBarTime == 0)
      return(MS_UPDATE_NOT_READY);

   if(currentBarTime == m_lastBarTime)
      return(0);                                    // no hay vela cerrada nueva

   const int window    = 2 * m_strength + 1;
   const int available = Bars(m_symbol, m_timeframe) - 1;   // velas cerradas
   if(available < window)
      return(MS_UPDATE_NOT_READY);

   int count;
   if(m_lastCandidateTime == 0)
     {
      //--- Escaneo inicial
      count = MathMin(m_lookbackBars, available);
     }
   else
     {
      const int lastShift = iBarShift(m_symbol, m_timeframe, m_lastCandidateTime, true);
      if(lastShift < 0)
        {
         //--- La vela de referencia ya no está en el historial (recarga/hueco):
         //    se reconstruye desde cero de forma determinista.
         PrintFormat("CMarketStructure [%s %s] - referencia perdida (%s); re-escaneando",
                     m_symbol, EnumToString(m_timeframe),
                     TimeToString(m_lastCandidateTime, TIME_DATE | TIME_MINUTES));
         Reset();
         count = MathMin(m_lookbackBars, available);
        }
      else
        {
         //--- Nuevas candidatas: shifts (lastShift-1) .. (N+1).
         //    Se copian desde shift 1 hasta (lastShift-1)+N para incluir sus vecinas izquierdas.
         count = lastShift - 1 + m_strength;
         if(count < window)
           {
            m_lastBarTime = currentBarTime;
            return(0);
           }
         count = MathMin(count, available);
        }
     }

   const int added = ScanClosedBars(count, currentBarTime);
   if(added < 0)
      return(MS_UPDATE_NOT_READY);

   m_lastBarTime = currentBarTime;
   return(added);
  }

//+------------------------------------------------------------------+
//| Escanea las 'count' velas cerradas más recientes (shift 1..count)|
//| y añade los swings encontrados, del más antiguo al más reciente. |
//+------------------------------------------------------------------+
int CMarketStructure::ScanClosedBars(const int count, const datetime currentBarTime)
  {
   double   highs[];
   double   lows[];
   datetime times[];
   ArraySetAsSeries(highs, true);
   ArraySetAsSeries(lows, true);
   ArraySetAsSeries(times, true);

   //--- índice 0 = shift 1 (última vela cerrada)
   if(CopyHigh(m_symbol, m_timeframe, 1, count, highs) != count)
      return(-1);
   if(CopyLow(m_symbol, m_timeframe, 1, count, lows) != count)
      return(-1);
   if(CopyTime(m_symbol, m_timeframe, 1, count, times) != count)
      return(-1);

   int added = 0;
   for(int j = count - 1 - m_strength; j >= m_strength; j--)
     {
      //--- La N-ésima vela derecha es j-N; cierra cuando abre la siguiente (j-N-1).
      const int      confirmIdx  = j - m_strength - 1;
      const datetime confirmedAt = (confirmIdx >= 0) ? times[confirmIdx] : currentBarTime;

      if(IsSwingHigh(highs, j, m_strength))
        {
         SwingPoint s;
         s.type        = SWING_HIGH;
         s.timeframe   = m_timeframe;
         s.time        = times[j];
         s.price       = highs[j];
         s.strength    = m_strength;
         s.confirmedAt = confirmedAt;
         s.label       = STRUCTURE_NONE;
         AddSwing(s);
         added++;
        }
      if(IsSwingLow(lows, j, m_strength))
        {
         SwingPoint s;
         s.type        = SWING_LOW;
         s.timeframe   = m_timeframe;
         s.time        = times[j];
         s.price       = lows[j];
         s.strength    = m_strength;
         s.confirmedAt = confirmedAt;
         s.label       = STRUCTURE_NONE;
         AddSwing(s);
         added++;
        }
     }

   //--- La candidata más reciente evaluada es la de índice N (shift N+1)
   m_lastCandidateTime = times[m_strength];
   return(added);
  }

//+------------------------------------------------------------------+
void CMarketStructure::AddSwing(const SwingPoint &swing)
  {
   const int size = ArraySize(m_swings);
   if(ArrayResize(m_swings, size + 1, 64) != size + 1)
     {
      PrintFormat("CMarketStructure [%s] - ArrayResize falló (err %d)",
                  EnumToString(m_timeframe), GetLastError());
      return;
     }
   m_swings[size] = swing;

   const int excess = ArraySize(m_swings) - m_maxSwings;
   if(excess > 0)
      ArrayRemove(m_swings, 0, excess);
  }

//+------------------------------------------------------------------+
bool CMarketStructure::GetSwing(const int index, SwingPoint &out) const
  {
   const int size = ArraySize(m_swings);
   if(index < 0 || index >= size)
      return(false);
   out = m_swings[size - 1 - index];
   return(true);
  }

//+------------------------------------------------------------------+
bool CMarketStructure::GetLastSwing(const ENUM_SWING_TYPE type, SwingPoint &out) const
  {
   for(int i = ArraySize(m_swings) - 1; i >= 0; i--)
     {
      if(m_swings[i].type == type)
        {
         out = m_swings[i];
         return(true);
        }
     }
   return(false);
  }

#endif // SMARTMONEYEA_MARKETSTRUCTURE_MQH
//+------------------------------------------------------------------+
