//+------------------------------------------------------------------+
//|                                                  VisualModel.mqh |
//|                                               SmartMoneyEA v0.13.0|
//|                                                                  |
//|  Diagnóstico visual (definitions.md §14.8): traduce lo que YA han  |
//|  producido los motores a elementos dibujables y a las filas del    |
//|  panel. SOLO LECTURA: no detecta, no recalcula y no decide nada.   |
//|  Todo se reconstruye desde el historial de los motores, así que    |
//|  cambiar de timeframe o borrar los objetos no pierde información.  |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_VISUALMODEL_MQH
#define SMARTMONEYEA_VISUALMODEL_MQH

#include "EntryFeed.mqh"
#include "VisualTypes.mqh"

#define DIAG_FVG_KEEP   200      // FVG por timeframe cuyo estado se sigue
#define DIAG_SCAN_BACK  500      // Sweeps y setups recientes que se revisan
#define DIAG_STEPS      8

enum ENUM_DIAG_STEP
  {
   DST_LIQUIDITY = 0,
   DST_SWEEP,
   DST_CHOCH,
   DST_DISP,
   DST_FVG,
   DST_MITIGATION,
   DST_ENGULFING,
   DST_ENTRY
  };

struct DiagConfig
  {
   bool              htf, liquidity, sweeps, choch, disp, fvg, mitigation, engulfing, entries, panel;
   bool              onlyCurrentTf;
   bool              testerTabs;         // pestañas de otros timeframes en el Tester visual
   int               maxEvents;          // por tipo y timeframe
   int               maxLevels;          // niveles de liquidez vigentes por lado y timeframe
  };

struct DiagFvg
  {
   FvgEvent          ev;
   datetime          mitigatedAt;        // cierre de la vela M1 que mitiga (0 = no)
   datetime          mitigationBar;
   datetime          invalidatedAt;
  };

//--- Candidatos (FVG M1) de un setup, contados desde el registro de CSetupEngine
struct DiagCandidates
  {
   int               total;
   int               active;
   int               activeMitigated;
  };

struct DiagChain
  {
   bool              has;
   bool              open;               // sigue viva
   int               setupId;            // 0 = solo hay Sweep, sin CHOCH todavía
   int               dir;
   int               sweepSeq;
   ENUM_TIMEFRAMES   sweepTf;
   datetime          chochBar;
   ENUM_DIAG_STATE   st[DIAG_STEPS];
   string            note;               // por qué terminó, o qué falta
  };

struct DiagRow
  {
   string            name;
   string            value;
   ENUM_DIAG_STATE   state;
  };

struct DiagLastEvent
  {
   datetime          time;
   string            text;
   int               dir;
   double            price;
  };

struct DiagPanelData
  {
   DiagRow           rows[DIAG_TF_COUNT];
   DiagChain         chain;
   DiagLastEvent     last;
   string            htfMode;
  };

//+------------------------------------------------------------------+
//| Funciones puras (TestVisualDiagnostics)                           |
//+------------------------------------------------------------------+
string DiagStepName(const int s)
  {
   const string n[DIAG_STEPS] = { "Liquidez", "Sweep", "CHOCH", "Displacement", "FVG", "Mitigación", "Engulfing", "Entrada" };
   return(n[s]);
  }

//--- resultado de una señal: el del motor de entrada, sin interpretar
ENUM_DIAG_STATE DiagExecState(const ENUM_SIGNAL_STATUS sig, const ENUM_EXEC_STATUS exec)
  {
   if(sig != SIG_TRIGGERED)
      return(DS_REJECTED);
   switch(exec)
     {
      case EXEC_OPENED:      return(DS_EXECUTED);
      case EXEC_SIGNAL_ONLY: return(DS_SIGNAL_ONLY);
      case EXEC_HISTORICAL:  return(DS_SIGNAL_ONLY);
      case EXEC_PENDING:     return(DS_WAIT);
      default:               break;
     }
   return(DS_REJECTED);
  }

string DiagExecText(const ENUM_SIGNAL_STATUS sig, const ENUM_EXEC_STATUS exec)
  {
   if(sig == SIG_REJECTED_WARMUP)
      return("en calentamiento");
   if(sig == SIG_REJECTED_HTF)
      return("H4/H1 no coinciden");
   switch(exec)
     {
      case EXEC_OPENED:          return("orden ejecutada");
      case EXEC_SIGNAL_ONLY:     return("solo señal (trading desactivado)");
      case EXEC_HISTORICAL:      return("anterior al arranque del EA");
      case EXEC_STALE:           return("señal tardía");
      case EXEC_POSITION_OPEN:   return("ya había una posición abierta");
      case EXEC_PRICE_BEYOND_SL: return("precio más allá del SL");
      case EXEC_SL_TOO_CLOSE:    return("SL demasiado cerca");
      case EXEC_SL_TOO_FAR:      return("SL mayor que el máximo");
      case EXEC_TP_TOO_CLOSE:    return("TP demasiado cerca");
      case EXEC_NO_LIQUIDITY:    return("sin liquidez para el TP");
      case EXEC_LIQ_TOO_CLOSE:   return("liquidez del TP muy cerca");
      case EXEC_LOT_BELOW_MIN:   return("lote menor que el mínimo");
      case EXEC_NO_MARGIN:       return("margen insuficiente");
      case EXEC_ORDER_FAILED:    return("la orden falló");
      case EXEC_RISK_ABOVE_MAX:  return("riesgo mayor que el tope");
      case EXEC_PAUSED:          return("pausa activa");
      case EXEC_PENDING:         return("enviando la orden");
      default:                   break;
     }
   return(ExecStatusToString(exec));
  }

//--- por qué un setup vinculado terminó sin señal (SetupNoEntryReason)
string DiagEndText(const SetupRecord &r)
  {
   const string why = SetupNoEntryReason(r);
   string t = "sin Engulfing M5";
   if(why == "NO_DISPLACEMENT")
      t = "sin Displacement";
   else if(why == "NO_FVG")
      t = "sin FVG";
   else if(why == "FVG_WITHOUT_DISPLACEMENT")
      t = "FVG sin Displacement";
   else if(why == "CANDIDATES_INVALIDATED")
      t = "FVG invalidadas";
   else if(why == "NOT_MITIGATED")
      t = "FVG sin mitigar";
   else if(why == "ENGULFING_BEFORE_LINK")
      t = "Engulfing antes del Sweep";
   return((r.endReason == SETUP_SUPERSEDED ? "nuevo CHOCH M1: " : "extremo del Sweep superado: ") + t);
  }

