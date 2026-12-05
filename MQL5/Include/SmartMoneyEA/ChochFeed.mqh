//+------------------------------------------------------------------+
//|                                                    ChochFeed.mqh |
//|                                               SmartMoneyEA v0.6.0 |
//|                                                                  |
//|  Conecta la estructura (§2) con el motor de CHOCH (§5) para UN    |
//|  símbolo y timeframe. No contiene reglas: datos y orden.          |
//|                                                                  |
//|  - Se registra como oyente del CStructureFeed del MISMO           |
//|    timeframe (C2): recibe cada vela cerrada, en orden, con los    |
//|    eventos de estructura de ese cierre. Escaneo inicial y tiempo  |
//|    real siguen el mismo camino que la estructura.                 |
//|  - Lee los eventos del cierre en el momento en que se emiten, así |
//|    que el recorte del buffer de eventos de la §2                  |
//|    (InpMaxStoredSwings) no limita el historial de CHOCH. Si un    |
//|    cierre emitiera más eventos de los que caben, se cuenta una    |
//|    alerta de capacidad (debe ser 0).                              |
//|  - Exportación opcional a CSV (carpeta común de MT5): velas OHLC, |
//|    eventos de estructura, CHOCH y resumen, para que Python        |
//|    valide la §2 y la §5 de forma independiente.                   |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_CHOCHFEED_MQH
#define SMARTMONEYEA_CHOCHFEED_MQH

#include "StructureFeed.mqh"
#include "ChochEngine.mqh"

#define CHOCH_EXPORT_FOLDER "SmartMoneyEA"

//+------------------------------------------------------------------+
//| Oyente opcional (v0.6.0, Displacement): recibe cada vela cerrada |
//| justo después de que la §2 y el CHOCH (§5) la procesen, con los  |
//| CHOCH de ese cierre. No altera nada del CHOCH.                   |
//+------------------------------------------------------------------+
class CChochBarListener
  {
public:
   //--- 'newChochs' = CHOCH emitidos en este cierre (los más recientes del motor).
   //    Devolver false fuerza la reconstrucción completa de la estructura.
   virtual bool      OnChochBar(const datetime barTime, const datetime closeTime, const double close,
                                CChochEngine *engine, const int newChochs) { return(true); }
   //--- La estructura se reinicia y volverá a entregar las velas desde el inicio
   virtual void      OnChochReset(void) {}
  };

class CChochFeed : public CStructureBarListener
  {
private:
   CStructureFeed   *m_feed;
   CChochEngine      m_engine;
   string            m_symbol;
   ENUM_TIMEFRAMES   m_timeframe;
   int               m_strength;
   int               m_digits;
   bool              m_initialized;
   long              m_unlogged;          // CHOCH nuevos aún no recogidos por TakeNewEvents
   long              m_capacityAlerts;    // cierres con más eventos de los que guarda el motor de la §2
   long              m_warmupMismatches;  // fin de calentamiento distinto del de la §2.5 (debe ser 0)

   bool              m_export;
   string            m_exportPrefix;
   int               m_fhBars;
   int               m_fhStruct;
   int               m_fhChoch;
   datetime          m_firstFedBar;       // primera vela entregada por la estructura (0 = ninguna)
   long              m_exportAlerts;      // velas que no se pudieron leer para exportar
   CChochBarListener *m_listener;

   void              OpenExport(void);
   void              CloseExport(void);
   void              ExportBar(const datetime barTime, const datetime closeTime, const double close);
   void              ExportPrefixBars(const datetime barTime);
   void              ExportStructureEvents(const StructureEvent &events[], const int n);
   void              ExportChochs(const int count);

public:
                     CChochFeed(void);
                    ~CChochFeed(void) { CloseExport(); }

   //--- 'feed' debe estar ya inicializado. Hay que llamarlo antes del primer feed.Update().
   bool              Init(CStructureFeed *feed, const int digits, const bool exportCsv, const string exportTag);

   virtual bool      OnStructureBar(const datetime barTime, const datetime closeTime, const double close,
                                    CStructureEngine *engine, const int newEvents);
   virtual void      OnStructureReset(void);

   //--- CHOCH nuevos desde la última llamada (para el diario)
   int               TakeNewEvents(void) { const int n = (int)m_unlogged; m_unlogged = 0; return(n); }

   //--- Cierra la exportación y escribe el resumen para Python
   void              Finish(void);

   long              CapacityAlerts(void)   const { return(m_capacityAlerts); }
   long              WarmupMismatches(void) const { return(m_warmupMismatches); }
   long              ExportAlerts(void)     const { return(m_exportAlerts); }
   void              SetListener(CChochBarListener *listener) { m_listener = listener; }
   string            Symbol(void)           const { return(m_symbol); }
   ENUM_TIMEFRAMES   Timeframe(void)        const { return(m_timeframe); }
   int               PriceDigits(void)      const { return(m_digits); }
   bool              Exporting(void)        const { return(m_export); }
   string            ExportPrefix(void)     const { return(m_exportPrefix); }
   CChochEngine     *Engine(void) { return(GetPointer(m_engine)); }
  };

