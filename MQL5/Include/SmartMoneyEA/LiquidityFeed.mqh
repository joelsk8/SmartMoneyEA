//+------------------------------------------------------------------+
//|                                                LiquidityFeed.mqh |
//|                                               SmartMoneyEA v0.4.0 |
//|                                                                  |
//|  Conecta los swings brutos (§1) con el motor de Liquidity (§3)    |
//|  para UN símbolo y timeframe. No contiene reglas: datos y orden.  |
//|                                                                  |
//|  - Usa su PROPIO CMarketStructure (misma clase y mismo N que la   |
//|    Fase 1) dimensionado para Liquidity: lookback suficiente para  |
//|    el calentamiento (§3.7) y buffer de swings con la capacidad    |
//|    del peor caso (§3.6). Así no altera la memoria ni los          |
//|    resultados de las Fases 1 y 2, y ningún buffer impone un       |
//|    límite accidental (InpMaxStoredSwings no interviene).          |
//|  - Escaneo inicial y tiempo real siguen el MISMO camino: cada     |
//|    vela cerrada, en orden cronológico, se entrega al motor con    |
//|    su OHLC y los swings cuyo confirmedAt es su cierre.            |
//|  - Exportación opcional a CSV (carpeta común de MT5) para que     |
//|    Python reproduzca y valide la formación de pools.              |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_LIQUIDITYFEED_MQH
#define SMARTMONEYEA_LIQUIDITYFEED_MQH

#include "MarketStructure.mqh"
#include "LiquidityEngine.mqh"

#define LIQ_FEED_NOT_READY (-1)
#define LIQ_EXPORT_FOLDER  "SmartMoneyEA"

//+------------------------------------------------------------------+
//| Oyente opcional (v0.4.0, Sweep): recibe cada vela cerrada justo  |
//| después de que el motor de Liquidity la procese, con los eventos |
//| de ese cierre. No altera nada de Liquidity.                      |
//+------------------------------------------------------------------+
class CLiquidityBarListener
  {
public:
   //--- 'newEvents' = eventos de Liquidity emitidos en este cierre (los más recientes del motor).
   //    Devolver false fuerza la reconstrucción completa (como un rechazo del motor).
   virtual bool      OnLiquidityBar(const MqlRates &bar, const datetime closeTime,
                                    CLiquidityEngine *engine, const int newEvents) { return(true); }
   //--- El feed se reinicia y volverá a entregar las velas desde el inicio del escaneo
   virtual void      OnLiquidityReset(void) {}
  };

class CLiquidityFeed
  {
private:
   string            m_symbol;
   ENUM_TIMEFRAMES   m_timeframe;
   int               m_strength;
   int               m_lookback;          // velas del escaneo inicial
   int               m_swingCapacity;     // capacidad del buffer de swings brutos
   int               m_digits;
   bool              m_initialized;

   CMarketStructure  m_swings;
   CLiquidityEngine  m_engine;
   datetime          m_lastCurrentBarTime;
   datetime          m_lastFedBarTime;
   long              m_capacityAlerts;    // veces que el buffer pudo perder swings (debe ser 0)

   //--- Exportación
   bool              m_export;
   string            m_exportPrefix;
   int               m_fhBars;
   int               m_fhEvents;

   CLiquidityBarListener *m_listener;

   bool              StartSwings(void);
   void              ResetAll(void);
   int               CollectSwings(const datetime fromClose, const datetime toClose, SwingPoint &out[]);
   void              ExportBar(const MqlRates &bar, const datetime closeTime);
   void              ExportEvents(const int count);
   void              OpenExport(void);
   void              CloseExport(void);

public:
                     CLiquidityFeed(void);
                    ~CLiquidityFeed(void) { CloseExport(); }

   bool              Init(const string symbol, const ENUM_TIMEFRAMES timeframe, const int strength,
                          const double k, const int horizon, const int minLookback, const bool exportCsv,
                          const string exportTag);

   //--- Retorna el nº de eventos nuevos, o LIQ_FEED_NOT_READY (reintentar en el próximo tick).
   int               Update(void);

   //--- Cierra la exportación y escribe el resumen (meta) para Python
   void              Finish(void);

   void              SetListener(CLiquidityBarListener *listener) { m_listener = listener; }
   string            ExportPrefix(void)   const { return(m_exportPrefix); }
   bool              Exporting(void)      const { return(m_export); }

   CLiquidityEngine *Engine(void)               { return(GetPointer(m_engine)); }
   int               Lookback(void)       const { return(m_lookback); }
   int               SwingCapacity(void)  const { return(m_swingCapacity); }
   long              CapacityAlerts(void) const { return(m_capacityAlerts); }
  };