//--- cadena de un setup vinculado. hasSig: disparó; exec solo es válido con hasSig
void DiagChainFromSetup(const SetupRecord &r, const DiagCandidates &c, const bool hasSig, const ENUM_SIGNAL_STATUS sig,
                        const ENUM_EXEC_STATUS exec, DiagChain &ch)
  {
   ch.has      = true;
   ch.open     = (r.endReason == SETUP_OPEN);
   ch.setupId  = r.id;
   ch.dir      = r.direction;
   ch.sweepSeq = r.refSweepSeq;
   ch.sweepTf  = r.refTimeframe;
   ch.chochBar = r.chochBarTime;
   ch.note     = "";
   for(int i = 0; i < DIAG_STEPS; i++)
      ch.st[i] = DS_WAIT;
   ch.st[DST_LIQUIDITY] = DS_CONFIRMED;
   ch.st[DST_SWEEP]     = DS_CONFIRMED;
   ch.st[DST_CHOCH]     = DS_CONFIRMED;
   if(r.dispSeen > 0 || r.candidates > 0)
      ch.st[DST_DISP] = DS_CONFIRMED;
   if(r.endReason == SETUP_TRIGGERED)
     {
      ch.st[DST_DISP]       = DS_CONFIRMED;
      ch.st[DST_FVG]        = DS_CONFIRMED;
      ch.st[DST_MITIGATION] = DS_MITIGATED;
      ch.st[DST_ENGULFING]  = DS_CONFIRMED;
      ch.st[DST_ENTRY]      = hasSig ? DiagExecState(sig, exec) : DS_WAIT;
      ch.note               = hasSig ? DiagExecText(sig, exec) : "";
      return;
     }
   if(c.active > 0)
      ch.st[DST_FVG] = DS_DETECTED;
   else if(c.total > 0)
      ch.st[DST_FVG] = DS_INVALID;           // ninguna puede disparar ya (invalidada o gastada)
   if(c.activeMitigated > 0)
      ch.st[DST_MITIGATION] = DS_MITIGATED;
   if(!ch.open)
     {
      ch.st[DST_ENTRY] = DS_INVALID;
      ch.note          = DiagEndText(r);
      return;
     }
   for(int i = DST_DISP; i < DIAG_STEPS; i++)
      if(ch.st[i] == DS_WAIT || ch.st[i] == DS_INVALID)
        {
         ch.note = "falta " + (i == DST_FVG && ch.st[i] == DS_INVALID ? "otra FVG" : DiagStepName(i));
         break;
        }
  }

string DiagTrendText(const ENUM_STRUCTURE_TREND t)
  {
   return(t == STRUCT_TREND_UP ? "ALCISTA ↑" : (t == STRUCT_TREND_DOWN ? "BAJISTA ↓" : "SIN DEFINIR"));
  }

//+------------------------------------------------------------------+
class CDiagModel
  {
private:
   DiagConfig        m_cfg;
   string            m_symbol;
   int               m_digits;
   double            m_point;
   CStructureFeed   *m_feed[DIAG_TF_COUNT];
   CChochEngine     *m_choch[DIAG_TF_COUNT];
   CDisplacementEngine *m_disp[DIAG_TF_COUNT];
   CFvgEngine       *m_fvg[DIAG_TF_COUNT];
   CSweepEngine     *m_sweep[DIAG_TF_COUNT];  // solo H1, M30 y M15
   CMitigationEngine *m_mit;
   CEngulfingEngine *m_eng;
   CEntryFeed       *m_entry;
   CSetupEngine     *m_setup;

   //--- estado de los FVG recientes
   struct FvgRing
     {
      DiagFvg        a[];
      long           seen;
     };
   FvgRing           m_ring[DIAG_TF_COUNT];
   int               m_seenMit, m_seenInv;

   //--- unidades de liquidez vigentes, releídas solo cuando su motor procesa una vela
   struct LevelCache
     {
      SweepUnit      u[];
      long           bars;
     };
   LevelCache        m_levels[DIAG_TF_COUNT];

   DiagItem          m_items[];
   int               m_n;
   DiagPanelData     m_panel;
   datetime          m_chainFvg[];            // FVG candidatas de la cadena mostrada

   double            Px(const long pts) const { return(NormalizeDouble(pts * m_point, m_digits)); }
   string            Ps(const double p) const { return(DoubleToString(p, m_digits)); }
   string            Hm(const datetime t) const { return(TimeToString(t, TIME_MINUTES)); }
   string            Dt(const datetime t) const { return(TimeToString(t, TIME_DATE | TIME_MINUTES)); }
   int               Mask(const int focus) const { return(m_cfg.onlyCurrentTf ? focus : DIAG_ALL_TF); }
   void              Add(const string id, const ENUM_DIAG_CLASS cls, const ENUM_DIAG_SHAPE shape, const ENUM_TIMEFRAMES tf,
                         const int mask, const int dir, const ENUM_DIAG_STATE state, const bool strong, const datetime t1,
                         const double p1, const datetime t2, const double p2, const string text, const string tip);
   void              Last(const datetime t, const string text, const int dir, const double price);
   void              LoadFvgs(const int i);
   void              SyncFvgs(void);
   int               FindFvg(const int i, const datetime bar3) const;
   void              SyncLevels(const int i);
   bool              FindSetupSweep(const SweepEvent &ev, SetupSweep &out) const;
   bool              FindView(const int setupId, EntryView &out) const;
   void              Candidates(const int setupId, DiagCandidates &c, const bool collect);
   void              BuildChain(void);
   void              BuildRows(void);
   void              AddStructure(const int i);
   void              AddLiquidity(const int i, const double price);
   void              AddSweeps(const int i);
   void              AddChochs(const int i);
   void              AddDisplacements(const int i);
   void              AddFvgs(const int i);
   void              AddEngulfings(void);
   void              AddLinks(void);
   void              AddEntries(void);

public:
                     CDiagModel(void);
   void              Setup(const string symbol, const int digits, const DiagConfig &cfg);
   bool              SetTimeframe(const ENUM_TIMEFRAMES tf, CStructureFeed *feed, CChochEngine *choch, CDisplacementEngine *disp,
                                  CFvgEngine *fvg);
   bool              SetSweep(CSweepEngine *sweep);
   void              SetChain(CConfirmationFeed *confirm, CEntryFeed *entry);

   //--- cambia cuando algún motor ha avanzado. Barato: se llama en cada tick
   long              Stamp(void);
   void              Build(const double price);
   int               Count(void) const { return(m_n); }
   void              Get(const int i, DiagItem &out) const { out = m_items[i]; }
   void              GetPanel(DiagPanelData &out) const { out = m_panel; }
  };