//+------------------------------------------------------------------+
CChochFeed::CChochFeed(void)
   : m_feed(NULL), m_symbol(""), m_timeframe(PERIOD_CURRENT), m_strength(0), m_digits(0),
     m_initialized(false), m_unlogged(0), m_capacityAlerts(0), m_warmupMismatches(0), m_export(false),
     m_exportPrefix(""), m_fhBars(INVALID_HANDLE), m_fhStruct(INVALID_HANDLE), m_fhChoch(INVALID_HANDLE),
     m_firstFedBar(0), m_exportAlerts(0), m_listener(NULL)
  {
  }

//+------------------------------------------------------------------+
bool CChochFeed::Init(CStructureFeed *feed, const int digits, const bool exportCsv, const string exportTag)
  {
   m_initialized = false;
   if(feed == NULL)
      return(false);
   CMarketStructure *swings = feed.Swings();
   if(CheckPointer(swings) == POINTER_INVALID)
     {
      Print("CChochFeed::Init - CStructureFeed sin inicializar");
      return(false);
     }
   m_feed      = feed;
   m_symbol    = swings.Symbol();
   m_timeframe = swings.Timeframe();
   m_strength  = swings.Strength();
   m_digits    = digits;
   if(!m_engine.Init(m_timeframe))                       // C2: mismo timeframe que su estructura
      return(false);
   m_unlogged         = 0;
   m_capacityAlerts   = 0;
   m_warmupMismatches = 0;
   m_firstFedBar      = 0;
   m_exportAlerts     = 0;
   m_export       = exportCsv;
   m_exportPrefix = StringFormat("%s\\%s_%s_%s", CHOCH_EXPORT_FOLDER, exportTag, m_symbol,
                                 StringSubstr(EnumToString(m_timeframe), 7));
   feed.SetListener(GetPointer(this));
   m_initialized = true;
   OpenExport();
   return(true);
  }

//+------------------------------------------------------------------+
bool CChochFeed::OnStructureBar(const datetime barTime, const datetime closeTime, const double close,
                                CStructureEngine *engine, const int newEvents)
  {
   if(!m_initialized)
      return(true);

   //--- Eventos de estructura de este cierre, en el orden en que se emitieron
   int n = MathMax(0, newEvents);
   if(n > engine.EventCount())
     {
      m_capacityAlerts++;
      PrintFormat("CChochFeed [%s] - ALERTA de capacidad: %d eventos en un cierre y el motor de la §2 guarda %d",
                  EnumToString(m_timeframe), n, engine.EventCount());
      n = engine.EventCount();
     }
   StructureEvent events[];
   ArrayResize(events, n);
   for(int i = 0; i < n; i++)
      engine.GetEvent(n - 1 - i, events[i]);

   if(m_export)
     {
      if(m_firstFedBar == 0)
        {
         m_firstFedBar = barTime;
         ExportPrefixBars(barTime);
        }
      ExportBar(barTime, closeTime, close);
      ExportStructureEvents(events, n);
     }

   const int r = m_engine.OnStructureBar(barTime, closeTime, events, n);
   if(r < 0)
      return(false);
   if(r > 0)
     {
      ExportChochs(r);
      m_unlogged += r;
     }

   //--- El fin del calentamiento visto por el CHOCH debe ser el de la §2.5
   if(m_engine.WarmupEndTime() != engine.WarmupConfirmedAt())
     {
      m_warmupMismatches++;
      PrintFormat("CChochFeed [%s] - calentamiento distinto del de la §2.5 (%s vs %s)", EnumToString(m_timeframe),
                  TimeToString(m_engine.WarmupEndTime()), TimeToString(engine.WarmupConfirmedAt()));
     }
   if(m_listener != NULL && !m_listener.OnChochBar(barTime, closeTime, close, GetPointer(m_engine), r))
      return(false);
   return(true);
  }

