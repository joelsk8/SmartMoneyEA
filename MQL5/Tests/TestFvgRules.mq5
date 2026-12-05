//+------------------------------------------------------------------+
//|                                                 TestFvgRules.mq5 |
//|                                                     SmartMoneyEA |
//|  Tests del FVG (Fase 7). Especificación: docs/definitions.md §7   |
//|  (F1–F3, aprobadas 2026-12-04).                                   |
//|                                                                  |
//|  Ejecutar como Script. Resultado en la pestaña "Expertos".        |
//|                                                                  |
//|  1. Autocomprobaciones del framework.                            |
//|  2. Casos de especificación por los motores reales (§6 -> §7),    |
//|     con invariantes y referencia de fuerza bruta en cada caso.    |
//|     Esperados calculados a mano y contrastados con                |
//|     Python/analysis/fvg_oracle.py --case.                         |
//|  3. Robustez: 6 timeframes, entradas incoherentes, R2, cebado,    |
//|     huecos de tiempo, sin look-ahead, inmutabilidad, Reset,       |
//|     propiedad aleatoria contra la referencia y capacidad.         |
//+------------------------------------------------------------------+
#property script_show_inputs false

#include "FvgTestFramework.mqh"

CFvgCase *g_cases[];
int       g_passed = 0;
int       g_failed = 0;

CFvgCase *NewCase(const string name, const string rule)
  {
   CFvgCase *c = new CFvgCase(name, rule);
   const int n = ArraySize(g_cases);
   ArrayResize(g_cases, n + 1);
   g_cases[n] = c;
   return(c);
  }

void Check(const bool condition, const string name)
  {
   if(condition)
      g_passed++;
   else
     {
      g_failed++;
      PrintFormat("FAIL: %s", name);
     }
  }

#define Q   2000.0, 2005.0, 1995.0, 2000.0     // vela tranquila (TR 10,00)

