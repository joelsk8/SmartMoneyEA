//+------------------------------------------------------------------+
//|                                        TestVisualDiagnostics.mq5 |
//|                                                     SmartMoneyEA |
//|  Tests de v0.13.0 (§14.8): textos y estados, cadena a partir de un |
//|  SetupRecord, archivo de las pestañas del Tester y objetos del     |
//|  gráfico (sin duplicados, sin restos).                             |
//|  Que la estrategia no cambia y el cambio de timeframe se prueban   |
//|  de extremo a extremo (docs/changelog.md).                         |
//+------------------------------------------------------------------+
#property script_show_inputs false

#include <SmartMoneyEA\VisualDiagnostics.mqh>

int g_ok[4], g_fail[4];          // 0 tipos, 1 cadena, 2 reinicio, 3 objetos

void Check(const int group, const bool cond, const string name)
  {
   if(cond)
      g_ok[group]++;
   else
     {
      g_fail[group]++;
      PrintFormat("FAIL: %s", name);
     }
  }

void TestTypes(void)
  {
   for(int i = 0; i < DIAG_TF_COUNT; i++)
     {
      Check(0, DiagTfIndex(DiagTf(i)) == i, "índice de timeframe " + DiagTfName(DiagTf(i)));
      Check(0, DiagViewBit(DiagTf(i)) == 1 << i, "vista de " + DiagTfName(DiagTf(i)));
     }
   Check(0, DiagTfIndex(PERIOD_D1) == -1 && DiagBit(PERIOD_D1) == 0, "D1 no es de la estrategia");
   Check(0, DiagViewBit(PERIOD_D1) == DiagBit(PERIOD_H4), "un gráfico D1 muestra lo de H4");
   Check(0, DiagViewBit(PERIOD_M10) == DiagBit(PERIOD_M5), "un gráfico M10 muestra lo de M5");
   Check(0, DiagViewBit(PERIOD_M2) == DiagBit(PERIOD_M1), "un gráfico M2 muestra lo de M1");

   DiagItem d, e;
   d.id = "FV_M1_1";
   d.cls = DC_FVG;
   d.shape = DSH_ZONE;
   d.tf = PERIOD_M1;
   d.mask = 48;
   d.dir = -1;
   d.state = DS_MITIGATED;
   d.strong = true;
   d.t1 = D'2025.01.07 15:30';
   d.t2 = 0;
   d.p1 = 2650.12;
   d.p2 = 2649.5;
   d.text = "FVG";
   d.tip = "x";
   Check(0, DiagDecode(DiagEncode(d), e), "la línea se lee");
   Check(0, e.cls == d.cls && e.shape == d.shape && e.mask == d.mask && e.dir == d.dir && e.state == d.state && e.t1 == d.t1 && e.t2 == d.t2 &&
         MathAbs(e.p1 - d.p1) < 1e-9 && MathAbs(e.p2 - d.p2) < 1e-9, "ida y vuelta del archivo");
   Check(0, !DiagDecode("", e) && !DiagDecode("1,2,3", e), "línea incompleta rechazada");
   e = d;
   Check(0, DiagSame(d, e), "iguales");
   e.state = DS_INVALID;
   Check(0, !DiagSame(d, e), "un cambio de estado se redibuja");

   Check(0, DiagExecState(SIG_TRIGGERED, EXEC_OPENED) == DS_EXECUTED, "abierta = EJECUTADO");
   Check(0, DiagExecState(SIG_TRIGGERED, EXEC_SIGNAL_ONLY) == DS_SIGNAL_ONLY, "sin trading = SOLO SEÑAL");
   Check(0, DiagExecState(SIG_TRIGGERED, EXEC_PENDING) == DS_WAIT, "orden pendiente = ESPERANDO");
   Check(0, DiagExecState(SIG_REJECTED_HTF, EXEC_NOT_TRIGGERED) == DS_REJECTED, "HTF en contra = RECHAZADO");
   Check(0, DiagExecState(SIG_TRIGGERED, EXEC_SL_TOO_FAR) == DS_REJECTED, "SL lejano = RECHAZADO");
   for(int s = 0; s <= EXEC_PENDING; s++)
      Check(0, DiagExecText(SIG_TRIGGERED, (ENUM_EXEC_STATUS)s) != "" && StringLen(DiagExecText(SIG_TRIGGERED, (ENUM_EXEC_STATUS)s)) <= 50, StringFormat("texto del resultado %d", s));
   for(int c = 0; c <= DC_LEVEL_TP; c++)
      for(int st = 0; st <= DS_REJECTED; st++)
        {
         const int a = DiagColorIndex((ENUM_DIAG_CLASS)c, +1, (ENUM_DIAG_STATE)st), b = DiagColorIndex((ENUM_DIAG_CLASS)c, -1, (ENUM_DIAG_STATE)st);
         Check(0, a >= 0 && a < DIAG_COLORS && b >= 0 && b < DIAG_COLORS, StringFormat("color de la clase %d estado %d", c, st));
        }
  }