//+------------------------------------------------------------------+
CLiquidityFeed::CLiquidityFeed(void)
   : m_symbol(""), m_timeframe(PERIOD_CURRENT), m_strength(0), m_lookback(0), m_swingCapacity(0),
     m_digits(0), m_initialized(false), m_lastCurrentBarTime(0), m_lastFedBarTime(0), m_capacityAlerts(0),
     m_export(false), m_exportPrefix(""), m_fhBars(INVALID_HANDLE), m_fhEvents(INVALID_HANDLE),
     m_listener(NULL)
  {
  }

//+------------------------------------------------------------------+
bool CLiquidityFeed::Init(const string symbol, const ENUM_TIMEFRAMES timeframe, const int strength,
                          const double k, const int horizon, const int minLookback, const bool exportCsv,
                          const string exportTag)
  {
   m_initialized = false;
   m_symbol      = symbol;
   m_timeframe   = timeframe;
   m_strength    = strength;
   m_digits      = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   const double point = SymbolInfoDouble(symbol, SYMBOL_POINT);

   if(!m_engine.Init(timeframe, strength, k, horizon, m_digits, point))
      return(false);

   //--- §3.7: el escaneo inicial cubre el calentamiento completo; §3.6: buffer del peor caso
   m_lookback      = (int)MathMax((long)minLookback, m_engine.WarmupBars());
   m_swingCapacity = CLiquidityEngine::RequiredSwingCapacity(m_lookback, strength) + 2;

   m_export       = exportCsv;
   m_exportPrefix = StringFormat("%s\\%s_%s_%s", LIQ_EXPORT_FOLDER, exportTag, symbol,
                                 StringSubstr(EnumToString(timeframe), 7));
   if(!StartSwings())
      return(false);
   m_initialized = true;
   OpenExport();
   return(true);
  }

//+------------------------------------------------------------------+
bool CLiquidityFeed::StartSwings(void)
  {
   m_lastCurrentBarTime = 0;
   m_lastFedBarTime     = 0;
   return(m_swings.Init(m_symbol, m_timeframe, m_strength, m_lookback, m_swingCapacity));
  }

void CLiquidityFeed::ResetAll(void)
  {
   m_engine.Reset();
   StartSwings();
   if(m_export)
     {
      CloseExport();
      OpenExport();       // la reconstrucción se exporta desde cero
     }
   if(m_listener != NULL)
      m_listener.OnLiquidityReset();
  }

