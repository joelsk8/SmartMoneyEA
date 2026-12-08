//+------------------------------------------------------------------+
//|                                               TestEntryRules.mq5 |
//|                                                     SmartMoneyEA |
//|  Tests de Entry & Management + Risk Management (§10–§14,          |
//|  v0.9.0): vínculo Sweep -> CHOCH M1, vida del setup, disparo,     |
//|  calentamiento, HTF, SL/TP y lote.                                 |
//|                                                                  |
//|  Ejecutar como Script. Resultado en la pestaña "Expertos".        |
//|  Tiempos en minutos desde T0, precios en puntos (punto = 1).      |
//|  Las llamadas siguen el orden del feed en cada instante:          |
//|  vela M1, Sweeps, CHOCH, FVG, invalidaciones, Engulfing.          |
//+------------------------------------------------------------------+
#property script_show_inputs false

#include <SmartMoneyEA\SetupEngine.mqh>
#include <SmartMoneyEA\EntryRisk.mqh>

#define T0 D'2026.01.05 00:00'

int g_ok[4], g_fail[4];          // 0 especificación, 1 riesgo, 2 robustez, 3 observación (v0.10.0)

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

datetime M(const int minute) { return(T0 + minute * 60); }

//--- Helpers de eventos
void Bar(CSetupEngine &e, const int m, const long h, const long l) { e.OnM1Bar(M(m), M(m + 1), (double)h, (double)l); }
void Bars(CSetupEngine &e, const int from, const int to, const long h, const long l)
  {
   for(int m = from; m <= to; m++)
      Bar(e, m, h, l);
  }

bool Sweep(CSetupEngine &e, const ENUM_TIMEFRAMES tf, const int side, const int barMin, const long extreme,
           const bool warm = false, const int unit = 1)
  {
   SweepEvent s;
   ZeroMemory(s);
   s.timeframe   = tf;
   s.side        = (side > 0) ? SWING_HIGH : SWING_LOW;
   s.unitId      = unit;
   s.barTime     = M(barMin);
   s.confirmedAt = M(barMin) + PeriodSeconds(tf);
   s.level       = (double)extreme;
   s.high        = (side > 0) ? (double)extreme : (double)extreme + 50;
   s.low         = (side > 0) ? (double)extreme - 50 : (double)extreme;
   s.inWarmup    = warm;
   return(e.AddSweep(s));
  }

bool Choch(CSetupEngine &e, const int dir, const int barMin)
  {
   ChochEvent c;
   ZeroMemory(c);
   c.timeframe   = PERIOD_M1;
   c.direction   = dir;
   c.barTime     = M(barMin);
   c.confirmedAt = M(barMin + 1);
   c.level       = 100;
   return(e.AddChoch(c));
  }

bool Fvg(CSetupEngine &e, const int dir, const int bar3Min, const int chochBarMin, const bool disp = true, const int linkedOverride = -1)
  {
   FvgEvent f;
   ZeroMemory(f);
   f.timeframe        = PERIOD_M1;
   f.direction        = dir;
   f.bar3Time         = M(bar3Min);
   f.confirmedAt      = M(bar3Min + 1);
   f.topPoints        = 108;
   f.bottomPoints     = 104;
   f.displacement     = disp;
   f.chochLinked      = (linkedOverride < 0) ? disp : (linkedOverride == 1);
   f.chochBarTime     = M(chochBarMin);
   f.chochDirection   = dir;
   f.chochConfirmedAt = M(chochBarMin + 1);
   return(e.AddFvg(f));
  }

void Inv(CSetupEngine &e, const int bar3Min, const int barMin)
  {
   InvalidationEvent v;
   ZeroMemory(v);
   v.fvgTimeframe = PERIOD_M1;
   v.fvgBar3Time  = M(bar3Min);
   v.barTime      = M(barMin);
   v.confirmedAt  = M(barMin + 1);
   e.AddInvalidation(v);
  }

bool Link(CSetupEngine &e, const int dir, const int bar3Min, const int engBarMin, const int ordinal = 1, const bool warm = false)
  {
   EngulfingLink k;
   ZeroMemory(k);
   k.engulfingBarTime     = M(engBarMin);
   k.engulfingConfirmedAt = M(engBarMin + 5);
   k.direction            = dir;
   k.mitigationId         = 7;
   k.fvgTimeframe         = PERIOD_M1;
   k.fvgBar3Time          = M(bar3Min);
   k.mitigationConfirmedAt = M(bar3Min + 2);
   k.ordinal              = ordinal;
   k.inWarmup             = warm;
   return(e.AddLink(k, 106.0));
  }

void Disp(CSetupEngine &e, const int dir, const int barMin, const int chochBarMin, const bool linked = true)
  {
   DisplacementEvent d;
   ZeroMemory(d);
   d.timeframe      = PERIOD_M1;
   d.direction      = dir;
   d.barTime        = M(barMin);
   d.confirmedAt    = M(barMin + 1);
   d.linked         = linked;
   d.chochBarTime   = linked ? M(chochBarMin) : 0;
   d.chochDirection = linked ? dir : 0;
   e.ObserveDisplacement(d);
  }

bool Mit(CSetupEngine &e, const int bar3Min, const int barMin, const long id = 5)
  {
   MitigationEvent m;
   ZeroMemory(m);
   m.id           = id;
   m.fvgTimeframe = PERIOD_M1;
   m.fvgBar3Time  = M(bar3Min);
   m.barTime      = M(barMin);
   m.confirmedAt  = M(barMin + 1);
   return(e.ObserveMitigation(m));
  }

void Fresh(CSetupEngine &e, const ENUM_HTF_MODE mode = HTF_H4_AND_H1, const int h4 = +1, const int h1 = +1)
  {
   e.Init(0, 1.0, mode);
   e.SetM1WarmupEnd(T0);
   if(h4 != 0)
      e.SetHtfWarmup(PERIOD_H4, T0, h4);
   if(h1 != 0)
      e.SetHtfWarmup(PERIOD_H1, T0, h1);
  }

//--- Escenario base BUY: velas 0..14 (extremo 90 en la 3), Sweep M15 confirmado en 15, CHOCH +1 en la vela 20,
//    FVG M1 (vela 3 = 22), Engulfing de ordinal 1 confirmado en 30
void Base(CSetupEngine &e, const bool withLink = true)
  {
   Bars(e, 0, 2, 110, 100);
   Bar(e, 3, 110, 90);
   Bars(e, 4, 14, 110, 100);
   Sweep(e, PERIOD_M15, -1, 0, 90);
   Bars(e, 15, 20, 110, 100);
   Choch(e, +1, 20);
   Bars(e, 21, 22, 110, 100);
   Fvg(e, +1, 22, 20);
   Bars(e, 23, 29, 110, 100);
   if(withLink)
      Link(e, +1, 22, 25);
  }

