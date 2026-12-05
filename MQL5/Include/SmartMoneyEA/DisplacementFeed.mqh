//+------------------------------------------------------------------+
//|                                             DisplacementFeed.mqh |
//|                                               SmartMoneyEA v0.7.0 |
//|                                                                  |
//|  Conecta la estructura + CHOCH (§2, §5) con el motor de           |
//|  Displacement (§6) para UN símbolo y timeframe. Sin reglas:       |
//|  datos y orden.                                                   |
//|                                                                  |
//|  - Se registra como oyente del CChochFeed del MISMO timeframe     |
//|    (C2): recibe cada vela cerrada, en orden, después de la §2 y   |
//|    la §5, con los CHOCH de ese cierre (orden de proceso §6).      |
//|  - Lee el OHLC de cada vela del historial del timeframe.          |
//|  - Cebado del ATR: antes de la primera vela entregada pasa al     |
//|    motor las 15 velas anteriores del historial, así la primera    |
//|    vela entregada ya tiene sus 14 TR anteriores (§6 C1).          |
//|  - Exportación opcional a CSV (carpeta común de MT5), con el      |
//|    mismo prefijo que el CHOCH, para que Python valide la §6.      |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_DISPLACEMENTFEED_MQH
#define SMARTMONEYEA_DISPLACEMENTFEED_MQH

#include "ChochFeed.mqh"
#include "DisplacementEngine.mqh"

#define DISP_PRIME_BARS (DISP_ATR_PERIOD + 1)   // 14 TR necesitan 15 velas

//+------------------------------------------------------------------+
//| Oyente opcional (v0.7.0, FVG): recibe cada vela de cebado y cada |
//| vela cerrada después de la §6, con el Displacement de esa vela.  |
//| No cambia nada del Displacement. false = forzar reconstrucción.   |
//+------------------------------------------------------------------+
class CDisplacementBarListener
  {
public:
   virtual bool      OnDisplacementPrimeBar(const MqlRates &bar, const datetime closeTime) { return(true); }
   virtual bool      OnDisplacementBar(const MqlRates &bar, const datetime closeTime, CDisplacementEngine *engine,
                                       const bool isDisplacement, const datetime structureWarmupEnd) { return(true); }
   virtual void      OnDisplacementReset(void) {}
  };

class CDisplacementFeed : public CChochBarListener
  {
private:
   CChochFeed       *m_choch;
   CDisplacementEngine m_engine;
   string            m_symbol;
   ENUM_TIMEFRAMES   m_timeframe;
   int               m_digits;
   bool              m_initialized;
   bool              m_primed;
   long              m_primedBars;
   long              m_unlogged;
   long              m_dataAlerts;        // velas sin OHLC coherente en el historial (debe ser 0)

   bool              m_export;
   string            m_exportPrefix;
   int               m_fhBars;
   int               m_fhDisp;
   CDisplacementBarListener *m_listener;
   long              m_listenerAlerts;    // velas de cebado rechazadas por el oyente (debe ser 0)

   bool              ReadBar(const datetime barTime, MqlRates &bar);
   void              Prime(const datetime firstBarTime);
   void              OpenExport(void);
   void              CloseExport(void);
   void              ExportBar(const MqlRates &bar, const datetime closeTime, const bool primed);
   void              ExportLast(void);

public:
                     CDisplacementFeed(void);
                    ~CDisplacementFeed(void) { CloseExport(); }

   //--- 'choch' debe estar ya inicializado. Hay que llamarlo antes del primer Update de la estructura.
   bool              Init(CChochFeed *choch, const double k, const bool exportCsv);

   virtual bool      OnChochBar(const datetime barTime, const datetime closeTime, const double close,
                                CChochEngine *engine, const int newChochs);
   virtual void      OnChochReset(void);

   int               TakeNewEvents(void) { const int n = (int)m_unlogged; m_unlogged = 0; return(n); }
   void              Finish(void);

   long              DataAlerts(void) const { return(m_dataAlerts); }
   long              ListenerAlerts(void) const { return(m_listenerAlerts); }
   void              SetListener(CDisplacementBarListener *listener) { m_listener = listener; }
   string            Symbol(void)       const { return(m_symbol); }
   ENUM_TIMEFRAMES   Timeframe(void)    const { return(m_timeframe); }
   int               PriceDigits(void)  const { return(m_digits); }
   bool              Exporting(void)    const { return(m_export); }
   string            ExportPrefix(void) const { return(m_exportPrefix); }
   long              PrimedBars(void) const { return(m_primedBars); }
   CDisplacementEngine *Engine(void) { return(GetPointer(m_engine)); }
  };