//+------------------------------------------------------------------+
int CLiquidityFeed::Update(void)
  {
   if(!m_initialized)
      return(LIQ_FEED_NOT_READY);

   const bool firstRun = (m_lastFedBarTime == 0);
   const int  added    = m_swings.Update();
   if(added < 0)
      return(LIQ_FEED_NOT_READY);

   const datetime currentBarTime = iTime(m_symbol, m_timeframe, 0);
   if(currentBarTime == 0)
     {
      if(firstRun)
         StartSwings();          // el escaneo inicial y la primera entrega deben ser del mismo tick
      return(LIQ_FEED_NOT_READY);
     }
   if(currentBarTime == m_lastCurrentBarTime)
      return(0);

   //--- Primera vela a entregar (shift)
   int startShift;
   if(firstRun)
     {
      //--- Misma ventana que acaba de escanear CMarketStructure (mismo tick, mismas velas)
      const int available = Bars(m_symbol, m_timeframe) - 1;
      startShift = MathMin(m_lookback, available);
     }
   else
     {
      const int lastShift = iBarShift(m_symbol, m_timeframe, m_lastFedBarTime, true);
      if(lastShift < 0)
        {
         PrintFormat("CLiquidityFeed [%s %s] - referencia perdida (%s); reconstruyendo",
                     m_symbol, EnumToString(m_timeframe), TimeToString(m_lastFedBarTime));
         ResetAll();
         return(LIQ_FEED_NOT_READY);
        }
      startShift = lastShift - 1;
     }
   if(startShift < 1)
     {
      m_lastCurrentBarTime = currentBarTime;
      return(0);
     }

   MqlRates rates[];
   datetime times[];
   ArraySetAsSeries(rates, true);
   ArraySetAsSeries(times, true);
   const int count = startShift;
   if(CopyRates(m_symbol, m_timeframe, 1, count, rates) != count ||       // rates[i] = shift i+1
      CopyTime(m_symbol, m_timeframe, 0, count + 1, times) != count + 1)  // times[i] = shift i
     {
      if(firstRun)
         StartSwings();          // el próximo intento re-escanea la misma ventana que entregará
      return(LIQ_FEED_NOT_READY);
     }

   SwingPoint pending[];
   const int pendingCount = CollectSwings(times[count - 1], times[0], pending);

   int newEvents = 0;
   int p = 0;
   for(int shift = count; shift >= 1; shift--)
     {
      const MqlRates bar      = rates[shift - 1];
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
            PrintFormat("CLiquidityFeed [%s] - swing %s sin vela de cierre correspondiente (confirmedAt %s)",
                        EnumToString(m_timeframe), TimeToString(pending[p].time), TimeToString(pending[p].confirmedAt));
         p++;
        }

      const int r = m_engine.OnBarClose(bar.time, closeTime, bar.high, bar.low, bar.close, batch, n);
      if(r < 0)
        {
         ResetAll();
         return(LIQ_FEED_NOT_READY);
        }
      ExportBar(bar, closeTime);
      if(r > 0)
        {
         ExportEvents(r);
         newEvents += r;
        }
      if(m_listener != NULL && !m_listener.OnLiquidityBar(bar, closeTime, GetPointer(m_engine), r))
        {
         ResetAll();
         return(LIQ_FEED_NOT_READY);
        }
      m_lastFedBarTime = bar.time;
     }

   m_lastCurrentBarTime = currentBarTime;
   return(newEvents);
  }

//+------------------------------------------------------------------+
//| Swings con fromClose <= confirmedAt <= toClose, cronológicos.    |
//| Comprueba que el buffer no haya descartado ninguno de ese rango. |
//+------------------------------------------------------------------+
int CLiquidityFeed::CollectSwings(const datetime fromClose, const datetime toClose, SwingPoint &out[])
  {
   ArrayResize(out, 0);
   const int total = m_swings.Count();
   if(total >= m_swingCapacity)
     {
      SwingPoint oldest;
      if(m_swings.GetSwing(total - 1, oldest) && oldest.confirmedAt > fromClose)
        {
         m_capacityAlerts++;
         PrintFormat("CLiquidityFeed [%s] - ERROR: el buffer de swings (%d) está lleno y pudo descartar swings del rango",
                     EnumToString(m_timeframe), m_swingCapacity);
        }
     }

   SwingPoint reversed[];
   int n = 0;
   for(int i = 0; i < total; i++)                         // 0 = más reciente
     {
      SwingPoint s;
      if(!m_swings.GetSwing(i, s) || s.confirmedAt < fromClose)
         break;
      if(s.confirmedAt <= toClose)
        {
         ArrayResize(reversed, n + 1, 64);
         reversed[n++] = s;
        }
     }
   ArrayResize(out, n);
   for(int i = 0; i < n; i++)
      out[i] = reversed[n - 1 - i];
   return(n);
  }

//+------------------------------------------------------------------+
//| Exportación CSV (carpeta común: Terminal\Common\Files\SmartMoneyEA) |
//+------------------------------------------------------------------+
void CLiquidityFeed::OpenExport(void)
  {
   if(!m_export)
      return;
   const int flags = FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON;
   m_fhBars   = FileOpen(m_exportPrefix + "_bars.csv", flags);
   m_fhEvents = FileOpen(m_exportPrefix + "_events.csv", flags);
   if(m_fhBars == INVALID_HANDLE || m_fhEvents == INVALID_HANDLE)
     {
      PrintFormat("CLiquidityFeed [%s] - no se pudo abrir la exportación %s (err %d)",
                  EnumToString(m_timeframe), m_exportPrefix, GetLastError());
      CloseExport();
      m_export = false;
      return;
     }
   FileWriteString(m_fhBars, "bar_index,time,close_time,open,high,low,close\n");
   FileWriteString(m_fhEvents, "type,swing_type,bar_time,confirmed_at,swing_time,swing_price,swing_bar_index,pool_id,"
                   "level,level_before,zone_low,zone_high,member_count,prev_member_time,prev_member_bar_index,"
                   "age_bars,has_atr,atr,tol\n");
  }

