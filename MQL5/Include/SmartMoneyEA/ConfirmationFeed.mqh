//+------------------------------------------------------------------+
//|                                             ConfirmationFeed.mqh |
//|                                               SmartMoneyEA v0.9.0 |
//|                                                                  |
//|  Conecta los FVG y CHOCH de los 6 timeframes con Mitigation (§8)  |
//|  y Engulfing M5 (§9) para UN símbolo. Sin reglas: datos y orden.  |
//|                                                                  |
//|  - Recoge los FVG y CHOCH nuevos de cada timeframe.               |
//|  - Lee del historial las velas M1 y M5 cerradas desde el primer   |
//|    FVG y las procesa en orden de cierre; en el mismo instante,    |
//|    primero M1 (Mitigation) y después M5 (Engulfing).              |
//|  - Compuerta anti-lookahead: una vela que cierra en C solo se     |
//|    procesa cuando todos los timeframes han entregado sus FVG y    |
//|    CHOCH con confirmedAt <= C (están al día o ya pasaron C).      |
//|  - Exportación opcional a CSV (carpeta común de MT5).             |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_CONFIRMATIONFEED_MQH
#define SMARTMONEYEA_CONFIRMATIONFEED_MQH

#include "FvgFeed.mqh"
#include "EngulfingEngine.mqh"

#define CF_M5_PRIME_LOOKBACK (7 * 86400)

//+------------------------------------------------------------------+
//| Oyente opcional (v0.9.0, Entry): recibe cada vela M1/M5 justo      |
//| después de que Mitigation / Engulfing la procesen, y puede         |
//| limitar la compuerta (fuentes propias que aún no están al día).   |
//| No altera nada de la §8 ni de la §9.                              |
//+------------------------------------------------------------------+
class CConfirmationBarListener
  {
public:
   virtual datetime  CfGateLimit(void) { return(D'3000.01.01'); }
   virtual void      OnCfM1Bar(const MqlRates &bar, const datetime closeTime) {}
   virtual void      OnCfM5Bar(const MqlRates &bar, const datetime closeTime) {}
  };

class CConfirmationFeed
  {
private:
   string            m_symbol;
   int               m_digits;
   double            m_point;
   bool              m_initialized;
   CMitigationEngine m_mit;
   CEngulfingEngine  m_eng;

   CChochFeed       *m_chochSrc[CF_TF_COUNT];
   CFvgFeed         *m_fvgSrc[CF_TF_COUNT];
   ENUM_TIMEFRAMES   m_srcTf[CF_TF_COUNT];
   int               m_srcCount;
   long              m_seenChoch[CF_TF_COUNT];
   long              m_seenFvg[CF_TF_COUNT];
   datetime          m_lastChochBar[CF_TF_COUNT];
   datetime          m_lastFvgBar[CF_TF_COUNT];
   long              m_sourceResets;

   bool              m_started;
   datetime          m_start;
   datetime          m_minFvg;

   MqlRates          m_m1[];
   datetime          m_m1Close[];
   int               m_m1Pos;
   datetime          m_m1Last;              // última vela M1 leída (0 = ninguna)
   datetime          m_m1LastClose;         // su cierre (= apertura de la vela siguiente)
   MqlRates          m_m5[];
   datetime          m_m5Close[];
   bool              m_m5Prime[];
   int               m_m5Pos;
   datetime          m_m5Last;
   datetime          m_m5LastClose;
   long              m_dataAlerts;

   long              m_newMit, m_newInv, m_newEng, m_newLink;
   CConfirmationBarListener *m_listener;

   bool              m_export;
   string            m_prefix;
   int               m_fhM1, m_fhM5, m_fhMit, m_fhInv, m_fhEng, m_fhLink;
   int               m_expMit, m_expInv, m_expEng, m_expLink;

   void              Poll(void);
   datetime          Gate(void);
   bool              RefillM1(void);
   bool              RefillM5(void);
   void              OpenExport(void);
   void              CloseExport(void);
   void              ExportNew(void);
   string            Px(const double v) const { return(DoubleToString(v, m_digits)); }

public:
                     CConfirmationFeed(void);
                    ~CConfirmationFeed(void) { CloseExport(); }

   bool              Init(const string symbol, const int digits, const bool exportCsv, const string exportTag);
   bool              AddSource(CChochFeed *choch, CFvgFeed *fvg);
   //--- Llamar después de actualizar todos los timeframes
   void              Process(void);
   void              Finish(void);

   long              TakeNewMitigations(void) { const long n = m_newMit; m_newMit = 0; return(n); }
   long              TakeNewLinks(void)       { const long n = m_newLink; m_newLink = 0; return(n); }
   long              DataAlerts(void)   const { return(m_dataAlerts); }
   long              SourceResets(void) const { return(m_sourceResets); }
   datetime          StartTime(void)    const { return(m_start); }
   CMitigationEngine *Mitigation(void) { return(GetPointer(m_mit)); }
   CEngulfingEngine  *Engulfing(void)  { return(GetPointer(m_eng)); }
   void              SetListener(CConfirmationBarListener *listener) { m_listener = listener; }
  };

