//+------------------------------------------------------------------+
//|                                                    EntryFeed.mqh |
//|                                               SmartMoneyEA v0.11.0|
//|                                                                  |
//|  Conecta las fases §1–§9 con Entry (§10–§14) para UN símbolo:     |
//|  - recoge Sweeps (H1/M30/M15), CHOCH M1, FVG M1 y CHOCH H4/H1;    |
//|  - se cuelga del flujo M1/M5 de CConfirmationFeed (mismo orden y   |
//|    misma compuerta anti-lookahead, ampliada con los Sweeps);       |
//|  - alimenta CSetupEngine en el orden fijo de cada instante;        |
//|  - ejecuta los disparos (SL, TP, lote) y gestiona la posición;     |
//|  - registra y exporta setups, señales y operaciones.               |
//|  Las reglas están en CSetupEngine (§10, §11) y EntryRisk (§12,    |
//|  §13); aquí solo hay datos, orden, ejecución y registro (§14).     |
//|  v0.10.0 (Research, solo observación): funnel por setup,          |
//|  candidatos, operaciones virtuales en los dos modos de TP, precio  |
//|  de mercado y ATR en cada señal, velas M1 con spread y metadatos.  |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_ENTRYFEED_MQH
#define SMARTMONEYEA_ENTRYFEED_MQH

#include <Trade\Trade.mqh>
#include "ConfirmationFeed.mqh"
#include "SweepFeed.mqh"
#include "DisplacementFeed.mqh"
#include "SetupEngine.mqh"
#include "EntryRisk.mqh"
#include "RiskSizing.mqh"
#include "ExecConfig.mqh"

#define ENTRY_SWEEP_TF 3

struct EntryConfig
  {
   bool              trading;
   ENUM_HTF_MODE     htfMode;
   long              bufferPoints;
   long              maxSlPoints;
   ENUM_TP_MODE      tpMode;
   double            rr;
   double            liqMinRR;
   double            riskPercent;
   int               deviationPoints;
   int               maxDelaySeconds;
   long              magic;
   bool              log;
   //--- v0.11.0 (§13.3): modo de lote; LOT_RISK_PERCENT = comportamiento de v0.10.0
   ENUM_LOT_MODE     lotMode;
   double            fixedLot;
   double            maxRiskPercent;
  };

struct SignalRow
  {
   EntrySignal       sig;
   ENUM_EXEC_STATUS  exec;
   datetime          processedAt;
   long              nextLiqPoints;     // dato: siguiente liquidez respecto al precio de señal (0 = ninguna)
   ENUM_TIMEFRAMES   nextLiqTf;
   int               nextLiqUnit;
   bool              quoted;            // se leyó el precio de mercado
   EntryQuote        quote;
   EntryPlan         plan;
   ENUM_TIMEFRAMES   tpLiqTf;
   int               tpLiqUnit;
   double            balance;
   double            riskMoney;
   double            lossPerLot;
   double            lots;
   bool              capped;
   ulong             ticket;
   //--- v0.11.0: riesgo real y margen (registro y panel)
   double            riskRealMoney;
   double            riskRealPct;
   double            minLotRiskMoney;
   double            marginRequired;
   double            marginFree;
  };

//--- v0.11.0: estado de solo lectura para el panel (§14.6). No contiene reglas.
struct EntryStatus
  {
   bool              trading;            // InpEnableTrading
   bool              paused;
   ENUM_LOT_MODE     lotMode;
   double            riskPercent;
   double            fixedLot;
   double            maxRiskPercent;
   double            balance;
   double            equity;
   string            currency;
   double            volMin, volStep, volMax;
   double            budget;             // riesgo permitido con el balance actual
   double            sizingLot;          // lote con el que se mide el SL máximo (mínimo o fijo)
   long              maxSlPoints;        // SL máximo ejecutable con ese lote (0 = no calculable)
   bool              hasSignal;          // última señal disparada y procesada desde el arranque
   int               setupId;
   int               direction;
   datetime          signalTime;
   ENUM_EXEC_STATUS  exec;
   bool              quoted;
   double            entry, sl, tp;
   double            tpR;
   double            lots;
   double            riskMoney;
   double            riskRealMoney;
   double            riskRealPct;
   double            minLotRiskMoney;
   double            marginRequired;
   double            marginFree;
   bool              hasTrade;
   ulong             ticket;
   int               tradeDirection;
   double            tradeMfeR;
   int               digits;
  };

struct TradeRow
  {
   int               setupId;
   ulong             ticket;
   int               direction;
   string            status;            // CLOSED / OPEN_AT_END / RECOVERED
   datetime          signalTime;
   datetime          openTime;
   long              entryReqPoints;
   double            entryPrice;
   double            slPrice;
   double            tpPrice;
   long              slDistPoints;
   double            lots;
   double            balance;
   double            riskMoney;
   double            lossPerLot;
   long              spreadPoints;
   datetime          fvgBar3Time;
   long              nextLiqPoints;
   long              mfePoints;
   long              maePoints;
   datetime          mfeTime;
   datetime          maeTime;
   datetime          closeTime;
   double            exitPrice;
   string            exitReason;
   double            profit;
   double            commission;
   double            swap;
  };

//--- v0.10.0: operación virtual de una señal en un modo de TP (Research)
struct ShadowRow
  {
   int               setupId;
   datetime          signalTime;
   ENUM_SIGNAL_STATUS sigStatus;
   ENUM_EXEC_STATUS  exec;
   ENUM_TP_MODE      mode;
   ENUM_EXEC_STATUS  planStatus;        // EXEC_OPENED = plan válido
   EntryQuote        quote;
   EntryPlan         plan;
   ENUM_TIMEFRAMES   tpLiqTf;
   int               tpLiqUnit;
   VirtualTrade      v;
  };

//--- v0.13.0: señal ya resuelta (y su operación), para el diagnóstico visual (§14.8). No contiene reglas.
struct EntryView
  {
   int               setupId;            // 0 = posición recuperada al arrancar
   int               direction;
   datetime          time;
   double            signalPrice;
   ENUM_SIGNAL_STATUS sig;
   ENUM_EXEC_STATUS  exec;
   double            entry, sl, tp;      // 0 = sin plan
   double            rr;
   ENUM_TP_MODE      tpMode;
   ENUM_TIMEFRAMES   tpLiqTf;
   datetime          openTime;
   datetime          closeTime;
   double            exitPrice;
   string            exitReason;
  };
#define ENTRY_VIEW_KEEP 200

class CEntryFeed : public CConfirmationBarListener
  {
private:
   string            m_symbol;
   int               m_digits;
   double            m_point;
   EntryConfig       m_cfg;
   bool              m_initialized;
   datetime          m_startTime;
   CSetupEngine      m_eng;
   CConfirmationFeed *m_cf;
   CTrade            m_trade;

   CSweepEngine     *m_sw[ENTRY_SWEEP_TF];
   int               m_swCount;
   CChochEngine     *m_chM1;
   CFvgEngine       *m_fvM1;
   CDisplacementEngine *m_dpM1;         // v0.10.0: solo observación
   CChochEngine     *m_chHtf[2];        // H4, H1
   long              m_seenSw[ENTRY_SWEEP_TF];
   datetime          m_lastSw[ENTRY_SWEEP_TF];
   long              m_seenCh, m_seenFv, m_seenHtf[2];
   datetime          m_lastCh, m_lastFv, m_lastHtf[2];
   long              m_seenInv, m_seenLink, m_seenMit, m_seenDp;
   datetime          m_lastDp;
   int               m_seenSig;
   long              m_sourceResets;
   long              m_dataAlerts;

   SweepEvent        m_pSw[];
   int               m_pSwRank[];
   int               m_pSwPos;
   ChochEvent        m_pCh[];
   int               m_pChPos;
   FvgEvent          m_pFv[];
   int               m_pFvPos;
   DisplacementEvent m_pDp[];
   int               m_pDpPos;

   //--- ejecución y posición
   bool              m_hasPending;
   SignalRow         m_pending;
   bool              m_hasTrade;
   TradeRow          m_tr;
   long              m_execCount[EXEC_PENDING + 1];
   int               m_trades;
   double            m_sumR;

   bool              m_export;
   string            m_prefix;
   int               m_fhSig, m_fhTrade, m_fhShadow;

   //--- v0.10.0: Research
   ShadowRow         m_shadow[];        // operaciones virtuales abiertas
   long              m_shadowRows;
   long              m_shadowClosed[VEXIT_END + 1];
   string            m_runInfo;
   double            m_initialBalance;

   //--- v0.11.0: pausa (§14.6) y última señal para el panel
   bool              m_paused;
   bool              m_hasLast;
   SignalRow         m_last;

   //--- v0.11.1: riesgo de las señales sin lote y de las abiertas (solo informe del tester)
   double            m_blockedMinPct;
   double            m_blockedMaxPct;
   double            m_openedMaxPct;

   //--- v0.12.0 (§14.7): configuración desde el panel
   bool              m_configFromPanel;
   int               m_configChanges;    // cambios aplicados con el EA ya en marcha

   //--- v0.13.0 (§14.8): señales resueltas para el diagnóstico visual (solo se escriben)
   EntryView         m_views[];
   long              m_viewVersion;

   void              ResetState(void);
   void              AddView(const EntryView &v);
   void              ViewSignal(const SignalRow &row);
   void              ViewClose(void);

   long              ToPts(const double price) const { return((long)MathRound(price / m_point)); }
   double            Px(const long pts) const { return(NormalizeDouble(pts * m_point, m_digits)); }
   int               SweepRank(const ENUM_TIMEFRAMES tf) const { return(tf == PERIOD_H1 ? 1 : (tf == PERIOD_M30 ? 2 : 3)); }
   void              Poll(void);
   void              PushSweep(const SweepEvent &ev);
   void              IngestUpTo(const datetime t, const bool inclusive);
   void              HandleNewSignals(void);
   void              Execute(SignalRow &row);
   void              TryOpen(SignalRow &row);
   void              Finalize(SignalRow &row);
   void              TrackRisk(const SignalRow &row);
   string            ConfigError(const string symbol, const EntryConfig &cfg) const;
   int               LevelsAsOf(const int direction, const datetime t, LiqLevel &out[]) const;
   bool              PositionOpen(void);
   void              CloseTrade(void);
   void              WriteTrade(const TradeRow &t);
   bool              OppositeChochBetween(const int dir, const datetime from, const datetime to);
   bool              FvgInvalidatedBetween(const datetime bar3, const datetime from, const datetime to);
   void              OpenExport(void);
   long              AtrPoints(const ENUM_TIMEFRAMES tf) const;
   void              PlanFor(const SignalRow &row, const ENUM_TP_MODE mode, EntryPlan &plan, ENUM_TIMEFRAMES &liqTf, int &liqUnit) const;
   void              CreateShadows(const SignalRow &row);
   void              WriteShadow(const ShadowRow &sh);
   void              UpdateShadows(void);
   void              WriteMarket(void);

public:
                     CEntryFeed(void);
                    ~CEntryFeed(void);
   bool              Init(const string symbol, const int digits, const EntryConfig &cfg, const bool exportCsv,
                          const string exportTag, CConfirmationFeed *cf);
   bool              AddSweepSource(CSweepFeed *sweep);
   bool              SetSources(CChochFeed *chochM1, CFvgFeed *fvgM1, CChochFeed *chochH4, CChochFeed *chochH1);
   //--- v0.10.0: fuentes y datos solo de observación
   bool              SetDisplacementSource(CDisplacementFeed *dispM1);
   void              SetRunInfo(const string keyValueLines) { m_runInfo = keyValueLines; }

   //--- v0.11.0 (§14.6): la pausa solo restringe; sin InpEnableTrading no hace nada
   void              SetPaused(const bool paused) { m_paused = paused && m_cfg.trading; }
   bool              Paused(void) const { return(m_paused); }
   bool              Trading(void) const { return(m_cfg.trading); }
   void              GetStatus(EntryStatus &st);

   //--- v0.12.0 (§14.7): panel de configuración. initial = antes de procesar la primera señal
   bool              ApplyExec(const ExecConfig &x, const bool initial, int &field, string &err);
   void              GetExec(ExecConfig &x) const;
   void              SetConfigFromPanel(const bool v) { m_configFromPanel = v; }

   //--- CConfirmationBarListener
   virtual datetime  CfGateLimit(void);
   virtual void      OnCfM1Bar(const MqlRates &bar, const datetime closeTime);
   virtual void      OnCfM5Bar(const MqlRates &bar, const datetime closeTime);

   //--- Llamar al principio de cada tick: reintentos de orden y gestión de la posición abierta (§14.4)
   void              Manage(void);
   void              Finish(void);
   void              PrintTesterSummary(void);         // v0.11.1: resumen legible al final del backtest

   CSetupEngine     *Engine(void) { return(GetPointer(m_eng)); }
   int               ViewCount(void) const { return(ArraySize(m_views)); }
   long              ViewVersion(void) const { return(m_viewVersion); }
   bool              GetView(const int i, EntryView &out) const
                       {
                        if(i < 0 || i >= ArraySize(m_views))
                           return(false);
                        out = m_views[i];
                        return(true);
                       }
   long              ExecCount(const ENUM_EXEC_STATUS s) const { return(m_execCount[s]); }
   int               Trades(void) const { return(m_trades); }
   double            SumR(void) const { return(m_sumR); }
   long              SourceResets(void) const { return(m_sourceResets); }
   long              DataAlerts(void) const { return(m_dataAlerts); }
  };