//+------------------------------------------------------------------+
CDisplacementFeed::CDisplacementFeed(void)
   : m_choch(NULL), m_symbol(""), m_timeframe(PERIOD_CURRENT), m_digits(0), m_initialized(false),
     m_primed(false), m_primedBars(0), m_unlogged(0), m_dataAlerts(0), m_export(false), m_exportPrefix(""),
     m_fhBars(INVALID_HANDLE), m_fhDisp(INVALID_HANDLE), m_listener(NULL), m_listenerAlerts(0)
  {
  }

//+------------------------------------------------------------------+
bool CDisplacementFeed::Init(CChochFeed *choch, const double k, const bool exportCsv)
  {
   m_initialized = false;
   if(choch == NULL)
      return(false);
   m_choch     = choch;
   m_symbol    = choch.Symbol();
   m_timeframe = choch.Timeframe();
   m_digits    = choch.PriceDigits();
   const double point = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
   if(!m_engine.Init(m_timeframe, k, m_digits, point))     // C2: mismo timeframe, su propio k
      return(false);
   m_primed       = false;
   m_primedBars   = 0;
   m_unlogged     = 0;
   m_dataAlerts   = 0;
   m_listenerAlerts = 0;
   m_export       = exportCsv && choch.Exporting();       // Python necesita también la exportación del CHOCH
   m_exportPrefix = choch.ExportPrefix();
   choch.SetListener(GetPointer(this));
   m_initialized = true;
   OpenExport();
   return(true);
  }

//+------------------------------------------------------------------+
bool CDisplacementFeed::ReadBar(const datetime barTime, MqlRates &bar)
  {
   MqlRates rates[];
   const int shift = iBarShift(m_symbol, m_timeframe, barTime, true);
   if(shift < 0 || CopyRates(m_symbol, m_timeframe, shift, 1, rates) != 1 || rates[0].time != barTime)
      return(false);
   bar = rates[0];
   return(true);
  }

//--- Las 15 velas anteriores a la primera entregada: solo alimentan el ATR (no generan eventos,
//    porque ninguna tiene aún 14 TR anteriores)
void CDisplacementFeed::Prime(const datetime firstBarTime)
  {
   m_primed = true;
   const int shift = iBarShift(m_symbol, m_timeframe, firstBarTime, true);
   const int avail = (shift < 0) ? 0 : MathMin(DISP_PRIME_BARS, Bars(m_symbol, m_timeframe) - 1 - shift);
   MqlRates rates[];
   if(avail <= 0 || CopyRates(m_symbol, m_timeframe, shift + 1, avail, rates) != avail)
     {
      if(avail > 0)
         m_dataAlerts++;
      return;
     }
   ChochEvent none[];
   for(int i = 0; i < avail; i++)              // no as-series: [0] = la más antigua
     {
      const datetime closeTime = (i + 1 < avail) ? rates[i + 1].time : firstBarTime;
      if(m_engine.OnBarClose(rates[i].time, closeTime, rates[i].open, rates[i].high, rates[i].low,
                             rates[i].close, none, 0, 0) < 0)
        {
         m_dataAlerts++;
         return;
        }
      ExportBar(rates[i], closeTime, true);
      m_primedBars++;
      if(m_listener != NULL && !m_listener.OnDisplacementPrimeBar(rates[i], closeTime))
         m_listenerAlerts++;
     }
  }

//+------------------------------------------------------------------+
bool CDisplacementFeed::OnChochBar(const datetime barTime, const datetime closeTime, const double close,
                                   CChochEngine *engine, const int newChochs)
  {
   if(!m_initialized)
      return(true);
   if(!m_primed)
      Prime(barTime);

   MqlRates bar;
   if(!ReadBar(barTime, bar) || bar.close != close)
     {
      m_dataAlerts++;
      PrintFormat("CDisplacementFeed [%s] - vela %s sin OHLC coherente en el historial",
                  EnumToString(m_timeframe), TimeToString(barTime));
      return(false);                                         // reconstrucción completa
     }

   //--- CHOCH de este cierre, en su orden de emisión
   const int n = MathMax(0, MathMin(newChochs, engine.EventCount()));
   ChochEvent chochs[];
   ArrayResize(chochs, n);
   for(int i = 0; i < n; i++)
      engine.GetEvent(n - 1 - i, chochs[i]);

   ExportBar(bar, closeTime, false);
   const int r = m_engine.OnBarClose(barTime, closeTime, bar.open, bar.high, bar.low, bar.close, chochs, n,
                                     engine.WarmupEndTime());
   if(r < 0)
      return(false);
   if(r > 0)
     {
      ExportLast();
      m_unlogged++;
     }
   //--- Oyente (FVG, §7): después de la §6, con el Displacement de esta vela
   if(m_listener != NULL && !m_listener.OnDisplacementBar(bar, closeTime, GetPointer(m_engine), r > 0,
                                                         engine.WarmupEndTime()))
      return(false);
   return(true);
  }