//+------------------------------------------------------------------+
CConfirmationFeed::CConfirmationFeed(void)
   : m_symbol(""), m_digits(0), m_point(0.0), m_initialized(false), m_srcCount(0), m_sourceResets(0), m_started(false),
     m_start(0), m_minFvg(0), m_m1Pos(0), m_m1Last(0), m_m1LastClose(0), m_m5Pos(0), m_m5Last(0), m_m5LastClose(0), m_dataAlerts(0), m_newMit(0),
     m_newInv(0), m_newEng(0), m_newLink(0), m_listener(NULL), m_export(false), m_prefix(""), m_fhM1(INVALID_HANDLE),
     m_fhM5(INVALID_HANDLE), m_fhMit(INVALID_HANDLE), m_fhInv(INVALID_HANDLE), m_fhEng(INVALID_HANDLE),
     m_fhLink(INVALID_HANDLE), m_expMit(0), m_expInv(0), m_expEng(0), m_expLink(0)
  {
   for(int i = 0; i < CF_TF_COUNT; i++)
     {
      m_chochSrc[i] = NULL;
      m_fvgSrc[i]   = NULL;
     }
  }

bool CConfirmationFeed::Init(const string symbol, const int digits, const bool exportCsv, const string exportTag)
  {
   m_initialized = false;
   //--- v0.13.0: un segundo Init (cambio de inputs, cuenta o símbolo) parte del mismo estado que el primero
   CloseExport();
   m_srcCount = 0;
   m_sourceResets = m_dataAlerts = 0;
   m_started = false;
   m_start = m_minFvg = 0;
   ArrayFree(m_m1);
   ArrayFree(m_m1Close);
   ArrayFree(m_m5);
   ArrayFree(m_m5Close);
   ArrayFree(m_m5Prime);
   m_m1Pos = m_m5Pos = 0;
   m_m1Last = m_m1LastClose = m_m5Last = m_m5LastClose = 0;
   m_newMit = m_newInv = m_newEng = m_newLink = 0;
   m_expMit = m_expInv = m_expEng = m_expLink = 0;
   m_symbol = symbol;
   m_digits = digits;
   m_point  = SymbolInfoDouble(symbol, SYMBOL_POINT);
   if(!m_mit.Init(digits, m_point) || !m_eng.Init(digits, m_point))
      return(false);
   m_export = exportCsv;
   m_prefix = StringFormat("SmartMoneyEA\\%s_%s", exportTag, symbol);
   m_initialized = true;
   OpenExport();
   return(true);
  }

bool CConfirmationFeed::AddSource(CChochFeed *choch, CFvgFeed *fvg)
  {
   if(m_srcCount >= CF_TF_COUNT || choch == NULL || fvg == NULL || CfTfRank(fvg.Engine().Timeframe()) < 0)
      return(false);
   const int i = m_srcCount++;
   m_chochSrc[i]     = choch;
   m_fvgSrc[i]       = fvg;
   m_srcTf[i]        = fvg.Engine().Timeframe();
   m_seenChoch[i]    = 0;
   m_seenFvg[i]      = 0;
   m_lastChochBar[i] = 0;
   m_lastFvgBar[i]   = 0;
   return(true);
  }