//+------------------------------------------------------------------+
CEntryFeed::CEntryFeed(void)
   : m_symbol(""), m_digits(0), m_point(0.0), m_initialized(false), m_startTime(0), m_cf(NULL), m_swCount(0),
     m_chM1(NULL), m_fvM1(NULL), m_dpM1(NULL), m_seenCh(0), m_seenFv(0), m_lastCh(0), m_lastFv(0), m_seenInv(0),
     m_seenLink(0), m_seenMit(0), m_seenDp(0), m_lastDp(0), m_seenSig(0), m_sourceResets(0), m_dataAlerts(0), m_pSwPos(0),
     m_pChPos(0), m_pFvPos(0), m_pDpPos(0), m_hasPending(false), m_hasTrade(false), m_trades(0), m_sumR(0.0), m_export(false),
     m_prefix(""), m_fhSig(INVALID_HANDLE), m_fhTrade(INVALID_HANDLE), m_fhShadow(INVALID_HANDLE), m_shadowRows(0),
     m_runInfo(""), m_initialBalance(0.0), m_paused(false), m_hasLast(false),
     m_blockedMinPct(0.0), m_blockedMaxPct(0.0), m_openedMaxPct(0.0),
     m_configFromPanel(false), m_configChanges(0), m_viewVersion(0)
  {
   ArrayInitialize(m_shadowClosed, 0);
   for(int i = 0; i < ENTRY_SWEEP_TF; i++)
     {
      m_sw[i] = NULL;
      m_seenSw[i] = 0;
      m_lastSw[i] = 0;
     }
   m_chHtf[0] = m_chHtf[1] = NULL;
   m_seenHtf[0] = m_seenHtf[1] = 0;
   m_lastHtf[0] = m_lastHtf[1] = 0;
   ArrayInitialize(m_execCount, 0);
  }

CEntryFeed::~CEntryFeed(void)
  {
   if(m_fhSig != INVALID_HANDLE)
      FileClose(m_fhSig);
   if(m_fhTrade != INVALID_HANDLE)
      FileClose(m_fhTrade);
   if(m_fhShadow != INVALID_HANDLE)
      FileClose(m_fhShadow);
  }

//--- v0.13.0: un segundo Init (cambio de inputs, cuenta o símbolo) parte del mismo estado que el primero
void CEntryFeed::ResetState(void)
  {
   if(m_fhSig != INVALID_HANDLE)
      FileClose(m_fhSig);
   if(m_fhTrade != INVALID_HANDLE)
      FileClose(m_fhTrade);
   if(m_fhShadow != INVALID_HANDLE)
      FileClose(m_fhShadow);
   m_fhSig = m_fhTrade = m_fhShadow = INVALID_HANDLE;
   m_swCount = 0;
   for(int i = 0; i < ENTRY_SWEEP_TF; i++)
     {
      m_sw[i]     = NULL;
      m_seenSw[i] = 0;
      m_lastSw[i] = 0;
     }
   m_seenHtf[0] = m_seenHtf[1] = 0;
   m_lastHtf[0] = m_lastHtf[1] = 0;
   m_seenCh = m_seenFv = m_seenDp = m_seenInv = m_seenLink = m_seenMit = 0;
   m_lastCh = m_lastFv = m_lastDp = 0;
   m_seenSig = 0;
   m_sourceResets = m_dataAlerts = 0;
   ArrayFree(m_pSw);
   ArrayFree(m_pSwRank);
   ArrayFree(m_pCh);
   ArrayFree(m_pFv);
   ArrayFree(m_pDp);
   m_pSwPos = m_pChPos = m_pFvPos = m_pDpPos = 0;
   m_hasPending = m_hasTrade = m_hasLast = m_paused = false;
   ArrayInitialize(m_execCount, 0);
   m_trades = 0;
   m_sumR   = 0.0;
   ArrayFree(m_shadow);
   m_shadowRows = 0;
   ArrayInitialize(m_shadowClosed, 0);
   m_blockedMinPct = m_blockedMaxPct = m_openedMaxPct = 0.0;
   m_configChanges = 0;
   ArrayFree(m_views);
   m_viewVersion++;
  }

//+------------------------------------------------------------------+
//| v0.13.0 (§14.8): copia de lo ya decidido, para dibujarlo. Nada de  |
//| esto se vuelve a leer desde la lógica de entrada.                  |
//+------------------------------------------------------------------+
void CEntryFeed::AddView(const EntryView &v)
  {
   int n = ArraySize(m_views);
   if(n >= ENTRY_VIEW_KEEP)
     {
      ArrayRemove(m_views, 0, n - ENTRY_VIEW_KEEP + 1);
      n = ArraySize(m_views);
     }
   ArrayResize(m_views, n + 1, ENTRY_VIEW_KEEP);
   m_views[n] = v;
   m_viewVersion++;
  }

void CEntryFeed::ViewSignal(const SignalRow &row)
  {
   EntryView v;
   ZeroMemory(v);
   v.setupId     = row.sig.setupId;
   v.direction   = row.sig.direction;
   v.time        = row.sig.time;
   v.signalPrice = row.sig.signalPrice;
   v.sig         = row.sig.status;
   v.exec        = row.exec;
   v.tpMode      = m_cfg.tpMode;
   v.tpLiqTf     = row.tpLiqTf;
   if(row.quoted && row.plan.slPoints > 0 && row.plan.tpPoints > 0)
     {
      v.entry = Px(row.plan.entryPoints);
      v.sl    = Px(row.plan.slPoints);
      v.tp    = Px(row.plan.tpPoints);
      v.rr    = row.plan.slDistPoints > 0 ? (double)row.plan.tpDistPoints / row.plan.slDistPoints : 0.0;
     }
   if(row.exec == EXEC_OPENED)
     {
      v.openTime = m_tr.openTime;
      v.entry    = m_tr.entryPrice;
     }
   AddView(v);
  }

void CEntryFeed::ViewClose(void)
  {
   for(int i = ArraySize(m_views) - 1; i >= 0; i--)
      if(m_views[i].exec == EXEC_OPENED && m_views[i].setupId == m_tr.setupId)
        {
         m_views[i].closeTime  = m_tr.closeTime;
         m_views[i].exitPrice  = m_tr.exitPrice;
         m_views[i].exitReason = m_tr.exitReason;
         m_viewVersion++;
         return;
        }
  }

//--- qué parámetro de ejecución es inválido ("" = ninguno)
string CEntryFeed::ConfigError(const string symbol, const EntryConfig &cfg) const
  {
   ExecConfig x;
   x.lotMode         = cfg.lotMode;
   x.riskPercent     = cfg.riskPercent;
   x.fixedLot        = cfg.fixedLot;
   x.maxRiskPercent  = cfg.maxRiskPercent;
   x.bufferPoints    = cfg.bufferPoints;
   x.maxSlPoints     = cfg.maxSlPoints;
   x.tpMode          = cfg.tpMode;
   x.rr              = cfg.rr;
   x.liqMinRR        = cfg.liqMinRR;
   x.deviationPoints = cfg.deviationPoints;
   x.maxDelaySeconds = cfg.maxDelaySeconds;
   int f;
   const string e = ExecConfigError(x, SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP), SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN),
                                    SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX), f);
   return(e == "" ? "" : StringFormat("%s=%s (%s)", ExecFieldInput(f), DoubleToString(ExecFieldGet(x, f), ExecFieldIsInteger(f) ? 0 : 4), e));
  }

//+------------------------------------------------------------------+
//| v0.12.0 (§14.7): parámetros de ejecución desde el panel. Valen     |
//| para las señales siguientes; no toca motores, contexto HTF, señales |
//| ya resueltas ni la posición abierta. Todo o nada.                  |
//+------------------------------------------------------------------+
bool CEntryFeed::ApplyExec(const ExecConfig &x, const bool initial, int &field, string &err)
  {
   field = XF_NONE;
   err   = "";
   if(!m_initialized)
      err = "el motor no está iniciado";
   else if(m_hasPending)
      err = "orden en curso, repite";
   else
      err = ExecConfigError(x, SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_STEP), SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN),
                            SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MAX), field);
   if(err != "")
      return(false);
   ExecConfig old;
   GetExec(old);
   if(!initial && !ExecConfigEqual(old, x))
      m_configChanges++;
   m_cfg.lotMode         = x.lotMode;
   m_cfg.riskPercent     = x.riskPercent;
   m_cfg.fixedLot        = x.fixedLot;
   m_cfg.maxRiskPercent  = x.maxRiskPercent;
   m_cfg.bufferPoints    = x.bufferPoints;
   m_cfg.maxSlPoints     = x.maxSlPoints;
   m_cfg.tpMode          = x.tpMode;
   m_cfg.rr              = x.rr;
   m_cfg.liqMinRR        = x.liqMinRR;
   m_cfg.deviationPoints = x.deviationPoints;
   m_cfg.maxDelaySeconds = x.maxDelaySeconds;
   m_trade.SetDeviationInPoints((ulong)x.deviationPoints);
   return(true);
  }

void CEntryFeed::GetExec(ExecConfig &x) const
  {
   x.lotMode         = m_cfg.lotMode;
   x.riskPercent     = m_cfg.riskPercent;
   x.fixedLot        = m_cfg.fixedLot;
   x.maxRiskPercent  = m_cfg.maxRiskPercent;
   x.bufferPoints    = m_cfg.bufferPoints;
   x.maxSlPoints     = m_cfg.maxSlPoints;
   x.tpMode          = m_cfg.tpMode;
   x.rr              = m_cfg.rr;
   x.liqMinRR        = m_cfg.liqMinRR;
   x.deviationPoints = m_cfg.deviationPoints;
   x.maxDelaySeconds = m_cfg.maxDelaySeconds;
  }

