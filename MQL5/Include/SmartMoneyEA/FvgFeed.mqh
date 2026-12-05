//+------------------------------------------------------------------+
//|                                                      FvgFeed.mqh |
//|                                               SmartMoneyEA v0.7.0 |
//|                                                                  |
//|  Conecta el Displacement (§6) con el motor de FVG (§7) para UN    |
//|  símbolo y timeframe. Sin reglas: datos y orden.                  |
//|                                                                  |
//|  - Oyente del CDisplacementFeed del MISMO timeframe: recibe las   |
//|    velas de cebado (solo ATR) y cada vela cerrada después de la   |
//|    §2, la §5 y la §6, con el Displacement de esa vela.            |
//|  - Exportación opcional a CSV (carpeta común de MT5), con el      |
//|    mismo prefijo; las velas son las de _disp_bars.csv.            |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_FVGFEED_MQH
#define SMARTMONEYEA_FVGFEED_MQH

#include "DisplacementFeed.mqh"
#include "FvgEngine.mqh"

class CFvgFeed : public CDisplacementBarListener
  {
private:
   CFvgEngine        m_engine;
   ENUM_TIMEFRAMES   m_timeframe;
   string            m_symbol;
   int               m_digits;
   bool              m_initialized;
   long              m_unlogged;
   bool              m_export;
   string            m_exportPrefix;
   int               m_fh;

   void              OpenExport(void);
   void              CloseExport(void);
   void              ExportLast(void);

public:
                     CFvgFeed(void);
                    ~CFvgFeed(void) { CloseExport(); }

   //--- 'disp' debe estar ya inicializado. Hay que llamarlo antes del primer Update de la estructura.
   bool              Init(CDisplacementFeed *disp, const bool exportCsv);

   virtual bool      OnDisplacementPrimeBar(const MqlRates &bar, const datetime closeTime);
   virtual bool      OnDisplacementBar(const MqlRates &bar, const datetime closeTime, CDisplacementEngine *engine,
                                       const bool isDisplacement, const datetime structureWarmupEnd);
   virtual void      OnDisplacementReset(void);

   int               TakeNewEvents(void) { const int n = (int)m_unlogged; m_unlogged = 0; return(n); }
   void              Finish(void);
   CFvgEngine       *Engine(void) { return(GetPointer(m_engine)); }
  };

//+------------------------------------------------------------------+
CFvgFeed::CFvgFeed(void)
   : m_timeframe(PERIOD_CURRENT), m_symbol(""), m_digits(0), m_initialized(false), m_unlogged(0), m_export(false),
     m_exportPrefix(""), m_fh(INVALID_HANDLE)
  {
  }

bool CFvgFeed::Init(CDisplacementFeed *disp, const bool exportCsv)
  {
   m_initialized = false;
   if(disp == NULL)
      return(false);
   m_symbol    = disp.Symbol();
   m_timeframe = disp.Timeframe();
   m_digits    = disp.PriceDigits();
   if(!m_engine.Init(m_timeframe, m_digits, SymbolInfoDouble(m_symbol, SYMBOL_POINT)))
      return(false);
   m_unlogged     = 0;
   m_export       = exportCsv && disp.Exporting();         // Python necesita las velas del Displacement
   m_exportPrefix = disp.ExportPrefix();
   disp.SetListener(GetPointer(this));
   m_initialized = true;
   OpenExport();
   return(true);
  }

bool CFvgFeed::OnDisplacementPrimeBar(const MqlRates &bar, const datetime closeTime)
  {
   if(!m_initialized)
      return(true);
   return(m_engine.OnPrimeBar(bar.time, closeTime, bar.open, bar.high, bar.low, bar.close));
  }

bool CFvgFeed::OnDisplacementBar(const MqlRates &bar, const datetime closeTime, CDisplacementEngine *engine,
                                 const bool isDisplacement, const datetime structureWarmupEnd)
  {
   if(!m_initialized)
      return(true);
   DisplacementEvent d;
   const bool has = isDisplacement && engine.GetEvent(0, d);
   const int r = m_engine.OnBarClose(bar.time, closeTime, bar.open, bar.high, bar.low, bar.close, has, d,
                                     structureWarmupEnd);
   if(r < 0)
      return(false);
   if(r > 0)
     {
      ExportLast();
      m_unlogged++;
     }
   return(true);
  }