//--- FVG y CHOCH nuevos de cada timeframe, y fin del calentamiento
void CConfirmationFeed::Poll(void)
  {
   for(int i = 0; i < m_srcCount; i++)
     {
      CChochEngine *ce = m_chochSrc[i].Engine();
      const long tc = ce.TotalEvents();
      if(tc < m_seenChoch[i])
        {
         m_sourceResets++;
         m_seenChoch[i] = 0;
        }
      for(long q = m_seenChoch[i]; q < tc; q++)
        {
         ChochEvent ev;
         if(ce.GetEvent((int)(tc - 1 - q), ev) && ev.barTime > m_lastChochBar[i])
           {
            m_eng.AddChoch(ev);
            m_lastChochBar[i] = ev.barTime;
           }
        }
      m_seenChoch[i] = tc;

      CFvgEngine *fe = m_fvgSrc[i].Engine();
      const long tf = fe.TotalEvents();
      if(tf < m_seenFvg[i])
        {
         m_sourceResets++;
         m_seenFvg[i] = 0;
        }
      for(long q = m_seenFvg[i]; q < tf; q++)
        {
         FvgEvent ev;
         if(fe.GetEvent((int)(tf - 1 - q), ev) && ev.bar3Time > m_lastFvgBar[i])
           {
            m_mit.AddFvg(ev);
            m_eng.AddFvgTime(ev.timeframe, ev.confirmedAt);
            m_lastFvgBar[i] = ev.bar3Time;
            if(m_minFvg == 0 || ev.confirmedAt < m_minFvg)
               m_minFvg = ev.confirmedAt;
           }
        }
      m_seenFvg[i] = tf;

      m_mit.SetWarmupEnd(m_srcTf[i], ce.WarmupEndTime());
      m_eng.SetWarmupEnd(m_srcTf[i], ce.WarmupEndTime());
     }
  }

//--- Instante hasta el que todos los timeframes han entregado sus eventos
datetime CConfirmationFeed::Gate(void)
  {
   datetime g = D'3000.01.01';
   for(int i = 0; i < m_srcCount; i++)
     {
      const datetime last = m_fvgSrc[i].Engine().LastCloseTime();
      const datetime cur  = iTime(m_symbol, m_srcTf[i], 0);
      const bool upToDate = (last > 0 && cur > 0 && last >= cur);
      if(!upToDate && last < g)
         g = last;
     }
   return(g);
  }

//--- Lee las velas M1 cerradas posteriores a la última leída (o desde el inicio)
bool CConfirmationFeed::RefillM1(void)
  {
   const datetime cur = iTime(m_symbol, PERIOD_M1, 0);
   if(cur <= 0 || (m_m1Last > 0 && cur <= m_m1LastClose))   // ninguna vela cerrada nueva
      return(false);
   const datetime from = (m_m1Last == 0) ? m_start : m_m1Last + 1;
   if(cur - 1 < from)
      return(false);
   MqlRates r[];
   const int n = CopyRates(m_symbol, PERIOD_M1, from, cur - 1, r);
   if(n < 0)
     {
      m_dataAlerts++;
      return(false);
     }
   if(n == 0)
      return(false);
   ArrayResize(m_m1, n);
   ArrayResize(m_m1Close, n);
   for(int i = 0; i < n; i++)
     {
      m_m1[i]      = r[i];
      m_m1Close[i] = (i + 1 < n) ? r[i + 1].time : cur;
     }
   m_m1Pos       = 0;
   m_m1Last      = r[n - 1].time;
   m_m1LastClose = cur;
   return(true);
  }