bool CEntryFeed::Init(const string symbol, const int digits, const EntryConfig &cfg, const bool exportCsv,
                      const string exportTag, CConfirmationFeed *cf)
  {
   m_initialized = false;
   const string err = (cf == NULL) ? "falta la fuente de confirmaciones" : ConfigError(symbol, cfg);
   if(err != "")
     {
      PrintFormat("CEntryFeed::Init - parámetro inválido: %s", err);
      return(false);
     }
   ResetState();
   m_symbol = symbol;
   m_digits = digits;
   m_point  = SymbolInfoDouble(symbol, SYMBOL_POINT);
   m_cfg    = cfg;
   if(!m_eng.Init(digits, m_point, cfg.htfMode))
      return(false);
   m_cf = cf;
   m_cf.SetListener(GetPointer(this));
   m_startTime = TimeCurrent();
   m_initialBalance = AccountInfoDouble(ACCOUNT_BALANCE);
   m_trade.SetExpertMagicNumber((ulong)cfg.magic);
   m_trade.SetDeviationInPoints((ulong)cfg.deviationPoints);
   m_trade.SetTypeFillingBySymbol(symbol);
   m_trade.SetMarginMode();
   m_export = exportCsv;
   m_prefix = StringFormat("SmartMoneyEA\\%s_%s", exportTag, symbol);
   OpenExport();
   //--- §14.2: una posición abierta del EA (reinicio) se recupera y bloquea nuevas entradas
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      const ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || PositionGetString(POSITION_SYMBOL) != symbol || PositionGetInteger(POSITION_MAGIC) != cfg.magic)
         continue;
      ZeroMemory(m_tr);
      m_tr.ticket     = ticket;
      m_tr.status     = "RECOVERED";
      m_tr.direction  = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? +1 : -1;
      m_tr.openTime   = (datetime)PositionGetInteger(POSITION_TIME);
      m_tr.entryPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      m_tr.slPrice    = PositionGetDouble(POSITION_SL);
      m_tr.tpPrice    = PositionGetDouble(POSITION_TP);
      m_tr.lots       = PositionGetDouble(POSITION_VOLUME);
      m_tr.slDistPoints = MathAbs(ToPts(m_tr.entryPrice) - ToPts(m_tr.slPrice));
      m_hasTrade = true;
      EntryView v;
      ZeroMemory(v);
      v.direction = m_tr.direction;
      v.time      = v.openTime = m_tr.openTime;
      v.sig       = SIG_TRIGGERED;
      v.exec      = EXEC_OPENED;
      v.tpMode    = cfg.tpMode;
      v.tpLiqTf   = PERIOD_CURRENT;
      v.entry     = v.signalPrice = m_tr.entryPrice;
      v.sl        = m_tr.slPrice;
      v.tp        = m_tr.tpPrice;
      v.rr        = m_tr.slDistPoints > 0 ? (double)MathAbs(ToPts(v.tp) - ToPts(v.entry)) / m_tr.slDistPoints : 0.0;
      AddView(v);
      PrintFormat("CEntryFeed - posición recuperada #%I64u", ticket);
      break;
     }
   m_initialized = true;
   return(true);
  }

bool CEntryFeed::AddSweepSource(CSweepFeed *sweep)
  {
   if(sweep == NULL || m_swCount >= ENTRY_SWEEP_TF)
      return(false);
   m_sw[m_swCount++] = sweep.Engine();
   return(true);
  }

bool CEntryFeed::SetSources(CChochFeed *chochM1, CFvgFeed *fvgM1, CChochFeed *chochH4, CChochFeed *chochH1)
  {
   if(chochM1 == NULL || fvgM1 == NULL || chochH4 == NULL || chochH1 == NULL || chochM1.Timeframe() != PERIOD_M1 ||
      fvgM1.Engine().Timeframe() != PERIOD_M1 || chochH4.Timeframe() != PERIOD_H4 || chochH1.Timeframe() != PERIOD_H1)
      return(false);
   m_chM1     = chochM1.Engine();
   m_fvM1     = fvgM1.Engine();
   m_chHtf[0] = chochH4.Engine();
   m_chHtf[1] = chochH1.Engine();
   return(true);
  }

bool CEntryFeed::SetDisplacementSource(CDisplacementFeed *dispM1)
  {
   if(dispM1 == NULL || dispM1.Engine().Timeframe() != PERIOD_M1)
      return(false);
   m_dpM1 = dispM1.Engine();
   return(true);
  }

//+------------------------------------------------------------------+
//| Fuentes                                                          |
//+------------------------------------------------------------------+
void CEntryFeed::PushSweep(const SweepEvent &ev)
  {
   //--- orden: confirmedAt, timeframe mayor primero, llegada
   const int rank = SweepRank(ev.timeframe);
   int n = ArraySize(m_pSw);
   ArrayResize(m_pSw, n + 1, 64);
   ArrayResize(m_pSwRank, n + 1, 64);
   int at = n;
   while(at > m_pSwPos && (m_pSw[at - 1].confirmedAt > ev.confirmedAt ||
                           (m_pSw[at - 1].confirmedAt == ev.confirmedAt && m_pSwRank[at - 1] > rank)))
     {
      m_pSw[at]     = m_pSw[at - 1];
      m_pSwRank[at] = m_pSwRank[at - 1];
      at--;
     }
   m_pSw[at]     = ev;
   m_pSwRank[at] = rank;
  }

void CEntryFeed::Poll(void)
  {
   for(int j = 0; j < m_swCount; j++)
     {
      const long total = m_sw[j].TotalEvents();
      if(total < m_seenSw[j])
        {
         m_sourceResets++;
         m_seenSw[j] = 0;
        }
      for(long q = m_seenSw[j]; q < total; q++)
        {
         SweepEvent ev;
         if(m_sw[j].GetEvent((int)(total - 1 - q), ev) && ev.confirmedAt >= m_lastSw[j])
           {
            PushSweep(ev);
            m_lastSw[j] = ev.confirmedAt;
           }
        }
      m_seenSw[j] = total;
     }
   if(m_chM1 != NULL)
     {
      const long total = m_chM1.TotalEvents();
      if(total < m_seenCh)
        {
         m_sourceResets++;
         m_seenCh = 0;
        }
      for(long q = m_seenCh; q < total; q++)
        {
         ChochEvent ev;
         if(m_chM1.GetEvent((int)(total - 1 - q), ev) && ev.confirmedAt >= m_lastCh)
           {
            const int n = ArraySize(m_pCh);
            ArrayResize(m_pCh, n + 1, 256);
            m_pCh[n] = ev;
            m_lastCh = ev.confirmedAt;
           }
        }
      m_seenCh = total;
      m_eng.SetM1WarmupEnd(m_chM1.WarmupEndTime());
     }
   if(m_fvM1 != NULL)
     {
      const long total = m_fvM1.TotalEvents();
      if(total < m_seenFv)
        {
         m_sourceResets++;
         m_seenFv = 0;
        }
      for(long q = m_seenFv; q < total; q++)
        {
         FvgEvent ev;
         if(m_fvM1.GetEvent((int)(total - 1 - q), ev) && ev.confirmedAt > m_lastFv)
           {
            const int n = ArraySize(m_pFv);
            ArrayResize(m_pFv, n + 1, 256);
            m_pFv[n] = ev;
            m_lastFv = ev.confirmedAt;
           }
        }
      m_seenFv = total;
     }
   if(m_dpM1 != NULL)
     {
      const long total = m_dpM1.TotalEvents();
      if(total < m_seenDp)
        {
         m_sourceResets++;
         m_seenDp = 0;
        }
      for(long q = m_seenDp; q < total; q++)
        {
         DisplacementEvent ev;
         if(m_dpM1.GetEvent((int)(total - 1 - q), ev) && ev.confirmedAt >= m_lastDp)
           {
            const int n = ArraySize(m_pDp);
            ArrayResize(m_pDp, n + 1, 256);
            m_pDp[n] = ev;
            m_lastDp = ev.confirmedAt;
           }
        }
      m_seenDp = total;
     }
   for(int h = 0; h < 2; h++)
     {
      if(m_chHtf[h] == NULL)
         continue;
      const ENUM_TIMEFRAMES tf = (h == 0) ? PERIOD_H4 : PERIOD_H1;
      const long total = m_chHtf[h].TotalEvents();
      if(total < m_seenHtf[h])
        {
         m_sourceResets++;
         m_seenHtf[h] = 0;
        }
      for(long q = m_seenHtf[h]; q < total; q++)
        {
         ChochEvent ev;
         if(m_chHtf[h].GetEvent((int)(total - 1 - q), ev) && ev.confirmedAt >= m_lastHtf[h])
           {
            m_eng.AddHtfChoch(tf, ev.direction, ev.confirmedAt);
            m_lastHtf[h] = ev.confirmedAt;
           }
        }
      m_seenHtf[h] = total;
      m_eng.SetHtfWarmup(tf, m_chHtf[h].WarmupEndTime(), m_chHtf[h].WarmupDirection());
     }
  }

//--- Compuerta: los Sweeps hasta C deben estar entregados (su timeframe al día o ya pasado C)
datetime CEntryFeed::CfGateLimit(void)
  {
   if(!m_initialized)
      return(D'3000.01.01');
   Poll();
   datetime g = D'3000.01.01';
   for(int j = 0; j < m_swCount; j++)
     {
      const datetime last = m_sw[j].LastCloseTime();
      const datetime cur  = iTime(m_symbol, m_sw[j].Timeframe(), 0);
      const bool upToDate = (last > 0 && cur > 0 && last >= cur);
      if(!upToDate && last < g)
         g = last;
     }
   return(g);
  }

//--- Entrega al motor los eventos pendientes con confirmedAt < t (o <= t): por instante, Sweeps,
//    después CHOCH M1 y después FVG M1
void CEntryFeed::IngestUpTo(const datetime t, const bool inclusive)
  {
   while(true)
     {
      datetime best = 0;
      int type = -1;
      if(m_pSwPos < ArraySize(m_pSw))
        {
         best = m_pSw[m_pSwPos].confirmedAt;
         type = 0;
        }
      if(m_pChPos < ArraySize(m_pCh) && (type < 0 || m_pCh[m_pChPos].confirmedAt < best))
        {
         best = m_pCh[m_pChPos].confirmedAt;
         type = 1;
        }
      if(m_pFvPos < ArraySize(m_pFv) && (type < 0 || m_pFv[m_pFvPos].confirmedAt < best))
        {
         best = m_pFv[m_pFvPos].confirmedAt;
         type = 2;
        }
      if(m_pDpPos < ArraySize(m_pDp) && (type < 0 || m_pDp[m_pDpPos].confirmedAt < best))
        {
         best = m_pDp[m_pDpPos].confirmedAt;
         type = 3;                                // observación: después de Sweeps, CHOCH y FVG del mismo instante
        }
      if(type < 0 || (inclusive ? best > t : best >= t))
         break;
      bool ok = true;
      if(type == 0)
         ok = m_eng.AddSweep(m_pSw[m_pSwPos++]);
      else if(type == 1)
         ok = m_eng.AddChoch(m_pCh[m_pChPos++]);
      else if(type == 2)
         m_eng.AddFvg(m_pFv[m_pFvPos++]);
      else
         m_eng.ObserveDisplacement(m_pDp[m_pDpPos++]);
      if(!ok)
         m_dataAlerts++;
     }
   //--- compacta las colas consumidas
   if(m_pSwPos > 1024)
     {
      ArrayRemove(m_pSw, 0, m_pSwPos);
      ArrayRemove(m_pSwRank, 0, m_pSwPos);
      m_pSwPos = 0;
     }
   if(m_pChPos > 1024)
     {
      ArrayRemove(m_pCh, 0, m_pChPos);
      m_pChPos = 0;
     }
   if(m_pFvPos > 1024)
     {
      ArrayRemove(m_pFv, 0, m_pFvPos);
      m_pFvPos = 0;
     }
   if(m_pDpPos > 1024)
     {
      ArrayRemove(m_pDp, 0, m_pDpPos);
      m_pDpPos = 0;
     }
  }