void CLiquidityFeed::ExportBar(const MqlRates &bar, const datetime closeTime)
  {
   if(m_fhBars == INVALID_HANDLE)
      return;
   FileWriteString(m_fhBars, StringFormat("%I64d,%I64d,%I64d,%s,%s,%s,%s\n", m_engine.BarsProcessed() - 1,
                                          (long)bar.time, (long)closeTime,
                                          DoubleToString(bar.open, m_digits), DoubleToString(bar.high, m_digits),
                                          DoubleToString(bar.low, m_digits), DoubleToString(bar.close, m_digits)));
  }

void CLiquidityFeed::ExportEvents(const int count)
  {
   if(m_fhEvents == INVALID_HANDLE)
      return;
   for(int k = MathMin(count, m_engine.EventCount()) - 1; k >= 0; k--)
     {
      LiquidityEvent e;
      if(!m_engine.GetEvent(k, e))
         continue;
      const string type = (e.type == LIQ_EVENT_SWING) ? "SWING" : (e.type == LIQ_EVENT_POOL_FORMED ? "POOL_FORMED" : "POOL_EXTENDED");
      FileWriteString(m_fhEvents,
                      StringFormat("%s,%d,%I64d,%I64d,%I64d,%s,%I64d,%d,%s,%s,%s,%s,%d,%I64d,%I64d,%d,%d,%.17g,%.17g\n",
                                   type, (int)e.swingType, (long)e.barTime, (long)e.confirmedAt, (long)e.swingTime,
                                   DoubleToString(e.swingPrice, m_digits), e.swingBarIndex, e.poolId,
                                   DoubleToString(e.level, m_digits), DoubleToString(e.levelBefore, m_digits),
                                   DoubleToString(e.zoneLow, m_digits), DoubleToString(e.zoneHigh, m_digits),
                                   e.memberCount, (long)e.prevMemberTime, e.prevMemberBarIndex, e.ageBars,
                                   e.hasAtr ? 1 : 0, e.atr, e.tol));
     }
  }

void CLiquidityFeed::CloseExport(void)
  {
   if(m_fhBars != INVALID_HANDLE)
      FileClose(m_fhBars);
   if(m_fhEvents != INVALID_HANDLE)
      FileClose(m_fhEvents);
   m_fhBars   = INVALID_HANDLE;
   m_fhEvents = INVALID_HANDLE;
  }

void CLiquidityFeed::Finish(void)
  {
   if(!m_export)
      return;
   CloseExport();
   const int h = FileOpen(m_exportPrefix + "_meta.csv", FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h == INVALID_HANDLE)
      return;
   FileWriteString(h, "key,value\n");
   FileWriteString(h, StringFormat("symbol,%s\ntimeframe,%s\nstrength,%d\nk,%.17g\nhorizon,%d\ndigits,%d\n",
                                   m_symbol, EnumToString(m_timeframe), m_strength, m_engine.K(),
                                   m_engine.Horizon(), m_digits));
   FileWriteString(h, StringFormat("lookback,%d\nswing_capacity,%d\nwarmup_bars,%I64d\nwarmup_end,%I64d\n",
                                   m_lookback, m_swingCapacity, m_engine.WarmupBars(), (long)m_engine.WarmupEndTime()));
   FileWriteString(h, StringFormat("bars,%I64d\nevents,%I64d\ncapacity_alerts,%I64d\n",
                                   m_engine.BarsProcessed(), m_engine.TotalEvents(), m_capacityAlerts));
   FileClose(h);
  }

#endif // SMARTMONEYEA_LIQUIDITYFEED_MQH
//+------------------------------------------------------------------+