bool CConfirmationFeed::RefillM5(void)
  {
   const datetime cur = iTime(m_symbol, PERIOD_M5, 0);
   if(cur <= 0 || (m_m5Last > 0 && cur <= m_m5LastClose))
      return(false);
   const bool first = (m_m5Last == 0);
   const datetime from = first ? m_start - CF_M5_PRIME_LOOKBACK : m_m5Last + 1;
   if(cur - 1 < from)
      return(false);
   MqlRates r[];
   const int n = CopyRates(m_symbol, PERIOD_M5, from, cur - 1, r);
   if(n < 0)
     {
      m_dataAlerts++;
      return(false);
     }
   if(n == 0)
      return(false);
   //--- Al empezar: la vela de cebado es la última con cierre <= inicio; se descartan las anteriores
   int skip = 0;
   if(first)
     {
      int firstReal = n;
      for(int i = 0; i < n; i++)
        {
         const datetime c = (i + 1 < n) ? r[i + 1].time : cur;
         if(c > m_start)
           {
            firstReal = i;
            break;
           }
        }
      skip = MathMax(0, firstReal - 1);
     }
   const int m = n - skip;
   ArrayResize(m_m5, m);
   ArrayResize(m_m5Close, m);
   ArrayResize(m_m5Prime, m);
   for(int i = 0; i < m; i++)
     {
      m_m5[i]      = r[skip + i];
      m_m5Close[i] = (skip + i + 1 < n) ? r[skip + i + 1].time : cur;
      m_m5Prime[i] = first && (m_m5Close[i] <= m_start);
     }
   m_m5Pos       = 0;
   m_m5Last      = r[n - 1].time;
   m_m5LastClose = cur;
   return(true);
  }

//+------------------------------------------------------------------+
void CConfirmationFeed::Process(void)
  {
   if(!m_initialized)
      return;
   Poll();
   datetime gate = Gate();
   if(m_listener != NULL)
      gate = MathMin(gate, m_listener.CfGateLimit());
   if(!m_started)
     {
      if(m_minFvg == 0 || gate < m_minFvg)
         return;
      m_started = true;
      m_start   = m_minFvg;
     }
   const datetime NONE = D'3000.01.01';
   while(true)
     {
      if(m_m1Pos >= ArraySize(m_m1))
         RefillM1();
      if(m_m5Pos >= ArraySize(m_m5))
         RefillM5();
      const datetime c1 = (m_m1Pos < ArraySize(m_m1)) ? m_m1Close[m_m1Pos] : NONE;
      const datetime c5 = (m_m5Pos < ArraySize(m_m5)) ? m_m5Close[m_m5Pos] : NONE;
      const datetime next = MathMin(c1, c5);
      if(next == NONE || next > gate)
         break;
      if(c1 <= c5)                                  // mismo instante: M1 (Mitigation) antes que M5 (Engulfing)
        {
         const MqlRates b = m_m1[m_m1Pos];
         if(m_mit.OnM1Bar(b.time, c1, b.open, b.high, b.low, b.close) < 0)
            m_dataAlerts++;
         if(m_fhM1 != INVALID_HANDLE)
            FileWriteString(m_fhM1, StringFormat("%I64d,%I64d,%s,%s,%s,%s\n", (long)b.time, (long)c1, Px(b.open),
                                                 Px(b.high), Px(b.low), Px(b.close)));
         m_m1Pos++;
         if(m_listener != NULL)
            m_listener.OnCfM1Bar(b, c1);
        }
      else
        {
         const MqlRates b = m_m5[m_m5Pos];
         const bool prime = m_m5Prime[m_m5Pos];
         if(m_eng.OnM5Bar(b.time, c5, b.open, b.high, b.low, b.close, prime, GetPointer(m_mit)) < 0)
            m_dataAlerts++;
         if(m_fhM5 != INVALID_HANDLE)
            FileWriteString(m_fhM5, StringFormat("%I64d,%I64d,%s,%s,%s,%s,%d\n", (long)b.time, (long)c5, Px(b.open),
                                                 Px(b.high), Px(b.low), Px(b.close), prime ? 1 : 0));
         m_m5Pos++;
         if(m_listener != NULL && !prime)
            m_listener.OnCfM5Bar(b, c5);
        }
      ExportNew();
     }
  }