string SigStr(CSetupEngine &e, const int i)
  {
   EntrySignal g;
   if(!e.GetSignal(i, g))
      return("none");
   return(StringFormat("setup=%d dir=%+d %s t=%d fvg=%d ext=%I64d sw=%s#%d n=%d h4=%d h1=%d w=%d", g.setupId, g.direction,
                       SignalStatusToString(g.status), (int)((g.time - T0) / 60), (int)((g.fvgBar3Time - T0) / 60),
                       g.extremePoints, EnumToString(g.sweepTimeframe), g.sweepUnitId, g.sweepCount, g.htfH4, g.htfH1,
                       g.inWarmup ? 1 : 0));
  }

ENUM_SETUP_SWEEP_STATUS SwSt(CSetupEngine &e, const int i)
  {
   SetupSweep w;
   e.GetSweep(i, w);
   return(w.status);
  }

SetupRecord Rec(CSetupEngine &e, const int i)
  {
   SetupRecord r;
   ZeroMemory(r);
   e.GetSetup(i, r);
   return(r);
  }

//+------------------------------------------------------------------+
//| Especificación §10–§11                                            |
//+------------------------------------------------------------------+
void SpecTests(void)
  {
   const int G = 0;
     {
      CSetupEngine e;
      Fresh(e);
      Base(e);
      SetupSweep w;
      e.GetSweep(0, w);
      const SetupRecord r = Rec(e, 0);
      Check(G, e.SignalCount() == 1 && SigStr(e, 0) == "setup=1 dir=+1 TRIGGERED t=30 fvg=22 ext=90 sw=PERIOD_M15#1 n=1 h4=1 h1=1 w=0" &&
            w.status == SSW_LINKED && w.extremeBarTime == M(3) && w.extremeExact && w.setupId == 1 && r.linked &&
            r.linkedAt == M(21) && r.endReason == SETUP_TRIGGERED && r.endTime == M(30) && e.Anomalies() == 0,
            "§10/§11 escenario base BUY: " + SigStr(e, 0));
     }
     {
      CSetupEngine e;                                  // A2: CHOCH anterior a la vela del extremo
      Fresh(e);
      Bars(e, 0, 1, 110, 100);
      Bar(e, 2, 110, 100);
      Choch(e, +1, 2);
      Bar(e, 3, 110, 90);
      Bars(e, 4, 14, 110, 100);
      Sweep(e, PERIOD_M15, -1, 0, 90);
      Check(G, SwSt(e, 0) == SSW_ALIVE && !Rec(e, 0).linked, "§10.2 CHOCH anterior al extremo del Sweep no se vincula");
     }
     {
      CSetupEngine e;                                  // A2: CHOCH dentro de la vela del Sweep, después del extremo
      Fresh(e);
      Bars(e, 0, 2, 110, 100);
      Bar(e, 3, 110, 90);
      Bars(e, 4, 5, 110, 100);
      Choch(e, +1, 5);
      Bars(e, 6, 14, 110, 100);
      Sweep(e, PERIOD_M15, -1, 0, 90);
      const SetupRecord r = Rec(e, 0);
      Check(G, SwSt(e, 0) == SSW_LINKED && r.linked && r.linkedAt == M(15), "§10.2 CHOCH dentro de la vela del Sweep tras el extremo se vincula al confirmarse el Sweep");
     }
     {
      CSetupEngine e;                                  // A2: vela del extremo = la primera que lo alcanza
      Fresh(e);
      Bars(e, 0, 2, 110, 100);
      Bar(e, 3, 110, 90);
      Bars(e, 4, 5, 110, 100);
      Choch(e, +1, 5);
      Bar(e, 6, 110, 90);
      Bars(e, 7, 14, 110, 100);
      Sweep(e, PERIOD_M15, -1, 0, 90);
      SetupSweep w;
      e.GetSweep(0, w);
      Check(G, w.extremeBarTime == M(3) && w.status == SSW_LINKED, "§10.2 dos velas alcanzan el extremo: cuenta la primera");
     }
     {
      CSetupEngine e;                                  // A2: CHOCH en la propia vela del extremo
      Fresh(e);
      Bars(e, 0, 2, 110, 100);
      Bar(e, 3, 110, 90);
      Choch(e, +1, 3);
      Bars(e, 4, 14, 110, 100);
      Sweep(e, PERIOD_M15, -1, 0, 90);
      Check(G, SwSt(e, 0) == SSW_LINKED, "§10.2 CHOCH en la misma vela M1 del extremo se vincula");
     }
     {
      CSetupEngine e;                                  // A2: extremo en la última vela; Sweep y CHOCH en el mismo instante
      Fresh(e);
      Bars(e, 0, 13, 110, 100);
      Bar(e, 14, 110, 90);
      Sweep(e, PERIOD_M15, -1, 0, 90);
      Choch(e, +1, 14);
      Check(G, SwSt(e, 0) == SSW_LINKED && Rec(e, 0).linkedAt == M(15), "§10.2 CHOCH en la vela del extremo confirmado junto al Sweep se vincula");
     }
     {
      CSetupEngine e;                                  // A3: mecha más allá del extremo invalida
      Fresh(e);
      Bars(e, 0, 2, 110, 100);
      Bar(e, 3, 110, 90);
      Bars(e, 4, 14, 110, 100);
      Sweep(e, PERIOD_M15, -1, 0, 90);
      Bar(e, 15, 110, 89);
      Bars(e, 16, 20, 110, 100);
      Choch(e, +1, 20);
      SetupSweep w;
      e.GetSweep(0, w);
      Check(G, w.status == SSW_INVALIDATED && w.statusTime == M(16) && !Rec(e, 0).linked, "§10.3 mecha M1 por debajo del extremo invalida el Sweep");
     }
     {
      CSetupEngine e;                                  // A3: mecha dentro de la vela del Sweep tras el extremo (datos M1 distintos)
      Fresh(e);
      Bars(e, 0, 2, 110, 100);
      Bar(e, 3, 110, 90);
      Bars(e, 4, 5, 110, 100);
      Bar(e, 6, 110, 88);
      Bars(e, 7, 14, 110, 100);
      Sweep(e, PERIOD_M15, -1, 0, 90);
      SetupSweep w;
      e.GetSweep(0, w);
      Check(G, w.status == SSW_INVALIDATED && w.extremeBarTime == M(3), "§10.3 mecha dentro de la propia vela del Sweep, después del extremo, invalida");
     }
     {
      CSetupEngine e;                                  // A3: igualar el extremo no invalida
      Fresh(e);
      Bars(e, 0, 2, 110, 100);
      Bar(e, 3, 110, 90);
      Bars(e, 4, 14, 110, 100);
      Sweep(e, PERIOD_M15, -1, 0, 90);
      Bar(e, 15, 110, 90);
      Bars(e, 16, 20, 110, 100);
      Choch(e, +1, 20);
      Check(G, SwSt(e, 0) == SSW_LINKED, "§10.3 igualar el extremo no invalida");
     }
     {
      CSetupEngine e;                                  // A5: su primer CHOCH ya no estaba abierto
      Fresh(e);
      Bars(e, 0, 2, 110, 100);
      Bar(e, 3, 110, 90);
      Bars(e, 4, 5, 110, 100);
      Choch(e, +1, 5);
      Bars(e, 6, 8, 110, 100);
      Choch(e, -1, 8);
      Bars(e, 9, 14, 110, 100);
      Sweep(e, PERIOD_M15, -1, 0, 90);
      Bars(e, 15, 20, 110, 100);
      Choch(e, +1, 20);
      SetupSweep w;
      e.GetSweep(0, w);
      Check(G, w.status == SSW_CONSUMED_DEAD && w.setupId == 1 && !Rec(e, 2).linked && Rec(e, 0).endReason == SETUP_SUPERSEDED,
            "§10.5 Sweep consumido por un CHOCH ya cerrado no se vincula al siguiente");
     }
     {
      CSetupEngine e;                                  // A5 + B4: varios CHOCH después del Sweep
      Fresh(e);
      Base(e, false);
      Choch(e, -1, 29);
      Bars(e, 30, 33, 110, 100);
      Choch(e, +1, 33);
      Check(G, Rec(e, 0).endReason == SETUP_SUPERSEDED && Rec(e, 0).endTime == M(30) && !Rec(e, 2).linked && e.SignalCount() == 0,
            "§10.5/§11.3 el siguiente CHOCH cierra el setup y el Sweep no se reutiliza");
     }
     {
      CSetupEngine e;                                  // A4: varios Sweeps, referencia = el más profundo
      Fresh(e);
      Bars(e, 0, 1, 110, 100);
      Bar(e, 2, 110, 85);
      Bars(e, 3, 16, 110, 100);
      Bar(e, 17, 110, 95);
      Bars(e, 18, 29, 110, 100);
      Sweep(e, PERIOD_M30, -1, 0, 85, false, 4);
      Sweep(e, PERIOD_M15, -1, 15, 95, false, 9);
      Bars(e, 30, 31, 110, 100);
      Choch(e, +1, 31);
      const SetupRecord r = Rec(e, 0);
      Check(G, r.sweepCount == 2 && r.refTimeframe == PERIOD_M30 && r.refExtremePoints == 85 && r.refSweepSeq == 1,
            "§10.4 varios Sweeps: referencia = el más profundo");
     }
     {
      CSetupEngine e;                                  // A4: empate -> timeframe mayor
      Fresh(e);
      Bars(e, 0, 2, 110, 100);
      Bar(e, 3, 110, 90);
      Bars(e, 4, 14, 110, 100);
      Sweep(e, PERIOD_M15, -1, 0, 90, false, 2);
      Bars(e, 15, 20, 110, 100);
      Choch(e, +1, 20);
      Bars(e, 21, 29, 110, 100);
      Sweep(e, PERIOD_M30, -1, 0, 90, false, 3);
      const SetupRecord r = Rec(e, 0);
      Check(G, r.sweepCount == 2 && r.refTimeframe == PERIOD_M30 && SwSt(e, 1) == SSW_LINKED, "§10.4 empate de extremo: timeframe mayor");
     }
     {
      CSetupEngine e;                                  // B4: mecha más allá del extremo de referencia cierra el setup
      Fresh(e);
      Base(e, false);
      e.OnM1Bar(M(29) + 60 * 0, M(29) + 60, 110, 100);   // ya procesada en Base: rechazada (R2)
      CSetupEngine f;
      Fresh(f);
      Bars(f, 0, 2, 110, 100);
      Bar(f, 3, 110, 90);
      Bars(f, 4, 14, 110, 100);
      Sweep(f, PERIOD_M15, -1, 0, 90);
      Bars(f, 15, 20, 110, 100);
      Choch(f, +1, 20);
      Bars(f, 21, 22, 110, 100);
      Fvg(f, +1, 22, 20);
      Bar(f, 23, 110, 89);
      Bars(f, 24, 29, 110, 100);
      Link(f, +1, 22, 25);
      Check(G, Rec(f, 0).endReason == SETUP_SWEEP_INVALIDATED && Rec(f, 0).endTime == M(24) && f.SignalCount() == 0,
            "§11.3 mecha más allá del extremo de referencia cierra el setup");
     }
     {
      CSetupEngine e;                                  // B2: FVG de otro CHOCH o sin Displacement
      Fresh(e);
      Bars(e, 0, 2, 110, 100);
      Bar(e, 3, 110, 90);
      Bars(e, 4, 14, 110, 100);
      Sweep(e, PERIOD_M15, -1, 0, 90);
      Bars(e, 15, 20, 110, 100);
      Choch(e, +1, 20);
      Bars(e, 21, 22, 110, 100);
      const bool a = Fvg(e, +1, 22, 19);
      Bar(e, 23, 110, 100);
      const bool b = Fvg(e, +1, 23, 20, false);
      Bar(e, 24, 110, 100);
      const bool b2 = Fvg(e, +1, 24, 20, false, 1);      // ligado al CHOCH pero sin Displacement
      Bars(e, 25, 29, 110, 100);
      Link(e, +1, 22, 25);
      Link(e, +1, 23, 25);
      Check(G, !a && !b && !b2 && Rec(e, 0).candidates == 0 && e.SignalCount() == 0, "§11.1 FVG de otro CHOCH o sin Displacement no es candidato");
     }
     {
      CSetupEngine e;                                  // B3: solo el ordinal 1
      Fresh(e);
      Base(e, false);
      Link(e, +1, 22, 25, 2);
      Check(G, e.SignalCount() == 0 && Rec(e, 0).endReason == SETUP_OPEN, "§11.2 Engulfing de ordinal 2 no dispara");
     }
     {
      CSetupEngine e;                                  // B3: ordinal 1 antes del vínculo
      Fresh(e);
      Bars(e, 0, 2, 110, 100);
      Bar(e, 3, 110, 90);
      Bars(e, 4, 5, 110, 100);
      Choch(e, +1, 5);
      Bars(e, 6, 7, 110, 100);
      Fvg(e, +1, 7, 5);
      Bars(e, 8, 9, 110, 100);
      Link(e, +1, 7, 5);                                // confirmado en el 10, antes del Sweep (15)
      Bars(e, 10, 14, 110, 100);
      Sweep(e, PERIOD_M15, -1, 0, 90);
      Bars(e, 15, 29, 110, 100);
      Link(e, +1, 7, 25, 2);
      const SetupRecord r = Rec(e, 0);
      Check(G, r.linked && r.candidatesSpent == 1 && e.SignalCount() == 0, "§11.2 ordinal 1 antes del vínculo: el candidato se gasta");
     }
     {
      CSetupEngine e;                                  // B5: el primer candidato en recibir su ordinal 1
      Fresh(e);
      Base(e, false);
      Fvg(e, +1, 29, 20);                               // confirmado en el 30
      Bar(e, 30, 110, 100);
      Link(e, +1, 29, 26);                              // confirmado en el 31
      Bars(e, 31, 34, 110, 100);
      Link(e, +1, 22, 30);                              // confirmado en el 35
      Check(G, e.SignalCount() == 1 && SigStr(e, 0) == "setup=1 dir=+1 TRIGGERED t=31 fvg=29 ext=90 sw=PERIOD_M15#1 n=1 h4=1 h1=1 w=0",
            "§11.4 varios candidatos: dispara el primero que recibe su ordinal 1: " + SigStr(e, 0));
     }
     {
      CSetupEngine e;                                  // B5: mismo Engulfing para dos candidatos -> orden canónico
      Fresh(e);
      Base(e, false);
      Fvg(e, +1, 29, 20);
      Bar(e, 30, 110, 100);
      Bars(e, 31, 34, 110, 100);
      Link(e, +1, 22, 30);
      Link(e, +1, 29, 30);
      Check(G, e.SignalCount() == 1 && SigStr(e, 0) == "setup=1 dir=+1 TRIGGERED t=35 fvg=22 ext=90 sw=PERIOD_M15#1 n=1 h4=1 h1=1 w=0",
            "§11.4 mismo Engulfing para dos candidatos: el primero en orden canónico");
      Check(G, Rec(e, 0).candidates == 2 && e.Anomalies() == 0, "§11.4 los dos FVG son candidatos");
     }
     {
      CSetupEngine e;                                  // B4: candidato invalidado
      Fresh(e);
      Base(e, false);
      Inv(e, 22, 29);
      Link(e, +1, 22, 25);
      Check(G, e.SignalCount() == 0 && Rec(e, 0).candidatesInvalidated == 1, "§11.3 FVG candidato invalidado no dispara");
     }
     {
      //--- C: modos HTF con H4 UP y H1 DOWN
      const ENUM_HTF_MODE modes[4] = { HTF_H4_AND_H1, HTF_H4_ONLY, HTF_H1_ONLY, HTF_OFF };
      const ENUM_SIGNAL_STATUS want[4] = { SIG_REJECTED_HTF, SIG_TRIGGERED, SIG_REJECTED_HTF, SIG_TRIGGERED };
      bool ok = true;
      for(int k = 0; k < 4; k++)
        {
         CSetupEngine e;
         Fresh(e, modes[k], +1, +1);
         e.AddHtfChoch(PERIOD_H1, -1, M(10));
         Base(e);
         EntrySignal g;
         ok = ok && e.GetSignal(0, g) && g.status == want[k] && g.htfH4 == 1 && g.htfH1 == -1;
        }
      Check(G, ok, "§11.5 modos HTF con H4 UP y H1 DOWN");
      CSetupEngine u;
      Fresh(u, HTF_H4_AND_H1, 0, +1);                   // H4 sin calentar = UNDEFINED
      Base(u);
      EntrySignal g;
      Check(G, u.GetSignal(0, g) && g.status == SIG_REJECTED_HTF && g.htfH4 == 0, "§11.5 HTF UNDEFINED bloquea");
      CSetupEngine v;
      Fresh(v, HTF_H4_AND_H1, +1, +1);
      v.AddHtfChoch(PERIOD_H4, -1, M(31));              // cambia después del instante de entrada: no cuenta
      Base(v);
      Check(G, v.GetSignal(0, g) && g.status == SIG_TRIGGERED, "§11.5 HTF evaluado en el instante de entrada (sin look-ahead)");
      CSetupEngine x;
      Fresh(x, HTF_H4_AND_H1, +1, +1);
      x.AddHtfChoch(PERIOD_H4, -1, M(30));              // confirmado en el mismo instante: visible
      Base(x);
      Check(G, x.GetSignal(0, g) && g.status == SIG_REJECTED_HTF && g.htfH4 == -1, "§11.5 HTF confirmado en el mismo instante es visible");
      CSetupEngine y;
      Fresh(y, HTF_H4_AND_H1, 0, +1);
      y.SetHtfWarmup(PERIOD_H4, M(100), +1);            // calentamiento H4 termina después de la entrada
      Base(y);
      Check(G, y.GetSignal(0, g) && g.status == SIG_REJECTED_HTF && g.htfH4 == 0, "§11.5 HTF antes del fin de su calentamiento = UNDEFINED");
     }
     {
      CSetupEngine e;                                  // calentamiento
      Fresh(e);
      Base(e, false);
      Link(e, +1, 22, 25, 1, true);
      EntrySignal g;
      Check(G, e.GetSignal(0, g) && g.status == SIG_REJECTED_WARMUP && Rec(e, 0).endReason == SETUP_TRIGGERED,
            "§11.6 evento de la cadena en calentamiento: sin entrada y el setup termina");
     }
     {
      CSetupEngine e;                                  // SELL simétrico
      Fresh(e, HTF_H4_AND_H1, -1, -1);
      Bars(e, 0, 2, 110, 100);
      Bar(e, 3, 120, 100);
      Bars(e, 4, 14, 110, 100);
      Sweep(e, PERIOD_M15, +1, 0, 120);
      Bars(e, 15, 20, 110, 100);
      Choch(e, -1, 20);
      Bars(e, 21, 22, 110, 100);
      Fvg(e, -1, 22, 20);
      Bars(e, 23, 29, 110, 100);
      Link(e, -1, 22, 25);
      Check(G, SigStr(e, 0) == "setup=1 dir=-1 TRIGGERED t=30 fvg=22 ext=120 sw=PERIOD_M15#1 n=1 h4=-1 h1=-1 w=0",
            "§10/§11 SELL simétrico: " + SigStr(e, 0));
     }
     {
      CSetupEngine e;                                  // mismo instante: CHOCH contrario antes que el Engulfing
      Fresh(e);
      Base(e, false);
      Choch(e, -1, 29);                                 // confirmado en el 30
      Link(e, +1, 22, 25);                              // confirmado en el 30
      CSetupEngine f;                                   // mismo instante: mecha de la vela que cierra en 30
      Fresh(f);
      Bars(f, 0, 2, 110, 100);
      Bar(f, 3, 110, 90);
      Bars(f, 4, 14, 110, 100);
      Sweep(f, PERIOD_M15, -1, 0, 90);
      Bars(f, 15, 20, 110, 100);
      Choch(f, +1, 20);
      Bars(f, 21, 22, 110, 100);
      Fvg(f, +1, 22, 20);
      Bars(f, 23, 28, 110, 100);
      Bar(f, 29, 110, 89);
      Link(f, +1, 22, 25);
      Check(G, e.SignalCount() == 0 && f.SignalCount() == 0, "§11.3 en el mismo instante, CHOCH contrario y mecha cierran el setup antes del Engulfing");
     }
     {
      CSetupEngine e;                                  // §10.6: extremo anterior al calentamiento M1
      e.Init(0, 1.0, HTF_OFF);
      e.SetM1WarmupEnd(M(10));
      Bars(e, 0, 2, 110, 100);
      Bar(e, 3, 110, 90);
      Bars(e, 4, 14, 110, 100);
      Sweep(e, PERIOD_M15, -1, 0, 90);
      CSetupEngine f;                                   // vela del Sweep anterior a la primera vela M1
      Fresh(f);
      Bars(f, 10, 14, 110, 100);
      Sweep(f, PERIOD_M15, -1, 0, 90);
      Check(G, SwSt(e, 0) == SSW_BEFORE_START && SwSt(f, 0) == SSW_BEFORE_START, "§10.6 Sweep anterior al calentamiento M1 o al primer dato no se evalúa");
     }
  }

