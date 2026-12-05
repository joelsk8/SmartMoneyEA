//+------------------------------------------------------------------+
//|                                                    EntryFeed.mqh |
//|                                               SmartMoneyEA v0.9.0 |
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
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_ENTRYFEED_MQH
#define SMARTMONEYEA_ENTRYFEED_MQH

#include <Trade\Trade.mqh>
#include "ConfirmationFeed.mqh"
#include "SweepFeed.mqh"
#include "SetupEngine.mqh"
#include "EntryRisk.mqh"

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
   datetime          closeTime;
   double            exitPrice;
   string            exitReason;
   double            profit;
   double            commission;
   double            swap;
  };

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
   CChochEngine     *m_chHtf[2];        // H4, H1
   long              m_seenSw[ENTRY_SWEEP_TF];
   datetime          m_lastSw[ENTRY_SWEEP_TF];
   long              m_seenCh, m_seenFv, m_seenHtf[2];
   datetime          m_lastCh, m_lastFv, m_lastHtf[2];
   long              m_seenInv, m_seenLink;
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
   int               m_fhSig, m_fhTrade;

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
   int               LevelsAsOf(const int direction, const datetime t, LiqLevel &out[]) const;
   bool              PositionOpen(void);
   void              CloseTrade(void);
   void              WriteTrade(const TradeRow &t);
   bool              OppositeChochBetween(const int dir, const datetime from, const datetime to);
   bool              FvgInvalidatedBetween(const datetime bar3, const datetime from, const datetime to);
   void              OpenExport(void);

public:
                     CEntryFeed(void);
                    ~CEntryFeed(void);
   bool              Init(const string symbol, const int digits, const EntryConfig &cfg, const bool exportCsv,
                          const string exportTag, CConfirmationFeed *cf);
   bool              AddSweepSource(CSweepFeed *sweep);
   bool              SetSources(CChochFeed *chochM1, CFvgFeed *fvgM1, CChochFeed *chochH4, CChochFeed *chochH1);

   //--- CConfirmationBarListener
   virtual datetime  CfGateLimit(void);
   virtual void      OnCfM1Bar(const MqlRates &bar, const datetime closeTime);
   virtual void      OnCfM5Bar(const MqlRates &bar, const datetime closeTime);

   //--- Llamar al principio de cada tick: reintentos de orden y gestión de la posición abierta (§14.4)
   void              Manage(void);
   void              Finish(void);

   CSetupEngine     *Engine(void) { return(GetPointer(m_eng)); }
   long              ExecCount(const ENUM_EXEC_STATUS s) const { return(m_execCount[s]); }
   int               Trades(void) const { return(m_trades); }
   double            SumR(void) const { return(m_sumR); }
   long              SourceResets(void) const { return(m_sourceResets); }
   long              DataAlerts(void) const { return(m_dataAlerts); }
  };

//+------------------------------------------------------------------+
CEntryFeed::CEntryFeed(void)
   : m_symbol(""), m_digits(0), m_point(0.0), m_initialized(false), m_startTime(0), m_cf(NULL), m_swCount(0),
     m_chM1(NULL), m_fvM1(NULL), m_seenCh(0), m_seenFv(0), m_lastCh(0), m_lastFv(0), m_seenInv(0), m_seenLink(0),
     m_seenSig(0), m_sourceResets(0), m_dataAlerts(0), m_pSwPos(0), m_pChPos(0), m_pFvPos(0), m_hasPending(false),
     m_hasTrade(false), m_trades(0), m_sumR(0.0), m_export(false), m_prefix(""), m_fhSig(INVALID_HANDLE),
     m_fhTrade(INVALID_HANDLE)
  {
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
  }