void CEntryFeed::OnCfM1Bar(const MqlRates &bar, const datetime closeTime)
  {
   if(!m_initialized)
      return;
   IngestUpTo(closeTime, false);
   if(m_eng.OnM1Bar(bar.time, closeTime, bar.high, bar.low) < 0)
      m_dataAlerts++;
   IngestUpTo(closeTime, true);
   CMitigationEngine *mit = m_cf.Mitigation();
   //--- observación: mitigaciones de este cierre, antes que las invalidaciones del mismo cierre
   const int nm = mit.MitigationCount();
   for(; m_seenMit < nm; m_seenMit++)
     {
      MitigationEvent me;
      if(mit.GetMitigation((int)m_seenMit, me))
         m_eng.ObserveMitigation(me);
     }
   const int ni = mit.InvalidationCount();
   for(; m_seenInv < ni; m_seenInv++)
     {
      InvalidationEvent v;
      if(mit.GetInvalidation((int)m_seenInv, v))
         m_eng.AddInvalidation(v);
     }
  }

void CEntryFeed::OnCfM5Bar(const MqlRates &bar, const datetime closeTime)
  {
   if(!m_initialized)
      return;
   IngestUpTo(closeTime, true);
   CEngulfingEngine *eng = m_cf.Engulfing();
   const int nl = eng.LinkCount();
   for(; m_seenLink < nl; m_seenLink++)
     {
      EngulfingLink k;
      if(eng.GetLink((int)m_seenLink, k))
         m_eng.AddLink(k, bar.close);
     }
   HandleNewSignals();
  }

//+------------------------------------------------------------------+
//| Liquidez contraria vigente en t (§12.3): unidades del lado        |
//| opuesto a la entrada, activas y sin cruzar en t                   |
//+------------------------------------------------------------------+
int CEntryFeed::LevelsAsOf(const int direction, const datetime t, LiqLevel &out[]) const
  {
   ArrayResize(out, 0);
   const ENUM_SWING_TYPE side = (direction > 0) ? SWING_HIGH : SWING_LOW;
   for(int j = 0; j < m_swCount; j++)
     {
      const ENUM_TIMEFRAMES tf = m_sw[j].Timeframe();
      const int period = PeriodSeconds(tf);
      for(int id = 1; id <= m_sw[j].UnitCount(); id++)
        {
         SweepUnit u;
         if(!m_sw[j].GetUnitById(id, u) || u.side != side || u.activeFrom > t ||
            (u.activeUntil != 0 && u.activeUntil <= t) || (u.crossed && u.crossBarTime + period <= t))
            continue;
         const int n = ArraySize(out);
         ArrayResize(out, n + 1, 64);
         out[n].levelPoints = ToPts(u.level);
         out[n].tfRank      = SweepRank(tf);
         out[n].timeframe   = tf;
         out[n].unitId      = u.id;
        }
     }
   return(ArraySize(out));
  }

bool CEntryFeed::PositionOpen(void)
  {
   if(m_hasTrade || m_hasPending)
      return(true);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      const ulong ticket = PositionGetTicket(i);
      if(ticket != 0 && PositionGetString(POSITION_SYMBOL) == m_symbol && PositionGetInteger(POSITION_MAGIC) == m_cfg.magic)
         return(true);
     }
   return(false);
  }

//+------------------------------------------------------------------+
//| Ejecución (§11.5–§11.7, §12, §13, §14)                             |
//+------------------------------------------------------------------+
void CEntryFeed::HandleNewSignals(void)
  {
   for(; m_seenSig < m_eng.SignalCount(); m_seenSig++)
     {
      SignalRow row;
      ZeroMemory(row);
      m_eng.GetSignal(m_seenSig, row.sig);
      row.processedAt = TimeCurrent();
      LiqLevel lv[];
      LevelsAsOf(row.sig.direction, row.sig.time, lv);
      const long sp = ToPts(row.sig.signalPrice);
      const int k = SelectNextLiquidity(row.sig.direction, sp, sp, lv);
      if(k >= 0)
        {
         row.nextLiqPoints = lv[k].levelPoints;
         row.nextLiqTf     = lv[k].timeframe;
         row.nextLiqUnit   = lv[k].unitId;
        }
      //--- v0.10.0: precio de mercado y plan también para las señales que no operan (solo registro y Research)
      MqlTick tick;
      if(row.sig.time >= m_startTime && SymbolInfoTick(m_symbol, tick) && tick.bid > 0.0 && tick.ask > 0.0)
        {
         row.quoted = true;
         row.quote.bidPoints        = ToPts(tick.bid);
         row.quote.askPoints        = ToPts(tick.ask);
         row.quote.stopsLevelPoints = SymbolInfoInteger(m_symbol, SYMBOL_TRADE_STOPS_LEVEL);
         PlanFor(row, m_cfg.tpMode, row.plan, row.tpLiqTf, row.tpLiqUnit);
        }
      Execute(row);
      if(row.quoted)
         CreateShadows(row);
     }
  }

void CEntryFeed::PlanFor(const SignalRow &row, const ENUM_TP_MODE mode, EntryPlan &plan, ENUM_TIMEFRAMES &liqTf, int &liqUnit) const
  {
   EntryParams p;
   p.direction     = row.sig.direction;
   p.extremePoints = row.sig.extremePoints;
   p.bufferPoints  = m_cfg.bufferPoints;
   p.maxSlPoints   = m_cfg.maxSlPoints;
   p.tpMode        = mode;
   p.rr            = m_cfg.rr;
   p.liqMinRR      = m_cfg.liqMinRR;
   LiqLevel lv[];
   LevelsAsOf(row.sig.direction, row.sig.time, lv);
   PlanEntry(p, row.quote, lv, plan);
   liqTf   = PERIOD_CURRENT;
   liqUnit = 0;
   if(plan.liqIndex >= 0)
     {
      liqTf   = lv[plan.liqIndex].timeframe;
      liqUnit = lv[plan.liqIndex].unitId;
     }
  }

//--- ATR(14) del timeframe en su última vela cerrada (media simple de las 14 TR), en puntos. Dato de contexto.
long CEntryFeed::AtrPoints(const ENUM_TIMEFRAMES tf) const
  {
   MqlRates r[];
   if(CopyRates(m_symbol, tf, 1, 15, r) != 15)
      return(0);
   double sum = 0.0;
   for(int i = 1; i < 15; i++)
      sum += MathMax(r[i].high, r[i - 1].close) - MathMin(r[i].low, r[i - 1].close);
   return((long)MathRound(sum / 14.0 / m_point));
  }

//+------------------------------------------------------------------+
//| Operaciones virtuales (v0.10.0, Research): cada señal con precio   |
//| se sigue en los dos modos de TP de la §12, sin órdenes             |
//+------------------------------------------------------------------+
void CEntryFeed::CreateShadows(const SignalRow &row)
  {
   for(int m = 0; m < 2; m++)
     {
      ShadowRow sh;
      ZeroMemory(sh);
      sh.setupId    = row.sig.setupId;
      sh.signalTime = row.sig.time;
      sh.sigStatus  = row.sig.status;
      sh.exec       = row.exec;
      sh.mode       = (m == 0) ? TP_FIXED_RR : TP_NEXT_LIQUIDITY;
      sh.quote      = row.quote;
      PlanFor(row, sh.mode, sh.plan, sh.tpLiqTf, sh.tpLiqUnit);
      sh.planStatus = sh.plan.status;
      m_shadowRows++;
      if(sh.planStatus != EXEC_OPENED)
        {
         WriteShadow(sh);
         continue;
        }
      VirtualOpen(sh.v, sh.plan, row.sig.direction, TimeCurrent());
      const int n = ArraySize(m_shadow);
      ArrayResize(m_shadow, n + 1, 16);
      m_shadow[n] = sh;
     }
  }

void CEntryFeed::UpdateShadows(void)
  {
   if(ArraySize(m_shadow) == 0)
      return;
   MqlTick tick;
   if(!SymbolInfoTick(m_symbol, tick) || tick.bid <= 0.0 || tick.ask <= 0.0)
      return;
   const long bid = ToPts(tick.bid), ask = ToPts(tick.ask);
   const datetime t = TimeCurrent();
   for(int i = ArraySize(m_shadow) - 1; i >= 0; i--)
      if(VirtualUpdate(m_shadow[i].v, bid, ask, t))
        {
         m_shadowClosed[m_shadow[i].v.exitReason]++;
         WriteShadow(m_shadow[i]);
         ArrayRemove(m_shadow, i, 1);
        }
  }

void CEntryFeed::WriteShadow(const ShadowRow &sh)
  {
   if(m_fhShadow == INVALID_HANDLE)
      return;
   string out = StringFormat("%d,%I64d,%s,%s,%s,%s,%I64d,%I64d,%I64d,%I64d,%I64d,%I64d,%I64d,%I64d,%s,%d,", sh.setupId,
                             (long)sh.signalTime, SignalStatusToString(sh.sigStatus), ExecStatusToString(sh.exec),
                             sh.mode == TP_FIXED_RR ? "FIXED_RR" : "NEXT_LIQUIDITY", ExecStatusToString(sh.planStatus),
                             sh.quote.bidPoints, sh.quote.askPoints, sh.plan.spreadPoints, sh.plan.entryPoints, sh.plan.slPoints,
                             sh.plan.tpPoints, sh.plan.slDistPoints, sh.plan.tpDistPoints,
                             sh.plan.liqIndex >= 0 ? EnumToString(sh.tpLiqTf) : "", sh.tpLiqUnit);
   if(sh.planStatus == EXEC_OPENED)
     {
      const VirtualTrade v = sh.v;
      out += StringFormat("%I64d,%I64d,%I64d,%s,%.4f,%I64d,%I64d,%.4f,%.4f,%I64d,%I64d,%I64d\n", (long)v.openTime, (long)v.exitTime,
                          v.exitPoints, VirtualExitToString(v.exitReason), VirtualR(v), v.mfePoints, v.maePoints,
                          v.slDistPoints > 0 ? (double)v.mfePoints / v.slDistPoints : 0.0,
                          v.slDistPoints > 0 ? (double)v.maePoints / v.slDistPoints : 0.0, (long)(v.mfeTime - v.openTime),
                          (long)(v.maeTime - v.openTime), (long)(v.exitTime - v.openTime));
     }
   else
      out += ",,,NONE,,,,,,,,\n";
   FileWriteString(m_fhShadow, out);
   FileFlush(m_fhShadow);
  }