//+------------------------------------------------------------------+
//| Exportación CSV                                                  |
//+------------------------------------------------------------------+
void CConfirmationFeed::OpenExport(void)
  {
   if(!m_export)
      return;
   const int flags = FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON;
   m_fhM1   = FileOpen(m_prefix + "_cf_m1_bars.csv", flags);
   m_fhM5   = FileOpen(m_prefix + "_cf_m5_bars.csv", flags);
   m_fhMit  = FileOpen(m_prefix + "_mitigations.csv", flags);
   m_fhInv  = FileOpen(m_prefix + "_invalidations.csv", flags);
   m_fhEng  = FileOpen(m_prefix + "_engulfings.csv", flags);
   m_fhLink = FileOpen(m_prefix + "_engulf_links.csv", flags);
   if(m_fhM1 == INVALID_HANDLE || m_fhM5 == INVALID_HANDLE || m_fhMit == INVALID_HANDLE || m_fhInv == INVALID_HANDLE ||
      m_fhEng == INVALID_HANDLE || m_fhLink == INVALID_HANDLE)
     {
      PrintFormat("CConfirmationFeed - no se pudo abrir la exportación %s (err %d)", m_prefix, GetLastError());
      CloseExport();
      m_export = false;
      return;
     }
   FileWriteString(m_fhM1, "time,close_time,open,high,low,close\n");
   FileWriteString(m_fhM5, "time,close_time,open,high,low,close,primed\n");
   FileWriteString(m_fhMit, "id,fvg_timeframe,fvg_direction,fvg_bar3_time,fvg_confirmed_at,fvg_top_points,fvg_bottom_points,"
                   "fvg_displacement,fvg_choch_linked,fvg_ordinal,bar_time,confirmed_at,open,high,low,close,penetration_points,"
                   "penetration_pct,reached_midpoint,reached_far_edge,closed_inside,invalidated_same_bar,age_seconds,"
                   "age_m1_bars,age_tf_periods,in_warmup\n");
   FileWriteString(m_fhInv, "mitigation_id,fvg_timeframe,fvg_direction,fvg_bar3_time,fvg_confirmed_at,mitigation_confirmed_at,"
                   "bar_time,confirmed_at,close,same_bar_as_mitigation,age_seconds,in_warmup\n");
   FileWriteString(m_fhEng, "direction,prev_bar_time,bar_time,confirmed_at,prev_open,prev_close,open,close,in_warmup\n");
   FileWriteString(m_fhLink, "engulfing_bar_time,engulfing_confirmed_at,direction,mitigation_id,fvg_timeframe,fvg_bar3_time,"
                   "fvg_confirmed_at,mitigation_confirmed_at,ordinal,m5_bars_since_mitigation,mitigation_inside_a,"
                   "opposite_choch_since,new_fvg_since,touches_zone,in_warmup\n");
  }

void CConfirmationFeed::CloseExport(void)
  {
   int h[6];
   h[0] = m_fhM1; h[1] = m_fhM5; h[2] = m_fhMit; h[3] = m_fhInv; h[4] = m_fhEng; h[5] = m_fhLink;
   for(int i = 0; i < 6; i++)
      if(h[i] != INVALID_HANDLE)
         FileClose(h[i]);
   m_fhM1 = m_fhM5 = m_fhMit = m_fhInv = m_fhEng = m_fhLink = INVALID_HANDLE;
  }

