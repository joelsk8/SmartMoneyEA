//+------------------------------------------------------------------+
//|                                        TestDisplacementRules.mq5 |
//|                                                     SmartMoneyEA |
//|  Tests del Displacement (Fase 6). Especificación:                 |
//|  docs/definitions.md §6 (C1–C5, aprobadas 2026-12-04).            |
//|                                                                  |
//|  Ejecutar como Script. Resultado en la pestaña "Expertos".        |
//|                                                                  |
//|  1. Autocomprobaciones del framework.                            |
//|  2. Casos de especificación por el motor real, con invariantes y  |
//|     referencia de fuerza bruta en cada caso. Los esperados se     |
//|     calcularon a mano y se contrastaron con                       |
//|     Python/analysis/displacement_oracle.py --case.                |
//|  3. Robustez: 6 timeframes, entradas incoherentes, R2, sin        |
//|     look-ahead (prefijos), inmutabilidad, Reset, k inválido,      |
//|     propiedad aleatoria contra la referencia y capacidad.         |
//+------------------------------------------------------------------+
#property script_show_inputs false

#include "DisplacementTestFramework.mqh"

CDispCase *g_cases[];
int        g_passed = 0;
int        g_failed = 0;

CDispCase *NewCase(const string name, const string rule)
  {
   CDispCase *c = new CDispCase(name, rule);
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

#define Q   2000.0, 2005.0, 1995.0, 2000.0     // vela tranquila (TR 10,00 tras un cierre en 2000)
#define UP  2000.0, 2060.0, 2000.0, 2060.0     // Displacement alcista claro
#define DN  2000.0, 2000.0, 1940.0, 1940.0     // Displacement bajista claro

//+------------------------------------------------------------------+
//| Casos de especificación (docs/definitions.md §6)                 |
//| Base(): velas 0..14 con TR 10,00 -> la vela 15 tiene ATR = 10,00 |
//| (14 TR anteriores = 14 000 puntos).                              |
//+------------------------------------------------------------------+
void BuildCases(void)
  {
   //--- [C1] Cuerpo exactamente igual a k x ATR: es Displacement (>=)
     {
      CDispCase *c = NewCase("Cuerpo = k x ATR es Displacement", "C1");
      c.checkPoints = true;
      c.Base(); c.Bar(2000.0, 2010.0, 2000.0, 2010.0);
      c.Expect(15, +1, -1, 0, -1, 1000, 14000);
     }
   //--- [C1] Cuerpo un punto inferior: no
     {
      CDispCase *c = NewCase("Cuerpo un punto por debajo no es Displacement", "C1");
      c.Base(); c.Bar(2000.0, 2010.0, 2000.0, 2009.99);
     }
   //--- [C1] Cuerpo un punto superior: sí
     {
      CDispCase *c = NewCase("Cuerpo un punto por encima es Displacement", "C1");
      c.checkPoints = true;
      c.Base(); c.Bar(2000.0, 2011.0, 2000.0, 2010.01);
      c.Expect(15, +1, -1, 0, -1, 1001, 14000);
     }
   //--- [C1] Bajista
     {
      CDispCase *c = NewCase("Vela bajista: Displacement bajista", "C1");
      c.checkPoints = true;
      c.Base(); c.Bar(2000.0, 2000.0, 1990.0, 1990.0);
      c.Expect(15, -1, -1, 0, -1, 1000, 14000);
     }
   //--- [C1] Doji con rango enorme: nunca
     {
      CDispCase *c = NewCase("Doji (Close = Open): nunca es Displacement", "C1");
      c.Base(); c.Bar(2000.0, 2100.0, 1900.0, 2000.0);
     }
   //--- [C1] El ATR no incluye la vela evaluada (con ella sería 23,57 y no llegaría)
     {
      CDispCase *c = NewCase("ATR sin la vela evaluada", "C1");
      c.checkPoints = true;
      c.Base(); c.Bar(2000.0, 2100.0, 1900.0, 2010.0);
      c.Expect(15, +1, -1, 0, -1, 1000, 14000);
     }
   //--- [C1] El ATR sí incluye la vela anterior: su TR de 200 eleva el umbral
     {
      CDispCase *c = NewCase("ATR con la TR de la vela anterior", "C1");
      c.Base(); c.Bar(2000.0, 2100.0, 1900.0, 2000.0); c.Bar(2000.0, 2010.0, 2000.0, 2010.0);
     }
   //--- [C1] Calentamiento del ATR: con 14 velas previas (13 TR) no se evalúa
     {
      CDispCase *c = NewCase("Sin 14 TR anteriores no se evalúa", "C1/ATR");
      c.Repeat(14, 2000.0, 2005.0, 1995.0, 2000.0); c.Bar(2000.0, 2100.0, 2000.0, 2100.0);
     }
   //--- [C1] Tolerancia de k: 1,1 x 14 000 = 15 400,000000000002 en coma flotante; 1 100 pts x 14 = 15 400
     {
      CDispCase *c = NewCase("Tolerancia: k = 1,1 con igualdad exacta", "C1/técnica");
      c.checkPoints = true;
      c.k = 1.1;
      c.Base(); c.Bar(2000.0, 2011.0, 2000.0, 2011.0);
      c.Expect(15, +1, -1, 0, -1, 1100, 14000);
     }
   //--- [C1] Normalización: precios con ruido de coma flotante se llevan a puntos enteros
     {
      CDispCase *c = NewCase("Normalización a puntos", "C1/técnica");
      c.checkPoints = true;
      for(int i = 0; i < 15; i++)
         c.Bar(2000.1 + 0.2 - 0.3, 2005.1 - 0.1, 1995.3 - 0.3, 2000.7 - 0.7);   // = 2000 / 2005 / 1995 / 2000 con ruido
      c.Bar(2000.0, 2010.0, 2000.0, 2000.1 + 9.9);                              // cuerpo 10,00 con ruido
      c.Expect(15, +1, -1, 0, -1, 1000, 14000);
     }
   //--- [C1] ATR = 0 (14 velas planas): cualquier cuerpo cumple >= k x 0
     {
      CDispCase *c = NewCase("ATR = 0: cuerpo de 1 punto cumple", "C1");
      c.checkPoints = true;
      c.Repeat(15, 2000.0, 2000.0, 2000.0, 2000.0); c.Bar(2000.0, 2000.01, 2000.0, 2000.01);
      c.Expect(15, +1, -1, 0, -1, 1, 0);
     }
   //--- [C1] Doji con ATR = 0: tampoco (Close = Open nunca es Displacement, aunque 0 >= k x 0)
     {
      CDispCase *c = NewCase("Doji con ATR = 0: nunca es Displacement", "C1");
      c.Repeat(16, 2000.0, 2000.0, 2000.0, 2000.0);
     }
   //--- [C3] Sin CHOCH: se registra sin vínculo
     {
      CDispCase *c = NewCase("Displacement sin CHOCH", "C3/C4");
      c.Base(); c.Bar(UP);
      c.Expect(15, +1);
     }
   //--- [C3/C4/C5] Ventana completa: misma vela, ordinales, cambio de dirección, cierre y doble CHOCH
     {
      CDispCase *c = NewCase("Ventana: misma vela, ordinales 1-2-3, dirección, siguiente CHOCH, doble CHOCH", "C3/C4/C5");
      c.checkPoints = true;
      c.Base();
      c.Bar(UP, "U");          // 15: misma vela del CHOCH UP -> ordinal 1, 0 velas
      c.Bar(Q);                // 16
      c.Bar(UP);               // 17: ordinal 2, 2 velas
      c.Bar(DN);               // 18: dirección contraria -> sin vínculo
      c.Bar(UP);               // 19: ordinal 3, 4 velas
      c.Bar(Q, "D");           // 20: siguiente CHOCH (DOWN) cierra la ventana del UP
      c.Bar(UP);               // 21: ya no se liga al UP
      c.Bar(DN);               // 22: CHOCH DOWN de la vela 20, ordinal 1, 2 velas
      c.Bar(UP, "UD");         // 23: doble CHOCH; el vigente tras el cierre es el DOWN -> la vela alcista no se liga
      c.Bar(DN);               // 24: DOWN de la vela 23, ordinal 1, 1 vela
      c.Expect(15, +1, 15, 1, 0, 6000, 14000);
      c.Expect(17, +1, 15, 2, 2, 6000, 24500);
      c.Expect(18, -1, -1, 0, -1, 6000, 29500);
      c.Expect(19, +1, 15, 3, 4, 6000, 40500);
      c.Expect(21, +1, -1, 0, -1, 6000, 57000);
      c.Expect(22, -1, 20, 1, 2, 6000, 62000);
      c.Expect(23, +1, -1, 0, -1, 6000, 73000);
      c.Expect(24, -1, 23, 1, 1, 6000, 84000);
     }
   //--- [C5] Doble CHOCH con vela bajista: se liga al último CHOCH del cierre, en su misma vela
     {
      CDispCase *c = NewCase("Doble CHOCH con vela bajista: ordinal 1 en la misma vela", "C5");
      c.Base();
      c.Bar(Q, "D");           // 15
      c.Bar(DN, "UD");         // 16: el vigente es el DOWN de esta vela (el DOWN de la 15 queda sustituido)
      c.Bar(Q);                // 17
      c.Bar(DN);               // 18: ordinal 2 del DOWN de la 16
      c.Expect(16, -1, 16, 1, 0);
      c.Expect(18, -1, 16, 2, 2);
     }
   //--- [C3/C4] CHOCH sin Displacement en su vela: el primero posterior es ordinal 1
     {
      CDispCase *c = NewCase("Primer Displacement posterior al CHOCH es ordinal 1", "C3/C4");
      c.Base(); c.Bar(Q, "U"); c.Bar(Q); c.Bar(Q); c.Bar(UP);
      c.Expect(18, +1, 15, 1, 3);
     }
   //--- [Calentamiento §2.5] antes del fin del calentamiento in_warmup = 1; en su cierre ya no
     {
      CDispCase *c = NewCase("in_warmup antes del fin del calentamiento de la §2.5", "técnica");
      c.warmupBar = 17;
      c.Base(); c.Bar(UP); c.Bar(Q); c.Bar(UP); c.Bar(UP);
      c.Expect(15, +1);        // in_warmup (15 < 17)
      c.Expect(17, +1);        // ya no (cierre de la vela 17 = fin del calentamiento)
      c.Expect(18, +1);
     }
  }

//+------------------------------------------------------------------+
//| Autocomprobaciones del framework                                 |
//+------------------------------------------------------------------+
bool CompareDisp(CDispCase *tc, const TestDisp &got[], string &why)
  {
   if(ArraySize(got) != ArraySize(tc.expected))
     {
      why = StringFormat("esperados %d, obtenidos %d", ArraySize(tc.expected), ArraySize(got));
      return(false);
     }
   for(int i = 0; i < ArraySize(got); i++)
      if(!TestDispEq(tc.expected[i], got[i], tc.checkPoints))
        {
         why = StringFormat("#%d esperado [%s] obtenido [%s]", i, TestDispToStr(tc.expected[i]), TestDispToStr(got[i]));
         return(false);
        }
   return(true);
  }

void FrameworkSelfTests(void)
  {
   CDispCase *ref = NULL;
   for(int i = 0; i < ArraySize(g_cases); i++)
      if(ArraySize(g_cases[i].expected) >= 5)
        {
         ref = g_cases[i];
         break;
        }
   Check(ref != NULL, "framework: existe un caso con 5 o más esperados");
   if(ref == NULL)
      return;
   string why;
   TestDisp base[];
   ArrayCopy(base, ref.expected);
   Check(CompareDisp(ref, base, why), "framework: resultado idéntico se acepta");
   for(int m = 0; m < 10; m++)
     {
      TestDisp r[];
      ArrayCopy(r, base);
      string what;
      switch(m)
        {
         case 0: r[1].bar++;                       what = "vela";            break;
         case 1: r[1].direction = -r[1].direction; what = "dirección";       break;
         case 2: r[1].linked = !r[1].linked;       what = "vínculo";         break;
         case 3: r[1].chochBar++;                  what = "CHOCH ligado";    break;
         case 4: r[1].ordinal++;                   what = "ordinal";         break;
         case 5: r[1].barsSince++;                 what = "velas desde";     break;
         case 6: r[1].inWarmup = !r[1].inWarmup;   what = "calentamiento";   break;
         case 7: r[1].trSumPoints++;               what = "suma de TR";      break;
         case 8: ArrayResize(r, ArraySize(r) - 1); what = "evento ausente";  break;
         default:
            ArrayResize(r, ArraySize(r) + 1); r[ArraySize(r) - 1] = r[0]; what = "evento sobrante"; break;
        }
      Check(!CompareDisp(ref, r, why), "framework: detecta " + what);
     }
   //--- La referencia de fuerza bruta reproduce los esperados escritos a mano
   for(int i = 0; i < ArraySize(g_cases); i++)
     {
      TestDisp r[];
      RefDisplacements(g_cases[i], r);
      Check(CompareDisp(g_cases[i], r, why), "framework: referencia = esperados en " + g_cases[i].name + " " + why);
     }
  }

//+------------------------------------------------------------------+
//| Robustez                                                         |
//+------------------------------------------------------------------+
CDispCase *RandomCase(const int seed, const int nbars, const ENUM_TIMEFRAMES tf)
  {
   MathSrand(seed);
   CDispCase *c = new CDispCase("aleatorio", "propiedad");
   c.timeframe = tf;
   c.k = 0.5 + (MathRand() % 11) / 10.0;                   // 0,5 .. 1,5
   c.warmupBar = MathRand() % 200;
   double price = 2000.0;
   for(int i = 0; i < nbars; i++)
     {
      const double o = price + (MathRand() % 201 - 100) / 100.0;
      double cl;
      const int r = MathRand() % 10;
      if(r == 0)
         cl = o;                                            // doji
      else if(r < 3)
         cl = o + (MathRand() % 3001 - 1500) / 100.0;       // vela grande
      else
         cl = o + (MathRand() % 601 - 300) / 100.0;
      const double h = MathMax(o, cl) + (MathRand() % 300) / 100.0;
      const double l = MathMin(o, cl) - (MathRand() % 300) / 100.0;
      const int q = MathRand() % 40;
      const string ch = (q == 0) ? "U" : (q == 1) ? "D" : (q == 2) ? "UD" : (q == 3) ? "DU" : "";
      c.Bar(o, h, l, cl, ch);
      price = cl;
     }
   return(c);
  }

void RobustnessTests(void)
  {
   string why;

   //--- C2: los 6 timeframes dan el mismo resultado (en velas) y cada evento lleva su timeframe
     {
      const ENUM_TIMEFRAMES tfs[6] = { PERIOD_H4, PERIOD_H1, PERIOD_M30, PERIOD_M15, PERIOD_M5, PERIOD_M1 };
      bool ok = true;
      for(int t = 0; t < 6; t++)
        {
         CDispCase *c = RandomCase(777, 1500, tfs[t]);
         TestDisp got[];
         DisplacementEvent ev[];
         long an = 0;
         ok = ok && RunDispCase(c, got, ev, an) && CheckDispInvariants(c, got, ev, an, why) && ArraySize(got) > 0;
         for(int i = 0; i < ArraySize(ev); i++)
            ok = ok && ev[i].timeframe == tfs[t] && ev[i].confirmedAt - ev[i].barTime == PeriodSeconds(tfs[t]);
         delete c;
        }
      Check(ok, "robustez C2: H4, H1, M30, M15, M5 y M1 con su propio timeframe y la misma referencia " + why);
     }
   //--- C2: un CHOCH de otro timeframe o de otra vela se descarta como anomalía
     {
      CDisplacementEngine e;
      e.Init(PERIOD_M5, 1.0, DISP_TEST_DIGITS, DISP_TEST_POINT);
      const datetime t0 = DISP_TEST_BASE_TIME;
      ChochEvent none[];
      for(int i = 0; i < 15; i++)
         e.OnBarClose(t0 + i * 300, t0 + (i + 1) * 300, 2000, 2005, 1995, 2000, none, 0, 0);
      ChochEvent ch[];
      TestChochsOf("U", PERIOD_M1, t0 + 15 * 300, 300, ch);      // otro timeframe
      e.OnBarClose(t0 + 15 * 300, t0 + 16 * 300, UP, ch, 1, 0);
      TestChochsOf("U", PERIOD_M5, t0 + 15 * 300, 300, ch);      // vela anterior
      e.OnBarClose(t0 + 16 * 300, t0 + 17 * 300, UP, ch, 1, 0);
      DisplacementEvent a, b;
      e.GetEvent(1, a);
      e.GetEvent(0, b);
      Check(e.Anomalies() == 2 && e.EventCount() == 2 && !a.linked && !b.linked && e.ChochsSeen() == 0,
            "robustez C2: CHOCH de otro timeframe o de otra vela no abre ventana (anomalía)");
     }
   //--- R2: vela repetida, anterior o sin cerrar se rechaza sin cambiar el estado
     {
      CDisplacementEngine e;
      e.Init(PERIOD_M1, 1.0, DISP_TEST_DIGITS, DISP_TEST_POINT);
      const datetime t0 = DISP_TEST_BASE_TIME;
      ChochEvent none[];
      for(int i = 0; i < 16; i++)
         e.OnBarClose(t0 + i * 60, t0 + (i + 1) * 60, UP, none, 0, 0);
      const long n0 = e.TotalEvents(), b0 = e.BarsProcessed();
      const int r1 = e.OnBarClose(t0 + 15 * 60, t0 + 16 * 60, UP, none, 0, 0);
      const int r2 = e.OnBarClose(t0, t0 + 60, UP, none, 0, 0);
      const int r3 = e.OnBarClose(t0 + 20 * 60, t0 + 20 * 60, UP, none, 0, 0);
      Check(r1 == -1 && r2 == -1 && r3 == -1 && e.TotalEvents() == n0 && e.BarsProcessed() == b0,
            "robustez R2: vela repetida, anterior o sin cerrar se rechaza");
     }
   //--- Sin look-ahead: procesar solo las primeras t velas da exactamente el prefijo del resultado completo
     {
      CDispCase *c = RandomCase(4242, 2000, PERIOD_M1);
      TestDisp full[];
      DisplacementEvent fev[];
      long an = 0;
      bool ok = RunDispCase(c, full, fev, an);
      for(int t = 20; ok && t <= 2000; t += 97)
        {
         TestDisp part[];
         DisplacementEvent pev[];
         ok = RunDispCase(c, part, pev, an, t);
         int expectN = 0;
         while(expectN < ArraySize(full) && full[expectN].bar < t)
            expectN++;
         ok = ok && ArraySize(part) == expectN;
         for(int i = 0; ok && i < expectN; i++)
            ok = TestDispEq(full[i], part[i], true);
        }
      delete c;
      Check(ok, "robustez anti-lookahead: el resultado hasta la vela t no depende de velas posteriores");
     }
   //--- Inmutabilidad: los eventos ya emitidos no cambian al seguir procesando (CHOCH nuevos incluidos)
     {
      CDispCase *c = RandomCase(99, 3000, PERIOD_M1);
      CDisplacementEngine e;
      e.Init(PERIOD_M1, c.k, DISP_TEST_DIGITS, DISP_TEST_POINT);
      DisplacementEvent snap[];
      bool ok = true;
      for(int i = 0; i < ArraySize(c.bars); i++)
        {
         const datetime t = DISP_TEST_BASE_TIME + i * 60;
         ChochEvent ch[];
         const int n = TestChochsOf(c.bars[i].chochs, PERIOD_M1, t, 60, ch);
         e.OnBarClose(t, t + 60, c.bars[i].open, c.bars[i].high, c.bars[i].low, c.bars[i].close, ch, n, 0);
         if(i == 1500)
           {
            ArrayResize(snap, e.EventCount());
            for(int q = 0; q < e.EventCount(); q++)
               e.GetEvent(e.EventCount() - 1 - q, snap[q]);
           }
        }
      for(int q = 0; ok && q < ArraySize(snap); q++)
        {
         DisplacementEvent now;
         e.GetEvent(e.EventCount() - 1 - q, now);
         ok = now.barTime == snap[q].barTime && now.direction == snap[q].direction && now.linked == snap[q].linked &&
              now.chochBarTime == snap[q].chochBarTime && now.ordinal == snap[q].ordinal &&
              now.barsSinceChoch == snap[q].barsSinceChoch && now.trSumPoints == snap[q].trSumPoints &&
              now.inWarmup == snap[q].inWarmup && now.atr == snap[q].atr;
        }
      delete c;
      Check(ok && ArraySize(snap) > 0, "robustez R3: los Displacements y sus vínculos no se reescriben");
     }
   //--- Reset y k inválido
     {
      CDisplacementEngine e;
      e.Init(PERIOD_M1, 1.0, DISP_TEST_DIGITS, DISP_TEST_POINT);
      ChochEvent none[];
      ChochEvent ch[];
      const datetime t0 = DISP_TEST_BASE_TIME;
      for(int i = 0; i < 15; i++)
         e.OnBarClose(t0 + i * 60, t0 + (i + 1) * 60, Q, none, 0, 0);
      TestChochsOf("U", PERIOD_M1, t0 + 15 * 60, 60, ch);
      e.OnBarClose(t0 + 15 * 60, t0 + 16 * 60, UP, ch, 1, 0);
      e.Reset();
      const bool clean = e.EventCount() == 0 && e.BarsProcessed() == 0 && e.Linked() == 0 && e.ChochsSeen() == 0 &&
                         e.FirstEvaluatedBar() == 0;
      for(int i = 0; i < 15; i++)
         e.OnBarClose(t0 + i * 60, t0 + (i + 1) * 60, Q, none, 0, 0);
      e.OnBarClose(t0 + 15 * 60, t0 + 16 * 60, UP, none, 0, 0);   // sin CHOCH tras Reset: no hereda la ventana
      DisplacementEvent d;
      e.GetEvent(0, d);
      CDisplacementEngine bad;
      Check(clean && e.EventCount() == 1 && !d.linked && !bad.Init(PERIOD_M1, 0.0, 2, 0.01) &&
            !bad.Init(PERIOD_M1, -1.0, 2, 0.01), "robustez Reset y k <= 0 rechazado");
     }
   //--- Propiedad: el motor coincide con la referencia de fuerza bruta en estructuras aleatorias
     {
      bool ok = true;
      long total = 0, linked = 0, ord3 = 0, sameBar = 0, doubleChoch = 0;
      for(int seed = 1; seed <= 30; seed++)
        {
         CDispCase *c = RandomCase(seed, 3000, PERIOD_M1);
         TestDisp got[];
         DisplacementEvent ev[];
         long an = 0;
         why = "";
         if(!RunDispCase(c, got, ev, an) || !CheckDispInvariants(c, got, ev, an, why))
           {
            ok = false;
            PrintFormat("   semilla %d: %s", seed, why);
           }
         for(int i = 0; i < ArraySize(got); i++)
           {
            total++;
            if(got[i].linked) linked++;
            if(got[i].ordinal >= 3) ord3++;
            if(got[i].linked && got[i].barsSince == 0) sameBar++;
            if(got[i].linked && StringLen(c.bars[got[i].chochBar].chochs) == 2) doubleChoch++;
           }
         delete c;
        }
      PrintFormat("   propiedad: 30 series x 3000 velas -> %I64d displacements, %I64d ligados, %I64d con ordinal >= 3, "
                  "%I64d en la vela del CHOCH, %I64d ligados a una vela con doble CHOCH", total, linked, ord3, sameBar, doubleChoch);
      Check(ok, "robustez propiedad: motor = referencia de fuerza bruta en 30 series aleatorias");
      Check(linked > 0 && total > linked && ord3 > 0 && sameBar > 0 && doubleChoch > 0,
            "robustez propiedad: las series cubren ligados, sin vínculo, ordinal >= 3, misma vela y doble CHOCH");
     }
   //--- Capacidad: 300 000 Displacements sin recorte
     {
      CDisplacementEngine e;
      e.Init(PERIOD_M1, 1.0, DISP_TEST_DIGITS, DISP_TEST_POINT);
      ChochEvent none[];
      const datetime t0 = DISP_TEST_BASE_TIME;
      for(int i = 0; i < 15; i++)
         e.OnBarClose(t0 + i * 60, t0 + (i + 1) * 60, Q, none, 0, 0);
      const int total = 300000;
      for(int i = 0; i < total; i++)
        {
         const datetime t = t0 + (datetime)(15 + i) * 60;
         if(i % 2 == 0)
            e.OnBarClose(t, t + 60, 1999.5, 2000.5, 1999.5, 2000.5, none, 0, 0);   // cuerpo 100 pts = TR (las 14 primeras aún llevan TR de 1 000 pts de la base)
         else
            e.OnBarClose(t, t + 60, 2000.5, 2000.5, 1999.5, 1999.5, none, 0, 0);
        }
      DisplacementEvent first, last;
      e.GetEvent(e.EventCount() - 1, first);
      e.GetEvent(0, last);
      Check(e.TotalEvents() == total - 14 && e.EventCount() == e.TotalEvents() && first.barIndex < 40 &&
            last.barIndex == 15 + total - 1, StringFormat("robustez capacidad: %I64d Displacements guardados sin recorte",
                                                          e.TotalEvents()));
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
      TestDisp got[];
      DisplacementEvent ev[];
      long an = 0;
      string why = "";
      bool ok = RunDispCase(g_cases[i], got, ev, an);
      if(!ok)
         why = "el motor rechazó una vela";
      ok = ok && CompareDisp(g_cases[i], got, why);
      ok = ok && CheckDispInvariants(g_cases[i], got, ev, an, why);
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

   PrintFormat("TestDisplacementRules framework: %d OK, %d FAIL", frameworkOk, frameworkFail);
   PrintFormat("TestDisplacementRules robustez: %d OK, %d FAIL", g_passed - beforeOk, g_failed - beforeFail);
   PrintFormat("TestDisplacementRules especificación: %d OK, %d FAIL de %d casos", specOk, specFail, ArraySize(g_cases));

   for(int i = 0; i < ArraySize(g_cases); i++)
      delete g_cases[i];
  }
//+------------------------------------------------------------------+