void CEntryFeed::Execute(SignalRow &row)
  {
   if(row.sig.status != SIG_TRIGGERED)
      row.exec = EXEC_NOT_TRIGGERED;
   else if(row.sig.time < m_startTime)
      row.exec = EXEC_HISTORICAL;
   else if(PositionOpen())
      row.exec = EXEC_POSITION_OPEN;
   else if(TimeCurrent() - row.sig.time > m_cfg.maxDelaySeconds)
      row.exec = EXEC_STALE;
   else
     {
      TryOpen(row);
      if(row.exec == EXEC_PENDING)
        {
         m_pending    = row;
         m_hasPending = true;
         return;
        }
     }
   Finalize(row);
  }

void CEntryFeed::TryOpen(SignalRow &row)
  {
   MqlTick tick;
   if(!SymbolInfoTick(m_symbol, tick) || tick.bid <= 0.0 || tick.ask <= 0.0)
     {
      row.exec = EXEC_PENDING;
      return;
     }
   row.quoted = true;
   row.quote.bidPoints        = ToPts(tick.bid);
   row.quote.askPoints        = ToPts(tick.ask);
   row.quote.stopsLevelPoints = SymbolInfoInteger(m_symbol, SYMBOL_TRADE_STOPS_LEVEL);
   EntryParams p;
   p.direction     = row.sig.direction;
   p.extremePoints = row.sig.extremePoints;
   p.bufferPoints  = m_cfg.bufferPoints;
   p.maxSlPoints   = m_cfg.maxSlPoints;
   p.tpMode        = m_cfg.tpMode;
   p.rr            = m_cfg.rr;
   p.liqMinRR      = m_cfg.liqMinRR;
   LiqLevel lv[];
   LevelsAsOf(row.sig.direction, row.sig.time, lv);
   if(!PlanEntry(p, row.quote, lv, row.plan))
     {
      row.exec = row.plan.status;
      return;
     }
   if(row.plan.liqIndex >= 0)
     {
      row.tpLiqTf   = lv[row.plan.liqIndex].timeframe;
      row.tpLiqUnit = lv[row.plan.liqIndex].unitId;
     }
   //--- §13.1: lote por riesgo
   const ENUM_ORDER_TYPE type = (row.sig.direction > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   const double entry = Px(row.plan.entryPoints), sl = Px(row.plan.slPoints), tp = Px(row.plan.tpPoints);
   row.balance   = AccountInfoDouble(ACCOUNT_BALANCE);
   double profit = 0.0;
   if(OrderCalcProfit(type, m_symbol, 1.0, entry, sl, profit) && profit < 0.0)
      row.lossPerLot = -profit;
   else
     {
      const double tickSize = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_SIZE);
      const double tickValue = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_VALUE);
      row.lossPerLot = (tickSize > 0.0) ? row.plan.slDistPoints * m_point / tickSize * tickValue : 0.0;
     }
   //--- §13.1 / §13.3 (RiskSizing): en LOT_RISK_PERCENT, el mismo cálculo que v0.10.0
   SizingInput si;
   si.mode           = m_cfg.lotMode;
   si.balance        = row.balance;
   si.riskPercent    = m_cfg.riskPercent;
   si.fixedLot       = m_cfg.fixedLot;
   si.maxRiskPercent = m_cfg.maxRiskPercent;
   si.lossPerLot     = row.lossPerLot;
   si.step           = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_STEP);
   si.minLot         = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN);
   si.maxLot         = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MAX);
   SizingResult sr;
   const bool sized = SizePosition(si, sr);
   row.riskMoney       = sr.riskMoney;
   row.lots            = sr.lots;
   row.capped          = sr.capped;
   row.riskRealMoney   = sr.riskRealMoney;
   row.riskRealPct     = sr.riskRealPct;
   row.minLotRiskMoney = sr.minLotRiskMoney;
   if(!sized)
     {
      row.exec = sr.status;
      return;
     }
   double margin = 0.0;
   const bool marginOk = OrderCalcMargin(type, m_symbol, row.lots, entry, margin);
   row.marginFree = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(marginOk)
      row.marginRequired = margin;
   if(marginOk && margin > row.marginFree)
     {
      row.exec = EXEC_NO_MARGIN;
      return;
     }
   if(!m_cfg.trading)
     {
      row.exec = EXEC_SIGNAL_ONLY;
      return;
     }
   if(m_paused)                                            // §14.6: después de !trading (sin efecto en SIGNAL_ONLY)
     {
      row.exec = EXEC_PAUSED;
      return;
     }
   const string comment = StringFormat("SMEA#%d", row.sig.setupId);
   const bool sent = (type == ORDER_TYPE_BUY) ? m_trade.Buy(row.lots, m_symbol, tick.ask, sl, tp, comment)
                                              : m_trade.Sell(row.lots, m_symbol, tick.bid, sl, tp, comment);
   const uint rc = m_trade.ResultRetcode();
   if(!sent || (rc != TRADE_RETCODE_DONE && rc != TRADE_RETCODE_PLACED && rc != TRADE_RETCODE_DONE_PARTIAL))
     {
      PrintFormat("CEntryFeed - orden rechazada (setup %d): retcode %u %s", row.sig.setupId, rc, m_trade.ResultRetcodeDescription());
      row.exec = EXEC_PENDING;
      return;
     }
   //--- posición abierta: localizarla por magic y símbolo
   ulong ticket = 0;
   for(int i = PositionsTotal() - 1; i >= 0 && ticket == 0; i--)
     {
      const ulong t = PositionGetTicket(i);
      if(t != 0 && PositionGetString(POSITION_SYMBOL) == m_symbol && PositionGetInteger(POSITION_MAGIC) == m_cfg.magic)
         ticket = t;
     }
   row.ticket = ticket;
   row.exec   = EXEC_OPENED;
   ZeroMemory(m_tr);
   m_tr.setupId        = row.sig.setupId;
   m_tr.ticket         = ticket;
   m_tr.direction      = row.sig.direction;
   m_tr.status         = "CLOSED";
   m_tr.signalTime     = row.sig.time;
   m_tr.openTime       = TimeCurrent();
   m_tr.entryReqPoints = row.plan.entryPoints;
   m_tr.entryPrice     = (ticket != 0 && PositionSelectByTicket(ticket)) ? PositionGetDouble(POSITION_PRICE_OPEN) : m_trade.ResultPrice();
   if(ticket != 0 && PositionSelectByTicket(ticket))
      m_tr.openTime = (datetime)PositionGetInteger(POSITION_TIME);
   m_tr.slPrice        = sl;
   m_tr.tpPrice        = tp;
   m_tr.slDistPoints   = MathAbs(ToPts(m_tr.entryPrice) - row.plan.slPoints);
   m_tr.lots           = row.lots;
   m_tr.balance        = row.balance;
   m_tr.riskMoney      = row.riskMoney;
   m_tr.lossPerLot     = row.lossPerLot;
   m_tr.spreadPoints   = row.plan.spreadPoints;
   m_tr.fvgBar3Time    = row.sig.fvgBar3Time;
   m_tr.nextLiqPoints  = row.nextLiqPoints;
   m_tr.mfeTime        = m_tr.openTime;
   m_tr.maeTime        = m_tr.openTime;
   m_hasTrade = (ticket != 0);
   if(ticket == 0)
      m_dataAlerts++;
  }

//+------------------------------------------------------------------+
//| v0.11.1: informe del tester. Solo lee la señal ya resuelta: no     |
//| cambia estados, lotes, órdenes ni exportaciones.                   |
//+------------------------------------------------------------------+
void CEntryFeed::TrackRisk(const SignalRow &row)
  {
   if(row.exec == EXEC_OPENED)
     {
      m_openedMaxPct = MathMax(m_openedMaxPct, row.riskRealPct);
      return;
     }
   if(row.exec != EXEC_LOT_BELOW_MIN && row.exec != EXEC_RISK_ABOVE_MAX)
      return;
   const bool   minLot = (row.exec == EXEC_LOT_BELOW_MIN);
   const double money  = minLot ? row.minLotRiskMoney : row.riskRealMoney;
   const double pct    = (row.balance > 0.0) ? money / row.balance * 100.0 : 0.0;
   m_blockedMinPct = (m_blockedMaxPct == 0.0) ? pct : MathMin(m_blockedMinPct, pct);
   m_blockedMaxPct = MathMax(m_blockedMaxPct, pct);
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_OPTIMIZATION))
      PrintFormat("[LOTE] setup %d %s SL=%I64d pts | %s", row.sig.setupId, row.sig.direction > 0 ? "BUY" : "SELL",
                  row.plan.slDistPoints,
                  BlockedLotText(row.exec, minLot ? SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN) : row.lots, money, row.balance,
                                 minLot ? m_cfg.riskPercent : m_cfg.maxRiskPercent, AccountInfoString(ACCOUNT_CURRENCY)));
  }

void CEntryFeed::PrintTesterSummary(void)
  {
   if(!m_initialized || !MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_OPTIMIZATION))
      return;
   const string ccy = AccountInfoString(ACCOUNT_CURRENCY);
   long valid = 0;
   for(int s = 0; s < EXEC_PENDING; s++)
      if(s != EXEC_NOT_TRIGGERED && s != EXEC_HISTORICAL)
         valid += m_execCount[s];
   Print("========== RESUMEN DEL BACKTEST ==========");
   PrintFormat("Balance: %.2f -> %.2f %s | apalancamiento 1:%I64d", m_initialBalance, AccountInfoDouble(ACCOUNT_BALANCE), ccy,
               AccountInfoInteger(ACCOUNT_LEVERAGE));
   if(m_cfg.lotMode == LOT_FIXED)
      PrintFormat("Lote: LOT_FIXED %.2f, tope InpMaxRiskPercent=%.2f%%", m_cfg.fixedLot, m_cfg.maxRiskPercent);
   else
      PrintFormat("Lote: LOT_RISK_PERCENT, InpRiskPercent=%.2f%%", m_cfg.riskPercent);
   ExecConfig x;
   GetExec(x);
   PrintFormat("Configuración (%s): %s", m_configFromPanel ? "PANEL" : "INPUTS", ExecConfigText(x));
   if(m_configChanges > 0)
      PrintFormat("ATENCIÓN: la configuración se cambió %d veces durante la prueba: el resultado mezcla varias", m_configChanges);
   PrintFormat("Señales con contexto válido: %I64d | abiertas: %I64d | no ejecutadas: %I64d", valid, m_execCount[EXEC_OPENED],
               valid - m_execCount[EXEC_OPENED]);
   for(int s = 0; s < EXEC_PENDING; s++)
      if(s != EXEC_OPENED && s != EXEC_NOT_TRIGGERED && s != EXEC_HISTORICAL && m_execCount[s] > 0)
         PrintFormat("   %s: %I64d", ExecStatusToString((ENUM_EXEC_STATUS)s), m_execCount[s]);
   if(m_execCount[EXEC_OPENED] > 0)
      PrintFormat("Riesgo real máximo de una operación abierta: %.2f%% del balance", m_openedMaxPct);
   const long blocked = m_execCount[EXEC_LOT_BELOW_MIN] + m_execCount[EXEC_RISK_ABOVE_MAX];
   if(blocked > 0)
      PrintFormat("ATENCIÓN: %I64d señales sin operar porque el lote %s arriesgaba entre %.2f%% y %.2f%% del balance (límite%s %.2f%%). "
                  "El riesgo NO se aumentó.", blocked, m_cfg.lotMode == LOT_FIXED ? "fijo" : "mínimo del bróker", m_blockedMinPct,
                  m_blockedMaxPct, m_configChanges > 0 ? " al terminar" : "", m_cfg.lotMode == LOT_FIXED ? m_cfg.maxRiskPercent : m_cfg.riskPercent);
   if(!m_cfg.trading)
      Print("ATENCIÓN: InpEnableTrading=false -> el backtest NO abre operaciones. Ponlo en true en Inputs para operar en el tester.");
   Print("==========================================");
  }

