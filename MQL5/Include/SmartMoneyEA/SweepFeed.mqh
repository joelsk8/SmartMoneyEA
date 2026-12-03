//+------------------------------------------------------------------+
//|                                                    SweepFeed.mqh |
//|                                               SmartMoneyEA v0.4.0 |
//|                                                                  |
//|  Conecta Liquidity (§3) con el motor de Sweep (§4) para UN        |
//|  símbolo y timeframe. No contiene reglas: datos y orden.          |
//|                                                                  |
//|  - Se registra como oyente del CLiquidityFeed del MISMO           |
//|    timeframe (S2): recibe cada vela cerrada, en orden, con los    |
//|    eventos de Liquidity de ese cierre. Escaneo inicial y tiempo   |
//|    real siguen el mismo camino que Liquidity.                     |
//|  - Exportación opcional a CSV (carpeta común de MT5) con el mismo |
//|    prefijo que Liquidity, para que Python valide los Sweeps.      |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_SWEEPFEED_MQH
#define SMARTMONEYEA_SWEEPFEED_MQH

#include "LiquidityFeed.mqh"
#include "SweepEngine.mqh"

class CSweepFeed : public CLiquidityBarListener
  {
private:
   CLiquidityFeed   *m_liq;
   CSweepEngine      m_engine;
   int               m_digits;
   bool              m_initialized;
   long              m_unlogged;          // Sweeps nuevos aún no recogidos por TakeNewEvents

   bool              m_export;
   string            m_exportPrefix;
   int               m_fhSweeps;

   void              OpenExport(void);
   void              CloseExport(void);
   void              ExportEvents(const int count);

public:
                     CSweepFeed(void);
                    ~CSweepFeed(void) { CloseExport(); }

   //--- 'liq' debe estar ya inicializado. Hay que llamarlo antes del primer liq.Update().
   bool              Init(CLiquidityFeed *liq, const bool exportCsv);

   virtual bool      OnLiquidityBar(const MqlRates &bar, const datetime closeTime,
                                    CLiquidityEngine *engine, const int newEvents);
   virtual void      OnLiquidityReset(void);

   //--- Sweeps nuevos desde la última llamada (para el diario)
   int               TakeNewEvents(void) { const int n = (int)m_unlogged; m_unlogged = 0; return(n); }

   //--- Cierra la exportación y escribe unidades y resumen para Python
   void              Finish(void);

   CSweepEngine     *Engine(void) { return(GetPointer(m_engine)); }
  };

//+------------------------------------------------------------------+
CSweepFeed::CSweepFeed(void)
   : m_liq(NULL), m_digits(0), m_initialized(false), m_unlogged(0), m_export(false), m_exportPrefix(""),
     m_fhSweeps(INVALID_HANDLE)
  {
  }

//+------------------------------------------------------------------+
bool CSweepFeed::Init(CLiquidityFeed *liq, const bool exportCsv)
  {
   m_initialized = false;
   if(liq == NULL)
      return(false);
   m_liq = liq;
   CLiquidityEngine *le = liq.Engine();
   m_digits = le.PriceDigits();
   //--- §3.7: el calentamiento de Sweep es el de Liquidity, de la que salen las unidades
   if(!m_engine.Init(le.Timeframe(), m_digits, le.PricePoint(), le.WarmupBars()))
      return(false);
   m_export       = exportCsv && liq.Exporting();      // las velas las exporta Liquidity (_bars.csv)
   m_exportPrefix = liq.ExportPrefix();
   m_unlogged     = 0;
   liq.SetListener(GetPointer(this));
   m_initialized = true;
   OpenExport();
   return(true);
  }

//+------------------------------------------------------------------+
bool CSweepFeed::OnLiquidityBar(const MqlRates &bar, const datetime closeTime,
                                CLiquidityEngine *engine, const int newEvents)
  {
   if(!m_initialized)
      return(true);
   //--- Eventos de Liquidity de este cierre, en el orden en que se emitieron
   LiquidityEvent events[];
   const int n = MathMax(0, MathMin(newEvents, engine.EventCount()));
   ArrayResize(events, n);
   for(int i = 0; i < n; i++)
      engine.GetEvent(n - 1 - i, events[i]);

   const int r = m_engine.OnBarClose(bar.time, closeTime, bar.high, bar.low, bar.close, events, n);
   if(r < 0)
      return(false);
   if(r > 0)
     {
      ExportEvents(r);
      m_unlogged += r;
     }
   return(true);
  }

void CSweepFeed::OnLiquidityReset(void)
  {
   m_engine.Reset();
   m_unlogged = 0;
   if(m_export)
     {
      CloseExport();
      OpenExport();       // la reconstrucción se exporta desde cero
     }
  }