//+------------------------------------------------------------------+
//| Casos de especificación (docs/definitions.md §7)                 |
//| Base(): velas 0..14 -> la vela 15 o posterior tiene 14 TR previas |
//| de 1 000 puntos (ATR 10,00) mientras sigan las velas tranquilas.  |
//+------------------------------------------------------------------+
void BuildCases(void)
  {
   //--- [F1] Alcista básico: Low3 > High1, zona High1 .. Low3
     {
      CFvgCase *c = NewCase("FVG alcista por mechas", "F1");
      c.Base(); c.Bar(Q); c.Bar(2000, 2008, 1999, 2007); c.Bar(2007, 2012, 2006, 2010);
      c.Fvg(17, +1, 200500, 200600, 14000);
     }
   //--- [F1] Igualdad Low3 = High1: no hay hueco
     {
      CFvgCase *c = NewCase("Low3 = High1 no es FVG", "F1");
      c.Base(); c.Bar(Q); c.Bar(2000, 2008, 1999, 2007); c.Bar(2007, 2012, 2005, 2010);
     }
   //--- [F1/F2] Hueco de 1 punto: es FVG (sin tamaño mínimo)
     {
      CFvgCase *c = NewCase("Hueco de 1 punto es FVG", "F1/F2");
      c.Base(); c.Bar(Q); c.Bar(2000, 2008, 1999, 2007); c.Bar(2007, 2012, 2005.01, 2010);
      c.Fvg(17, +1, 200500, 200501, 14000);
     }
   //--- [F1] Bajista: High3 < Low1, zona High3 .. Low1
     {
      CFvgCase *c = NewCase("FVG bajista por mechas", "F1");
      c.Base(); c.Bar(Q); c.Bar(2000, 2001, 1992, 1993); c.Bar(1993, 1994, 1990, 1991);
      c.Fvg(17, -1, 199400, 199500, 14000);
     }
   //--- [F1] Igualdad High3 = Low1 bajista: no
     {
      CFvgCase *c = NewCase("High3 = Low1 no es FVG", "F1");
      c.Base(); c.Bar(Q); c.Bar(2000, 2001, 1992, 1993); c.Bar(1993, 1995, 1990, 1991);
     }
   //--- [F1] Por mechas, no por cuerpos: los cuerpos dejarían hueco, las mechas no
     {
      CFvgCase *c = NewCase("Mechas solapadas: no es FVG aunque los cuerpos no se toquen", "F1");
      c.Base(); c.Bar(2000, 2008, 1995, 2001); c.Bar(2001, 2009, 2000, 2008); c.Bar(2006, 2010, 2007.99, 2009);
      c.Bar(2009, 2009, 2008, 2008.5);
     }
   //--- [F1] Vela 2 Doji o de color contrario: sin condición sobre la vela 2
     {
      CFvgCase *c = NewCase("Vela 2 Doji: es FVG", "F1");
      c.Base(); c.Bar(Q); c.Bar(2010, 2012, 2008, 2010); c.Bar(2010, 2011, 2007, 2009);
      c.Fvg(16, +1, 200500, 200800, 14000);
      c.Fvg(17, +1, 200500, 200700, 14000);
     }
   //--- [F3] Vela 2 Displacement alcista sin CHOCH
     {
      CFvgCase *c = NewCase("Vela 2 Displacement de la misma dirección, sin CHOCH", "F3");
      c.Base(); c.Bar(Q); c.Bar(2000, 2012, 1999, 2011); c.Bar(2011, 2015, 2006, 2014);
      c.Fvg(17, +1, 200500, 200600, 14000, true);
     }
   //--- [F3] Vela 2 Displacement ligado al CHOCH de su misma vela
     {
      CFvgCase *c = NewCase("Hereda CHOCH de la vela 2 (ordinal 1, 0 velas)", "F3");
      c.Base(); c.Bar(Q); c.Bar(2000, 2012, 1999, 2011, "U"); c.Bar(2011, 2015, 2006, 2014);
      c.Fvg(17, +1, 200500, 200600, 14000, true, 16, 1, 0);
     }
   //--- [F3] Vela 2 Displacement de dirección contraria: no se marca
     {
      CFvgCase *c = NewCase("Vela 2 Displacement contrario: sin Displacement", "F3");
      c.Base(); c.Bar(Q); c.Bar(2030, 2030, 2010, 2015); c.Bar(2015, 2020, 2010, 2018);
      c.Fvg(16, +1, 200500, 201000, 14000);
      c.Fvg(17, +1, 200500, 201000, 14000);
     }
   //--- [F3] Displacement en la vela 3 (no en la 2): no cuenta
     {
      CFvgCase *c = NewCase("Displacement en la vela 3 no se asocia", "F3");
      c.Base(); c.Bar(Q); c.Bar(2000, 2008, 1999, 2007); c.Bar(2007, 2030, 2006, 2029);
      c.Fvg(17, +1, 200500, 200600, 14000);
     }
   //--- [F3] Herencia de ordinal 1 y 2 y de barsSinceChoch del Displacement
     {
      CFvgCase *c = NewCase("Hereda ordinal y velas desde el CHOCH", "F3");
      c.Base();
      c.Bar(Q, "U");                          // 15: CHOCH UP
      c.Bar(Q);                               // 16
      c.Bar(2000, 2012, 1999, 2011);          // 17: Displacement ordinal 1, 2 velas
      c.Bar(2011, 2015, 2006, 2014);          // 18: FVG (16,17,18) con Displacement
      c.Bar(2014, 2014, 2013, 2014);          // 19: FVG (17,18,19), vela 2 sin Displacement
      c.Bar(2014, 2030, 2014, 2030);          // 20: Displacement ordinal 2, 5 velas
      c.Bar(2030, 2035, 2031, 2034);          // 21: FVG (19,20,21) con Displacement
      c.Fvg(18, +1, 200500, 200600, 14000, true, 15, 1, 2);
      c.Fvg(19, +1, 201200, 201300, 14300);
      c.Fvg(21, +1, 201400, 203100, 13300, true, 15, 2, 5);
     }
   //--- [F3/§6 C5] Doble CHOCH en la vela 2: hereda el último CHOCH del cierre (vía la §6)
     {
      CFvgCase *c = NewCase("Doble CHOCH en la vela 2: hereda el vigente", "F3");
      c.Base();
      c.Bar(2000, 2001, 1992, 1993, "D");     // 15
      c.Bar(1993, 1993, 1970, 1971, "UD");    // 16: Displacement bajista ligado al DOWN de esta vela
      c.Bar(1971, 1990, 1965, 1980);          // 17
      c.Fvg(16, -1, 199300, 199500, 14000);
      c.Fvg(17, -1, 199000, 199200, 13900, true, 16, 1, 0);
     }
   //--- [Derivada] Tríos solapados: cada uno es un FVG independiente (no se fusionan)
     {
      CFvgCase *c = NewCase("FVG consecutivos no se fusionan", "derivada/R3");
      c.Base();
      c.Bar(2000, 2005, 2000, 2005); c.Bar(2005, 2010, 2005, 2010); c.Bar(2010, 2015, 2010, 2015); c.Bar(2015, 2020, 2015, 2020);
      c.Fvg(17, +1, 200500, 201000, 13500);
      c.Fvg(18, +1, 201000, 201500, 13000);
     }
   //--- [F2] Sin 14 TR para la vela 2: se registra igual (ATR no disponible, tamaño/ATR = 0)
     {
      CFvgCase *c = NewCase("FVG sin ATR disponible se registra", "F2");
      c.Bar(Q); c.Bar(2000, 2008, 1999, 2007); c.Bar(2007, 2012, 2006, 2010);
      c.Fvg(2, +1, 200500, 200600, 0, false, -1, 0, -1, false);
     }
   //--- [Técnica] Velas de cebado: nunca forman parte de un FVG
     {
      CFvgCase *c = NewCase("Las velas de cebado no forman FVG", "técnica");
      c.primeCount = 15;
      c.Base();
      c.Bar(2000, 2008, 1999, 2007);          // 15: primera vela entregada
      c.Bar(2007, 2012, 2006, 2010);          // 16: (14,15,16) sería FVG, pero 14 es de cebado
      c.Bar(2010, 2011, 2009, 2010);          // 17: (15,16,17) sí
      c.Bar(2010, 2014, 2011, 2013);          // 18
      c.Fvg(17, +1, 200800, 200900, 13900);
     }
   //--- [Técnica] Normalización a puntos con ruido de coma flotante
     {
      CFvgCase *c = NewCase("Normalización a puntos", "técnica");
      c.Base(); c.Bar(Q); c.Bar(2000, 2008, 1999, 2007); c.Bar(2007, 2012, 2005.1 - 0.09, 2010);   // 2005,01 con ruido
      c.Fvg(17, +1, 200500, 200501, 14000);
     }
   //--- [Calentamiento §2.5]
     {
      CFvgCase *c = NewCase("in_warmup antes del fin del calentamiento de la §2.5", "técnica");
      c.warmupBar = 18;
      c.Base();
      c.Bar(2000, 2005, 2000, 2005); c.Bar(2005, 2010, 2005, 2010); c.Bar(2010, 2015, 2010, 2015); c.Bar(2015, 2020, 2015, 2020);
      c.Fvg(17, +1, 200500, 201000, 13500);     // calentamiento (17 < 18)
      c.Fvg(18, +1, 201000, 201500, 13000);     // ya no
     }
  }