CDiagModel::CDiagModel(void)
   : m_symbol(""), m_digits(0), m_point(0.0), m_mit(NULL), m_eng(NULL), m_entry(NULL), m_setup(NULL), m_seenMit(0), m_seenInv(0), m_n(0)
  {
   ZeroMemory(m_cfg);
   for(int i = 0; i < DIAG_TF_COUNT; i++)
     {
      m_feed[i]  = NULL;
      m_choch[i] = NULL;
      m_disp[i]  = NULL;
      m_fvg[i]   = NULL;
      m_sweep[i] = NULL;
      m_ring[i].seen   = 0;
      m_levels[i].bars = -1;
     }
  }

void CDiagModel::Setup(const string symbol, const int digits, const DiagConfig &cfg)
  {
   m_symbol  = symbol;
   m_digits  = digits;
   m_point   = SymbolInfoDouble(symbol, SYMBOL_POINT);
   m_cfg     = cfg;
   m_seenMit = m_seenInv = 0;
   m_n       = 0;
   for(int i = 0; i < DIAG_TF_COUNT; i++)
     {
      ArrayFree(m_ring[i].a);
      m_ring[i].seen = 0;
      ArrayFree(m_levels[i].u);
      m_levels[i].bars = -1;
     }
  }

bool CDiagModel::SetTimeframe(const ENUM_TIMEFRAMES tf, CStructureFeed *feed, CChochEngine *choch, CDisplacementEngine *disp, CFvgEngine *fvg)
  {
   const int i = DiagTfIndex(tf);
   if(i < 0)
      return(false);
   m_feed[i]  = feed;
   m_choch[i] = choch;
   m_disp[i]  = disp;
   m_fvg[i]   = fvg;
   return(true);
  }

bool CDiagModel::SetSweep(CSweepEngine *sweep)
  {
   const int i = (sweep == NULL) ? -1 : DiagTfIndex(sweep.Timeframe());
   if(i < 0)
      return(false);
   m_sweep[i] = sweep;
   return(true);
  }

void CDiagModel::SetChain(CConfirmationFeed *confirm, CEntryFeed *entry)
  {
   m_mit   = confirm.Mitigation();
   m_eng   = confirm.Engulfing();
   m_entry = entry;
   m_setup = entry.Engine();
  }

long CDiagModel::Stamp(void)
  {
   long s = m_mit.BarsProcessed() + m_eng.BarsProcessed() + m_entry.ViewVersion() * 1000003;
   for(int i = 0; i < DIAG_TF_COUNT; i++)
     {
      s += m_fvg[i].BarsProcessed();
      if(m_sweep[i] != NULL)
         s += m_sweep[i].BarsProcessed();
     }
   return(s);
  }

void CDiagModel::Add(const string id, const ENUM_DIAG_CLASS cls, const ENUM_DIAG_SHAPE shape, const ENUM_TIMEFRAMES tf, const int mask,
                     const int dir, const ENUM_DIAG_STATE state, const bool strong, const datetime t1, const double p1, const datetime t2,
                     const double p2, const string text, const string tip)
  {
   if(m_n >= ArraySize(m_items))
      ArrayResize(m_items, m_n + 256);
   m_items[m_n].id     = id;
   m_items[m_n].cls    = cls;
   m_items[m_n].shape  = shape;
   m_items[m_n].tf     = tf;
   m_items[m_n].mask   = mask;
   m_items[m_n].dir    = dir;
   m_items[m_n].state  = state;
   m_items[m_n].strong = strong;
   m_items[m_n].t1     = t1;
   m_items[m_n].p1     = p1;
   m_items[m_n].t2     = t2;
   m_items[m_n].p2     = p2;
   m_items[m_n].text   = text;
   m_items[m_n].tip    = tip;
   m_n++;
  }

//--- último evento; en un empate gana el eslabón posterior de la cadena (se llama en ese orden)
void CDiagModel::Last(const datetime t, const string text, const int dir, const double price)
  {
   if(t < m_panel.last.time)
      return;
   m_panel.last.time  = t;
   m_panel.last.text  = text;
   m_panel.last.dir   = dir;
   m_panel.last.price = price;
  }

//+------------------------------------------------------------------+
//| Estado de los FVG: FvgEngine da la zona; MitigationEngine, el     |
//| resto. Se incorporan solo los eventos nuevos.                     |
//+------------------------------------------------------------------+
int CDiagModel::FindFvg(const int i, const datetime bar3) const
  {
   for(int k = ArraySize(m_ring[i].a) - 1; k >= 0 && m_ring[i].a[k].ev.bar3Time >= bar3; k--)
      if(m_ring[i].a[k].ev.bar3Time == bar3)
         return(k);
   return(-1);
  }

void CDiagModel::LoadFvgs(const int i)
  {
   const long total = m_fvg[i].TotalEvents();
   if(total < m_ring[i].seen)                         // el motor se reconstruyó: se relee todo
     {
      for(int j = 0; j < DIAG_TF_COUNT; j++)
        {
         ArrayFree(m_ring[j].a);
         m_ring[j].seen = 0;
        }
      m_seenMit = m_seenInv = 0;
     }
   for(long q = MathMax(m_ring[i].seen, total - DIAG_FVG_KEEP); q < total; q++)
     {
      DiagFvg f;
      if(!m_fvg[i].GetEvent((int)(total - 1 - q), f.ev))
         continue;
      f.mitigatedAt = f.mitigationBar = f.invalidatedAt = 0;
      const int n = ArraySize(m_ring[i].a);
      ArrayResize(m_ring[i].a, n + 1, DIAG_FVG_KEEP);
      m_ring[i].a[n] = f;
     }
   m_ring[i].seen = total;
   const int excess = ArraySize(m_ring[i].a) - DIAG_FVG_KEEP;
   if(excess > 0)
      ArrayRemove(m_ring[i].a, 0, excess);
  }