//--- patrón de estados, un carácter por eslabón: . espera, D, C, M, I, E, S, R
string Pattern(const DiagChain &c)
  {
   const string k = ".DCMIESR";
   string s = "";
   for(int i = 0; i < DIAG_STEPS; i++)
      s += StringSubstr(k, (int)c.st[i], 1);
   return(s);
  }

void Chain(const string want, const string name, const SetupRecord &r, const int total, const int active, const int mitigated,
           const ENUM_SIGNAL_STATUS sig = SIG_TRIGGERED, const ENUM_EXEC_STATUS exec = EXEC_PENDING)
  {
   DiagCandidates c;
   c.total = total;
   c.active = active;
   c.activeMitigated = mitigated;
   DiagChain ch;
   DiagChainFromSetup(r, c, r.endReason == SETUP_TRIGGERED, sig, exec, ch);
   Check(1, Pattern(ch) == want, StringFormat("%s: %s, esperado %s", name, Pattern(ch), want));
   Check(1, StringLen(ch.note) <= 52, name + ": la nota cabe en el panel");
  }

void TestChain(void)
  {
   SetupRecord r;
   ZeroMemory(r);
   r.id = 7;
   r.direction = 1;
   r.linked = true;
   r.refTimeframe = PERIOD_M15;
   r.endReason = SETUP_OPEN;
   Chain("CCC.....", "vinculado", r, 0, 0, 0);
   r.dispSeen = 1;
   Chain("CCCC....", "con displacement", r, 0, 0, 0);
   r.candidates = 1;
   Chain("CCCCD...", "FVG activa", r, 1, 1, 0);
   Chain("CCCCI...", "única FVG invalidada, sigue abierto", r, 1, 0, 0);
   r.candidatesMitigated = 1;
   Chain("CCCCDM..", "FVG mitigada", r, 1, 1, 1);
   r.endReason = SETUP_TRIGGERED;
   Chain("CCCCCMCE", "ejecutada", r, 1, 1, 1, SIG_TRIGGERED, EXEC_OPENED);
   Chain("CCCCCMCS", "solo señal", r, 1, 1, 1, SIG_TRIGGERED, EXEC_SIGNAL_ONLY);
   Chain("CCCCCMCR", "rechazada por HTF", r, 1, 1, 1, SIG_REJECTED_HTF, EXEC_NOT_TRIGGERED);
   Chain("CCCCCMC.", "orden pendiente", r, 1, 1, 1, SIG_TRIGGERED, EXEC_PENDING);
   r.endReason = SETUP_SWEEP_INVALIDATED;
   Chain("CCCCDM.I", "invalidado sin engulfing", r, 1, 1, 1);
   r.endReason = SETUP_SUPERSEDED;
   r.dispSeen = 0;
   r.candidates = r.candidatesMitigated = 0;
   Chain("CCC....I", "sustituido por otro CHOCH", r, 0, 0, 0);
   Check(1, StringFind(DiagEndText(r), "sin Displacement") > 0, "motivo del fin");
  }