bool CEntryFeed::Init(const string symbol, const int digits, const EntryConfig &cfg, const bool exportCsv,
                      const string exportTag, CConfirmationFeed *cf)
  {
   m_initialized = false;
   if(cf == NULL || cfg.rr <= 0.0 || cfg.liqMinRR < 0.0 || cfg.riskPercent <= 0.0 || cfg.bufferPoints < 0 ||
      cfg.maxSlPoints < 0 || cfg.deviationPoints < 0 || cfg.maxDelaySeconds < 0)
     {
      Print("CEntryFeed::Init - parámetros inválidos");
      return(false);
     }
   m_symbol = symbol;
   m_digits = digits;
   m_point  = SymbolInfoDouble(symbol, SYMBOL_POINT);
   m_cfg    = cfg;
   if(!m_eng.Init(digits, m_point, cfg.htfMode))
      return(false);
   m_cf = cf;
   m_cf.SetListener(GetPointer(this));
   m_startTime = TimeCurrent();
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
      if(type < 0 || (inclusive ? best > t : best >= t))
         break;
      bool ok = true;
      if(type == 0)
         ok = m_eng.AddSweep(m_pSw[m_pSwPos++]);
      else if(type == 1)
         ok = m_eng.AddChoch(m_pCh[m_pChPos++]);
      else
         m_eng.AddFvg(m_pFv[m_pFvPos++]);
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
      Execute(row);
     }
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
   row.riskMoney = row.balance * m_cfg.riskPercent / 100.0;
   double profit = 0.0;
   if(OrderCalcProfit(type, m_symbol, 1.0, entry, sl, profit) && profit < 0.0)
      row.lossPerLot = -profit;
   else
     {
      const double tickSize = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_SIZE);
      const double tickValue = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_VALUE);
      row.lossPerLot = (tickSize > 0.0) ? row.plan.slDistPoints * m_point / tickSize * tickValue : 0.0;
     }
   row.lots = LotsForRisk(row.riskMoney, row.lossPerLot, SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_STEP),
                          SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN), SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MAX),
                          row.capped);
   if(row.lots <= 0.0)
     {
      row.exec = EXEC_LOT_BELOW_MIN;
      return;
     }
   double margin = 0.0;
   if(OrderCalcMargin(type, m_symbol, row.lots, entry, margin) && margin > AccountInfoDouble(ACCOUNT_MARGIN_FREE))
     {
      row.exec = EXEC_NO_MARGIN;
      return;
     }
   if(!m_cfg.trading)
     {
      row.exec = EXEC_SIGNAL_ONLY;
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
   m_hasTrade = (ticket != 0);
   if(ticket == 0)
      m_dataAlerts++;
  }

void CEntryFeed::Finalize(SignalRow &row)
  {
   m_execCount[row.exec]++;
   if(m_cfg.log)
      PrintFormat("[ENTRY] setup %d %s %s -> %s %s | Sweep %s#%d extremo=%s | entrada=%s SL=%s TP=%s lote=%.2f",
                  row.sig.setupId, row.sig.direction > 0 ? "BUY" : "SELL", TimeToString(row.sig.time),
                  SignalStatusToString(row.sig.status), ExecStatusToString(row.exec), EnumToString(row.sig.sweepTimeframe),
                  row.sig.sweepUnitId, DoubleToString(Px(row.sig.extremePoints), m_digits),
                  row.quoted ? DoubleToString(Px(row.plan.entryPoints), m_digits) : "-",
                  row.quoted ? DoubleToString(Px(row.plan.slPoints), m_digits) : "-",
                  row.quoted ? DoubleToString(Px(row.plan.tpPoints), m_digits) : "-", row.lots);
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
      FileWriteString(m_fhSig, StringFormat("%I64d,%I64d,%I64d,%I64d,%I64d,%I64d,%I64d,%I64d,%I64d,%s,%d,%.2f,%.2f,%.6f,%.2f,%d,%I64u\n",
                                            row.quote.bidPoints, row.quote.askPoints, row.plan.spreadPoints,
                                            row.quote.stopsLevelPoints, row.plan.entryPoints, row.plan.slPoints, row.plan.tpPoints,
                                            row.plan.slDistPoints, row.plan.tpDistPoints,
                                            row.plan.liqIndex >= 0 ? EnumToString(row.tpLiqTf) : "", row.tpLiqUnit, row.balance,
                                            row.riskMoney, row.lossPerLot, row.lots, row.capped ? 1 : 0, row.ticket));
   else
      FileWriteString(m_fhSig, ",,,,,,,,,,,,,,,,\n");
   FileFlush(m_fhSig);
  }