void CDiagModel::SyncFvgs(void)
  {
   for(int i = 0; i < DIAG_TF_COUNT; i++)
      LoadFvgs(i);
   for(int i = 0; i < DIAG_TF_COUNT; i++)              // una reconstrucción vacía los anteriores
      if(m_ring[i].seen == 0)
         LoadFvgs(i);
   for(; m_seenMit < m_mit.MitigationCount(); m_seenMit++)
     {
      MitigationEvent e;
      if(!m_mit.GetMitigation(m_seenMit, e))
         continue;
      const int i = DiagTfIndex(e.fvgTimeframe), k = (i < 0) ? -1 : FindFvg(i, e.fvgBar3Time);
      if(k >= 0)
        {
         m_ring[i].a[k].mitigatedAt   = e.confirmedAt;
         m_ring[i].a[k].mitigationBar = e.barTime;
        }
     }
   for(; m_seenInv < m_mit.InvalidationCount(); m_seenInv++)
     {
      InvalidationEvent e;
      if(!m_mit.GetInvalidation(m_seenInv, e))
         continue;
      const int i = DiagTfIndex(e.fvgTimeframe), k = (i < 0) ? -1 : FindFvg(i, e.fvgBar3Time);
      if(k >= 0)
         m_ring[i].a[k].invalidatedAt = e.confirmedAt;
     }
  }

void CDiagModel::SyncLevels(const int i)
  {
   if(m_sweep[i] == NULL || m_sweep[i].BarsProcessed() == m_levels[i].bars)
      return;
   m_levels[i].bars = m_sweep[i].BarsProcessed();
   ArrayResize(m_levels[i].u, 0, 256);
   int left = m_sweep[i].OpenUnitCount();
   for(int id = m_sweep[i].UnitCount(); id >= 1 && left > 0; id--)
     {
      SweepUnit u;
      if(!m_sweep[i].GetUnitById(id, u) || u.crossed || u.activeUntil != 0)
         continue;
      left--;
      const int n = ArraySize(m_levels[i].u);
      ArrayResize(m_levels[i].u, n + 1, 256);
      m_levels[i].u[n] = u;
     }
  }

//+------------------------------------------------------------------+
//| Cadena                                                            |
//+------------------------------------------------------------------+
bool CDiagModel::FindSetupSweep(const SweepEvent &ev, SetupSweep &out) const
  {
   for(int k = m_setup.SweepCount() - 1, n = 0; k >= 0 && n < DIAG_SCAN_BACK; k--, n++)
      if(m_setup.GetSweep(k, out) && out.timeframe == ev.timeframe && out.unitId == ev.unitId && out.barTime == ev.barTime)
         return(true);
   return(false);
  }

bool CDiagModel::FindView(const int setupId, EntryView &out) const
  {
   for(int k = m_entry.ViewCount() - 1; k >= 0; k--)
      if(m_entry.GetView(k, out) && out.setupId == setupId)
         return(true);
   return(false);
  }

void CDiagModel::Candidates(const int setupId, DiagCandidates &c, const bool collect)
  {
   c.total = c.active = c.activeMitigated = 0;
   for(int k = m_setup.CandidateLogCount() - 1; k >= 0; k--)
     {
      CandidateLog g;
      if(!m_setup.GetCandidateLog(k, g) || g.setupId < setupId)
         break;                                        // el registro está ordenado por setup
      if(g.setupId != setupId)
         continue;
      c.total++;
      if(g.status == CAND_ACTIVE)
        {
         c.active++;
         if(g.mitigatedAt != 0)
            c.activeMitigated++;
        }
      if(collect)
        {
         const int n = ArraySize(m_chainFvg);
         ArrayResize(m_chainFvg, n + 1, 32);
         m_chainFvg[n] = g.bar3Time;
        }
     }
  }

//--- La cadena mostrada: el setup vinculado abierto; si no hay, lo más reciente entre el último setup
//    vinculado ya terminado y un Sweep que sigue esperando su CHOCH M1
void CDiagModel::BuildChain(void)
  {
   ArrayResize(m_chainFvg, 0, 32);
   DiagChain ch;
   ch.has  = false;
   ch.open = false;
   ch.setupId = ch.dir = ch.sweepSeq = 0;
   ch.sweepTf  = PERIOD_CURRENT;
   ch.chochBar = 0;
   ch.note     = m_mit.BarsProcessed() == 0 ? "sin datos: esperando el primer tick del mercado" : "esperando un Sweep";
   for(int i = 0; i < DIAG_STEPS; i++)
      ch.st[i] = DS_WAIT;

   SetupRecord r;
   ZeroMemory(r);
   bool hasSetup = false;
   for(int k = m_setup.SetupCount() - 1, n = 0; k >= 0 && n < DIAG_SCAN_BACK && !hasSetup; k--, n++)
      hasSetup = m_setup.GetSetup(k, r) && r.linked;
   SetupSweep w;
   ZeroMemory(w);
   bool hasSweep = false;
   if(!hasSetup || r.endReason != SETUP_OPEN)
      for(int k = m_setup.SweepCount() - 1, n = 0; k >= 0 && n < DIAG_SCAN_BACK && !hasSweep; k--, n++)
         hasSweep = m_setup.GetSweep(k, w) && w.status == SSW_ALIVE && (!hasSetup || w.confirmedAt > r.endTime);
   if(hasSweep)
     {
      ch.has      = true;
      ch.open     = true;
      ch.dir      = w.direction;
      ch.sweepSeq = w.seq;
      ch.sweepTf  = w.timeframe;
      ch.st[DST_LIQUIDITY] = DS_CONFIRMED;
      ch.st[DST_SWEEP]     = DS_DETECTED;
      ch.note = "falta CHOCH M1 " + DiagArrow(w.direction);
     }
   else if(hasSetup)
     {
      DiagCandidates c;
      Candidates(r.id, c, true);
      EntryView v;
      const bool hasView = (r.endReason == SETUP_TRIGGERED) && FindView(r.id, v);
      DiagChainFromSetup(r, c, r.endReason == SETUP_TRIGGERED, hasView ? v.sig : SIG_TRIGGERED, hasView ? v.exec : EXEC_PENDING, ch);
     }
   else
      for(int i = 0; i < DIAG_TF_COUNT; i++)
         if(ArraySize(m_levels[i].u) > 0)
            ch.st[DST_LIQUIDITY] = DS_DETECTED;
   m_panel.chain = ch;
  }