void CEntryFeed::Finalize(SignalRow &row)
  {
   m_execCount[row.exec]++;
   TrackRisk(row);
   ViewSignal(row);
   if(row.exec != EXEC_NOT_TRIGGERED && row.exec != EXEC_HISTORICAL)
     {
      m_last    = row;
      m_hasLast = true;
     }
   for(int i = 0; i < ArraySize(m_shadow); i++)          // operaciones virtuales creadas con la orden aún pendiente
      if(m_shadow[i].setupId == row.sig.setupId)
         m_shadow[i].exec = row.exec;
   if(m_cfg.log)
      PrintFormat("[ENTRY] setup %d %s %s -> %s %s | Sweep %s#%d extremo=%s | entrada=%s SL=%s TP=%s lote=%.2f",
                  row.sig.setupId, row.sig.direction > 0 ? "BUY" : "SELL", TimeToString(row.sig.time),
                  SignalStatusToString(row.sig.status), ExecStatusToString(row.exec), EnumToString(row.sig.sweepTimeframe),
                  row.sig.sweepUnitId, DoubleToString(Px(row.sig.extremePoints), m_digits),
                  row.quoted ? DoubleToString(Px(row.plan.entryPoints), m_digits) : "-",
                  row.quoted ? DoubleToString(Px(row.plan.slPoints), m_digits) : "-",
                  row.quoted ? DoubleToString(Px(row.plan.tpPoints), m_digits) : "-", row.lots);
   if(m_cfg.log && row.lossPerLot > 0.0)
      PrintFormat("[ENTRY] setup %d riesgo: modo=%s permitido=%.2f real=%.2f (%.2f%%) con lote mínimo=%.2f", row.sig.setupId,
                  LotModeToString(m_cfg.lotMode), row.riskMoney, row.riskRealMoney, row.riskRealPct, row.minLotRiskMoney);
   if(m_fhSig == INVALID_HANDLE)
      return;
   const EntrySignal g = row.sig;
   FileWriteString(m_fhSig, StringFormat("%d,%d,%s,%s,%I64d,%I64d,%I64d,%s,%I64d,%I64d,%I64d,%I64d,%I64d,%I64d,%I64d,%I64d,%d,%d,%s,%d,"
                                         "%I64d,%I64d,%I64d,%d,%d,%d,",
                                         g.setupId, g.direction, SignalStatusToString(g.status), ExecStatusToString(row.exec),
                                         (long)g.time, (long)row.processedAt, (long)g.engulfingBarTime,
                                         DoubleToString(g.signalPrice, m_digits), (long)g.fvgBar3Time, (long)g.fvgConfirmedAt,
                                         g.fvgTopPoints, g.fvgBottomPoints, g.mitigationId, (long)g.mitigationConfirmedAt,
                                         (long)g.chochBarTime, (long)g.chochConfirmedAt, g.sweepCount, g.refSweepSeq,
                                         EnumToString(g.sweepTimeframe), g.sweepUnitId, (long)g.sweepBarTime,
                                         (long)g.sweepConfirmedAt, g.extremePoints, g.htfH4, g.htfH1, g.inWarmup ? 1 : 0));
   FileWriteString(m_fhSig, StringFormat("%I64d,%s,%d,", row.nextLiqPoints, row.nextLiqPoints > 0 ? EnumToString(row.nextLiqTf) : "",
                                         row.nextLiqUnit));
   if(row.quoted)
      FileWriteString(m_fhSig, StringFormat("%I64d,%I64d,%I64d,%I64d,%I64d,%I64d,%I64d,%I64d,%I64d,%s,%d,%.2f,%.2f,%.6f,%.2f,%d,%I64u,",
                                            row.quote.bidPoints, row.quote.askPoints, row.plan.spreadPoints,
                                            row.quote.stopsLevelPoints, row.plan.entryPoints, row.plan.slPoints, row.plan.tpPoints,
                                            row.plan.slDistPoints, row.plan.tpDistPoints,
                                            row.plan.liqIndex >= 0 ? EnumToString(row.tpLiqTf) : "", row.tpLiqUnit, row.balance,
                                            row.riskMoney, row.lossPerLot, row.lots, row.capped ? 1 : 0, row.ticket));
   else
      FileWriteString(m_fhSig, ",,,,,,,,,,,,,,,,,");
   //--- v0.10.0: contexto (ATR de la última vela cerrada en el momento de procesar la señal)
   if(row.quoted)
      FileWriteString(m_fhSig, StringFormat("%I64d,%I64d,%I64d,", (long)row.processedAt, AtrPoints(PERIOD_H1), AtrPoints(PERIOD_M15)));
   else
      FileWriteString(m_fhSig, ",,,");
   //--- v0.11.0: modo de lote y riesgo real (columnas añadidas al final)
   if(row.quoted && row.lossPerLot > 0.0)
      FileWriteString(m_fhSig, StringFormat("%s,%.2f,%.4f\n", LotModeToString(m_cfg.lotMode), row.riskRealMoney, row.riskRealPct));
   else
      FileWriteString(m_fhSig, StringFormat("%s,,\n", LotModeToString(m_cfg.lotMode)));
   FileFlush(m_fhSig);
  }

//+------------------------------------------------------------------+
//| Gestión (§14.3, §14.4): reintentos y posición abierta              |
//+------------------------------------------------------------------+
void CEntryFeed::Manage(void)
  {
   if(!m_initialized)
      return;
   UpdateShadows();
   if(m_hasPending)
     {
      if(TimeCurrent() - m_pending.sig.time > m_cfg.maxDelaySeconds)
        {
         m_pending.exec = EXEC_ORDER_FAILED;
         m_hasPending = false;
         Finalize(m_pending);
        }
      else
        {
         m_hasPending = false;                 // PositionOpen() no debe verse a sí misma
         TryOpen(m_pending);
         if(m_pending.exec == EXEC_PENDING)
            m_hasPending = true;
         else
            Finalize(m_pending);
        }
     }
   if(!m_hasTrade)
      return;
   if(PositionSelectByTicket(m_tr.ticket))
     {
      MqlTick tick;
      if(SymbolInfoTick(m_symbol, tick))
        {
         const long fav = (m_tr.direction > 0) ? ToPts(tick.bid) - ToPts(m_tr.entryPrice) : ToPts(m_tr.entryPrice) - ToPts(tick.ask);
         if(fav > m_tr.mfePoints)
           {
            m_tr.mfePoints = fav;
            m_tr.mfeTime   = TimeCurrent();
           }
         if(-fav > m_tr.maePoints)
           {
            m_tr.maePoints = -fav;
            m_tr.maeTime   = TimeCurrent();
           }
        }
      return;
     }
   CloseTrade();
  }

//+------------------------------------------------------------------+
//| v0.11.0 (§14.6): estado de solo lectura para el panel. Lee cuenta  |
//| y símbolo; no toca motores, velas, órdenes ni la posición.         |
//+------------------------------------------------------------------+
void CEntryFeed::GetStatus(EntryStatus &st)
  {
   ZeroMemory(st);
   st.trading        = m_cfg.trading;
   st.paused         = m_paused;
   st.lotMode        = m_cfg.lotMode;
   st.riskPercent    = m_cfg.riskPercent;
   st.fixedLot       = m_cfg.fixedLot;
   st.maxRiskPercent = m_cfg.maxRiskPercent;
   st.digits         = m_digits;
   st.balance        = AccountInfoDouble(ACCOUNT_BALANCE);
   st.equity         = AccountInfoDouble(ACCOUNT_EQUITY);
   st.currency       = AccountInfoString(ACCOUNT_CURRENCY);
   st.volMin         = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN);
   st.volStep        = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_STEP);
   st.volMax         = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MAX);
   const bool fixed  = (m_cfg.lotMode == LOT_FIXED);
   st.budget         = st.balance * (fixed ? m_cfg.maxRiskPercent : m_cfg.riskPercent) / 100.0;
   st.sizingLot      = fixed ? m_cfg.fixedLot : st.volMin;
   //--- pérdida de 1 lote por punto (misma fuente que la §13.1: OrderCalcProfit y, si no, tick_value)
   double perPoint = 0.0;
   MqlTick tick;
   if(SymbolInfoTick(m_symbol, tick) && tick.ask > 0.0)
     {
      double profit = 0.0;
      if(OrderCalcProfit(ORDER_TYPE_BUY, m_symbol, 1.0, tick.ask, tick.ask - 1000.0 * m_point, profit) && profit < 0.0)
         perPoint = -profit / 1000.0;
     }
   if(perPoint <= 0.0)
     {
      const double tickSize = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_SIZE);
      if(tickSize > 0.0)
         perPoint = m_point / tickSize * SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_VALUE);
     }
   st.maxSlPoints = MaxExecutableSlPoints(st.budget, perPoint, st.sizingLot);
   if(m_hasLast)
     {
      st.hasSignal       = true;
      st.setupId         = m_last.sig.setupId;
      st.direction       = m_last.sig.direction;
      st.signalTime      = m_last.sig.time;
      st.exec            = m_last.exec;
      st.quoted          = m_last.quoted;
      st.entry           = Px(m_last.plan.entryPoints);
      st.sl              = Px(m_last.plan.slPoints);
      st.tp              = Px(m_last.plan.tpPoints);
      st.tpR             = m_last.plan.slDistPoints > 0 ? (double)m_last.plan.tpDistPoints / m_last.plan.slDistPoints : 0.0;
      st.lots            = m_last.lots;
      st.riskMoney       = m_last.riskMoney;
      st.riskRealMoney   = m_last.riskRealMoney;
      st.riskRealPct     = m_last.riskRealPct;
      st.minLotRiskMoney = m_last.minLotRiskMoney;
      st.marginRequired  = m_last.marginRequired;
      st.marginFree      = m_last.marginFree;
     }
   st.hasTrade = m_hasTrade;
   if(m_hasTrade)
     {
      st.ticket         = m_tr.ticket;
      st.tradeDirection = m_tr.direction;
      st.tradeMfeR      = m_tr.slDistPoints > 0 ? (double)m_tr.mfePoints / m_tr.slDistPoints : 0.0;
     }
  }