//--- la causa del fallo de v0.12.0: el segundo OnInit no podía volver a registrar las fuentes
void TestReinit(void)
  {
   static CMarketStructure ms[DIAG_TF_COUNT];
   static CStructureFeed sf[DIAG_TF_COUNT];
   static CChochFeed cf[DIAG_TF_COUNT];
   static CDisplacementFeed df[DIAG_TF_COUNT];
   static CFvgFeed ff[DIAG_TF_COUNT];
   static CLiquidityFeed lf[3];
   static CSweepFeed wf[3];
   static CConfirmationFeed conf;
   static CEntryFeed entry;
   EntryConfig ec;
   ZeroMemory(ec);
   ec.htfMode = HTF_H4_AND_H1;
   ec.rr = 2.0;
   ec.liqMinRR = 1.0;
   ec.riskPercent = 1.0;
   ec.deviationPoints = 50;
   ec.maxDelaySeconds = 60;
   ec.magic = 99887766;
   ec.lotMode = LOT_RISK_PERCENT;
   ec.fixedLot = 0.01;
   ec.maxRiskPercent = 2.0;
   for(int pass = 1; pass <= 3; pass++)
     {
      bool ok = true;
      for(int i = 0; i < DIAG_TF_COUNT; i++)
         ok = ok && ms[i].Init(_Symbol, DiagTf(i), 2, 500, 200) && sf[i].Init(GetPointer(ms[i]), 200, 200) &&
              cf[i].Init(GetPointer(sf[i]), _Digits, false, "t") && df[i].Init(GetPointer(cf[i]), 1.0, false) && ff[i].Init(GetPointer(df[i]), false);
      Check(2, ok, StringFormat("motores, arranque %d", pass));
      ok = conf.Init(_Symbol, _Digits, false, "t");
      for(int i = 0; i < DIAG_TF_COUNT; i++)
         ok = ok && conf.AddSource(GetPointer(cf[i]), GetPointer(ff[i]));
      Check(2, ok, StringFormat("fuentes de la confirmación, arranque %d", pass));
      ok = entry.Init(_Symbol, _Digits, ec, false, "t", GetPointer(conf)) &&
           entry.SetSources(GetPointer(cf[5]), GetPointer(ff[5]), GetPointer(cf[0]), GetPointer(cf[1]));
      for(int j = 0; j < 3; j++)
         ok = ok && lf[j].Init(_Symbol, DiagTf(j + 1), 2, 0.1, 500, 500, false, "t") && wf[j].Init(GetPointer(lf[j]), false) &&
              entry.AddSweepSource(GetPointer(wf[j]));
      Check(2, ok, StringFormat("fuentes de la entrada, arranque %d", pass));
      Check(2, entry.ViewCount() == 0 && entry.Trades() == 0 && entry.Engine().SignalCount() == 0 && conf.Mitigation().MitigationCount() == 0,
            StringFormat("estado limpio, arranque %d", pass));
     }

   //--- objetos: motores sin eventos -> solo el panel; actualizar no crea objetos nuevos; al destruir no queda nada
   DiagConfig c;
   ZeroMemory(c);
   c.htf = c.liquidity = c.sweeps = c.choch = c.disp = c.fvg = c.mitigation = c.engulfing = c.entries = c.panel = true;
   c.maxEvents = 8;
   c.maxLevels = 3;
   for(int i = 0; i < DIAG_TF_COUNT; i++)              // historial real del gráfico
     {
      ms[i].Update();
      sf[i].Update();
     }
   for(int j = 0; j < 3; j++)
      lf[j].Update();
   conf.Process();
   static CVisualDiagnostics vis;
   CDiagModel *m = vis.Model();
   m.Setup(_Symbol, _Digits, c);
   for(int i = 0; i < DIAG_TF_COUNT; i++)
      m.SetTimeframe(DiagTf(i), GetPointer(sf[i]), cf[i].Engine(), df[i].Engine(), ff[i].Engine());
   for(int j = 0; j < 3; j++)
      m.SetSweep(wf[j].Engine());
   m.SetChain(GetPointer(conf), GetPointer(entry));
   const int signals = entry.Engine().SignalCount();
   Check(3, vis.Create(ChartID(), _Symbol, _Digits, c), "se crea");
   vis.Update(true);
   const int items = vis.Items(), objs = vis.Objects(), total = ObjectsTotal(0), pnl = vis.ObjectsCount(DIAG_PNL_PREFIX);
   PrintFormat("datos reales: %d elementos, %d objetos, %d en el panel", items, objs, pnl);
   Check(3, items > 50, "hay elementos de todos los timeframes");
   Check(3, items == m.Count(), "todos los elementos dibujados una vez (ids únicos)");
   Check(3, objs >= items && objs <= 2 * items, "como mucho dos objetos por elemento");
   Check(3, pnl == 34, "panel completo");
   for(int k = 0; k < 20; k++)
      vis.Update(true);
   Check(3, ObjectsTotal(0) == total, "20 actualizaciones no crean objetos");
   ulong t = GetMicrosecondCount();
   for(int k = 0; k < 10000; k++)
      vis.Update();
   t = GetMicrosecondCount() - t;
   PrintFormat("10000 llamadas sin novedades: %I64u us", t);
   Check(3, t < 2000000, "una llamada sin novedades cuesta menos de 0,2 ms");
   ObjectDelete(0, DIAG_OBJ_PREFIX + "SL_H4_1");
   vis.Update(true);
   Check(3, ObjectsTotal(0) == total, "un objeto borrado a mano se repone al cambiar de timeframe");
   int bad = 0;
   for(int i = 0; i < m.Count(); i++)
     {
      DiagItem d;
      m.Get(i, d);
      if(d.t1 <= 0 || d.p1 <= 0.0 || d.p2 <= 0.0 || (d.t2 != 0 && d.t2 < d.t1 && d.cls != DC_LINK) || StringLen(d.text) > 63 || d.mask == 0)
        {
         bad++;
         PrintFormat("elemento incorrecto: %s %s", d.id, DiagEncode(d));
        }
     }
   Check(3, bad == 0, "todos los elementos tienen tiempo, precio y texto válidos");
   Check(3, entry.Engine().SignalCount() == signals, "dibujar no crea señales");
   vis.Destroy();
   Check(3, vis.Objects() == 0 && vis.ObjectsCount(DIAG_PNL_PREFIX) == 0, "al quitarlo no queda ningún objeto");
  }

void OnStart(void)
  {
   ArrayInitialize(g_ok, 0);
   ArrayInitialize(g_fail, 0);
   TestTypes();
   TestChain();
   TestReinit();
   PrintFormat("TestVisualDiagnostics tipos: %d OK, %d FAIL", g_ok[0], g_fail[0]);
   PrintFormat("TestVisualDiagnostics cadena: %d OK, %d FAIL", g_ok[1], g_fail[1]);
   PrintFormat("TestVisualDiagnostics reinicio: %d OK, %d FAIL", g_ok[2], g_fail[2]);
   PrintFormat("TestVisualDiagnostics objetos: %d OK, %d FAIL", g_ok[3], g_fail[3]);
  }
//+------------------------------------------------------------------+