//+------------------------------------------------------------------+
//| §12–§13: SL, TP y lote                                            |
//+------------------------------------------------------------------+
EntryPlan Plan(const int dir, const long bid, const long ask, const long extreme, const long buffer = 0, const long maxSl = 0,
               const long stops = 0, const ENUM_TP_MODE mode = TP_FIXED_RR, const double rr = 2.0, const double liqMin = 1.0)
  {
   LiqLevel lv[];
   return(PlanWith(dir, bid, ask, extreme, lv, buffer, maxSl, stops, mode, rr, liqMin));
  }

EntryPlan PlanWith(const int dir, const long bid, const long ask, const long extreme, const LiqLevel &lv[], const long buffer = 0,
                   const long maxSl = 0, const long stops = 0, const ENUM_TP_MODE mode = TP_FIXED_RR, const double rr = 2.0,
                   const double liqMin = 1.0)
  {
   EntryParams p;
   p.direction = dir; p.extremePoints = extreme; p.bufferPoints = buffer; p.maxSlPoints = maxSl;
   p.tpMode = mode; p.rr = rr; p.liqMinRR = liqMin;
   EntryQuote q;
   q.bidPoints = bid; q.askPoints = ask; q.stopsLevelPoints = stops;
   EntryPlan plan;
   PlanEntry(p, q, lv, plan);
   return(plan);
  }