void CEntryFeed::CloseTrade(void)
  {
   m_hasTrade = false;
   if(HistorySelectByPosition(m_tr.ticket))
     {
      for(int i = 0; i < HistoryDealsTotal(); i++)
        {
         const ulong d = HistoryDealGetTicket(i);
         if(d == 0)
            continue;
         m_tr.commission += HistoryDealGetDouble(d, DEAL_COMMISSION);
         m_tr.swap       += HistoryDealGetDouble(d, DEAL_SWAP);
         m_tr.profit     += HistoryDealGetDouble(d, DEAL_PROFIT);
         const ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(d, DEAL_ENTRY);
         if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY || entry == DEAL_ENTRY_INOUT)
           {
            m_tr.exitPrice = HistoryDealGetDouble(d, DEAL_PRICE);
            m_tr.closeTime = (datetime)HistoryDealGetInteger(d, DEAL_TIME);
            const ENUM_DEAL_REASON r = (ENUM_DEAL_REASON)HistoryDealGetInteger(d, DEAL_REASON);
            m_tr.exitReason = (r == DEAL_REASON_SL) ? "SL" : (r == DEAL_REASON_TP) ? "TP" : (r == DEAL_REASON_SO) ? "STOP_OUT" : "OTHER";
           }
        }
     }
   if(m_tr.closeTime == 0)
     {
      m_tr.closeTime  = TimeCurrent();
      m_tr.exitReason = "UNKNOWN";
      m_dataAlerts++;
     }
   else
     {
      const long fav = m_tr.direction * (ToPts(m_tr.exitPrice) - ToPts(m_tr.entryPrice));
      if(fav > m_tr.mfePoints)
        {
         m_tr.mfePoints = fav;
         m_tr.mfeTime   = m_tr.closeTime;
        }
      if(-fav > m_tr.maePoints)
        {
         m_tr.maePoints = -fav;
         m_tr.maeTime   = m_tr.closeTime;
        }
     }
   ViewClose();
   WriteTrade(m_tr);
  }

bool CEntryFeed::OppositeChochBetween(const int dir, const datetime from, const datetime to)
  {
   if(m_chM1 == NULL)
      return(false);
   for(int i = 0; i < m_chM1.EventCount(); i++)       // 0 = más reciente
     {
      ChochEvent ev;
      if(!m_chM1.GetEvent(i, ev) || ev.confirmedAt <= from)
         break;
      if(ev.confirmedAt <= to && ev.direction == -dir)
         return(true);
     }
   return(false);
  }

bool CEntryFeed::FvgInvalidatedBetween(const datetime bar3, const datetime from, const datetime to)
  {
   CMitigationEngine *mit = m_cf.Mitigation();
   for(int i = mit.InvalidationCount() - 1; i >= 0; i--)
     {
      InvalidationEvent v;
      if(!mit.GetInvalidation(i, v) || v.confirmedAt <= from)
         break;
      if(v.fvgTimeframe == PERIOD_M1 && v.fvgBar3Time == bar3 && v.confirmedAt <= to)
         return(true);
     }
   return(false);
  }

void CEntryFeed::WriteTrade(const TradeRow &t)
  {
   const double slDist = t.slDistPoints * m_point;
   const double rPrice = (slDist > 0.0) ? t.direction * (t.exitPrice - t.entryPrice) / slDist : 0.0;
   const double rMoney = (t.riskMoney > 0.0) ? (t.profit + t.commission + t.swap) / t.riskMoney : 0.0;
   bool weekend = false;
   for(datetime d = t.openTime; d <= t.closeTime && !weekend; d += 86400)
     {
      MqlDateTime s;
      TimeToStruct(d, s);
      weekend = (s.day_of_week == 6 || s.day_of_week == 0);
     }
   if(t.status == "CLOSED")
     {
      m_trades++;
      m_sumR += rPrice;
     }
   if(m_cfg.log)
      PrintFormat("[TRADE] setup %d #%I64u %s %s -> %s %s R=%.2f beneficio=%.2f", t.setupId, t.ticket, t.direction > 0 ? "BUY" : "SELL",
                  TimeToString(t.openTime), TimeToString(t.closeTime), t.exitReason, rPrice, t.profit);
   if(m_fhTrade == INVALID_HANDLE)
      return;
   const long nextR100 = (t.nextLiqPoints > 0 && t.slDistPoints > 0)
                         ? (long)MathRound(100.0 * t.direction * (t.nextLiqPoints - ToPts(t.entryPrice)) / t.slDistPoints) : 0;
   FileWriteString(m_fhTrade, StringFormat("%d,%I64u,%d,%s,%I64d,%I64d,%I64d,%s,%s,%s,%I64d,%.2f,%.2f,%.2f,%.6f,%I64d,%I64d,%s,%s,"
                                           "%.2f,%.2f,%.2f,%.4f,%.4f,%.4f,%.4f,%I64d,%d,%d,%d,%.2f,%I64d,%I64d,%I64d,%I64d\n",
                                           t.setupId, t.ticket, t.direction, t.status, (long)t.signalTime, (long)t.openTime,
                                           t.entryReqPoints, DoubleToString(t.entryPrice, m_digits),
                                           DoubleToString(t.slPrice, m_digits), DoubleToString(t.tpPrice, m_digits),
                                           t.slDistPoints, t.lots, t.balance, t.riskMoney, t.lossPerLot, t.spreadPoints,
                                           (long)t.closeTime, DoubleToString(t.exitPrice, m_digits), t.exitReason, t.profit,
                                           t.commission, t.swap, rPrice, rMoney,
                                           t.slDistPoints > 0 ? (double)t.mfePoints / t.slDistPoints : 0.0,
                                           t.slDistPoints > 0 ? (double)t.maePoints / t.slDistPoints : 0.0,
                                           (long)(t.closeTime - t.openTime), weekend ? 1 : 0,
                                           OppositeChochBetween(t.direction, t.openTime, t.closeTime) ? 1 : 0,
                                           FvgInvalidatedBetween(t.fvgBar3Time, t.openTime, t.closeTime) ? 1 : 0,
                                           nextR100 / 100.0, t.mfePoints, t.maePoints,
                                           (long)(t.mfeTime > 0 ? t.mfeTime - t.openTime : 0),
                                           (long)(t.maeTime > 0 ? t.maeTime - t.openTime : 0)));
   FileFlush(m_fhTrade);
  }

//+------------------------------------------------------------------+
//| Exportación                                                      |
//+------------------------------------------------------------------+
void CEntryFeed::OpenExport(void)
  {
   if(!m_export)
      return;
   const int flags = FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON;
   m_fhSig   = FileOpen(m_prefix + "_signals.csv", flags);
   m_fhTrade = FileOpen(m_prefix + "_trades.csv", flags);
   m_fhShadow = FileOpen(m_prefix + "_shadow.csv", flags);
   if(m_fhSig == INVALID_HANDLE || m_fhTrade == INVALID_HANDLE || m_fhShadow == INVALID_HANDLE)
     {
      PrintFormat("CEntryFeed - no se pudo abrir la exportación %s (err %d)", m_prefix, GetLastError());
      m_export = false;
      return;
     }
   FileWriteString(m_fhSig, "setup_id,direction,status,exec_status,time,processed_at,engulfing_bar_time,signal_price,fvg_bar3_time,"
                   "fvg_confirmed_at,fvg_top_points,fvg_bottom_points,mitigation_id,mitigation_confirmed_at,choch_bar_time,"
                   "choch_confirmed_at,sweep_count,ref_sweep_seq,sweep_timeframe,sweep_unit_id,sweep_bar_time,sweep_confirmed_at,"
                   "extreme_points,htf_h4,htf_h1,in_warmup,next_liq_points,next_liq_timeframe,next_liq_unit_id,bid_points,"
                   "ask_points,spread_points,stops_level_points,entry_points,sl_points,tp_points,sl_dist_points,tp_dist_points,"
                   "tp_liq_timeframe,tp_liq_unit_id,balance,risk_money,loss_per_lot,lots,lot_capped,ticket,quote_time,atr_h1_points,"
                   "atr_m15_points,lot_mode,risk_real_money,risk_real_pct\n");
   FileWriteString(m_fhTrade, "setup_id,ticket,direction,status,signal_time,open_time,entry_req_points,entry_price,sl_price,tp_price,"
                   "sl_dist_points,lots,balance,risk_money,loss_per_lot,spread_points,close_time,exit_price,exit_reason,profit,"
                   "commission,swap,r_price,r_money,mfe_r,mae_r,duration_seconds,crossed_weekend,opposite_choch_m1,"
                   "fvg_invalidated,next_liq_r,mfe_points,mae_points,time_to_mfe_seconds,time_to_mae_seconds\n");
   FileWriteString(m_fhShadow, "setup_id,signal_time,signal_status,exec_status,tp_mode,plan_status,bid_points,ask_points,spread_points,"
                   "entry_points,sl_points,tp_points,sl_dist_points,tp_dist_points,tp_liq_timeframe,tp_liq_unit_id,open_time,"
                   "exit_time,exit_points,exit_reason,r,mfe_points,mae_points,mfe_r,mae_r,time_to_mfe_seconds,time_to_mae_seconds,"
                   "duration_seconds\n");
  }