//+------------------------------------------------------------------+
bool CompareFvg(CFvgCase *tc, const TestFvg &got[], string &why)
  {
   if(ArraySize(got) != ArraySize(tc.fexp))
     {
      why = StringFormat("esperados %d, obtenidos %d", ArraySize(tc.fexp), ArraySize(got));
      return(false);
     }
   for(int i = 0; i < ArraySize(got); i++)
      if(!TestFvgEq(tc.fexp[i], got[i]))
        {
         why = StringFormat("#%d esperado [%s] obtenido [%s]", i, TestFvgToStr(tc.fexp[i]), TestFvgToStr(got[i]));
         return(false);
        }
   return(true);
  }

void FrameworkSelfTests(void)
  {
   CFvgCase *ref = NULL;
   for(int i = 0; i < ArraySize(g_cases); i++)
      if(ArraySize(g_cases[i].fexp) >= 3)
        {
         ref = g_cases[i];
         break;
        }
   Check(ref != NULL, "framework: existe un caso con 3 o más esperados");
   if(ref == NULL)
      return;
   string why;
   TestFvg base[];
   ArrayCopy(base, ref.fexp);
   Check(CompareFvg(ref, base, why), "framework: resultado idéntico se acepta");
   for(int m = 0; m < 13; m++)
     {
      TestFvg r[];
      ArrayCopy(r, base);
      string what;
      switch(m)
        {
         case 0:  r[0].bar3++;                       what = "vela 3";          break;
         case 1:  r[0].direction = -r[0].direction;  what = "dirección";       break;
         case 2:  r[0].top++;                        what = "límite superior"; break;
         case 3:  r[0].bottom--;                     what = "límite inferior"; break;
         case 4:  r[0].size++;                       what = "tamaño";          break;
         case 5:  r[0].atrValid = !r[0].atrValid;    what = "ATR disponible";  break;
         case 6:  r[0].trSum++;                      what = "suma de TR";      break;
         case 7:  r[0].disp = !r[0].disp;            what = "Displacement";    break;
         case 8:  r[0].chochBar++;                   what = "CHOCH";           break;
         case 9:  r[0].ordinal++;                    what = "ordinal";         break;
         case 10: r[0].barsSince++;                  what = "velas desde";     break;
         case 11: r[0].inWarmup = !r[0].inWarmup;    what = "calentamiento";   break;
         default: ArrayResize(r, ArraySize(r) - 1);  what = "FVG ausente";     break;
        }
      Check(!CompareFvg(ref, r, why), "framework: detecta " + what);
     }
   for(int i = 0; i < ArraySize(g_cases); i++)
     {
      TestFvg r[];
      RefFvgs(g_cases[i], r);
      Check(CompareFvg(g_cases[i], r, why), "framework: referencia = esperados en " + g_cases[i].name + " " + why);
     }
  }