void AddLv(LiqLevel &lv[], const long level, const ENUM_TIMEFRAMES tf, const int rank, const int id)
  {
   const int n = ArraySize(lv);
   ArrayResize(lv, n + 1);
   lv[n].levelPoints = level; lv[n].timeframe = tf; lv[n].tfRank = rank; lv[n].unitId = id;
  }

void RiskTests(void)
  {
   const int G = 1;
   EntryPlan p = Plan(+1, 1000, 1010, 900);
   Check(G, p.status == EXEC_OPENED && p.entryPoints == 1010 && p.slPoints == 900 && p.slDistPoints == 110 && p.tpPoints == 1230 &&
         p.spreadPoints == 10, "§12 BUY: entrada Ask, SL = extremo, TP = 2 R");
   p = Plan(-1, 1000, 1010, 1100);
   Check(G, p.status == EXEC_OPENED && p.entryPoints == 1000 && p.slPoints == 1110 && p.slDistPoints == 110 && p.tpPoints == 780,
         "§12 SELL: entrada Bid, SL = extremo + spread, TP = 2 R");
   p = Plan(+1, 1000, 1010, 900, 5);
   EntryPlan q = Plan(-1, 1000, 1010, 1100, 5);
   Check(G, p.slPoints == 895 && q.slPoints == 1115, "§12.1 buffer en ambos lados");
   Check(G, Plan(+1, 900, 910, 900).status == EXEC_PRICE_BEYOND_SL && Plan(+1, 901, 911, 900).status == EXEC_OPENED,
         "§12.4 BUY: Bid en el SL o por debajo -> sin entrada");
   Check(G, Plan(-1, 1080, 1090, 1080).status == EXEC_PRICE_BEYOND_SL && Plan(-1, 1079, 1089, 1080).status == EXEC_OPENED,
         "§12.4 SELL: Ask en el SL o por encima -> sin entrada");
   Check(G, Plan(+1, 1000, 1010, 900, 0, 0, 101).status == EXEC_SL_TOO_CLOSE && Plan(+1, 1000, 1010, 900, 0, 0, 100).status == EXEC_OPENED,
         "§12.3 distancia mínima del bróker");
   Check(G, Plan(+1, 1000, 1010, 900, 0, 109).status == EXEC_SL_TOO_FAR && Plan(+1, 1000, 1010, 900, 0, 110).status == EXEC_OPENED,
         "§12.3 distancia máxima del SL");
   p = Plan(+1, 1000, 1010, 899, 0, 0, 0, TP_FIXED_RR, 1.5);
   Check(G, p.slDistPoints == 111 && p.tpDistPoints == 167 && p.tpPoints == 1177, "§12.2 TP fijo redondeado al punto: 1,5 x 111 = 166,5 -> 167");
   LiqLevel lv[];
   AddLv(lv, 1100, PERIOD_M15, 3, 5);
   AddLv(lv, 1250, PERIOD_M30, 2, 1);
   AddLv(lv, 1005, PERIOD_H1, 1, 9);
   AddLv(lv, 1250, PERIOD_H1, 1, 2);
   p = PlanWith(+1, 1000, 1010, 900, lv, 0, 0, 0, TP_NEXT_LIQUIDITY);
   Check(G, p.status == EXEC_LIQ_TOO_CLOSE && p.liqIndex == 0, "§12.3 liquidez: la más cercana por encima del Ask; a menos de 1 R -> sin entrada");
   p = PlanWith(+1, 1000, 1010, 900, lv, 0, 0, 0, TP_NEXT_LIQUIDITY, 2.0, 0.5);
   Check(G, p.status == EXEC_OPENED && p.tpPoints == 1100 && p.tpDistPoints == 90, "§12.3 liquidez con R mínimo 0,5");
   ArrayResize(lv, 0);
   AddLv(lv, 1250, PERIOD_M30, 2, 1);
   AddLv(lv, 1250, PERIOD_H1, 1, 2);
   p = PlanWith(+1, 1000, 1010, 900, lv, 0, 0, 0, TP_NEXT_LIQUIDITY);
   Check(G, p.status == EXEC_OPENED && p.liqIndex == 1 && p.tpPoints == 1250, "§12.3 empate de nivel: timeframe mayor");
   ArrayResize(lv, 0);
   AddLv(lv, 950, PERIOD_M15, 3, 1);
   AddLv(lv, 990, PERIOD_M15, 3, 2);
   AddLv(lv, 700, PERIOD_H1, 1, 3);
   p = PlanWith(-1, 1000, 1010, 1100, lv, 0, 0, 0, TP_NEXT_LIQUIDITY, 2.0, 0.3);
   Check(G, p.status == EXEC_OPENED && p.liqIndex == 0 && p.tpPoints == 960 && p.tpDistPoints == 40,
         "§12.3 SELL: nivel + spread por debajo del Bid; TP = nivel + spread");
   ArrayResize(lv, 0);
   Check(G, PlanWith(+1, 1000, 1010, 900, lv, 0, 0, 0, TP_NEXT_LIQUIDITY).status == EXEC_NO_LIQUIDITY, "§12.3 sin liquidez -> sin entrada");
   AddLv(lv, 1100, PERIOD_H1, 1, 1);
   Check(G, PlanWith(+1, 1000, 1010, 500, lv, 0, 0, 300, TP_NEXT_LIQUIDITY, 2.0, 0.1).status == EXEC_TP_TOO_CLOSE,
         "§12 TP más cerca que la distancia mínima del bróker -> sin entrada");

   bool capped = false;
   Check(G, MathAbs(LotsForRisk(100.0, 975.0, 0.01, 0.01, 50.0, capped) - 0.10) < 1e-12 && !capped, "§13.1 lote = 100 / 975 -> 0,10 (hacia abajo)");
   Check(G, MathAbs(LotsForRisk(100.0, 590.0, 0.01, 0.01, 50.0, capped) - 0.16) < 1e-12, "§13.1 lote = 100 / 590 = 0,169 -> 0,16");
   Check(G, LotsForRisk(100.0, 30000.0, 0.01, 0.01, 50.0, capped) == 0.0, "§13.1 por debajo del lote mínimo -> 0 (sin entrada)");
   Check(G, LotsForRisk(100.0, 2000.0, 0.01, 0.10, 50.0, capped) == 0.0, "§13.1 lote 0,05 con mínimo 0,10 -> 0 (nunca se sube)");
   Check(G, MathAbs(LotsForRisk(1e7, 1.0, 0.01, 0.01, 50.0, capped) - 50.0) < 1e-12 && capped, "§13.1 por encima del máximo -> máximo y marca");
   Check(G, MathAbs(LotsForRisk(100.0, 120.0, 0.1, 0.1, 50.0, capped) - 0.8) < 1e-12, "§13.1 paso de volumen 0,1");
   Check(G, MathAbs(LotsForRisk(100.0, 1000.0, 0.01, 0.01, 50.0, capped) - 0.10) < 1e-12, "§13.1 división exacta no pierde un paso");
   Check(G, LotsForRisk(100.0, 0.0, 0.01, 0.01, 50.0, capped) == 0.0, "§13.1 pérdida por lote inválida -> 0");
  }