void CChochFeed::OnStructureReset(void)
  {
   m_engine.Reset();
   m_unlogged    = 0;
   m_firstFedBar = 0;
   if(m_export)
     {
      CloseExport();
      OpenExport();       // la reconstrucción se exporta desde cero
     }
   if(m_listener != NULL)
      m_listener.OnChochReset();
  }

//+------------------------------------------------------------------+
//| Exportación CSV (carpeta común: Terminal\Common\Files\SmartMoneyEA) |
//+------------------------------------------------------------------+
void CChochFeed::OpenExport(void)
  {
   if(!m_export)
      return;
   const int flags = FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON;
   m_fhBars   = FileOpen(m_exportPrefix + "_struct_bars.csv", flags);
   m_fhStruct = FileOpen(m_exportPrefix + "_structure_events.csv", flags);
   m_fhChoch  = FileOpen(m_exportPrefix + "_chochs.csv", flags);
   if(m_fhBars == INVALID_HANDLE || m_fhStruct == INVALID_HANDLE || m_fhChoch == INVALID_HANDLE)
     {
      PrintFormat("CChochFeed [%s] - no se pudo abrir la exportación %s (err %d)",
                  EnumToString(m_timeframe), m_exportPrefix, GetLastError());
      CloseExport();
      m_export = false;
      return;
     }
   //--- fed = 1: vela entregada al motor de la §2. fed = 0: vela anterior, solo para detectar swings (§1)
   FileWriteString(m_fhBars, "time,close_time,open,high,low,close,fed\n");
   FileWriteString(m_fhStruct, "type,direction,bar_time,confirmed_at,level,level_time,level_label,"
                   "replaced_level,replaced_time,replaced_label,trend_after\n");
   FileWriteString(m_fhChoch, "direction,bar_time,confirmed_at,level,broken_swing_time,broken_swing_label,in_warmup\n");
  }

void CChochFeed::CloseExport(void)
  {
   if(m_fhBars != INVALID_HANDLE)
      FileClose(m_fhBars);
   if(m_fhStruct != INVALID_HANDLE)
      FileClose(m_fhStruct);
   if(m_fhChoch != INVALID_HANDLE)
      FileClose(m_fhChoch);
   m_fhBars   = INVALID_HANDLE;
   m_fhStruct = INVALID_HANDLE;
   m_fhChoch  = INVALID_HANDLE;
  }

//--- Las 2N+2 velas anteriores a la primera entregada: bastan para que Python detecte el swing más
//    antiguo de la estructura (su vela y sus N vecinas izquierdas quedan antes de la vela entregada).
void CChochFeed::ExportPrefixBars(const datetime barTime)
  {
   if(m_fhBars == INVALID_HANDLE)
      return;
   const int shift = iBarShift(m_symbol, m_timeframe, barTime, true);
   const int count = 2 * m_strength + 2;
   MqlRates rates[];
   if(shift < 0 || CopyRates(m_symbol, m_timeframe, shift + 1, count, rates) != count)
     {
      m_exportAlerts++;
      return;
     }
   for(int i = 0; i < count; i++)            // no as-series: [0] = la más antigua
     {
      const datetime closeTime = (i + 1 < count) ? rates[i + 1].time : barTime;
      FileWriteString(m_fhBars, StringFormat("%I64d,%I64d,%s,%s,%s,%s,0\n", (long)rates[i].time, (long)closeTime,
                                             DoubleToString(rates[i].open, m_digits), DoubleToString(rates[i].high, m_digits),
                                             DoubleToString(rates[i].low, m_digits), DoubleToString(rates[i].close, m_digits)));
     }
  }