//+------------------------------------------------------------------+
//| Robustez                                                         |
//+------------------------------------------------------------------+
CFvgCase *RandomCase(const int seed, const int nbars, const ENUM_TIMEFRAMES tf)
  {
   MathSrand(seed);
   CFvgCase *c = new CFvgCase("aleatorio", "propiedad");
   c.timeframe  = tf;
   c.k          = 0.5 + (MathRand() % 11) / 10.0;
   c.warmupBar  = MathRand() % 200;
   c.primeCount = 15;
   double price = 2000.0;
   for(int i = 0; i < nbars; i++)
     {
      const bool gap = (MathRand() % 20 == 0);                     // apertura con hueco (5 %)
      const double o = price + (gap ? (MathRand() % 4001 - 2000) / 100.0 : (MathRand() % 201 - 100) / 100.0);
      double cl;
      const int r = MathRand() % 10;
      if(r == 0)
         cl = o;
      else if(r < 3)
         cl = o + (MathRand() % 3001 - 1500) / 100.0;
      else
         cl = o + (MathRand() % 601 - 300) / 100.0;
      const double h = MathMax(o, cl) + (MathRand() % 300) / 100.0;
      const double l = MathMin(o, cl) - (MathRand() % 300) / 100.0;
      const int q = MathRand() % 40;
      const string ch = (i < c.primeCount) ? "" : (q == 0) ? "U" : (q == 1) ? "D" : (q == 2) ? "UD" : (q == 3) ? "DU" : "";
      c.Bar(o, h, l, cl, ch);
      price = cl;
     }
   return(c);
  }

