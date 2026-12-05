//+------------------------------------------------------------------+
//|                                               TestChochRules.mq5 |
//|                                                     SmartMoneyEA |
//|  Tests del CHOCH (Fase 5). Especificación: docs/definitions.md §5 |
//|  (C1 y C2, aprobadas 2026-12-04).                                 |
//|                                                                  |
//|  Ejecutar como Script. Resultado en la pestaña "Expertos".        |
//|                                                                  |
//|  1. Autocomprobaciones del framework.                            |
//|  2. Casos de especificación por la cadena real §2 -> §5, con los  |
//|     invariantes en cada caso. Los esperados se calcularon a mano  |
//|     y se contrastaron con Python/analysis/choch_oracle.py --case. |
//|  3. Robustez: entradas incoherentes, orden, Reset, propiedad 1:1  |
//|     sobre estructuras aleatorias, buffer mínimo de la §2 y        |
//|     capacidad (sin recorte del historial).                        |
//+------------------------------------------------------------------+
#property script_show_inputs false

#include "ChochTestFramework.mqh"

CChochCase *g_cases[];
int         g_passed = 0;
int         g_failed = 0;

CChochCase *NewCase(const string name, const string rule)
  {
   CChochCase *c = new CChochCase(name, rule);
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

//+------------------------------------------------------------------+
//| Casos de especificación (docs/definitions.md §5)                 |
//| c.Step(Close) y, en la misma línea, los swings brutos            |
//| confirmados en ese cierre. ExpectChoch(paso, dir, nivel, paso    |
//| del swing roto, etiqueta del swing roto).                        |
//+------------------------------------------------------------------+
void BuildCases(void)
  {
   //--- [C1] Ruptura contraria alcista (DOWN -> UP) = CHOCH; la inicial y el BOS no
     {
      CChochCase *c = NewCase("Contraria alcista es CHOCH; inicial y BOS no", "C1");
      c.Step(2690.00); c.Swing(SWING_HIGH, 2700.00);   // paso 0
      c.Step(2660.00); c.Swing(SWING_LOW, 2650.00);    // paso 1
      c.Step(2648.00);                                 // paso 2: inicial DOWN
      c.Step(2660.00); c.Swing(SWING_HIGH, 2680.00);   // paso 3
      c.Step(2685.00);                                 // paso 4: contraria UP
      c.Step(2670.00); c.Swing(SWING_LOW, 2660.00);    // paso 5
      c.Step(2690.00); c.Swing(SWING_HIGH, 2695.00);   // paso 6
      c.Step(2696.00);                                 // paso 7: BOS UP
      c.ExpectChoch(4, +1, 2680.00, 3, STRUCTURE_LH);
     }

   //--- [C1] Ruptura contraria bajista (UP -> DOWN) = CHOCH
     {
      CChochCase *c = NewCase("Contraria bajista es CHOCH", "C1");
      c.Step(2610.00); c.Swing(SWING_LOW, 2600.00);    // paso 0
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 1
      c.Step(2651.00);                                 // paso 2: inicial UP
      c.Step(2630.00); c.Swing(SWING_LOW, 2620.00);    // paso 3
      c.Step(2619.00);                                 // paso 4: contraria DOWN
      c.ExpectChoch(4, -1, 2620.00, 3, STRUCTURE_HL);
     }

   //--- [C1] La ruptura inicial alcista desde UNDEFINED no es CHOCH
     {
      CChochCase *c = NewCase("Ruptura inicial alcista: 0 CHOCH", "C1");
      c.Step(2610.00); c.Swing(SWING_LOW, 2600.00);    // paso 0
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 1
      c.Step(2651.00);                                 // paso 2: inicial UP
     }

   //--- [C1] Ruptura inicial bajista + BOS bajista: 0 CHOCH
     {
      CChochCase *c = NewCase("Ruptura inicial bajista y BOS bajista: 0 CHOCH", "C1");
      c.Step(2690.00); c.Swing(SWING_HIGH, 2700.00);   // paso 0
      c.Step(2660.00); c.Swing(SWING_LOW, 2650.00);    // paso 1
      c.Step(2648.00);                                 // paso 2: inicial DOWN
      c.Step(2655.00); c.Swing(SWING_HIGH, 2670.00);   // paso 3
      c.Step(2645.00); c.Swing(SWING_LOW, 2640.00);    // paso 4
      c.Step(2639.00);                                 // paso 5: BOS DOWN
     }

   //--- [C1] Sin salida de UNDEFINED no hay CHOCH
     {
      CChochCase *c = NewCase("Sin ruptura: 0 CHOCH", "C1");
      c.Step(2610.00); c.Swing(SWING_LOW, 2600.00);    // paso 0
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 1
      c.Step(2645.00);                                 // paso 2
     }

   //--- [C1 / §2.3 doble] UNDEFINED: inicial UP (no CHOCH) y contraria DOWN (CHOCH) en el mismo cierre
     {
      CChochCase *c = NewCase("Doble ruptura con UNDEFINED: solo la contraria es CHOCH", "C1/2.3 doble");
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 0
      c.Step(2645.00); c.Swing(SWING_LOW, 2660.00);    // paso 1
      c.Step(2655.00);                                 // paso 2: inicial UP + contraria DOWN
      c.Step(2655.00);                                 // paso 3
      c.ExpectChoch(2, -1, 2660.00, 1, STRUCTURE_NONE);
     }

   //--- [C1 / §2.3 doble] UP: BOS UP y contraria DOWN en el mismo cierre = 1 CHOCH
     {
      CChochCase *c = NewCase("Doble ruptura con UP: BOS + contraria = 1 CHOCH", "C1/2.3 doble");
      c.Step(2610.00); c.Swing(SWING_LOW, 2600.00);    // paso 0
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 1
      c.Step(2651.00);                                 // paso 2: inicial UP
      c.Step(2655.00); c.Swing(SWING_LOW, 2652.00);    // paso 3
      c.Step(2655.00); c.Swing(SWING_HIGH, 2654.00);   // paso 4
      c.Step(2653.00); c.Swing(SWING_LOW, 2656.00);    // paso 5
      c.Step(2655.00);                                 // paso 6: BOS UP + contraria DOWN
      c.Step(2655.00);                                 // paso 7
      c.ExpectChoch(6, -1, 2656.00, 5, STRUCTURE_HL);
     }

   //--- [C1 / §2.3 doble] DOWN: dos contrarias en el mismo cierre = 2 CHOCH, orden SH -> SL
     {
      CChochCase *c = NewCase("Doble ruptura con DOWN: 2 CHOCH en la misma vela (SH -> SL)", "C1/2.3 doble");
      c.Step(2690.00); c.Swing(SWING_HIGH, 2700.00);   // paso 0
      c.Step(2660.00); c.Swing(SWING_LOW, 2650.00);    // paso 1
      c.Step(2648.00);                                 // paso 2: inicial DOWN
      c.Step(2649.00); c.Swing(SWING_HIGH, 2652.00);   // paso 3
      c.Step(2651.00); c.Swing(SWING_LOW, 2654.00);    // paso 4
      c.Step(2653.00);                                 // paso 5: contraria UP + contraria DOWN
      c.Step(2653.00);                                 // paso 6
      c.ExpectChoch(5, +1, 2652.00, 3, STRUCTURE_LH);
      c.ExpectChoch(5, -1, 2654.00, 4, STRUCTURE_HL);
     }

   //--- [C1] Cadena de contrarias: cada una es CHOCH, con la etiqueta del swing roto
     {
      CChochCase *c = NewCase("Cadena de contrarias: HL, LH, LL y HH rotos", "C1/2.2");
      c.Step(2610.00); c.Swing(SWING_LOW, 2600.00);    // paso 0
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 1
      c.Step(2651.00);                                 // paso 2: inicial UP
      c.Step(2630.00); c.Swing(SWING_LOW, 2620.00);    // paso 3: HL
      c.Step(2619.00);                                 // paso 4: contraria DOWN
      c.Step(2625.00); c.Swing(SWING_HIGH, 2635.00);   // paso 5: LH
      c.Step(2636.00);                                 // paso 6: contraria UP
      c.Step(2615.00); c.Swing(SWING_LOW, 2610.00);    // paso 7: LL
      c.Step(2609.00);                                 // paso 8: contraria DOWN
      c.Step(2630.00); c.Swing(SWING_HIGH, 2660.00);   // paso 9: HH
      c.Step(2661.00);                                 // paso 10: contraria UP
      c.ExpectChoch(4, -1, 2620.00, 3, STRUCTURE_HL);
      c.ExpectChoch(6, +1, 2635.00, 5, STRUCTURE_LH);
      c.ExpectChoch(8, -1, 2610.00, 7, STRUCTURE_LL);
      c.ExpectChoch(10, +1, 2660.00, 9, STRUCTURE_HH);
     }

   //--- [C1] Contraria que rompe un swing sin etiqueta (NONE)
     {
      CChochCase *c = NewCase("Contraria sobre un swing NONE", "C1/2.2");
      c.Step(2690.00); c.Swing(SWING_HIGH, 2700.00);   // paso 0
      c.Step(2660.00); c.Swing(SWING_LOW, 2650.00);    // paso 1
      c.Step(2648.00);                                 // paso 2: inicial DOWN
      c.Step(2701.00);                                 // paso 3: contraria UP sobre 2700 (NONE)
      c.ExpectChoch(3, +1, 2700.00, 0, STRUCTURE_NONE);
     }

   //--- [C1 / R4] Contraria y reemplazo en el mismo cierre: el CHOCH lleva el nivel previo
     {
      CChochCase *c = NewCase("R4: el CHOCH usa el nivel conocido antes del cierre", "C1/R4");
      c.Step(2690.00); c.Swing(SWING_HIGH, 2700.00);   // paso 0
      c.Step(2660.00); c.Swing(SWING_LOW, 2650.00);    // paso 1
      c.Step(2648.00);                                 // paso 2: inicial DOWN
      c.Step(2660.00); c.Swing(SWING_HIGH, 2680.00);   // paso 3
      c.Step(2685.00); c.Swing(SWING_HIGH, 2690.00);   // paso 4: contraria UP sobre 2680; después 2690 reemplaza
      c.Step(2695.00);                                 // paso 5: BOS UP sobre 2690 (no CHOCH)
      c.ExpectChoch(4, +1, 2680.00, 3, STRUCTURE_LH);
     }

   //--- [C1] Cierre igual al nivel no rompe; la ruptura contraria llega después
     {
      CChochCase *c = NewCase("Cierre igual al nivel no es CHOCH", "C1/2.3");
      c.Step(2610.00); c.Swing(SWING_LOW, 2600.00);    // paso 0
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 1
      c.Step(2651.00);                                 // paso 2: inicial UP
      c.Step(2630.00); c.Swing(SWING_LOW, 2620.00);    // paso 3
      c.Step(2620.00);                                 // paso 4: igual, no rompe
      c.Step(2619.99);                                 // paso 5: contraria DOWN
      c.ExpectChoch(5, -1, 2620.00, 3, STRUCTURE_HL);
     }

   //--- [C1] Nivel consumido: más cierres al otro lado no generan otro CHOCH
     {
      CChochCase *c = NewCase("Nivel consumido: un solo CHOCH", "C1/2.3 consumo");
      c.Step(2610.00); c.Swing(SWING_LOW, 2600.00);    // paso 0
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 1
      c.Step(2651.00);                                 // paso 2: inicial UP
      c.Step(2630.00); c.Swing(SWING_LOW, 2620.00);    // paso 3
      c.Step(2619.00);                                 // paso 4: contraria DOWN
      c.Step(2618.00);                                 // paso 5
      c.Step(2615.00);                                 // paso 6
      c.ExpectChoch(4, -1, 2620.00, 3, STRUCTURE_HL);
     }

   //--- [C1 / §2.6] Vela SH+SL (entra solo el SH); la contraria rompe el SL estructural, no el descartado
     {
      CChochCase *c = NewCase("2.6: el CHOCH rompe el SL estructural, no el SL descartado", "C1/2.6");
      c.Step(2610.00); c.Swing(SWING_LOW, 2600.00);    // paso 0
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 1
      c.Step(2651.00);                                 // paso 2: inicial UP
      c.Step(2630.00); c.Swing(SWING_LOW, 2620.00);    // paso 3
      c.Step(2625.00); c.Swing(SWING_HIGH, 2660.00); c.Swing(SWING_LOW, 2615.00);   // paso 4: entra solo el SH
      c.Step(2619.00);                                 // paso 5: contraria DOWN sobre 2620
      c.ExpectChoch(5, -1, 2620.00, 3, STRUCTURE_HL);
     }
  }

//+------------------------------------------------------------------+
//| Autocomprobaciones del framework                                 |
//+------------------------------------------------------------------+
void CopyChoch(CChochResult *src, CChochResult *dst)
  {
   for(int i = 0; i < ArraySize(src.chochs); i++)
      dst.Add(src.chochs[i].step, src.chochs[i].direction, src.chochs[i].level, src.chochs[i].swingStep,
              src.chochs[i].label, src.chochs[i].inWarmup);
  }

StructureEvent MakeEvent(const ENUM_STRUCTURE_EVENT type, const int dir, const datetime bar, const double level,
                         const datetime levelTime, const ENUM_STRUCTURE_LABEL label,
                         const ENUM_TIMEFRAMES tf = PERIOD_M1, const int barSecs = 60)
  {
   StructureEvent e;
   e.type          = type;
   e.direction     = dir;
   e.timeframe     = tf;
   e.barTime       = bar;
   e.confirmedAt   = bar + barSecs;
   e.level         = level;
   e.levelTime     = levelTime;
   e.levelLabel    = label;
   e.replacedLevel = 0.0;
   e.replacedTime  = 0;
   e.replacedLabel = STRUCTURE_NONE;
   e.trendAfter    = (type == STRUCT_EVENT_REPLACE) ? STRUCT_TREND_UP : (dir > 0 ? STRUCT_TREND_UP : STRUCT_TREND_DOWN);
   return(e);
  }

ChochEvent ChochFrom(const StructureEvent &e)
  {
   ChochEvent c;
   c.timeframe        = e.timeframe;
   c.direction        = e.direction;
   c.barTime          = e.barTime;
   c.confirmedAt      = e.confirmedAt;
   c.level            = e.level;
   c.brokenSwingTime  = e.levelTime;
   c.brokenSwingLabel = e.levelLabel;
   c.inWarmup         = false;
   return(c);
  }

void FrameworkSelfTests(void)
  {
   CChochCase *ref = NULL;
   for(int i = 0; i < ArraySize(g_cases); i++)
      if(ArraySize(g_cases[i].expectedChoch.chochs) >= 2)
        {
         ref = g_cases[i];
         break;
        }
   Check(ref != NULL, "framework: existe un caso con 2 o más CHOCH");
   if(ref == NULL)
      return;
   CChochResult *exp = GetPointer(ref.expectedChoch);
   string why;

   CChochResult same;  CopyChoch(exp, GetPointer(same));
   Check(CompareChochResult(exp, GetPointer(same), why), "framework: resultado idéntico se acepta");
   CChochResult r1;    CopyChoch(exp, GetPointer(r1)); r1.chochs[0].step++;
   Check(!CompareChochResult(exp, GetPointer(r1), why), "framework: detecta paso distinto");
   CChochResult r2;    CopyChoch(exp, GetPointer(r2)); r2.chochs[0].direction = -r2.chochs[0].direction;
   Check(!CompareChochResult(exp, GetPointer(r2), why), "framework: detecta dirección distinta");
   CChochResult r3;    CopyChoch(exp, GetPointer(r3)); r3.chochs[0].level += 0.01;
   Check(!CompareChochResult(exp, GetPointer(r3), why), "framework: detecta nivel distinto");
   CChochResult r4;    CopyChoch(exp, GetPointer(r4)); r4.chochs[0].swingStep++;
   Check(!CompareChochResult(exp, GetPointer(r4), why), "framework: detecta swing roto distinto");
   CChochResult r5;    CopyChoch(exp, GetPointer(r5));
   r5.chochs[0].label = (r5.chochs[0].label == STRUCTURE_HH ? STRUCTURE_LH : STRUCTURE_HH);
   Check(!CompareChochResult(exp, GetPointer(r5), why), "framework: detecta etiqueta distinta");
   CChochResult r6;    CopyChoch(exp, GetPointer(r6)); r6.chochs[0].inWarmup = !r6.chochs[0].inWarmup;
   Check(!CompareChochResult(exp, GetPointer(r6), why), "framework: detecta calentamiento distinto");
   CChochResult r7;    CopyChoch(exp, GetPointer(r7)); r7.Add(99, +1, 1.0, 0, STRUCTURE_NONE, false);
   Check(!CompareChochResult(exp, GetPointer(r7), why), "framework: detecta CHOCH sobrante");
   CChochResult r8;    CopyChoch(exp, GetPointer(r8)); ArrayResize(r8.chochs, ArraySize(r8.chochs) - 1);
   Check(!CompareChochResult(exp, GetPointer(r8), why), "framework: detecta CHOCH ausente");
   CChochResult r9;
   for(int i = ArraySize(exp.chochs) - 1; i >= 0; i--)
      r9.Add(exp.chochs[i].step, exp.chochs[i].direction, exp.chochs[i].level, exp.chochs[i].swingStep,
             exp.chochs[i].label, exp.chochs[i].inWarmup);
   Check(!CompareChochResult(exp, GetPointer(r9), why), "framework: detecta orden distinto");

   //--- Invariantes: una ejecución correcta y sus mutaciones
   const datetime t0 = CHOCH_TEST_BASE_TIME;
   StructureEvent ev[3];
   ev[0] = MakeEvent(STRUCT_EVENT_INITIAL,  +1, t0 + 120, 2650.0, t0 + 60,  STRUCTURE_NONE);
   ev[1] = MakeEvent(STRUCT_EVENT_BOS,      +1, t0 + 300, 2670.0, t0 + 240, STRUCTURE_HH);
   ev[2] = MakeEvent(STRUCT_EVENT_CONTRARY, -1, t0 + 480, 2640.0, t0 + 360, STRUCTURE_HL);
   ChochEvent good[1];
   good[0] = ChochFrom(ev[2]);
   Check(CheckChochInvariants(ev, good, 0, 1, 60, why), "framework: invariantes aceptan una ejecución correcta");
   Check(!CheckChochInvariants(ev, good, 1, 1, 60, why), "framework: invariantes detectan anomalías");
   Check(!CheckChochInvariants(ev, good, 0, 2, 60, why), "framework: invariantes detectan recorte del historial");
   ChochEvent none[];
   Check(!CheckChochInvariants(ev, none, 0, 0, 60, why), "framework: invariantes detectan contraria sin CHOCH");
   ChochEvent extra[2];
   extra[0] = ChochFrom(ev[0]); extra[1] = good[0];
   Check(!CheckChochInvariants(ev, extra, 0, 2, 60, why), "framework: invariantes detectan inicial como CHOCH");
   ChochEvent bos[2];
   bos[0] = ChochFrom(ev[1]); bos[1] = good[0];
   Check(!CheckChochInvariants(ev, bos, 0, 2, 60, why), "framework: invariantes detectan BOS como CHOCH");
   ChochEvent m1[1]; m1[0] = good[0]; m1[0].level += 0.01;
   Check(!CheckChochInvariants(ev, m1, 0, 1, 60, why), "framework: invariantes detectan nivel distinto");
   ChochEvent m2[1]; m2[0] = good[0]; m2[0].confirmedAt = m2[0].barTime;
   Check(!CheckChochInvariants(ev, m2, 0, 1, 60, why), "framework: invariantes detectan confirmedAt adelantado");
   ChochEvent m3[1]; m3[0] = good[0]; m3[0].brokenSwingLabel = STRUCTURE_LL;
   Check(!CheckChochInvariants(ev, m3, 0, 1, 60, why), "framework: invariantes detectan etiqueta distinta");
   ChochEvent m4[1]; m4[0] = good[0]; m4[0].timeframe = PERIOD_M5;
   Check(!CheckChochInvariants(ev, m4, 0, 1, 60, why), "framework: invariantes detectan otro timeframe");

   //--- Datos de los casos: precios positivos y swings en pasos existentes
   for(int i = 0; i < ArraySize(g_cases); i++)
     {
      bool ok = g_cases[i].StepCount() > 0;
      for(int j = 0; j < ArraySize(g_cases[i].swings); j++)
         ok = ok && g_cases[i].swings[j].step >= 0 && g_cases[i].swings[j].step < g_cases[i].StepCount() &&
              g_cases[i].swings[j].price > 0.0;
      for(int j = 0; j < ArraySize(g_cases[i].expectedChoch.chochs); j++)
         ok = ok && g_cases[i].expectedChoch.chochs[j].step < g_cases[i].StepCount() &&
              g_cases[i].expectedChoch.chochs[j].swingStep < g_cases[i].expectedChoch.chochs[j].step;
      Check(ok, "datos válidos: " + g_cases[i].name);
     }
  }

//+------------------------------------------------------------------+
//| Robustez                                                         |
//+------------------------------------------------------------------+
int Feed(CChochEngine &ce, const datetime bar, StructureEvent &ev[], const int n, const int barSecs = 60)
  {
   return(ce.OnStructureBar(bar, bar + barSecs, ev, n));
  }

//--- Estructura aleatoria por la cadena real; devuelve false si algo falla
bool RandomRun(const int seed, const int steps, const int maxStructEvents, CChochResult *out, long &chochCount,
               long &contraryCount, long &doubleBars, string &why)
  {
   MathSrand(seed);
   CStructureCase tc("aleatorio", "propiedad");
   double price = 2650.0;
   for(int k = 0; k < steps; k++)
     {
      price += (MathRand() % 2001 - 1000) / 100.0;           // paseo aleatorio de ±10
      tc.Step(price);
      const int r = MathRand() % 10;
      //--- El swing puede quedar al otro lado del Close: así aparecen SL por encima del último SH,
      //    que es lo que permite la doble ruptura en un cierre (§2.3)
      const double hi = price + (MathRand() % 1500 - 400) / 100.0;
      const double lo = price - (MathRand() % 1500 - 400) / 100.0;
      if(r < 3)
         tc.Swing(SWING_HIGH, hi);
      else if(r < 6)
         tc.Swing(SWING_LOW, lo);
      else if(r == 6)
        {
         tc.Swing(SWING_HIGH, hi);                             // §2.6: misma vela SH + SL
         tc.Swing(SWING_LOW, lo);
        }
     }
   StructureEvent se[];
   ChochEvent     ch[];
   long anomalies = 0, total = 0;
   if(!RunChochChain(GetPointer(tc), out, se, ch, anomalies, total, maxStructEvents))
     {
      why = "la cadena rechazó una vela";
      return(false);
     }
   chochCount = total;
   contraryCount = 0;
   doubleBars = 0;
   for(int i = 0; i < ArraySize(se); i++)
      if(se[i].type == STRUCT_EVENT_CONTRARY)
         contraryCount++;
   for(int i = 1; i < ArraySize(ch); i++)
      if(ch[i].barTime == ch[i - 1].barTime)
         doubleBars++;
   return(CheckChochInvariants(se, ch, anomalies, total, CHOCH_TEST_BAR_SECS, why));
  }

void RobustnessTests(void)
  {
   const datetime t0 = CHOCH_TEST_BASE_TIME;

   //--- C2: evento de otro timeframe -> anomalía, sin CHOCH
     {
      CChochEngine ce; ce.Init(PERIOD_M1);
      StructureEvent ev[2];
      ev[0] = MakeEvent(STRUCT_EVENT_INITIAL, +1, t0, 2650.0, t0 - 300, STRUCTURE_NONE);
      Feed(ce, t0, ev, 1);
      ev[0] = MakeEvent(STRUCT_EVENT_CONTRARY, -1, t0 + 60, 2640.0, t0 - 240, STRUCTURE_HL, PERIOD_M5);
      const int r = Feed(ce, t0 + 60, ev, 1);
      Check(r == 0 && ce.EventCount() == 0 && ce.Anomalies() == 1, "robustez C2: contraria de otro timeframe no es CHOCH (anomalía)");
     }
   //--- R1/R2: evento de otra vela -> anomalía, sin CHOCH
     {
      CChochEngine ce; ce.Init(PERIOD_M1);
      StructureEvent ev[1];
      ev[0] = MakeEvent(STRUCT_EVENT_INITIAL, +1, t0, 2650.0, t0 - 300, STRUCTURE_NONE);
      Feed(ce, t0, ev, 1);
      ev[0] = MakeEvent(STRUCT_EVENT_CONTRARY, -1, t0 + 60, 2640.0, t0 - 240, STRUCTURE_HL);
      const int r = Feed(ce, t0 + 120, ev, 1);
      Check(r == 0 && ce.EventCount() == 0 && ce.Anomalies() == 1, "robustez R2: contraria de otra vela no es CHOCH (anomalía)");
     }
   //--- R2: vela repetida o anterior -> rechazada sin cambiar el estado
     {
      CChochEngine ce; ce.Init(PERIOD_M1);
      StructureEvent ev[1];
      ev[0] = MakeEvent(STRUCT_EVENT_INITIAL, +1, t0, 2650.0, t0 - 300, STRUCTURE_NONE);
      Feed(ce, t0, ev, 1);
      ev[0] = MakeEvent(STRUCT_EVENT_CONTRARY, -1, t0 + 60, 2640.0, t0 - 240, STRUCTURE_HL);
      Feed(ce, t0 + 60, ev, 1);
      StructureEvent again[1];
      again[0] = MakeEvent(STRUCT_EVENT_CONTRARY, +1, t0 + 60, 2660.0, t0 - 180, STRUCTURE_LH);
      const int r1 = Feed(ce, t0 + 60, again, 1);
      again[0] = MakeEvent(STRUCT_EVENT_CONTRARY, +1, t0, 2660.0, t0 - 180, STRUCTURE_LH);
      const int r2 = Feed(ce, t0, again, 1);
      StructureEvent empty[];
      const int r3 = ce.OnStructureBar(t0 + 180, t0 + 180, empty, 0);       // cierre == apertura
      Check(r1 == -1 && r2 == -1 && r3 == -1 && ce.EventCount() == 1 && ce.BarsProcessed() == 2,
            "robustez R2: vela repetida, anterior o sin cerrar se rechaza");
     }
   //--- C1: toda contraria es CHOCH, aunque la §2 la entregue sin inicial previa (anomalía de la §2)
     {
      CChochEngine ce; ce.Init(PERIOD_M1);
      StructureEvent ev[1];
      ev[0] = MakeEvent(STRUCT_EVENT_CONTRARY, -1, t0, 2640.0, t0 - 240, STRUCTURE_HL);
      const int r = Feed(ce, t0, ev, 1);
      ChochEvent c;
      ce.GetEvent(0, c);
      Check(r == 1 && ce.Anomalies() == 1 && c.inWarmup, "robustez C1: contraria sin inicial previa -> CHOCH en calentamiento + anomalía");
     }
   //--- §2.5: una segunda ruptura inicial no mueve el fin del calentamiento
     {
      CChochEngine ce; ce.Init(PERIOD_M1);
      StructureEvent ev[1];
      ev[0] = MakeEvent(STRUCT_EVENT_INITIAL, +1, t0, 2650.0, t0 - 300, STRUCTURE_NONE);
      Feed(ce, t0, ev, 1);
      ev[0] = MakeEvent(STRUCT_EVENT_INITIAL, -1, t0 + 60, 2640.0, t0 - 240, STRUCTURE_NONE);
      Feed(ce, t0 + 60, ev, 1);
      Check(ce.WarmupEndTime() == t0 + 60 && ce.Anomalies() == 1 && ce.EventCount() == 0,
            "robustez 2.5: segunda inicial -> anomalía, calentamiento intacto, sin CHOCH");
     }
   //--- C1: ni BOS ni reemplazo ni inicial son CHOCH
     {
      CChochEngine ce; ce.Init(PERIOD_M1);
      StructureEvent ev[3];
      ev[0] = MakeEvent(STRUCT_EVENT_INITIAL, +1, t0, 2650.0, t0 - 300, STRUCTURE_NONE);
      ev[1] = MakeEvent(STRUCT_EVENT_REPLACE, +1, t0, 2660.0, t0 - 120, STRUCTURE_HH);
      Feed(ce, t0, ev, 2);
      StructureEvent b[1];
      b[0] = MakeEvent(STRUCT_EVENT_BOS, +1, t0 + 60, 2660.0, t0 - 120, STRUCTURE_HH);
      Feed(ce, t0 + 60, b, 1);
      Check(ce.EventCount() == 0 && ce.Anomalies() == 0 && ce.InitialReceived() == 1 && ce.BosReceived() == 1 &&
            ce.ReplaceReceived() == 1, "robustez C1: inicial, BOS y reemplazo no son CHOCH");
     }
   //--- C1: sin condiciones adicionales. El motor no filtra: cada contraria recibida es un CHOCH,
   //    aunque repita la dirección del CHOCH anterior (con una §2 coherente no ocurre)
     {
      CChochEngine ce; ce.Init(PERIOD_M1);
      StructureEvent ev[1];
      ev[0] = MakeEvent(STRUCT_EVENT_INITIAL, +1, t0, 2650.0, t0 - 300, STRUCTURE_NONE);
      Feed(ce, t0, ev, 1);
      ev[0] = MakeEvent(STRUCT_EVENT_CONTRARY, -1, t0 + 60, 2640.0, t0 - 240, STRUCTURE_HL);
      Feed(ce, t0 + 60, ev, 1);
      ev[0] = MakeEvent(STRUCT_EVENT_CONTRARY, -1, t0 + 120, 2630.0, t0 - 180, STRUCTURE_LL);
      Feed(ce, t0 + 120, ev, 1);
      Check(ce.EventCount() == 2 && ce.ContraryReceived() == 2,
            "robustez C1: toda contraria recibida es CHOCH, sin condiciones adicionales");
     }
   //--- Orden: se conserva el orden de emisión de la §2 dentro del cierre
     {
      CChochEngine ce; ce.Init(PERIOD_M1);
      StructureEvent ev[2];
      ev[0] = MakeEvent(STRUCT_EVENT_INITIAL, -1, t0, 2650.0, t0 - 300, STRUCTURE_NONE);
      Feed(ce, t0, ev, 1);
      ev[0] = MakeEvent(STRUCT_EVENT_CONTRARY, +1, t0 + 60, 2652.0, t0 - 240, STRUCTURE_LH);
      ev[1] = MakeEvent(STRUCT_EVENT_CONTRARY, -1, t0 + 60, 2654.0, t0 - 180, STRUCTURE_HL);
      const int r = Feed(ce, t0 + 60, ev, 2);
      ChochEvent a, b;
      ce.GetEvent(1, a);
      ce.GetEvent(0, b);
      Check(r == 2 && a.direction == +1 && b.direction == -1 && a.confirmedAt == b.confirmedAt && ce.Anomalies() == 0,
            "robustez orden: dos CHOCH del mismo cierre en orden SH -> SL");
     }
   //--- Reset: vuelve al estado inicial
     {
      CChochEngine ce; ce.Init(PERIOD_M1);
      StructureEvent ev[1];
      ev[0] = MakeEvent(STRUCT_EVENT_INITIAL, +1, t0, 2650.0, t0 - 300, STRUCTURE_NONE);
      Feed(ce, t0, ev, 1);
      ev[0] = MakeEvent(STRUCT_EVENT_CONTRARY, -1, t0 + 60, 2640.0, t0 - 240, STRUCTURE_HL);
      Feed(ce, t0 + 60, ev, 1);
      ce.Reset();
      const bool clean = ce.EventCount() == 0 && ce.TotalEvents() == 0 && ce.WarmupEndTime() == 0 &&
                         ce.BarsProcessed() == 0 && ce.Anomalies() == 0 && ce.ContraryReceived() == 0;
      ev[0] = MakeEvent(STRUCT_EVENT_INITIAL, +1, t0, 2650.0, t0 - 300, STRUCTURE_NONE);
      const int r = Feed(ce, t0, ev, 1);                       // tras Reset se acepta de nuevo la primera vela
      Check(clean && r == 0 && ce.WarmupEndTime() == t0 + 60, "robustez Reset: estado inicial y reproceso desde el principio");
     }

   //--- Propiedad 1:1 sobre estructuras aleatorias, con el buffer de la §2 amplio y con el mínimo (4)
   long totalChochs = 0, totalDouble = 0;
   bool allOk = true, sameWithMinBuffer = true;
   for(int seed = 1; seed <= 40; seed++)
     {
      CChochResult big, small;
      long n1 = 0, c1 = 0, d1 = 0, n2 = 0, c2 = 0, d2 = 0;
      string w1 = "", w2 = "";
      const bool ok1 = RandomRun(seed, 2000, 100000, GetPointer(big), n1, c1, d1, w1);
      const bool ok2 = RandomRun(seed, 2000, 4, GetPointer(small), n2, c2, d2, w2);
      if(!ok1 || !ok2 || n1 != c1)
        {
         allOk = false;
         PrintFormat("   semilla %d: %s %s (CHOCH %I64d, contrarias %I64d)", seed, w1, w2, n1, c1);
        }
      string why2;
      if(!CompareChochResult(GetPointer(big), GetPointer(small), why2))
        {
         sameWithMinBuffer = false;
         PrintFormat("   semilla %d: buffer mínimo distinto: %s", seed, why2);
        }
      totalChochs += n1;
      totalDouble += d1;
     }
   PrintFormat("   propiedad: 40 estructuras aleatorias x 2000 velas -> %I64d CHOCH (%I64d velas con 2 CHOCH)",
               totalChochs, totalDouble);
   Check(allOk && totalChochs > 0, "robustez propiedad: CHOCH 1:1 con las contrarias en 40 estructuras aleatorias");
   Check(totalDouble > 0, "robustez propiedad: las estructuras aleatorias incluyen dobles contrarias en una vela");
   Check(sameWithMinBuffer, "robustez buffer: con el buffer mínimo de la §2 (4 eventos) el historial de CHOCH es idéntico");

   //--- Capacidad: 300 000 CHOCH sin recorte (M1: ~1 año de velas con una contraria en cada una)
     {
      CChochEngine ce; ce.Init(PERIOD_M1);
      StructureEvent ev[1];
      ev[0] = MakeEvent(STRUCT_EVENT_INITIAL, +1, t0, 2650.0, t0 - 300, STRUCTURE_NONE);
      Feed(ce, t0, ev, 1);
      const int total = 300000;
      for(int i = 1; i <= total; i++)
        {
         const datetime bar = t0 + (datetime)i * 60;
         ev[0] = MakeEvent(STRUCT_EVENT_CONTRARY, (i % 2 == 0) ? +1 : -1, bar, 2000.0 + i * 0.01, bar - 120,
                           STRUCTURE_HL);
         Feed(ce, bar, ev, 1);
        }
      ChochEvent first, last;
      ce.GetEvent(ce.EventCount() - 1, first);
      ce.GetEvent(0, last);
      Check(ce.EventCount() == total && ce.TotalEvents() == total && first.barTime == t0 + 60 &&
            last.barTime == t0 + (datetime)total * 60 && ce.Anomalies() == 0,
            StringFormat("robustez capacidad: %d CHOCH guardados sin recorte", total));
     }
  }

//+------------------------------------------------------------------+
void OnStart(void)
  {
   BuildCases();

   //--- 1. Framework
   FrameworkSelfTests();
   const int frameworkOk = g_passed, frameworkFail = g_failed;

   //--- 2. Especificación §5 (cadena real §2 -> §5) + invariantes
   int specOk = 0, specFail = 0;
   for(int i = 0; i < ArraySize(g_cases); i++)
     {
      CChochResult   got;
      StructureEvent se[];
      ChochEvent     ch[];
      long anomalies = 0, total = 0;
      string why = "";
      bool ok = RunChochChain(g_cases[i], GetPointer(got), se, ch, anomalies, total);
      if(!ok)
         why = "la cadena rechazó una vela";
      ok = ok && CompareChochResult(GetPointer(g_cases[i].expectedChoch), GetPointer(got), why);
      ok = ok && CheckChochInvariants(se, ch, anomalies, total, CHOCH_TEST_BAR_SECS, why);
      if(ok)
         specOk++;
      else
        {
         specFail++;
         PrintFormat("FAIL [%s] %s: %s", g_cases[i].rule, g_cases[i].name, why);
        }
     }

   //--- 3. Robustez
   const int beforeOk = g_passed, beforeFail = g_failed;
   RobustnessTests();

   PrintFormat("TestChochRules framework: %d OK, %d FAIL", frameworkOk, frameworkFail);
   PrintFormat("TestChochRules robustez: %d OK, %d FAIL", g_passed - beforeOk, g_failed - beforeFail);
   PrintFormat("TestChochRules especificación: %d OK, %d FAIL de %d casos", specOk, specFail, ArraySize(g_cases));

   for(int i = 0; i < ArraySize(g_cases); i++)
      delete g_cases[i];
  }
//+------------------------------------------------------------------+