void CChochFeed::ExportBar(const datetime barTime, const datetime closeTime, const double close)
  {
   if(m_fhBars == INVALID_HANDLE)
      return;
   MqlRates rates[];
   const int shift = iBarShift(m_symbol, m_timeframe, barTime, true);
   if(shift < 0 || CopyRates(m_symbol, m_timeframe, shift, 1, rates) != 1 || rates[0].time != barTime ||
      rates[0].close != close)
     {
      m_exportAlerts++;
      return;
     }
   FileWriteString(m_fhBars, StringFormat("%I64d,%I64d,%s,%s,%s,%s,1\n", (long)barTime, (long)closeTime,
                                          DoubleToString(rates[0].open, m_digits), DoubleToString(rates[0].high, m_digits),
                                          DoubleToString(rates[0].low, m_digits), DoubleToString(close, m_digits)));
  }

void CChochFeed::ExportStructureEvents(const StructureEvent &events[], const int n)
  {
   if(m_fhStruct == INVALID_HANDLE)
      return;
   for(int i = 0; i < n; i++)
     {
      string type;
      switch(events[i].type)
        {
         case STRUCT_EVENT_BOS:      type = "BOS";      break;
         case STRUCT_EVENT_CONTRARY: type = "CONTRARY"; break;
         case STRUCT_EVENT_INITIAL:  type = "INITIAL";  break;
         default:                    type = "REPLACE";  break;
        }
      FileWriteString(m_fhStruct,
                      StringFormat("%s,%d,%I64d,%I64d,%s,%I64d,%s,%s,%I64d,%s,%s\n", type, events[i].direction,
                                   (long)events[i].barTime, (long)events[i].confirmedAt,
                                   DoubleToString(events[i].level, m_digits), (long)events[i].levelTime,
                                   StructureLabelToString(events[i].levelLabel),
                                   DoubleToString(events[i].replacedLevel, m_digits), (long)events[i].replacedTime,
                                   StructureLabelToString(events[i].replacedLabel),
                                   StructureTrendToString(events[i].trendAfter)));
     }
  }

void CChochFeed::ExportChochs(const int count)
  {
   if(!m_export || m_fhChoch == INVALID_HANDLE)
      return;
   for(int k = MathMin(count, m_engine.EventCount()) - 1; k >= 0; k--)
     {
      ChochEvent e;
      if(!m_engine.GetEvent(k, e))
         continue;
      FileWriteString(m_fhChoch, StringFormat("%d,%I64d,%I64d,%s,%I64d,%s,%d\n", e.direction, (long)e.barTime,
                                              (long)e.confirmedAt, DoubleToString(e.level, m_digits),
                                              (long)e.brokenSwingTime, StructureLabelToString(e.brokenSwingLabel),
                                              e.inWarmup ? 1 : 0));
     }
  }

//+------------------------------------------------------------------+
void CChochFeed::Finish(void)
  {
   if(!m_export)
      return;
   CloseExport();
   const int h = FileOpen(m_exportPrefix + "_choch_meta.csv", FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h == INVALID_HANDLE)
      return;
   CStructureEngine *se = m_feed.Engine();
   FileWriteString(h, "key,value\n");
   FileWriteString(h, StringFormat("symbol,%s\ntimeframe,%s\nstrength,%d\ndigits,%d\nfirst_fed_bar,%I64d\n",
                                   m_symbol, EnumToString(m_timeframe), m_strength, m_digits, (long)m_firstFedBar));
   FileWriteString(h, StringFormat("bars,%I64d\nstructure_events,%I64d\ninitial,%I64d\ncontrary,%I64d\nbos,%I64d\nreplace,%I64d\n",
                                   m_engine.BarsProcessed(), se.TotalEvents(), m_engine.InitialReceived(),
                                   m_engine.ContraryReceived(), m_engine.BosReceived(), m_engine.ReplaceReceived()));
   FileWriteString(h, StringFormat("chochs,%I64d\nwarmup_end,%I64d\nanomalies,%I64d\ncapacity_alerts,%I64d\n"
                                   "warmup_mismatches,%I64d\nexport_alerts,%I64d\n",
                                   m_engine.TotalEvents(), (long)m_engine.WarmupEndTime(), m_engine.Anomalies(),
                                   m_capacityAlerts, m_warmupMismatches, m_exportAlerts));
   FileClose(h);
  }

#endif // SMARTMONEYEA_CHOCHFEED_MQH
//+------------------------------------------------------------------+