//+------------------------------------------------------------------+
//| Robustez                                                         |
//+------------------------------------------------------------------+
void RobustnessTests(void)
  {
   const int G = 2;
     {
      //--- sin look-ahead: añadir eventos futuros no cambia lo ya emitido
      CSetupEngine a, b;
      Fresh(a);
      Fresh(b);
      Base(a);
      Base(b);
      Bar(b, 30, 110, 50);                              // mecha muy por debajo después de la entrada
      Choch(b, -1, 30);
      Bars(b, 31, 40, 110, 100);
      Check(G, b.SignalCount() == 1 && SigStr(a, 0) == SigStr(b, 0) && Rec(a, 0).endTime == Rec(b, 0).endTime,
            "robustez anti-lookahead: eventos posteriores no cambian la señal ni el setup");
     }
     {
      //--- anti-lookahead: el instante de la señal es posterior o igual a toda la cadena
      CSetupEngine e;
      Fresh(e);
      Base(e);
      EntrySignal g;
      e.GetSignal(0, g);
      Check(G, g.time >= g.sweepConfirmedAt && g.time >= g.chochConfirmedAt && g.time >= g.fvgConfirmedAt &&
            g.time >= g.mitigationConfirmedAt && g.time == g.engulfingBarTime + 300, "robustez: la señal no usa eventos posteriores a su instante");
     }
     {
      //--- duplicados: un segundo ordinal 1 o un segundo Engulfing no generan otra señal
      CSetupEngine e;
      Fresh(e);
      Base(e);
      Link(e, +1, 22, 30);
      Link(e, +1, 22, 35);
      Check(G, e.SignalCount() == 1, "robustez duplicados: una señal por setup");
     }
     {
      //--- eventos tardíos y R2
      CSetupEngine e;
      Fresh(e);
      Bars(e, 0, 20, 110, 100);
      const bool s = Sweep(e, PERIOD_M15, -1, 0, 90);    // confirmado en 15 < 21
      const bool c = Choch(e, +1, 10);                    // confirmado en 11 < 21
      const int r1 = e.OnM1Bar(M(20), M(21), 110, 100);  // repetida
      const int r2 = e.OnM1Bar(M(25), M(25), 110, 100);  // sin cerrar
      SweepEvent bad;
      ZeroMemory(bad);
      bad.timeframe = PERIOD_H4;
      bad.confirmedAt = M(30);
      const bool h4 = e.AddSweep(bad);
      Check(G, !s && !c && r1 < 0 && r2 < 0 && !h4 && e.Anomalies() == 5 && e.SweepCount() == 0 && e.SetupCount() == 0,
            "robustez: Sweep/CHOCH tardíos, velas repetidas o sin cerrar y Sweep de otro timeframe se rechazan");
     }
     {
      //--- inmutabilidad: la señal y el setup emitidos no cambian
      CSetupEngine e;
      Fresh(e);
      Base(e);
      const string before = SigStr(e, 0);
      const SetupRecord r0 = Rec(e, 0);
      Bars(e, 30, 32, 110, 100);
      Choch(e, -1, 32);
      Bars(e, 33, 40, 110, 80);
      const SetupRecord r1 = Rec(e, 0);
      Check(G, SigStr(e, 0) == before && r0.endReason == r1.endReason && r0.endTime == r1.endTime && r0.refExtremePoints == r1.refExtremePoints,
            "robustez R3: señal y setup ya emitidos no se reescriben");
     }
     {
      //--- Reset
      CSetupEngine e;
      Fresh(e);
      Base(e);
      e.Reset();
      const bool clean = e.SignalCount() == 0 && e.SetupCount() == 0 && e.SweepCount() == 0 && e.BarsProcessed() == 0 && e.OpenSetup() < 0;
      e.SetM1WarmupEnd(T0);
      e.SetHtfWarmup(PERIOD_H4, T0, 1);
      e.SetHtfWarmup(PERIOD_H1, T0, 1);
      Base(e);
      CSetupEngine bad;
      Check(G, clean && e.SignalCount() == 1 && !bad.Init(0, 0.0, HTF_OFF), "robustez Reset y parámetros inválidos");
     }
     {
      //--- capacidad: 200 000 velas M1 (recorte del buffer) y 5 000 setups con disparo
      CSetupEngine e;
      Fresh(e, HTF_OFF);
      int sig = 0;
      for(int k = 0; k < 5000; k++)
        {
         const int b = k * 40;
         Bars(e, b, b + 2, 110, 100);
         Bar(e, b + 3, 110, 90);
         Bars(e, b + 4, b + 14, 110, 100);
         Sweep(e, PERIOD_M15, -1, b, 90, false, k + 1);
         Bars(e, b + 15, b + 20, 110, 100);
         Choch(e, +1, b + 20);
         Bars(e, b + 21, b + 22, 110, 100);
         Fvg(e, +1, b + 22, b + 20);
         Bars(e, b + 23, b + 29, 110, 100);
         if(Link(e, +1, b + 22, b + 25))
            sig++;
         Bars(e, b + 30, b + 38, 110, 100);
         Choch(e, -1, b + 38);
         Bar(e, b + 39, 110, 100);
        }
      Check(G, sig == 5000 && e.SignalCount() == 5000 && e.SetupCount() == 10000 && e.BarsProcessed() == 200000 && e.Anomalies() == 0,
            StringFormat("robustez capacidad: %d señales, %d CHOCH, %I64d velas", e.SignalCount(), e.SetupCount(), e.BarsProcessed()));
     }
  }