void CFvgFeed::OnDisplacementReset(void)
  {
   m_engine.Reset();
   m_unlogged = 0;
   if(m_export)
     {
      CloseExport();
      OpenExport();
     }
  }

//+------------------------------------------------------------------+
void CFvgFeed::OpenExport(void)
  {
   if(!m_export)
      return;
   m_fh = FileOpen(m_exportPrefix + "_fvgs.csv", FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(m_fh == INVALID_HANDLE)
     {
      PrintFormat("CFvgFeed [%s] - no se pudo abrir la exportación %s (err %d)", EnumToString(m_timeframe),
                  m_exportPrefix, GetLastError());
      m_export = false;
      return;
     }
   FileWriteString(m_fh, "direction,bar1_time,bar2_time,bar3_time,confirmed_at,bar_index,top,bottom,top_points,bottom_points,"
                   "size_points,size,midpoint,atr_valid,tr_sum_points,atr,size_atr,displacement,disp_body_atr,choch_linked,"
                   "choch_bar_time,choch_direction,choch_confirmed_at,ordinal,bars_since_choch,in_warmup\n");
  }

void CFvgFeed::CloseExport(void)
  {
   if(m_fh != INVALID_HANDLE)
      FileClose(m_fh);
   m_fh = INVALID_HANDLE;
  }

void CFvgFeed::ExportLast(void)
  {
   if(m_fh == INVALID_HANDLE)
      return;
   FvgEvent e;
   if(!m_engine.GetEvent(0, e))
      return;
   FileWriteString(m_fh, StringFormat("%d,%I64d,%I64d,%I64d,%I64d,%I64d,%s,%s,%I64d,%I64d,%I64d,%s,%.17g,%d,%I64d,%.17g,%.17g,"
                                      "%d,%.17g,%d,%I64d,%d,%I64d,%d,%d,%d\n",
                                      e.direction, (long)e.bar1Time, (long)e.bar2Time, (long)e.bar3Time, (long)e.confirmedAt,
                                      e.barIndex, DoubleToString(e.top, m_digits), DoubleToString(e.bottom, m_digits),
                                      e.topPoints, e.bottomPoints, e.sizePoints, DoubleToString(e.size, m_digits),
                                      e.midpoint, e.atrValid ? 1 : 0, e.trSumPoints, e.atr, e.sizeAtr,
                                      e.displacement ? 1 : 0, e.dispBodyAtr, e.chochLinked ? 1 : 0, (long)e.chochBarTime,
                                      e.chochDirection, (long)e.chochConfirmedAt, e.ordinal, e.barsSinceChoch,
                                      e.inWarmup ? 1 : 0));
  }

void CFvgFeed::Finish(void)
  {
   if(!m_export)
      return;
   CloseExport();
   const int h = FileOpen(m_exportPrefix + "_fvg_meta.csv", FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h == INVALID_HANDLE)
      return;
   FileWriteString(h, "key,value\n");
   FileWriteString(h, StringFormat("symbol,%s\ntimeframe,%s\ndigits,%d\npoint,%.17g\n", m_symbol,
                                   EnumToString(m_timeframe), m_digits, m_engine.Point()));
   FileWriteString(h, StringFormat("bars,%I64d\nprimed_bars,%I64d\nfvgs,%I64d\nwith_displacement,%I64d\n"
                                   "choch_linked,%I64d\nanomalies,%I64d\n",
                                   m_engine.BarsProcessed(), m_engine.PrimedBars(), m_engine.TotalEvents(),
                                   m_engine.WithDisplacement(), m_engine.ChochLinked(), m_engine.Anomalies()));
   FileClose(h);
  }

#endif // SMARTMONEYEA_FVGFEED_MQH
//+------------------------------------------------------------------+