void RobustnessTests(void)
  {
   string why;
   DisplacementEvent noDisp;
   ZeroMemory(noDisp);

   //--- 6 timeframes
     {
      const ENUM_TIMEFRAMES tfs[6] = { PERIOD_H4, PERIOD_H1, PERIOD_M30, PERIOD_M15, PERIOD_M5, PERIOD_M1 };
      bool ok = true;
      for(int t = 0; t < 6; t++)
        {
         CFvgCase *c = RandomCase(555, 1500, tfs[t]);
         TestFvg got[];
         FvgEvent ev[];
         long an = 0;
         ok = ok && RunFvgCase(c, got, ev, an) && CheckFvgInvariants(c, got, ev, an, why) && ArraySize(got) > 0;
         for(int i = 0; i < ArraySize(ev); i++)
            ok = ok && ev[i].timeframe == tfs[t] && ev[i].confirmedAt - ev[i].bar3Time == PeriodSeconds(tfs[t]);
         delete c;
        }
      Check(ok, "robustez: H4, H1, M30, M15, M5 y M1 con su propio timeframe y la misma referencia " + why);
     }
   //--- Displacement de otra vela o de otro timeframe: anomalía, no se marca
     {
      CFvgEngine e;
      e.Init(PERIOD_M5, DISP_TEST_DIGITS, DISP_TEST_POINT);
      const datetime t0 = DISP_TEST_BASE_TIME;
      for(int i = 0; i < 16; i++)
         e.OnBarClose(t0 + i * 300, t0 + (i + 1) * 300, Q, false, noDisp, 0);
      DisplacementEvent d;
      ZeroMemory(d);
      d.timeframe = PERIOD_M1; d.direction = +1; d.barTime = t0 + 16 * 300; d.confirmedAt = t0 + 17 * 300;
      e.OnBarClose(t0 + 16 * 300, t0 + 17 * 300, 2000, 2012, 1999, 2011, true, d, 0);   // otro timeframe
      e.OnBarClose(t0 + 17 * 300, t0 + 18 * 300, 2011, 2015, 2006, 2014, false, noDisp, 0);
      FvgEvent f;
      const bool got1 = e.GetEvent(0, f);
      d.timeframe = PERIOD_M5; d.barTime = t0 + 17 * 300; d.confirmedAt = t0 + 18 * 300;   // de otra vela
      e.OnBarClose(t0 + 18 * 300, t0 + 19 * 300, 2014, 2030, 2014, 2029, true, d, 0);
      Check(got1 && !f.displacement && e.Anomalies() == 2 && e.WithDisplacement() == 0,
            "robustez: Displacement de otro timeframe o de otra vela no se asocia (anomalía)");
     }
   //--- Cebado después de una vela entregada: rechazado
     {
      CFvgEngine e;
      e.Init(PERIOD_M1, DISP_TEST_DIGITS, DISP_TEST_POINT);
      const datetime t0 = DISP_TEST_BASE_TIME;
      e.OnPrimeBar(t0, t0 + 60, Q);
      e.OnBarClose(t0 + 60, t0 + 120, Q, false, noDisp, 0);
      Check(!e.OnPrimeBar(t0 + 120, t0 + 180, Q) && e.Anomalies() == 1 && e.PrimedBars() == 1,
            "robustez: vela de cebado tras una vela entregada se rechaza");
     }
   //--- R2
     {
      CFvgEngine e;
      e.Init(PERIOD_M1, DISP_TEST_DIGITS, DISP_TEST_POINT);
      const datetime t0 = DISP_TEST_BASE_TIME;
      for(int i = 0; i < 5; i++)
         e.OnBarClose(t0 + i * 60, t0 + (i + 1) * 60, 2000 + i * 10, 2005 + i * 10, 2000 + i * 10, 2005 + i * 10, false, noDisp, 0);
      const long n0 = e.TotalEvents(), b0 = e.BarsProcessed();
      const int r1 = e.OnBarClose(t0 + 4 * 60, t0 + 5 * 60, 2100, 2105, 2100, 2105, false, noDisp, 0);
      const int r2 = e.OnBarClose(t0, t0 + 60, 2100, 2105, 2100, 2105, false, noDisp, 0);
      const int r3 = e.OnBarClose(t0 + 9 * 60, t0 + 9 * 60, 2100, 2105, 2100, 2105, false, noDisp, 0);
      Check(n0 == 3 && r1 == -1 && r2 == -1 && r3 == -1 && e.TotalEvents() == n0 && e.BarsProcessed() == b0,
            "robustez R2: vela repetida, anterior o sin cerrar se rechaza");
     }
   //--- Hueco de tiempo (fin de semana): las velas consecutivas de la serie forman FVG igual
     {
      CFvgEngine e;
      e.Init(PERIOD_H1, DISP_TEST_DIGITS, DISP_TEST_POINT);
      const datetime fri = D'2026.11.06 22:00', mon = D'2026.11.09 01:00';
      e.OnBarClose(fri - 3600, fri, 2000, 2005, 1995, 2000, false, noDisp, 0);
      e.OnBarClose(fri, fri + 3600, 2000, 2005, 1999, 2004, false, noDisp, 0);
      e.OnBarClose(mon, mon + 3600, 2020, 2025, 2015, 2022, false, noDisp, 0);
      FvgEvent f;
      Check(e.GetEvent(0, f) && f.direction == +1 && f.bottomPoints == 200500 && f.topPoints == 201500 &&
            f.bar2Time == fri && f.bar3Time == mon && f.confirmedAt == mon + 3600,
            "robustez: hueco de fin de semana entre velas consecutivas forma FVG");
     }
   //--- Sin look-ahead: prefijos
     {
      CFvgCase *c = RandomCase(4242, 2000, PERIOD_M1);
      TestFvg full[];
      FvgEvent fev[];
      long an = 0;
      bool ok = RunFvgCase(c, full, fev, an);
      for(int t = 20; ok && t <= 2000; t += 97)
        {
         TestFvg part[];
         FvgEvent pev[];
         ok = RunFvgCase(c, part, pev, an, t);
         int expectN = 0;
         while(expectN < ArraySize(full) && full[expectN].bar3 < t)
            expectN++;
         ok = ok && ArraySize(part) == expectN;
         for(int i = 0; ok && i < expectN; i++)
            ok = TestFvgEq(full[i], part[i]);
        }
      delete c;
      Check(ok, "robustez anti-lookahead: el resultado hasta la vela t no depende de velas posteriores");
     }
   //--- Inmutabilidad
     {
      CFvgCase *c = RandomCase(99, 3000, PERIOD_M1);
      TestFvg half[], full[];
      FvgEvent hev[], fev[];
      long an = 0;
      bool ok = RunFvgCase(c, half, hev, an, 1500) && RunFvgCase(c, full, fev, an);
      for(int q = 0; ok && q < ArraySize(hev); q++)
         ok = hev[q].bar3Time == fev[q].bar3Time && hev[q].direction == fev[q].direction &&
              hev[q].topPoints == fev[q].topPoints && hev[q].bottomPoints == fev[q].bottomPoints &&
              hev[q].displacement == fev[q].displacement && hev[q].chochBarTime == fev[q].chochBarTime &&
              hev[q].ordinal == fev[q].ordinal && hev[q].trSumPoints == fev[q].trSumPoints && hev[q].inWarmup == fev[q].inWarmup;
      //--- además, sobre UNA misma instancia: lo leído a mitad no cambia al seguir
      CFvgEngine e;
      e.Init(PERIOD_M1, DISP_TEST_DIGITS, DISP_TEST_POINT);
      FvgEvent snap[];
      for(int i = 0; i < ArraySize(c.bars); i++)
        {
         const datetime t = DISP_TEST_BASE_TIME + i * 60;
         e.OnBarClose(t, t + 60, c.bars[i].open, c.bars[i].high, c.bars[i].low, c.bars[i].close, false, noDisp, 0);
         if(i == 1500)
           {
            ArrayResize(snap, e.EventCount());
            for(int q = 0; q < e.EventCount(); q++)
               e.GetEvent(e.EventCount() - 1 - q, snap[q]);
           }
        }
      for(int q = 0; ok && q < ArraySize(snap); q++)
        {
         FvgEvent now;
         e.GetEvent(e.EventCount() - 1 - q, now);
         ok = now.bar3Time == snap[q].bar3Time && now.topPoints == snap[q].topPoints &&
              now.bottomPoints == snap[q].bottomPoints && now.trSumPoints == snap[q].trSumPoints;
        }
      delete c;
      Check(ok && ArraySize(hev) > 0 && ArraySize(snap) > 0, "robustez R3: los FVG ya emitidos no se reescriben");
     }
   //--- Reset
     {
      CFvgEngine e;
      e.Init(PERIOD_M1, DISP_TEST_DIGITS, DISP_TEST_POINT);
      const datetime t0 = DISP_TEST_BASE_TIME;
      e.OnPrimeBar(t0, t0 + 60, Q);
      e.OnBarClose(t0 + 60, t0 + 120, 2000, 2005, 2000, 2005, false, noDisp, 0);
      e.OnBarClose(t0 + 120, t0 + 180, 2005, 2010, 2005, 2010, false, noDisp, 0);
      e.Reset();
      const bool clean = e.EventCount() == 0 && e.BarsProcessed() == 0 && e.PrimedBars() == 0;
      //--- tras Reset, las velas anteriores no cuentan como velas 1 y 2
      e.OnBarClose(t0 + 180, t0 + 240, 2010, 2015, 2010, 2015, false, noDisp, 0);
      e.OnBarClose(t0 + 240, t0 + 300, 2015, 2020, 2015, 2020, false, noDisp, 0);
      const long afterTwo = e.TotalEvents();
      const bool primeOk = e.OnPrimeBar(t0 + 300, t0 + 360, Q);   // tras entregar velas: rechazado
      CFvgEngine bad;
      Check(clean && afterTwo == 0 && !primeOk && !bad.Init(PERIOD_M1, 2, 0.0), "robustez Reset y punto inválido");
     }
   //--- Propiedad
     {
      bool ok = true;
      long total = 0, withDisp = 0, linked = 0, ord2 = 0, contrary = 0, up = 0, one = 0;
      for(int seed = 1; seed <= 30; seed++)
        {
         CFvgCase *c = RandomCase(seed, 3000, PERIOD_M1);
         TestFvg got[];
         FvgEvent ev[];
         long an = 0;
         why = "";
         if(!RunFvgCase(c, got, ev, an) || !CheckFvgInvariants(c, got, ev, an, why))
           {
            ok = false;
            PrintFormat("   semilla %d: %s", seed, why);
           }
         TestDisp disp[];
         RefDisplacements(c, disp);
         for(int i = 0; i < ArraySize(got); i++)
           {
            total++;
            if(got[i].direction > 0) up++;
            if(got[i].size == 1) one++;
            if(got[i].disp) withDisp++;
            if(got[i].chochBar >= 0) linked++;
            if(got[i].ordinal >= 2) ord2++;
            for(int q = 0; q < ArraySize(disp); q++)
               if(disp[q].bar == got[i].bar3 - 1 && disp[q].direction != got[i].direction)
                  contrary++;
           }
         delete c;
        }
      PrintFormat("   propiedad: 30 series x 3000 velas -> %I64d FVG (%I64d UP), %I64d con Displacement, %I64d ligados a CHOCH, "
                  "%I64d con ordinal >= 2, %I64d con Displacement contrario en la vela 2, %I64d de 1 punto",
                  total, up, withDisp, linked, ord2, contrary, one);
      Check(ok, "robustez propiedad: motor = referencia de fuerza bruta en 30 series aleatorias");
      Check(withDisp > 0 && total > withDisp && linked > 0 && withDisp > linked && ord2 > 0 && contrary > 0 &&
            up > 0 && total > up && one > 0,
            "robustez propiedad: cobertura de ambas direcciones, con/sin Displacement, CHOCH, ordinal >= 2, contrarios y 1 punto");
     }
   //--- Capacidad: 300 000 FVG sin recorte
     {
      CFvgEngine e;
      e.Init(PERIOD_M1, DISP_TEST_DIGITS, DISP_TEST_POINT);
      const datetime t0 = DISP_TEST_BASE_TIME;
      const int total = 300002;
      for(int i = 0; i < total; i++)
        {
         const double lo = 2000.0 + i * 0.10;
         e.OnBarClose(t0 + (datetime)i * 60, t0 + (datetime)(i + 1) * 60, lo, lo + 0.05, lo, lo + 0.05, false, noDisp, 0);
        }
      FvgEvent first, last;
      e.GetEvent(e.EventCount() - 1, first);
      e.GetEvent(0, last);
      Check(e.TotalEvents() == total - 2 && first.barIndex == 2 && last.barIndex == total - 1,
            StringFormat("robustez capacidad: %I64d FVG guardados sin recorte", e.TotalEvents()));
     }
  }