void CEntryFeed::Finish(void)
  {
   if(!m_initialized)
      return;
   Manage();
   if(m_hasPending)
     {
      m_pending.exec = EXEC_ORDER_FAILED;
      m_hasPending = false;
      Finalize(m_pending);
     }
   if(m_hasTrade)
     {
      //--- posición aún abierta al terminar: se registra su estado actual
      if(PositionSelectByTicket(m_tr.ticket))
        {
         m_tr.closeTime = TimeCurrent();
         m_tr.exitPrice = PositionGetDouble(POSITION_PRICE_CURRENT);
         m_tr.profit    = PositionGetDouble(POSITION_PROFIT);
         m_tr.swap      = PositionGetDouble(POSITION_SWAP);
         m_tr.exitReason = "OPEN";
         if(m_tr.status == "CLOSED")
            m_tr.status = "OPEN_AT_END";
         WriteTrade(m_tr);
        }
      else
         CloseTrade();
     }
   //--- operaciones virtuales abiertas al terminar: censuradas al precio actual
     {
      MqlTick tick;
      const bool ok = SymbolInfoTick(m_symbol, tick);
      for(int i = 0; i < ArraySize(m_shadow); i++)
        {
         VirtualClose(m_shadow[i].v, ok ? ToPts(tick.bid) : m_shadow[i].v.entryPoints, ok ? ToPts(tick.ask) : m_shadow[i].v.entryPoints,
                      TimeCurrent());
         m_shadowClosed[VEXIT_END]++;
         WriteShadow(m_shadow[i]);
        }
      ArrayFree(m_shadow);
     }
   if(!m_export)
      return;
   if(m_fhSig != INVALID_HANDLE)
      FileClose(m_fhSig);
   if(m_fhTrade != INVALID_HANDLE)
      FileClose(m_fhTrade);
   if(m_fhShadow != INVALID_HANDLE)
      FileClose(m_fhShadow);
   m_fhSig = m_fhTrade = m_fhShadow = INVALID_HANDLE;
   const int flags = FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON;

   int h = FileOpen(m_prefix + "_entry_sweeps.csv", flags);
   long swStatus[5];
   ArrayInitialize(swStatus, 0);
   if(h != INVALID_HANDLE)
     {
      FileWriteString(h, "seq,timeframe,unit_id,side,direction,bar_time,confirmed_at,level_points,extreme_points,extreme_bar_time,"
                      "extreme_exact,in_warmup,htf_h4,htf_h1,status,status_time,setup_id\n");
      for(int i = 0; i < m_eng.SweepCount(); i++)
        {
         SetupSweep w;
         m_eng.GetSweep(i, w);
         swStatus[w.status]++;
         FileWriteString(h, StringFormat("%d,%s,%d,%d,%d,%I64d,%I64d,%I64d,%I64d,%I64d,%d,%d,%d,%d,%s,%I64d,%d\n", w.seq,
                                         EnumToString(w.timeframe), w.unitId, w.side, w.direction, (long)w.barTime,
                                         (long)w.confirmedAt, w.levelPoints, w.extremePoints, (long)w.extremeBarTime,
                                         w.extremeExact ? 1 : 0, w.inWarmup ? 1 : 0, w.htfH4, w.htfH1,
                                         SweepStatusToString(w.status), (long)w.statusTime, w.setupId));
        }
      FileClose(h);
     }
   long ends[4];
   ArrayInitialize(ends, 0);
   long linked = 0;
   h = FileOpen(m_prefix + "_setups.csv", flags);
   if(h != INVALID_HANDLE)
     {
      FileWriteString(h, "id,direction,choch_bar_time,choch_confirmed_at,choch_level,choch_in_warmup,htf_h4_at_choch,htf_h1_at_choch,"
                      "linked_at,sweep_count,ref_sweep_seq,ref_timeframe,ref_extreme_points,candidates,candidates_invalidated,"
                      "candidates_spent,end_reason,end_time,disp_seen,fvg_linked_seen,candidates_mitigated,max_stage,no_entry_reason\n");
      for(int i = 0; i < m_eng.SetupCount(); i++)
        {
         SetupRecord r;
         m_eng.GetSetup(i, r);
         if(!r.linked)
            continue;                                   // solo los CHOCH vinculados a un Sweep son setups
         linked++;
         ends[r.endReason]++;
         FileWriteString(h, StringFormat("%d,%d,%I64d,%I64d,%s,%d,%d,%d,%I64d,%d,%d,%s,%I64d,%d,%d,%d,%s,%I64d,%d,%d,%d,%d,%s\n", r.id,
                                         r.direction, (long)r.chochBarTime, (long)r.chochConfirmedAt,
                                         DoubleToString(r.chochLevel, m_digits), r.chochInWarmup ? 1 : 0, r.htfH4AtChoch,
                                         r.htfH1AtChoch, (long)r.linkedAt, r.sweepCount, r.refSweepSeq,
                                         EnumToString(r.refTimeframe), r.refExtremePoints, r.candidates,
                                         r.candidatesInvalidated, r.candidatesSpent, SetupEndToString(r.endReason),
                                         (long)r.endTime, r.dispSeen, r.fvgLinkedSeen, r.candidatesMitigated, SetupMaxStage(r),
                                         SetupNoEntryReason(r)));
        }
      FileClose(h);
     }
   //--- v0.10.0: candidatos (todos los setups; los vinculados están en _setups.csv)
   h = FileOpen(m_prefix + "_setup_candidates.csv", flags);
   if(h != INVALID_HANDLE)
     {
      FileWriteString(h, "setup_id,fvg_bar3_time,fvg_confirmed_at,top_points,bottom_points,in_warmup,mitigation_id,mitigated_at,"
                      "ordinal1_at,status,status_time\n");
      for(int i = 0; i < m_eng.CandidateLogCount(); i++)
        {
         CandidateLog c;
         m_eng.GetCandidateLog(i, c);
         FileWriteString(h, StringFormat("%d,%I64d,%I64d,%I64d,%I64d,%d,%I64d,%I64d,%I64d,%s,%I64d\n", c.setupId, (long)c.bar3Time,
                                         (long)c.confirmedAt, c.topPoints, c.bottomPoints, c.inWarmup ? 1 : 0, c.mitigationId,
                                         (long)c.mitigatedAt, (long)c.ordinal1At, CandidateStatusToString(c.status),
                                         (long)c.statusTime));
        }
      FileClose(h);
     }
   WriteMarket();
   h = FileOpen(m_prefix + "_entry_meta.csv", flags);
   if(h == INVALID_HANDLE)
      return;
   FileWriteString(h, "key,value\n");
   FileWriteString(h, StringFormat("symbol,%s\ndigits,%d\npoint,%.17g\ntick_size,%.17g\ntick_value,%.17g\ncontract_size,%.17g\n"
                                   "volume_min,%.17g\nvolume_step,%.17g\nvolume_max,%.17g\nstart_time,%I64d\nfirst_m1_bar,%I64d\n"
                                   "trading,%d\nhtf_mode,%d\nsl_buffer_points,%I64d\nmax_sl_points,%I64d\ntp_mode,%d\ntp_rr,%.17g\n"
                                   "liq_min_rr,%.17g\nrisk_percent,%.17g\nmax_delay_seconds,%d\nmagic,%I64d\n"
                                   "lot_mode,%d\nfixed_lot,%.17g\nmax_risk_percent,%.17g\n",
                                   m_symbol, m_digits, m_point, SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_SIZE),
                                   SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_VALUE),
                                   SymbolInfoDouble(m_symbol, SYMBOL_TRADE_CONTRACT_SIZE),
                                   SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN), SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_STEP),
                                   SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MAX), (long)m_startTime, (long)m_eng.FirstBarTime(),
                                   m_cfg.trading ? 1 : 0, (int)m_cfg.htfMode, m_cfg.bufferPoints, m_cfg.maxSlPoints,
                                   (int)m_cfg.tpMode, m_cfg.rr, m_cfg.liqMinRR, m_cfg.riskPercent, m_cfg.maxDelaySeconds,
                                   m_cfg.magic, (int)m_cfg.lotMode, m_cfg.fixedLot, m_cfg.maxRiskPercent));
   FileWriteString(h, StringFormat("m1_bars,%I64d\nsweeps,%d\nsweeps_alive,%I64d\nsweeps_linked,%I64d\nsweeps_consumed_dead,%I64d\n"
                                   "sweeps_invalidated,%I64d\nsweeps_before_start,%I64d\nchochs_m1,%d\nchochs_unlinked,%I64d\n"
                                   "setups,%I64d\nsetups_open,%I64d\nsetups_superseded,%I64d\nsetups_sweep_invalidated,%I64d\n"
                                   "setups_triggered,%I64d\nsignals,%d\n",
                                   m_eng.BarsProcessed(), m_eng.SweepCount(), swStatus[SSW_ALIVE], swStatus[SSW_LINKED],
                                   swStatus[SSW_CONSUMED_DEAD], swStatus[SSW_INVALIDATED], swStatus[SSW_BEFORE_START],
                                   m_eng.SetupCount(), m_eng.ChochsUnlinked(), linked, ends[SETUP_OPEN], ends[SETUP_SUPERSEDED],
                                   ends[SETUP_SWEEP_INVALIDATED], ends[SETUP_TRIGGERED], m_eng.SignalCount()));
   for(int s = 0; s < EXEC_PENDING; s++)
      FileWriteString(h, StringFormat("exec_%s,%I64d\n", ExecStatusToString((ENUM_EXEC_STATUS)s), m_execCount[s]));
   FileWriteString(h, StringFormat("trades_closed,%d\nsum_r,%.4f\nanomalies,%I64d\ndata_alerts,%I64d\nsource_resets,%I64d\n",
                                   m_trades, m_sumR, m_eng.Anomalies(), m_dataAlerts, m_sourceResets));
   //--- v0.10.0: Research
   FileWriteString(h, StringFormat("end_time,%I64d\nm1_warmup_end,%I64d\nh4_warmup_end,%I64d\nh1_warmup_end,%I64d\n"
                                   "candidates_logged,%d\nshadow_rows,%I64d\nshadow_sl,%I64d\nshadow_tp,%I64d\nshadow_end,%I64d\n",
                                   (long)TimeCurrent(), m_chM1 != NULL ? (long)m_chM1.WarmupEndTime() : 0,
                                   m_chHtf[0] != NULL ? (long)m_chHtf[0].WarmupEndTime() : 0,
                                   m_chHtf[1] != NULL ? (long)m_chHtf[1].WarmupEndTime() : 0, m_eng.CandidateLogCount(),
                                   m_shadowRows, m_shadowClosed[VEXIT_SL], m_shadowClosed[VEXIT_TP], m_shadowClosed[VEXIT_END]));
   FileWriteString(h, StringFormat("tester,%d\naccount_server,%s\naccount_company,%s\naccount_currency,%s\naccount_leverage,%I64d\n"
                                   "account_trade_mode,%I64d\ninitial_balance,%.2f\nfinal_balance,%.2f\n",
                                   (int)MQLInfoInteger(MQL_TESTER), AccountInfoString(ACCOUNT_SERVER),
                                   AccountInfoString(ACCOUNT_COMPANY), AccountInfoString(ACCOUNT_CURRENCY),
                                   AccountInfoInteger(ACCOUNT_LEVERAGE), AccountInfoInteger(ACCOUNT_TRADE_MODE), m_initialBalance,
                                   AccountInfoDouble(ACCOUNT_BALANCE)));
   FileWriteString(h, StringFormat("swap_long,%.17g\nswap_short,%.17g\nswap_mode,%I64d\nswap_rollover3days,%I64d\ncalc_mode,%I64d\n"
                                   "stops_level,%I64d\nfreeze_level,%I64d\nspread_float,%I64d\nspread_current,%I64d\n"
                                   "margin_initial,%.17g\nfilling_mode,%I64d\n",
                                   SymbolInfoDouble(m_symbol, SYMBOL_SWAP_LONG), SymbolInfoDouble(m_symbol, SYMBOL_SWAP_SHORT),
                                   SymbolInfoInteger(m_symbol, SYMBOL_SWAP_MODE), SymbolInfoInteger(m_symbol, SYMBOL_SWAP_ROLLOVER3DAYS),
                                   SymbolInfoInteger(m_symbol, SYMBOL_TRADE_CALC_MODE), SymbolInfoInteger(m_symbol, SYMBOL_TRADE_STOPS_LEVEL),
                                   SymbolInfoInteger(m_symbol, SYMBOL_TRADE_FREEZE_LEVEL), SymbolInfoInteger(m_symbol, SYMBOL_SPREAD_FLOAT),
                                   SymbolInfoInteger(m_symbol, SYMBOL_SPREAD), SymbolInfoDouble(m_symbol, SYMBOL_MARGIN_INITIAL),
                                   SymbolInfoInteger(m_symbol, SYMBOL_FILLING_MODE)));
   FileWriteString(h, m_runInfo);
   if(m_configFromPanel)
      FileWriteString(h, StringFormat("config_source,PANEL\nconfig_changes,%d\n", m_configChanges));
   FileClose(h);
  }

//--- v0.10.0: velas M1 con spread y volumen desde el arranque (calidad de datos, costes y modelo nulo de Research)
void CEntryFeed::WriteMarket(void)
  {
   const int h = FileOpen(m_prefix + "_m1_market.csv", FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h == INVALID_HANDLE)
      return;
   FileWriteString(h, "time,open,high,low,close,spread,tick_volume\n");
   const datetime end = TimeCurrent();
   for(datetime from = m_startTime - m_startTime % 60; from < end; from += 30 * 86400)
     {
      const datetime to = (datetime)MathMin((long)end - 1, (long)from + 30 * 86400 - 1);
      MqlRates r[];
      const int n = CopyRates(m_symbol, PERIOD_M1, from, to, r);
      for(int i = 0; i < n; i++)
         if(r[i].time >= from && r[i].time <= to && r[i].time + 60 <= end)
            FileWriteString(h, StringFormat("%I64d,%s,%s,%s,%s,%d,%I64d\n", (long)r[i].time, DoubleToString(r[i].open, m_digits),
                                            DoubleToString(r[i].high, m_digits), DoubleToString(r[i].low, m_digits),
                                            DoubleToString(r[i].close, m_digits), r[i].spread, r[i].tick_volume));
     }
   FileClose(h);
  }

#endif // SMARTMONEYEA_ENTRYFEED_MQH
//+------------------------------------------------------------------+