void CDiagModel::BuildRows(void)
  {
   const DiagChain ch = m_panel.chain;
   const ENUM_HTF_MODE mode = m_setup.HtfMode();
   m_panel.htfMode = (mode == HTF_H4_AND_H1) ? "H4 y H1" : (mode == HTF_H4_ONLY ? "solo H4" : (mode == HTF_H1_ONLY ? "solo H1" : "sin filtro"));
   const string names[DIAG_TF_COUNT] = { "TENDENCIA", "CONTEXTO", "LIQUIDEZ", "LIQUIDEZ", "ENGULFING", "ENTRADA" };
   ENUM_STRUCTURE_TREND h4 = STRUCT_TREND_UNDEFINED;
   for(int i = 0; i < DIAG_TF_COUNT; i++)
     {
      m_panel.rows[i].name = names[i];
      if(i <= 1)
        {
         const ENUM_STRUCTURE_TREND t = m_feed[i].Engine().Trend();
         string v = DiagTrendText(t);
         if(i == 0)
            h4 = t;
         else if(t != STRUCT_TREND_UNDEFINED && h4 != STRUCT_TREND_UNDEFINED)
            v += (t == h4) ? " igual que H4" : " contra H4";
         m_panel.rows[i].value = v;
         m_panel.rows[i].state = (t == STRUCT_TREND_UNDEFINED) ? DS_WAIT : (i == 1 && t != h4 ? DS_DETECTED : DS_CONFIRMED);
        }
      else if(i <= 3)
        {
         int up = 0, dn = 0;
         for(int k = 0; k < ArraySize(m_levels[i].u); k++)
            if(m_levels[i].u[k].side == SWING_HIGH)
               up++;
            else
               dn++;
         const bool swept = ch.has && ch.open && ch.sweepTf == DiagTf(i);
         m_panel.rows[i].value = swept ? "SWEEP " + DiagArrow(ch.dir) + " " + DiagStateText(ch.st[DST_SWEEP])
                                       : (up + dn > 0 ? StringFormat("DETECTADA %d sup / %d inf", up, dn) : DiagStateText(DS_WAIT));
         m_panel.rows[i].state = swept ? DS_CONFIRMED : (up + dn > 0 ? DS_DETECTED : DS_WAIT);
        }
      else
        {
         const ENUM_DIAG_STATE s = ch.st[i == 4 ? DST_ENGULFING : DST_ENTRY];
         m_panel.rows[i].value = DiagStateText(s) + (ch.has && s != DS_WAIT ? " " + DiagSide(ch.dir) : "");
         m_panel.rows[i].state = s;
        }
     }
  }

//+------------------------------------------------------------------+
//| Elementos                                                         |
//+------------------------------------------------------------------+
void CDiagModel::AddStructure(const int i)
  {
   const ENUM_TIMEFRAMES tf = DiagTf(i);
   const string tn = DiagTfName(tf);
   CStructureEngine *e = m_feed[i].Engine();
   const int mask = Mask(1 << i);
   for(int k = 0; k < m_cfg.maxEvents; k++)
     {
      StructureSwing s;
      if(!e.GetSequenceSwing(k, s))
         break;
      const int d = (s.swing.type == SWING_HIGH) ? +1 : -1;
      const string lb = (s.swing.label == STRUCTURE_NONE) ? (d > 0 ? "SH" : "SL") : StructureLabelToString(s.swing.label);
      Add(StringFormat("ST_%s_%I64d_%d", tn, (long)s.swing.time, d), DC_SWING, DSH_TEXT, tf, mask, d, DS_CONFIRMED, false, s.swing.time,
          s.swing.price, s.swing.time, s.swing.price, lb, StringFormat("Estructura %s: %s %s (%s)", tn, lb, Ps(s.swing.price), Dt(s.swing.time)));
     }
   for(int d = -1; d <= 1; d += 2)
     {
      StructureSwing s;
      if(!e.GetLastStructuralSwing(d > 0 ? SWING_HIGH : SWING_LOW, s) || s.broken)
         continue;
      Add(StringFormat("SL_%s_%d", tn, d), DC_STRUCT_LEVEL, DSH_SEGMENT, tf, mask, d, DS_DETECTED, false, s.swing.time, s.swing.price, 0,
          s.swing.price, StringFormat("%s %s %s", d > 0 ? "SH" : "SL", tn, Ps(s.swing.price)), "Último nivel estructural sin romper");
     }
   for(int k = 0, n = 0; k < e.EventCount() && n < m_cfg.maxEvents; k++)
     {
      StructureEvent v;
      if(!e.GetEvent(k, v))
         break;
      if(v.type != STRUCT_EVENT_BOS && v.type != STRUCT_EVENT_INITIAL)
         continue;                                     // las contrarias son los CHOCH
      n++;
      Add(StringFormat("BO_%s_%I64d_%d", tn, (long)v.barTime, v.direction), DC_BOS, DSH_SEGMENT, tf, mask, v.direction, DS_CONFIRMED, false,
          v.levelTime, v.level, v.barTime, v.level, (v.type == STRUCT_EVENT_BOS ? "BOS " : "INICIO ") + DiagArrow(v.direction),
          StringFormat("%s %s: rompe %s en %s", tn, v.type == STRUCT_EVENT_BOS ? "BOS" : "ruptura inicial", Ps(v.level), Dt(v.barTime)));
     }
  }