void CConfirmationFeed::ExportNew(void)
  {
   const int nm = m_mit.MitigationCount(), ni = m_mit.InvalidationCount();
   const int ne = m_eng.EngulfingCount(), nl = m_eng.LinkCount();
   m_newMit  += nm - m_expMit;
   m_newInv  += ni - m_expInv;
   m_newEng  += ne - m_expEng;
   m_newLink += nl - m_expLink;
   for(; m_expMit < nm; m_expMit++)
     {
      MitigationEvent e;
      if(m_fhMit == INVALID_HANDLE || !m_mit.GetMitigation(m_expMit, e))
         continue;
      FileWriteString(m_fhMit, StringFormat("%I64d,%s,%d,%I64d,%I64d,%I64d,%I64d,%d,%d,%d,%I64d,%I64d,%s,%s,%s,%s,%I64d,%.17g,"
                                            "%d,%d,%d,%d,%I64d,%I64d,%I64d,%d\n",
                                            e.id, EnumToString(e.fvgTimeframe), e.fvgDirection, (long)e.fvgBar3Time,
                                            (long)e.fvgConfirmedAt, e.fvgTopPoints, e.fvgBottomPoints, e.fvgDisplacement ? 1 : 0,
                                            e.fvgChochLinked ? 1 : 0, e.fvgOrdinal, (long)e.barTime, (long)e.confirmedAt,
                                            Px(e.open), Px(e.high), Px(e.low), Px(e.close), e.penetrationPoints,
                                            e.penetrationPct, e.reachedMidpoint ? 1 : 0, e.reachedFarEdge ? 1 : 0,
                                            e.closedInside ? 1 : 0, e.invalidatedSameBar ? 1 : 0, e.ageSeconds, e.ageM1Bars,
                                            e.ageTfPeriods, e.inWarmup ? 1 : 0));
     }
   for(; m_expInv < ni; m_expInv++)
     {
      InvalidationEvent v;
      if(m_fhInv == INVALID_HANDLE || !m_mit.GetInvalidation(m_expInv, v))
         continue;
      FileWriteString(m_fhInv, StringFormat("%I64d,%s,%d,%I64d,%I64d,%I64d,%I64d,%I64d,%s,%d,%I64d,%d\n", v.mitigationId,
                                            EnumToString(v.fvgTimeframe), v.fvgDirection, (long)v.fvgBar3Time,
                                            (long)v.fvgConfirmedAt, (long)v.mitigationConfirmedAt, (long)v.barTime,
                                            (long)v.confirmedAt, Px(v.close), v.sameBarAsMitigation ? 1 : 0, v.ageSeconds,
                                            v.inWarmup ? 1 : 0));
     }
   for(; m_expEng < ne; m_expEng++)
     {
      EngulfingEvent g;
      if(m_fhEng == INVALID_HANDLE || !m_eng.GetEngulfing(m_expEng, g))
         continue;
      FileWriteString(m_fhEng, StringFormat("%d,%I64d,%I64d,%I64d,%s,%s,%s,%s,%d\n", g.direction, (long)g.prevBarTime,
                                            (long)g.barTime, (long)g.confirmedAt, Px(g.prevOpen), Px(g.prevClose),
                                            Px(g.open), Px(g.close), g.inWarmup ? 1 : 0));
     }
   for(; m_expLink < nl; m_expLink++)
     {
      EngulfingLink k;
      if(m_fhLink == INVALID_HANDLE || !m_eng.GetLink(m_expLink, k))
         continue;
      FileWriteString(m_fhLink, StringFormat("%I64d,%I64d,%d,%I64d,%s,%I64d,%I64d,%I64d,%d,%d,%d,%d,%d,%d,%d\n",
                                             (long)k.engulfingBarTime, (long)k.engulfingConfirmedAt, k.direction,
                                             k.mitigationId, EnumToString(k.fvgTimeframe), (long)k.fvgBar3Time,
                                             (long)k.fvgConfirmedAt, (long)k.mitigationConfirmedAt, k.ordinal,
                                             k.m5BarsSinceMitigation, k.mitigationInsideA ? 1 : 0,
                                             k.oppositeChochSince ? 1 : 0, k.newFvgSince ? 1 : 0, k.touchesZone ? 1 : 0,
                                             k.inWarmup ? 1 : 0));
     }
  }

//+------------------------------------------------------------------+
void CConfirmationFeed::Finish(void)
  {
   Process();
   if(!m_export)
      return;
   CloseExport();
   const int h = FileOpen(m_prefix + "_cf_meta.csv", FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h == INVALID_HANDLE)
      return;
   FileWriteString(h, "key,value\n");
   FileWriteString(h, StringFormat("symbol,%s\ndigits,%d\npoint,%.17g\nstart,%I64d\nm1_bars,%I64d\nm5_bars,%I64d\n"
                                   "m5_primed,%I64d\nfvgs_registered,%I64d\nmitigations,%d\ninvalidations,%d\nengulfings,%d\n"
                                   "links,%d\nanomalies,%I64d\ndata_alerts,%I64d\nsource_resets,%I64d\n",
                                   m_symbol, m_digits, m_point, (long)m_start, m_mit.BarsProcessed(), m_eng.BarsProcessed(),
                                   m_eng.PrimedBars(), m_mit.FvgsRegistered(), m_mit.MitigationCount(),
                                   m_mit.InvalidationCount(), m_eng.EngulfingCount(), m_eng.LinkCount(),
                                   m_mit.Anomalies() + m_eng.Anomalies(), m_dataAlerts, m_sourceResets));
   FileClose(h);
  }

#endif // SMARTMONEYEA_CONFIRMATIONFEED_MQH
//+------------------------------------------------------------------+