void CDisplacementFeed::OnChochReset(void)
  {
   m_engine.Reset();
   m_primed     = false;
   m_primedBars = 0;
   m_unlogged   = 0;
   if(m_listener != NULL)
      m_listener.OnDisplacementReset();
   if(m_export)
     {
      CloseExport();
      OpenExport();
     }
  }

//+------------------------------------------------------------------+
//| Exportación CSV                                                  |
//+------------------------------------------------------------------+
void CDisplacementFeed::OpenExport(void)
  {
   if(!m_export)
      return;
   const int flags = FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON;
   m_fhBars = FileOpen(m_exportPrefix + "_disp_bars.csv", flags);
   m_fhDisp = FileOpen(m_exportPrefix + "_displacements.csv", flags);
   if(m_fhBars == INVALID_HANDLE || m_fhDisp == INVALID_HANDLE)
     {
      PrintFormat("CDisplacementFeed [%s] - no se pudo abrir la exportación %s (err %d)",
                  EnumToString(m_timeframe), m_exportPrefix, GetLastError());
      CloseExport();
      m_export = false;
      return;
     }
   //--- primed = 1: vela anterior a la primera entregada, solo para el ATR
   FileWriteString(m_fhBars, "time,close_time,open,high,low,close,primed\n");
   FileWriteString(m_fhDisp, "direction,bar_time,confirmed_at,bar_index,open,close,body,body_points,tr_sum_points,atr,k,"
                   "body_atr,linked,choch_bar_time,choch_direction,choch_confirmed_at,ordinal,bars_since_choch,in_warmup\n");
  }

void CDisplacementFeed::CloseExport(void)
  {
   if(m_fhBars != INVALID_HANDLE)
      FileClose(m_fhBars);
   if(m_fhDisp != INVALID_HANDLE)
      FileClose(m_fhDisp);
   m_fhBars = INVALID_HANDLE;
   m_fhDisp = INVALID_HANDLE;
  }

void CDisplacementFeed::ExportBar(const MqlRates &bar, const datetime closeTime, const bool primed)
  {
   if(m_fhBars == INVALID_HANDLE)
      return;
   FileWriteString(m_fhBars, StringFormat("%I64d,%I64d,%s,%s,%s,%s,%d\n", (long)bar.time, (long)closeTime,
                                          DoubleToString(bar.open, m_digits), DoubleToString(bar.high, m_digits),
                                          DoubleToString(bar.low, m_digits), DoubleToString(bar.close, m_digits),
                                          primed ? 1 : 0));
  }

void CDisplacementFeed::ExportLast(void)
  {
   if(m_fhDisp == INVALID_HANDLE)
      return;
   DisplacementEvent e;
   if(!m_engine.GetEvent(0, e))
      return;
   FileWriteString(m_fhDisp,
                   StringFormat("%d,%I64d,%I64d,%I64d,%s,%s,%s,%I64d,%I64d,%.17g,%.17g,%.17g,%d,%I64d,%d,%I64d,%d,%d,%d\n",
                                e.direction, (long)e.barTime, (long)e.confirmedAt, e.barIndex,
                                DoubleToString(e.open, m_digits), DoubleToString(e.close, m_digits),
                                DoubleToString(e.body, m_digits), e.bodyPoints, e.trSumPoints, e.atr, e.k, e.bodyAtr,
                                e.linked ? 1 : 0, (long)e.chochBarTime, e.chochDirection, (long)e.chochConfirmedAt,
                                e.ordinal, e.barsSinceChoch, e.inWarmup ? 1 : 0));
  }

//+------------------------------------------------------------------+
void CDisplacementFeed::Finish(void)
  {
   if(!m_export)
      return;
   CloseExport();
   const int h = FileOpen(m_exportPrefix + "_disp_meta.csv", FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h == INVALID_HANDLE)
      return;
   FileWriteString(h, "key,value\n");
   FileWriteString(h, StringFormat("symbol,%s\ntimeframe,%s\ndigits,%d\npoint,%.17g\nk,%.17g\n", m_symbol,
                                   EnumToString(m_timeframe), m_digits, m_engine.Point(), m_engine.K()));
   FileWriteString(h, StringFormat("bars,%I64d\nprimed_bars,%I64d\nfirst_evaluated_bar,%I64d\ndisplacements,%I64d\n"
                                   "linked,%I64d\nchochs_seen,%I64d\nanomalies,%I64d\ndata_alerts,%I64d\n",
                                   m_engine.BarsProcessed(), m_primedBars, (long)m_engine.FirstEvaluatedBar(),
                                   m_engine.TotalEvents(), m_engine.Linked(), m_engine.ChochsSeen(),
                                   m_engine.Anomalies(), m_dataAlerts));
   FileClose(h);
  }

#endif // SMARTMONEYEA_DISPLACEMENTFEED_MQH
//+------------------------------------------------------------------+