//--- los maxLevels niveles vigentes más próximos al precio, por lado
void CDiagModel::AddLiquidity(const int i, const double price)
  {
   const ENUM_TIMEFRAMES tf = DiagTf(i);
   const string tn = DiagTfName(tf);
   for(int d = -1; d <= 1; d += 2)
     {
      int used[];
      for(int n = 0; n < m_cfg.maxLevels; n++)
        {
         int best = -1;
         for(int k = 0; k < ArraySize(m_levels[i].u); k++)
           {
            if((m_levels[i].u[k].side == SWING_HIGH) != (d > 0))
               continue;
            bool taken = false;
            for(int j = 0; j < ArraySize(used) && !taken; j++)
               taken = (used[j] == k);
            if(!taken && (best < 0 || MathAbs(m_levels[i].u[k].level - price) < MathAbs(m_levels[i].u[best].level - price)))
               best = k;
           }
         if(best < 0)
            break;
         ArrayResize(used, n + 1, 16);
         used[n] = best;
         const SweepUnit u = m_levels[i].u[best];
         const string kind = (u.kind == SWEEP_UNIT_POOL) ? StringFormat("%s x%d", d > 0 ? "EQH" : "EQL", u.memberCount) : (d > 0 ? "HIGH" : "LOW");
         Add(StringFormat("LQ_%s_%d", tn, u.id), DC_LIQ, DSH_SEGMENT, tf, Mask(1 << i), d, DS_DETECTED, false, u.swingTime, u.level, 0, u.level,
             StringFormat("LIQ %s %s %s", d > 0 ? "SUP" : "INF", tn, Ps(u.level)),
             StringFormat("Liquidez %s %s (%s), vigente desde %s, sin barrer", d > 0 ? "superior" : "inferior", tn, kind, Dt(u.activeFrom)));
        }
     }
  }

void CDiagModel::AddSweeps(const int i)
  {
   const ENUM_TIMEFRAMES tf = DiagTf(i);
   const string tn = DiagTfName(tf);
   for(int k = 0; k < m_cfg.maxEvents; k++)
     {
      SweepEvent e;
      if(!m_sweep[i].GetEvent(k, e))
         break;
      const int d = (e.side == SWING_LOW) ? +1 : -1;         // dirección de entrada que habilita (§10)
      SetupSweep w;
      const bool found = FindSetupSweep(e, w);
      ENUM_DIAG_STATE st = DS_DETECTED;
      string what = "sin procesar todavía por la entrada";
      if(found)
         switch(w.status)
           {
            case SSW_ALIVE:         what = "esperando CHOCH M1"; break;
            case SSW_LINKED:        st = DS_CONFIRMED; what = StringFormat("vinculado al setup #%d", w.setupId); break;
            case SSW_INVALIDATED:   st = DS_INVALID; what = "invalidado: el precio superó su extremo"; break;
            case SSW_CONSUMED_DEAD: st = DS_INVALID; what = "su CHOCH M1 ya había terminado"; break;
            case SSW_BEFORE_START:  st = DS_INVALID; what = "anterior a los datos M1 del EA"; break;
           }
      const bool strong = found && m_panel.chain.has && w.seq == m_panel.chain.sweepSeq;
      const datetime at = found ? w.extremeBarTime : e.barTime;
      const double   ex = (d > 0) ? e.low : e.high;
      const int mask = Mask((1 << i) | DiagBit(PERIOD_M1) | (strong ? DiagBit(PERIOD_M5) : 0));
      const string id = StringFormat("%s_%d", tn, e.unitId);
      if(k == 0)
         Last(e.confirmedAt, "SWEEP " + tn, d, e.level);
      Add("SWL_" + id, DC_SWEEP, DSH_SEGMENT, tf, mask, d, st, strong, MathMin(e.unitActiveFrom, at), e.level, at, e.level, "",
          StringFormat("Nivel barrido %s %s", tn, Ps(e.level)));
      Add("SW_" + id, DC_SWEEP, DSH_MARK, tf, mask, d, st, strong, at, ex, at, ex, "SWEEP " + DiagArrow(d) + " " + tn,
          StringFormat("Sweep %s de %s (nivel %s), confirmado %s: %s", tn, d > 0 ? "liquidez inferior -> BUY" : "liquidez superior -> SELL",
                       Ps(e.level), Dt(e.confirmedAt), what));
     }
  }

void CDiagModel::AddChochs(const int i)
  {
   const ENUM_TIMEFRAMES tf = DiagTf(i);
   const string tn = DiagTfName(tf);
   for(int k = 0; k < m_cfg.maxEvents; k++)
     {
      ChochEvent e;
      if(!m_choch[i].GetEvent(k, e))
         break;
      const bool strong = (tf == PERIOD_M1 && m_panel.chain.chochBar == e.barTime && m_panel.chain.dir == e.direction);
      if(k == 0 && tf == PERIOD_M1)
         Last(e.confirmedAt, "CHOCH M1", e.direction, e.level);
      Add(StringFormat("CH_%s_%I64d_%d", tn, (long)e.barTime, e.direction), DC_CHOCH, DSH_SEGMENT, tf,
          Mask((1 << i) | (strong ? DiagBit(PERIOD_M5) : 0)), e.direction, DS_CONFIRMED, strong, e.brokenSwingTime, e.level, e.barTime, e.level,
          StringFormat("CHOCH %s %s %s", DiagArrow(e.direction), Ps(e.level), Hm(e.barTime)),
          StringFormat("CHOCH %s %s: cierra más allá de %s el %s%s", tn, e.direction > 0 ? "alcista" : "bajista", Ps(e.level), Dt(e.barTime),
                       e.inWarmup ? " (calentamiento)" : ""));
     }
  }

void CDiagModel::AddDisplacements(const int i)
  {
   const ENUM_TIMEFRAMES tf = DiagTf(i);
   const string tn = DiagTfName(tf);
   for(int k = 0; k < m_cfg.maxEvents; k++)
     {
      DisplacementEvent e;
      if(!m_disp[i].GetEvent(k, e))
         break;
      const bool strong = (tf == PERIOD_M1 && e.linked && m_panel.chain.chochBar == e.chochBarTime && e.direction == m_panel.chain.dir);
      if(k == 0 && tf == PERIOD_M1)
         Last(e.confirmedAt, "DISPLACEMENT M1", e.direction, e.close);
      Add(StringFormat("DP_%s_%I64d", tn, (long)e.barTime), DC_DISP, DSH_MARK, tf, Mask(1 << i), e.direction, DS_CONFIRMED, strong, e.barTime,
          e.open, e.barTime, e.open, StringFormat("DISP %s", DiagArrow(e.direction)),
          StringFormat("Displacement %s %s: cuerpo %.2f x ATR (k=%.2f), %s", tn, DiagArrow(e.direction), e.bodyAtr, e.k,
                       e.linked ? "ligado al CHOCH de " + Dt(e.chochBarTime) : "sin CHOCH ligado"));
     }
  }