//+------------------------------------------------------------------+
void OnStart(void)
  {
   BuildCases();

   FrameworkSelfTests();
   const int frameworkOk = g_passed, frameworkFail = g_failed;

   int specOk = 0, specFail = 0;
   for(int i = 0; i < ArraySize(g_cases); i++)
     {
      TestFvg got[];
      FvgEvent ev[];
      long an = 0;
      string why = "";
      bool ok = RunFvgCase(g_cases[i], got, ev, an);
      if(!ok)
         why = "un motor rechazó una vela";
      ok = ok && CompareFvg(g_cases[i], got, why);
      ok = ok && CheckFvgInvariants(g_cases[i], got, ev, an, why);
      if(ok)
         specOk++;
      else
        {
         specFail++;
         PrintFormat("FAIL [%s] %s: %s", g_cases[i].rule, g_cases[i].name, why);
        }
     }

   const int beforeOk = g_passed, beforeFail = g_failed;
   RobustnessTests();

   PrintFormat("TestFvgRules framework: %d OK, %d FAIL", frameworkOk, frameworkFail);
   PrintFormat("TestFvgRules robustez: %d OK, %d FAIL", g_passed - beforeOk, g_failed - beforeFail);
   PrintFormat("TestFvgRules especificación: %d OK, %d FAIL de %d casos", specOk, specFail, ArraySize(g_cases));

   for(int i = 0; i < ArraySize(g_cases); i++)
      delete g_cases[i];
  }
//+------------------------------------------------------------------+