//+------------------------------------------------------------------+
//| v0.10.0: observación (funnel, candidatos) y operación virtual     |
//+------------------------------------------------------------------+
void ObservationTests(void)
  {
   const int G = 3;
     {
      //--- funnel completo del escenario base con observaciones
      CSetupEngine e;
      Fresh(e);
      Bars(e, 0, 2, 110, 100);
      Bar(e, 3, 110, 90);
      Bars(e, 4, 14, 110, 100);
      Sweep(e, PERIOD_M15, -1, 0, 90);
      Bars(e, 15, 20, 110, 100);
      Choch(e, +1, 20);
      Bar(e, 21, 110, 100);
      Disp(e, +1, 21, 20);
      Disp(e, +1, 21, 19);                              // ligado a otro CHOCH: no cuenta
      Disp(e, -1, 21, 20);                              // dirección contraria: no cuenta
      Bar(e, 22, 110, 100);
      Fvg(e, +1, 22, 20);
      Bar(e, 23, 110, 100);
      Fvg(e, +1, 23, 20, false, 1);                     // ligado sin Displacement: cuenta como FVG ligado
      Bars(e, 24, 26, 110, 100);
      const bool m1 = Mit(e, 22, 26);
      const bool m2 = Mit(e, 22, 27);                   // segunda mitigación del mismo candidato: no cuenta
      Bars(e, 27, 29, 110, 100);
      Link(e, +1, 22, 25);
      const SetupRecord r = Rec(e, 0);
      CandidateLog c;
      e.GetCandidateLog(0, c);
      Check(G, m1 && !m2 && r.dispSeen == 1 && r.fvgLinkedSeen == 2 && r.candidates == 1 && r.candidatesMitigated == 1 &&
            SetupMaxStage(r) == 5 && SetupNoEntryReason(r) == "" && e.CandidateLogCount() == 1 && c.setupId == 1 &&
            c.status == CAND_TRIGGERED && c.ordinal1At == M(30) && c.mitigatedAt == M(27) && c.mitigationId == 5,
            "observación: funnel del escenario base, candidato disparado");
     }
     {
      //--- motivos de no entrada por etapa
      SetupRecord r;
      ZeroMemory(r);
      r.endReason = SETUP_SUPERSEDED;
      const string a = SetupNoEntryReason(r);
      r.fvgLinkedSeen = 1;
      const string a2 = SetupNoEntryReason(r);
      r.dispSeen = 1;
      const string b = SetupNoEntryReason(r);
      r.fvgLinkedSeen = 0;
      const string b2 = SetupNoEntryReason(r);
      r.candidates = 2;
      r.candidatesInvalidated = 2;
      const string c = SetupNoEntryReason(r);
      r.candidatesInvalidated = 1;
      const string d = SetupNoEntryReason(r);
      r.candidatesMitigated = 1;
      r.candidatesSpent = 1;
      const string f = SetupNoEntryReason(r);
      r.candidatesMitigated = 2;
      const string g = SetupNoEntryReason(r);
      Check(G, a == "NO_DISPLACEMENT" && a2 == "NO_DISPLACEMENT" && b == "FVG_WITHOUT_DISPLACEMENT" && b2 == "NO_FVG" &&
            c == "CANDIDATES_INVALIDATED" && d == "NOT_MITIGATED" && f == "ENGULFING_BEFORE_LINK" && g == "NO_ENGULFING" &&
            SetupMaxStage(r) == 4, "observación: motivos de no entrada por etapa: " + a + " " + b + " " + b2 + " " + c + " " + d + " " + f + " " + g);
     }
     {
      //--- candidato invalidado no se mitiga después; candidato gastado queda registrado
      CSetupEngine e;
      Fresh(e);
      Base(e, false);
      Inv(e, 22, 29);
      const bool m = Mit(e, 22, 29);
      CandidateLog c;
      e.GetCandidateLog(0, c);
      CSetupEngine f;
      Fresh(f);
      Bars(f, 0, 2, 110, 100);
      Bar(f, 3, 110, 90);
      Bars(f, 4, 5, 110, 100);
      Choch(f, +1, 5);
      Bars(f, 6, 7, 110, 100);
      Fvg(f, +1, 7, 5);
      Bars(f, 8, 9, 110, 100);
      Link(f, +1, 7, 5);
      CandidateLog g;
      f.GetCandidateLog(0, g);
      Check(G, !m && c.status == CAND_INVALIDATED && c.statusTime == M(30) && Rec(e, 0).candidatesMitigated == 0 &&
            SetupNoEntryReason(Rec(e, 0)) == "" + "CANDIDATES_INVALIDATED" && g.status == CAND_SPENT && g.ordinal1At == M(10),
            "observación: candidato invalidado y candidato gastado");
     }
     {
      //--- la observación no cambia ninguna decisión: mismas señales y setups con y sin observaciones
      CSetupEngine a, b;
      Fresh(a);
      Fresh(b);
      Base(a);
      Bars(b, 0, 2, 110, 100);
      Bar(b, 3, 110, 90);
      Bars(b, 4, 14, 110, 100);
      Sweep(b, PERIOD_M15, -1, 0, 90);
      Bars(b, 15, 20, 110, 100);
      Choch(b, +1, 20);
      Bar(b, 21, 110, 100);
      Disp(b, +1, 21, 20);
      Bar(b, 22, 110, 100);
      Fvg(b, +1, 22, 20);
      Bars(b, 23, 26, 110, 100);
      Mit(b, 22, 26);
      Bars(b, 27, 29, 110, 100);
      Link(b, +1, 22, 25);
      Check(G, SigStr(a, 0) == SigStr(b, 0) && Rec(a, 0).endTime == Rec(b, 0).endTime && a.Anomalies() == 0 && b.Anomalies() == 0 &&
            b.Now() == a.Now(), "observación: no altera señales, setups ni el instante procesado");
     }
     {
      //--- operación virtual BUY: TP; precio de salida = nivel; MFE/MAE con la salida
      EntryPlan p;
      ZeroMemory(p);
      p.entryPoints = 1010; p.slPoints = 900; p.tpPoints = 1230; p.slDistPoints = 110;
      VirtualTrade v;
      VirtualOpen(v, p, +1, M(0));
      const bool c1 = VirtualUpdate(v, 1000, 1010, M(1));   // -10
      const bool c2 = VirtualUpdate(v, 960, 970, M(2));     // -50
      const bool c3 = VirtualUpdate(v, 1200, 1210, M(3));   // +190
      const bool c4 = VirtualUpdate(v, 1240, 1250, M(4));   // TP (Bid >= 1230) -> sale a 1230
      const bool c5 = VirtualUpdate(v, 1300, 1310, M(5));   // ya cerrada
      Check(G, !c1 && !c2 && !c3 && c4 && !c5 && v.exitReason == VEXIT_TP && v.exitPoints == 1230 && v.exitTime == M(4) &&
            v.mfePoints == 220 && v.mfeTime == M(4) && v.maePoints == 50 && v.maeTime == M(2) && MathAbs(VirtualR(v) - 2.0) < 1e-12,
            "virtual BUY: TP al nivel, MFE/MAE y R");
     }
     {
      //--- operación virtual SELL: SL por Ask; END censurada
      EntryPlan p;
      ZeroMemory(p);
      p.entryPoints = 1000; p.slPoints = 1110; p.tpPoints = 780; p.slDistPoints = 110;
      VirtualTrade v;
      VirtualOpen(v, p, -1, M(0));
      const bool c1 = VirtualUpdate(v, 1095, 1105, M(1));   // Ask 1105 < SL
      const bool c2 = VirtualUpdate(v, 1100, 1110, M(2));   // Ask = SL -> SL
      VirtualTrade w;
      VirtualOpen(w, p, -1, M(0));
      VirtualUpdate(w, 950, 960, M(1));
      VirtualClose(w, 970, 980, M(9));
      Check(G, !c1 && c2 && v.exitReason == VEXIT_SL && v.exitPoints == 1110 && MathAbs(VirtualR(v) + 1.0) < 1e-12 && v.maePoints == 110 &&
            w.exitReason == VEXIT_END && w.exitPoints == 980 && w.mfePoints == 40 && MathAbs(VirtualR(w) - 20.0 / 110.0) < 1e-12,
            "virtual SELL: SL por Ask al nivel; END censurada al Ask");
     }
  }

//+------------------------------------------------------------------+
void OnStart(void)
  {
   ArrayInitialize(g_ok, 0);
   ArrayInitialize(g_fail, 0);
   SpecTests();
   RiskTests();
   RobustnessTests();
   ObservationTests();
   PrintFormat("TestEntryRules especificación: %d OK, %d FAIL", g_ok[0], g_fail[0]);
   PrintFormat("TestEntryRules riesgo: %d OK, %d FAIL", g_ok[1], g_fail[1]);
   PrintFormat("TestEntryRules robustez: %d OK, %d FAIL", g_ok[2], g_fail[2]);
   PrintFormat("TestEntryRules observación: %d OK, %d FAIL", g_ok[3], g_fail[3]);
  }
//+------------------------------------------------------------------+