void CDiagModel::AddFvgs(const int i)
  {
   const ENUM_TIMEFRAMES tf = DiagTf(i);
   const string tn = DiagTfName(tf);
   const int size = ArraySize(m_ring[i].a);
   for(int k = size - 1, n = 0; k >= 0; k--, n++)
     {
      const DiagFvg f = m_ring[i].a[k];
      bool strong = false;                             // las candidatas de la cadena se muestran aunque no sean de las últimas
      for(int j = 0; j < ArraySize(m_chainFvg) && tf == PERIOD_M1 && !strong; j++)
         strong = (m_chainFvg[j] == f.ev.bar3Time);
      if(n >= m_cfg.maxEvents && !strong)
        {
         if(tf != PERIOD_M1 || ArraySize(m_chainFvg) == 0 || f.ev.bar3Time < m_chainFvg[ArraySize(m_chainFvg) - 1])
            break;
         continue;
        }
      const ENUM_DIAG_STATE st = (f.invalidatedAt != 0) ? DS_INVALID : (f.mitigatedAt != 0 ? DS_MITIGATED : DS_DETECTED);
      const string name = (st == DS_INVALID) ? "INVALIDADA" : (st == DS_MITIGATED ? "MITIGADA" : "ACTIVA");
      const int d = f.ev.direction, mask = Mask((1 << i) | (strong ? DiagBit(PERIOD_M5) : 0));
      const string key = StringFormat("%s_%I64d", tn, (long)f.ev.bar3Time);
      if(tf == PERIOD_M1 && k == size - 1)
         Last(f.ev.confirmedAt, "FVG M1", d, f.ev.midpoint);
      if(m_cfg.fvg)
         Add("FV_" + key, DC_FVG, DSH_ZONE, tf, mask, d, st, strong, f.ev.bar2Time, f.ev.top, f.invalidatedAt, f.ev.bottom,
             StringFormat("FVG %s %s %s", tn, DiagArrow(d), name),
             StringFormat("FVG %s %s %s-%s, confirmada %s: %s%s", tn, d > 0 ? "alcista" : "bajista", Ps(f.ev.bottom), Ps(f.ev.top),
                          Dt(f.ev.confirmedAt), name, strong ? StringFormat(" (candidata del setup #%d)", m_panel.chain.setupId) : ""));
      if(f.mitigatedAt == 0)
         continue;
      const double edge = (d > 0) ? f.ev.top : f.ev.bottom;
      if(tf == PERIOD_M1)
         Last(f.mitigatedAt, "MITIGACIÓN FVG M1", d, edge);
      if(m_cfg.mitigation)
         Add("MT_" + key, DC_MITIGATION, DSH_MARK, tf, mask, d, DS_MITIGATED, strong, f.mitigationBar, edge, f.mitigationBar, edge, "MITIG",
             StringFormat("Mitigación de la FVG %s de %s: primer toque de %s el %s", tn, Dt(f.ev.bar3Time), Ps(edge), Dt(f.mitigationBar)));
     }
  }

//--- Confirmaciones de la §9 sobre FVG M1, las que usa la entrada. Una vela puede confirmar varias FVG: una marca por vela
void CDiagModel::AddEngulfings(void)
  {
   datetime prev = 0;
   for(int k = m_eng.LinkCount() - 1, n = 0; k >= 0 && n < m_cfg.maxEvents; k--)
     {
      EngulfingLink e;
      if(!m_eng.GetLink(k, e))
         break;
      if(e.fvgTimeframe != PERIOD_M1 || e.ordinal != 1 || e.engulfingBarTime == prev)
         continue;
      prev = e.engulfingBarTime;
      n++;
      bool strong = false;
      for(int j = 0; j < ArraySize(m_chainFvg) && !strong; j++)
         strong = (m_chainFvg[j] == e.fvgBar3Time);
      EngulfingEvent g;
      ZeroMemory(g);
      bool ok = false;
      for(int q = m_eng.EngulfingCount() - 1; q >= 0 && !ok; q--)
        {
         ok = m_eng.GetEngulfing(q, g) && g.barTime == e.engulfingBarTime;
         if(!ok && g.barTime < e.engulfingBarTime)
            break;
        }
      if(!ok)
         continue;
      const double p = (e.direction > 0) ? g.low : g.high;
      if(n == 1)
         Last(e.engulfingConfirmedAt, "ENGULFING M5", e.direction, g.close);
      Add(StringFormat("EN_%I64d", (long)e.engulfingBarTime), DC_ENGULFING, DSH_MARK, PERIOD_M5, Mask(DiagBit(PERIOD_M5) | DiagBit(PERIOD_M1)),
          e.direction, DS_CONFIRMED, strong, e.engulfingBarTime, p, e.engulfingBarTime, p,
          StringFormat("ENGULFING %s %s", DiagSide(e.direction), Hm(e.engulfingBarTime)),
          StringFormat("Engulfing M5 %s de %s, confirma la FVG M1 de %s", DiagSide(e.direction), Dt(e.engulfingBarTime), Dt(e.fvgBar3Time)));
     }
  }