//+------------------------------------------------------------------+
//| Exportación CSV (carpeta común: Terminal\Common\Files\SmartMoneyEA) |
//+------------------------------------------------------------------+
void CSweepFeed::OpenExport(void)
  {
   if(!m_export)
      return;
   m_fhSweeps = FileOpen(m_exportPrefix + "_sweeps.csv", FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(m_fhSweeps == INVALID_HANDLE)
     {
      PrintFormat("CSweepFeed - no se pudo abrir la exportación %s (err %d)", m_exportPrefix, GetLastError());
      m_export = false;
      return;
     }
   FileWriteString(m_fhSweeps, "side,unit_id,unit_kind,pool_id,version,level,zone_low,zone_high,member_count,members,"
                   "unit_has_atr,unit_atr,tol,unit_active_from,bar_time,confirmed_at,bar_index,high,low,close,"
                   "penetration,has_atr,atr,in_warmup\n");
  }

void CSweepFeed::ExportEvents(const int count)
  {
   if(m_fhSweeps == INVALID_HANDLE)
      return;
   for(int k = MathMin(count, m_engine.EventCount()) - 1; k >= 0; k--)
     {
      SweepEvent e;
      if(!m_engine.GetEvent(k, e))
         continue;
      FileWriteString(m_fhSweeps,
                      StringFormat("%d,%d,%s,%d,%d,%s,%s,%s,%d,%s,%d,%.17g,%.17g,%I64d,%I64d,%I64d,%I64d,%s,%s,%s,%s,%d,%.17g,%d\n",
                                   (int)e.side, e.unitId, e.unitKind == SWEEP_UNIT_SWING ? "SWING" : "POOL", e.poolId,
                                   e.version, DoubleToString(e.level, m_digits), DoubleToString(e.zoneLow, m_digits),
                                   DoubleToString(e.zoneHigh, m_digits), e.memberCount, e.members, e.unitHasAtr ? 1 : 0,
                                   e.unitAtr, e.tol, (long)e.unitActiveFrom, (long)e.barTime, (long)e.confirmedAt,
                                   e.barIndex, DoubleToString(e.high, m_digits), DoubleToString(e.low, m_digits),
                                   DoubleToString(e.close, m_digits), DoubleToString(e.penetration, m_digits),
                                   e.hasAtr ? 1 : 0, e.atr, e.inWarmup ? 1 : 0));
     }
  }

void CSweepFeed::CloseExport(void)
  {
   if(m_fhSweeps != INVALID_HANDLE)
      FileClose(m_fhSweeps);
   m_fhSweeps = INVALID_HANDLE;
  }

//+------------------------------------------------------------------+
//| Unidades (todas las versiones con su primer cruce) y resumen     |
//+------------------------------------------------------------------+
void CSweepFeed::Finish(void)
  {
   if(!m_export)
      return;
   CloseExport();
   const int flags = FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON;
   int h = FileOpen(m_exportPrefix + "_sweep_units.csv", flags);
   if(h != INVALID_HANDLE)
     {
      FileWriteString(h, "unit_id,unit_kind,side,pool_id,version,level,zone_low,zone_high,member_count,members,"
                      "active_from,active_until,crossed,swept,cross_bar_time\n");
      for(int id = 1; id <= m_engine.UnitCount(); id++)
        {
         SweepUnit u;
         if(!m_engine.GetUnitById(id, u))
            continue;
         FileWriteString(h, StringFormat("%d,%s,%d,%d,%d,%s,%s,%s,%d,%s,%I64d,%I64d,%d,%d,%I64d\n",
                                         u.id, u.kind == SWEEP_UNIT_SWING ? "SWING" : "POOL", (int)u.side, u.poolId,
                                         u.version, DoubleToString(u.level, m_digits), DoubleToString(u.zoneLow, m_digits),
                                         DoubleToString(u.zoneHigh, m_digits), u.memberCount, u.members,
                                         (long)u.activeFrom, (long)u.activeUntil, u.crossed ? 1 : 0, u.swept ? 1 : 0,
                                         (long)u.crossBarTime));
        }
      FileClose(h);
     }
   h = FileOpen(m_exportPrefix + "_sweep_meta.csv", flags);
   if(h != INVALID_HANDLE)
     {
      FileWriteString(h, "key,value\n");
      FileWriteString(h, StringFormat("timeframe,%s\ndigits,%d\nwarmup_bars,%I64d\nwarmup_end,%I64d\n",
                                      EnumToString(m_engine.Timeframe()), m_digits, m_engine.WarmupBars(),
                                      (long)m_engine.WarmupEndTime()));
      FileWriteString(h, StringFormat("bars,%I64d\nunits,%d\ncrossings,%I64d\nsweeps,%I64d\nanomalies,%I64d\n",
                                      m_engine.BarsProcessed(), m_engine.UnitCount(), m_engine.Crossings(),
                                      m_engine.TotalEvents(), m_engine.Anomalies()));
      FileClose(h);
     }
  }

#endif // SMARTMONEYEA_SWEEPFEED_MQH
//+------------------------------------------------------------------+