//+------------------------------------------------------------------+
//| Gestión (§14.3, §14.4): reintentos y posición abierta              |
//+------------------------------------------------------------------+
void CEntryFeed::Manage(void)
  {
   if(!m_initialized)
      return;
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
         m_tr.mfePoints = MathMax(m_tr.mfePoints, fav);
         m_tr.maePoints = MathMax(m_tr.maePoints, -fav);
        }
      return;
     }
   CloseTrade();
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
      m_tr.mfePoints = MathMax(m_tr.mfePoints, fav);
      m_tr.maePoints = MathMax(m_tr.maePoints, -fav);
     }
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
                                           "%.2f,%.2f,%.2f,%.4f,%.4f,%.4f,%.4f,%I64d,%d,%d,%d,%.2f\n",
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
                                           nextR100 / 100.0));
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
   if(m_fhSig == INVALID_HANDLE || m_fhTrade == INVALID_HANDLE)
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
                   "tp_liq_timeframe,tp_liq_unit_id,balance,risk_money,loss_per_lot,lots,lot_capped,ticket\n");
   FileWriteString(m_fhTrade, "setup_id,ticket,direction,status,signal_time,open_time,entry_req_points,entry_price,sl_price,tp_price,"
                   "sl_dist_points,lots,balance,risk_money,loss_per_lot,spread_points,close_time,exit_price,exit_reason,profit,"
                   "commission,swap,r_price,r_money,mfe_r,mae_r,duration_seconds,crossed_weekend,opposite_choch_m1,"
                   "fvg_invalidated,next_liq_r\n");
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
   if(!m_export)
      return;
   if(m_fhSig != INVALID_HANDLE)
      FileClose(m_fhSig);
   if(m_fhTrade != INVALID_HANDLE)
      FileClose(m_fhTrade);
   m_fhSig = m_fhTrade = INVALID_HANDLE;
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
                      "candidates_spent,end_reason,end_time\n");
      for(int i = 0; i < m_eng.SetupCount(); i++)
        {
         SetupRecord r;
         m_eng.GetSetup(i, r);
         if(!r.linked)
            continue;                                   // solo los CHOCH vinculados a un Sweep son setups
         linked++;
         ends[r.endReason]++;
         FileWriteString(h, StringFormat("%d,%d,%I64d,%I64d,%s,%d,%d,%d,%I64d,%d,%d,%s,%I64d,%d,%d,%d,%s,%I64d\n", r.id,
                                         r.direction, (long)r.chochBarTime, (long)r.chochConfirmedAt,
                                         DoubleToString(r.chochLevel, m_digits), r.chochInWarmup ? 1 : 0, r.htfH4AtChoch,
                                         r.htfH1AtChoch, (long)r.linkedAt, r.sweepCount, r.refSweepSeq,
                                         EnumToString(r.refTimeframe), r.refExtremePoints, r.candidates,
                                         r.candidatesInvalidated, r.candidatesSpent, SetupEndToString(r.endReason),
                                         (long)r.endTime));
        }
      FileClose(h);
     }
   h = FileOpen(m_prefix + "_entry_meta.csv", flags);
   if(h == INVALID_HANDLE)
      return;
   FileWriteString(h, "key,value\n");
   FileWriteString(h, StringFormat("symbol,%s\ndigits,%d\npoint,%.17g\ntick_size,%.17g\ntick_value,%.17g\ncontract_size,%.17g\n"
                                   "volume_min,%.17g\nvolume_step,%.17g\nvolume_max,%.17g\nstart_time,%I64d\nfirst_m1_bar,%I64d\n"
                                   "trading,%d\nhtf_mode,%d\nsl_buffer_points,%I64d\nmax_sl_points,%I64d\ntp_mode,%d\ntp_rr,%.17g\n"
                                   "liq_min_rr,%.17g\nrisk_percent,%.17g\nmax_delay_seconds,%d\nmagic,%I64d\n",
                                   m_symbol, m_digits, m_point, SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_SIZE),
                                   SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_VALUE),
                                   SymbolInfoDouble(m_symbol, SYMBOL_TRADE_CONTRACT_SIZE),
                                   SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN), SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_STEP),
                                   SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MAX), (long)m_startTime, (long)m_eng.FirstBarTime(),
                                   m_cfg.trading ? 1 : 0, (int)m_cfg.htfMode, m_cfg.bufferPoints, m_cfg.maxSlPoints,
                                   (int)m_cfg.tpMode, m_cfg.rr, m_cfg.liqMinRR, m_cfg.riskPercent, m_cfg.maxDelaySeconds,
                                   m_cfg.magic));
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
   FileClose(h);
  }

#endif // SMARTMONEYEA_ENTRYFEED_MQH
//+------------------------------------------------------------------+