//--- Unión Sweep -> CHOCH -> FVG -> Engulfing de los últimos setups que dispararon y de la cadena abierta
void CDiagModel::AddLinks(void)
  {
   int n = 0;
   for(int k = m_setup.SetupCount() - 1, q = 0; k >= 0 && q < DIAG_SCAN_BACK && n < m_cfg.maxEvents; k--, q++)
     {
      SetupRecord r;
      if(!m_setup.GetSetup(k, r) || !r.linked || (r.endReason != SETUP_TRIGGERED && r.id != m_panel.chain.setupId))
         continue;
      n++;
      SetupSweep w;
      if(!m_setup.GetSweep(r.refSweepSeq - 1, w))
         continue;
      const bool strong = (r.id == m_panel.chain.setupId);
      const int mask = Mask(DiagBit(PERIOD_M1) | DiagBit(PERIOD_M5));
      const string tip = StringFormat("Cadena del setup #%d %s", r.id, DiagSide(r.direction));
      Add(StringFormat("LK_%d_1", r.id), DC_LINK, DSH_SEGMENT, PERIOD_M1, mask, r.direction, DS_CONFIRMED, strong, w.extremeBarTime,
          Px(w.extremePoints), r.chochBarTime, r.chochLevel, "", tip + ": Sweep -> CHOCH");
      if(r.endReason != SETUP_TRIGGERED)
         continue;
      for(int s = m_setup.SignalCount() - 1; s >= 0; s--)
        {
         EntrySignal g;
         if(!m_setup.GetSignal(s, g) || g.setupId < r.id)
            break;
         if(g.setupId != r.id)
            continue;
         const double mid = Px((g.fvgTopPoints + g.fvgBottomPoints) / 2);
         Add(StringFormat("LK_%d_2", r.id), DC_LINK, DSH_SEGMENT, PERIOD_M1, mask, r.direction, DS_CONFIRMED, strong, r.chochBarTime,
             r.chochLevel, g.fvgBar3Time, mid, "", tip + ": CHOCH -> FVG");
         Add(StringFormat("LK_%d_3", r.id), DC_LINK, DSH_SEGMENT, PERIOD_M1, mask, r.direction, DS_CONFIRMED, strong, g.fvgBar3Time, mid,
             g.time, g.signalPrice, "", tip + ": FVG -> Engulfing");
         break;
        }
     }
  }

void CDiagModel::AddEntries(void)
  {
   const int mask = Mask(DiagBit(PERIOD_M1) | DiagBit(PERIOD_M5) | DiagBit(PERIOD_M15));
   for(int k = m_entry.ViewCount() - 1, n = 0; k >= 0 && n < m_cfg.maxEvents; k--, n++)
     {
      EntryView v;
      if(!m_entry.GetView(k, v))
         break;
      const ENUM_DIAG_STATE st = DiagExecState(v.sig, v.exec);
      const bool opened = (v.exec == EXEC_OPENED), strong = (v.setupId == m_panel.chain.setupId);
      const datetime t = opened && v.openTime != 0 ? v.openTime : v.time;
      const double   p = v.entry > 0.0 ? v.entry : v.signalPrice;
      const string side = DiagSide(v.direction), id = IntegerToString(v.setupId);
      string text = side + " " + Ps(p) + " " + Hm(t);
      if(st == DS_REJECTED)
         text = side + " no: " + DiagExecText(v.sig, v.exec);
      else if(v.exec == EXEC_HISTORICAL)
         text = side + " histórica " + Hm(t);
      else if(!opened)
         text = "SEÑAL " + text;
      string tip = (v.setupId == 0) ? "Posición abierta recuperada al arrancar el EA"
                                    : StringFormat("Setup #%d %s, señal %s: cadena completa, %s", v.setupId, side, Dt(v.time), DiagExecText(v.sig, v.exec));
      if(v.closeTime != 0)
         tip += StringFormat(". Cerrada por %s en %s (%s)", v.exitReason, Ps(v.exitPrice), Dt(v.closeTime));
      if(n == 0)
         Last(v.time, opened ? "ENTRADA" : (st == DS_REJECTED ? "SEÑAL RECHAZADA" : "SEÑAL"), v.direction, p);
      if(m_cfg.entries)
         Add("E_" + id, DC_ENTRY, DSH_MARK, PERIOD_M1, mask, v.direction, st, strong, t, p, t, p, text, tip);
      if(!m_cfg.entries || v.sl <= 0.0 || v.tp <= 0.0 || (!opened && v.exec != EXEC_SIGNAL_ONLY))
         continue;
      //--- una señal sin orden no tiene cierre real: se dibuja un tramo fijo de una hora
      const datetime end = opened ? v.closeTime : t + 3600;
      Add("EL_" + id, DC_LEVEL_ENTRY, DSH_SEGMENT, PERIOD_M1, mask, v.direction, st, strong, t, v.entry, end, v.entry, "ENTRADA " + Ps(v.entry), tip);
      Add("ES_" + id, DC_LEVEL_SL, DSH_SEGMENT, PERIOD_M1, mask, v.direction, st, strong, t, v.sl, end, v.sl, "SL " + Ps(v.sl), tip);
      Add("ET_" + id, DC_LEVEL_TP, DSH_SEGMENT, PERIOD_M1, mask, v.direction, st, strong, t, v.tp, end, v.tp,
          StringFormat("TP %s %.2f R%s", Ps(v.tp), v.rr, v.tpMode == TP_NEXT_LIQUIDITY && DiagTfIndex(v.tpLiqTf) >= 0 ? " liquidez " + DiagTfName(v.tpLiqTf) : ""), tip);
     }
  }

void CDiagModel::Build(const double price)
  {
   m_n = 0;
   m_panel.last.time  = 0;
   m_panel.last.text  = "ninguno";
   m_panel.last.dir   = 0;
   m_panel.last.price = 0.0;
   SyncFvgs();
   for(int i = 0; i < DIAG_TF_COUNT; i++)
      SyncLevels(i);
   BuildChain();
   BuildRows();
   //--- orden de la cadena: en un empate de hora, el último evento es el eslabón posterior
   for(int i = 0; i < 2 && m_cfg.htf; i++)
      AddStructure(i);
   for(int i = 0; i < DIAG_TF_COUNT; i++)
      if(m_sweep[i] != NULL)
        {
         if(m_cfg.liquidity)
            AddLiquidity(i, price);
         if(m_cfg.sweeps)
            AddSweeps(i);
        }
   for(int i = 0; i < DIAG_TF_COUNT; i++)
     {
      if(m_cfg.choch)
         AddChochs(i);
      if(m_cfg.disp)
         AddDisplacements(i);
      if(m_cfg.fvg || m_cfg.mitigation)
         AddFvgs(i);
     }
   if(m_cfg.engulfing)
      AddEngulfings();
   if(m_cfg.entries)
      AddLinks();
   AddEntries();
  }

#endif // SMARTMONEYEA_VISUALMODEL_MQH
//+------------------------------------------------------------------+
