//+------------------------------------------------------------------+
//|                                               TestSweepRules.mq5 |
//|                                                     SmartMoneyEA |
//|  Tests de Sweep (Fase 4, v0.4.0).                                 |
//|  Especificación: docs/definitions.md §4 (S1-S5, aprobadas         |
//|  2026-12-03). Notación: LiquidityTestFramework.mqh; texto         |
//|  canónico: SweepTestFramework.mqh.                                |
//|                                                                  |
//|  Ejecutar como Script. Resultado en la pestaña "Expertos".        |
//|                                                                  |
//|  Los resultados esperados se contrastaron con un oráculo          |
//|  independiente (Python/analysis/sweep_oracle.py --case) y a mano. |
//|  Salvo que se indique otra cosa: N=2, k=0,10, H=500 y velas       |
//|  "marcadas" de rango 20 (ATR = 20 salvo velas explícitas B).      |
//+------------------------------------------------------------------+
#property script_show_inputs false

#include "SweepTestFramework.mqh"

CSwpCase *g_cases[];
int       g_passed = 0;
int       g_failed = 0;

CSwpCase *NewCase(const string name, const string rule, const int h, const int filter)
  {
   CSwpCase *c = new CSwpCase(name, rule, 2, 0.10, h, filter);
   const int m = ArraySize(g_cases);
   ArrayResize(g_cases, m + 1);
   g_cases[m] = c;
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
void BuildCases(void)
  {
   CSwpCase *c;

   //=== S1: buy-side ===
   c = NewCase("Buy-side: High 2655 > 2650 y Close 2645 < 2650 -> Sweep, penetración 5; ATR(14) informativo", "S1", 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 F3@2630 B2630/2655/2625/2645 F5@2630");
   c.Out("24 SWP H s18 lv2650.00 pen5.00");
   c.Unit("u1 H s18 lv2650.00 from20 until- swept24");
   c.Unit("u2 H s24 lv2655.00 from26 until- open");
   c.SweepAtr(0, 295.0 / 14.0);              // 13 TR de 20 + TR 35 de la vela que barre
   c.Warm("1");                              // H=500: todo es calentamiento
   c.Warmup(-1);

   c = NewCase("Buy-side: Close = nivel cuenta como dentro -> Sweep", "S1", 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 F3@2630 B2630/2655/2625/2650 F5@2630");
   c.Out("24 SWP H s18 lv2650.00 pen5.00");

   c = NewCase("Buy-side: Close 2650.01 > nivel -> cruce sin Sweep; la mecha posterior que vuelve dentro no genera Sweep (S4)", "S1/S4", 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 F3@2630 B2630/2655/2625/2650.01 F3@2630 B2630/2652/2625/2640 F5@2630");
   c.Out("24 CRS H s18 lv2650.00");
   c.Unit("u1 H s18 lv2650.00 from20 until- crossed24");
   c.Unit("u2 H s24 lv2655.00 from26 until- open");
   c.Unit("u3 H s28 lv2652.00 from30 until- open");

   c = NewCase("Buy-side: High = nivel no es cruce; esa vela forma EQH con el swing y el pool se barre después", "S1/S4", 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 F3@2630 B2630/2650/2625/2640 F5@2630 B2630/2650.5/2625/2640 F5@2630");
   c.Out("30 SWP H p1v1 lv2650.00 pen0.50");
   c.Unit("u1 H s18 lv2650.00 from20 until26 open");
   c.Unit("u2 H s24 lv2650.00 from26 until26 open");
   c.Unit("u3 H p1v1 lv2650.00 from26 until32 swept30");
   c.Unit("u4 H s30 lv2650.50 from32 until32 open");
   c.Unit("u5 H p1v2 lv2650.50 from32 until- open");

   //=== S1: sell-side ===
   c = NewCase("Sell-side: Low 2595 < 2600 y Close 2605 > 2600 -> Sweep, penetración 5", "S1", 500, -1);
   c.Bars("M- F16@2620 R2600 R2620 F3@2620 B2620/2625/2595/2605 F5@2620");
   c.Out("23 SWP L s17 lv2600.00 pen5.00");
   c.Unit("u1 L s17 lv2600.00 from19 until- swept23");
   c.Unit("u2 L s23 lv2595.00 from25 until- open");

   c = NewCase("Sell-side: Close = nivel cuenta como dentro -> Sweep", "S1", 500, -1);
   c.Bars("M- F16@2620 R2600 R2620 F3@2620 B2620/2625/2595/2600 F5@2620");
   c.Out("23 SWP L s17 lv2600.00 pen5.00");
   c.SweepAtr(0, 295.0 / 14.0);

   c = NewCase("Sell-side: Close 2599.99 < nivel -> cruce sin Sweep; la mecha posterior no genera Sweep (S4)", "S1/S4", 500, -1);
   c.Bars("M- F16@2620 R2600 R2620 F3@2620 B2620/2625/2595/2599.99 F3@2620 B2620/2625/2598/2610 F5@2620");
   c.Out("23 CRS L s17 lv2600.00");
   c.Unit("u1 L s17 lv2600.00 from19 until- crossed23");
   c.Unit("u2 L s23 lv2595.00 from25 until- open");
   c.Unit("u3 L s27 lv2598.00 from29 until- open");

   c = NewCase("Sell-side: Low = nivel no es cruce; el EQL resultante se barre después", "S1/S4", 500, -1);
   c.Bars("M- F16@2620 R2600 R2620 F3@2620 B2620/2625/2600/2610 F5@2620 B2620/2625/2599.5/2610 F5@2620");
   c.Out("29 SWP L p1v1 lv2600.00 pen0.50");
   c.Unit("u1 L s17 lv2600.00 from19 until25 open");
   c.Unit("u2 L s23 lv2600.00 from25 until25 open");
   c.Unit("u3 L p1v1 lv2600.00 from25 until31 swept29");
   c.Unit("u4 L s29 lv2599.50 from31 until31 open");
   c.Unit("u5 L p1v2 lv2599.50 from31 until- open");

   //=== S3: orden en el cierre / elegibilidad desde la vela siguiente ===
   c = NewCase("Swing confirmado en el cierre 20 -> la primera vela que puede barrerlo es la 21", "S3", 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 B2630/2655/2625/2645 F5@2630");
   c.Out("21 SWP H s18 lv2650.00 pen5.00");
   c.Unit("u1 H s18 lv2650.00 from20 until- swept21");
   c.Unit("u2 H s21 lv2655.00 from23 until- open");

   c = NewCase("EQH formado en el cierre 25 -> la vela 26 lo barre (versión p1v1); el swing 2651 barre antes al swing 2650", "S3/S5", 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 R2651 P2641 P2635 B2630/2653/2625/2645 F5@2630");
   c.Out("23 SWP H s18 lv2650.00 pen1.00");
   c.Out("26 SWP H p1v1 lv2651.00 pen2.00");
   c.Unit("u1 H s18 lv2650.00 from20 until25 swept23");
   c.Unit("u3 H s23 lv2651.00 from25 until25 open");
   c.Unit("u4 H p1v1 lv2651.00 from25 until- swept26");
   c.Unit("u5 H s26 lv2653.00 from28 until- open");
   c.SweepAtr(0, 20.0);
   c.SweepAtr(1, (13.0 * 20.0 + 28.0) / 14.0);

   //=== S4: un solo primer cruce por unidad ===
   c = NewCase("Pool cruzado con cierre fuera -> sin Sweep, y una mecha posterior que vuelve dentro tampoco lo genera", "S4", 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 R2651 P2641 P2635 B2630/2653/2625/2652 F3@2630 B2630/2652.5/2625/2640 F5@2630");
   c.Out("23 SWP H s18 lv2650.00 pen1.00");
   c.Out("26 CRS H p1v1 lv2651.00");
   c.Unit("u1 H s18 lv2650.00 from20 until25 swept23");
   c.Unit("u3 H s23 lv2651.00 from25 until25 open");
   c.Unit("u4 H p1v1 lv2651.00 from25 until- crossed26");
   c.Unit("u5 H s26 lv2653.00 from28 until32 open");
   c.Unit("u6 H s30 lv2652.50 from32 until32 open");
   c.Unit("u7 H p2v1 lv2653.00 from32 until- open");

   c = NewCase("Sin caducidad: con H=10 el swing sigue elegible 40 velas después y se barre (fuera del calentamiento)", "S4/§3.6", 10, +1);
   c.Bars("M+ F16@2620 R2650 R2630 F40@2630 B2630/2655/2625/2645 F3@2630");
   c.Out("61 SWP H s18 lv2650.00 pen5.00");
   c.Unit("u1 H s18 lv2650.00 from20 until- swept61");
   c.Unit("u2 H s61 lv2655.00 from63 until- open");
   c.Warm("0");

   //=== S5: versiones de pool ===
   c = NewCase("Pool formado con un swing ya barrido -> la versión p1v1 tiene su propio Sweep", "S5", 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 R2651 R2630 F3@2630 B2630/2653/2625/2645 F5@2630");
   c.Out("23 SWP H s18 lv2650.00 pen1.00");
   c.Out("30 SWP H p1v1 lv2651.00 pen2.00");
   c.Unit("u1 H s18 lv2650.00 from20 until25 swept23");
   c.Unit("u3 H s23 lv2651.00 from25 until25 open");
   c.Unit("u4 H p1v1 lv2651.00 from25 until- swept30");
   c.Unit("u5 H s30 lv2653.00 from32 until- open");

   c = NewCase("Versión barrida y ampliada subiendo el nivel -> la versión p1v2 tiene su propio Sweep; p1v1 no se reabre", "S5", 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 R2651 R2630 R2652 R2630 F3@2630 B2630/2653/2625/2645 F5@2630");
   c.Out("23 SWP H s18 lv2650.00 pen1.00");
   c.Out("29 SWP H p1v1 lv2651.00 pen1.00");
   c.Out("36 SWP H p1v2 lv2652.00 pen1.00");
   c.Unit("u1 H s18 lv2650.00 from20 until25 swept23");
   c.Unit("u3 H s23 lv2651.00 from25 until25 open");
   c.Unit("u4 H p1v1 lv2651.00 from25 until31 swept29");
   c.Unit("u7 H s29 lv2652.00 from31 until31 open");
   c.Unit("u8 H p1v2 lv2652.00 from31 until- swept36");
   c.Unit("u9 H s36 lv2653.00 from38 until- open");

   c = NewCase("Versión sin cruzar ampliada con el mismo nivel -> solo la nueva versión p1v2 se barre (sin doble conteo)", "S5", 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 R2651 R2630 R2650.5 R2630 F3@2630 B2630/2653/2625/2645 F5@2630");
   c.Out("23 SWP H s18 lv2650.00 pen1.00");
   c.Out("36 SWP H p1v2 lv2651.00 pen2.00");
   c.Unit("u1 H s18 lv2650.00 from20 until25 swept23");
   c.Unit("u3 H s23 lv2651.00 from25 until25 open");
   c.Unit("u4 H p1v1 lv2651.00 from25 until31 open");
   c.Unit("u7 H s29 lv2650.50 from31 until31 open");
   c.Unit("u8 H p1v2 lv2651.00 from31 until- swept36");
   c.Unit("u9 H s36 lv2653.00 from38 until- open");

   c = NewCase("Un miembro del pool no se evalúa por separado: High 2650.5 supera al miembro 2650 pero no al nivel 2651 -> nada", "§3.5", 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 R2651 P2641 P2635 B2630/2650.5/2625/2645 F3@2630 B2630/2652/2625/2645 F5@2630");
   c.Out("23 SWP H s18 lv2650.00 pen1.00");
   c.Out("30 SWP H p1v2 lv2651.00 pen1.00");
   c.Unit("u1 H s18 lv2650.00 from20 until25 swept23");
   c.Unit("u3 H s23 lv2651.00 from25 until25 open");
   c.Unit("u4 H p1v1 lv2651.00 from25 until28 open");
   c.Unit("u5 H s26 lv2650.50 from28 until28 open");
   c.Unit("u6 H p1v2 lv2651.00 from28 until32 swept30");
   c.Unit("u7 H s30 lv2652.00 from32 until32 open");
   c.Unit("u8 H p1v3 lv2652.00 from32 until- open");

   c = NewCase("EQL: SL 2600 barrido por el SL 2599; el EQL [2599,2600] se barre después con su nivel 2599", "S1/S5", 500, -1);
   c.Bars("M- F16@2620 R2600 R2620 R2599 R2620 F3@2620 B2620/2625/2595/2605 F5@2620");
   c.Out("22 SWP L s17 lv2600.00 pen1.00");
   c.Out("29 SWP L p1v1 lv2599.00 pen4.00");
   c.Unit("u1 L s17 lv2600.00 from19 until24 swept22");
   c.Unit("u3 L s22 lv2599.00 from24 until24 open");
   c.Unit("u4 L p1v1 lv2599.00 from24 until- swept29");
   c.Unit("u5 L s29 lv2595.00 from31 until- open");

   //=== Varias unidades y outside bar ===
   c = NewCase("Una vela barre dos unidades (2650 y 2640) -> dos Sweeps en la misma vela", "S4", 500, +1);
   c.Bars("M+ F16@2620 R2650 R2620 R2640 R2620 F3@2620 B2620/2655/2615/2635 F5@2620");
   c.Out("29 SWP H s18 lv2650.00 pen5.00");
   c.Out("29 SWP H s23 lv2640.00 pen15.00");
   c.Unit("u1 H s18 lv2650.00 from20 until- swept29");
   c.Unit("u3 H s23 lv2640.00 from25 until- swept29");
   c.Unit("u4 H s29 lv2655.00 from31 until- open");

   c = NewCase("Una vela cruza dos unidades: Sweep de 2650 (Close 2645) y cruce sin Sweep de 2640", "S1/S4", 500, +1);
   c.Bars("M+ F16@2620 R2650 R2620 R2640 R2620 F3@2620 B2620/2655/2615/2645 F5@2620");
   c.Out("29 SWP H s18 lv2650.00 pen5.00");
   c.Out("29 CRS H s23 lv2640.00");

   c = NewCase("Outside bar: Sweep buy-side y sell-side independientes en la misma vela (buy antes que sell)", "S1", 500, 0);
   c.Bars("M+ F16@2620 R2650 R2630 R2640 F3@2640 B2635/2655/2605/2635 F5@2630");
   c.Out("25 SWP H s18 lv2650.00 pen5.00");
   c.Out("25 SWP L s20 lv2610.00 pen5.00");
   c.Unit("u1 H s18 lv2650.00 from20 until- swept25");
   c.Unit("u2 L s20 lv2610.00 from22 until- swept25");
   c.Unit("u3 H s25 lv2655.00 from27 until- open");
   c.Unit("u4 L s25 lv2605.00 from27 until- open");

   //=== Calentamiento y ATR ===
   c = NewCase("H=10: calentamiento hasta el paso 15; Sweep del paso 7 en calentamiento y sin ATR (< 15 velas); los siguientes no", "§3.7", 10, +1);
   c.Bars("M+ F2@2620 R2650 R2630 B2630/2655/2625/2645 F12@2630 R2660 R2640 B2640/2665/2635/2655 F3@2640");
   c.Out("7 SWP H s4 lv2650.00 pen5.00");
   c.Out("22 SWP H s7 lv2655.00 pen5.00");
   c.Out("25 SWP H s22 lv2660.00 pen5.00");
   c.Warm("1,0,0");
   c.Warmup(15);
   c.SweepNoAtr(0);
   c.SweepAtr(1, 20.0);
   c.SweepAtr(2, 295.0 / 14.0);

   c = NewCase("H=10: Sweep en la vela 15, cuyo cierre termina el calentamiento -> ya no es calentamiento (confirmedAt = fin)", "§3.7", 10, +1);
   c.Bars("M+ F6@2620 R2650 R2630 F4@2630 B2630/2655/2625/2645 F3@2630");
   c.Out("15 SWP H s8 lv2650.00 pen5.00");
   c.Warm("0");
   c.Warmup(15);

   c = NewCase("H=10: Sweep en la vela 14, la anterior al fin del calentamiento -> calentamiento", "§3.7", 10, +1);
   c.Bars("M+ F6@2620 R2650 R2630 F3@2630 B2630/2655/2625/2645 F3@2630");
   c.Out("14 SWP H s8 lv2650.00 pen5.00");
   c.Warm("1");
   c.Warmup(15);
  }

//+------------------------------------------------------------------+
//| Robustez del motor (sin velas sintéticas de la notación)         |
//+------------------------------------------------------------------+
LiquidityEvent MakeSwingEvent(const ENUM_TIMEFRAMES tf, const datetime closeTime, const datetime swingTime,
                              const double price)
  {
   LiquidityEvent ev;
   ev.type               = LIQ_EVENT_SWING;
   ev.swingType          = SWING_HIGH;
   ev.timeframe          = tf;
   ev.barTime            = closeTime - 60;
   ev.confirmedAt        = closeTime;
   ev.swingTime          = swingTime;
   ev.swingPrice         = price;
   ev.swingBarIndex      = 0;
   ev.poolId             = -1;
   ev.level              = 0.0;
   ev.levelBefore        = 0.0;
   ev.zoneLow            = 0.0;
   ev.zoneHigh           = 0.0;
   ev.memberCount        = 0;
   ev.prevMemberTime     = 0;
   ev.prevMemberBarIndex = -1;
   ev.ageBars            = -1;
   ev.hasAtr             = false;
   ev.atr                = 0.0;
   ev.tol                = 0.0;
   return(ev);
  }

void RobustnessTests(void)
  {
   const datetime t0 = LTEST_BASE_TIME;
   LiquidityEvent none[];

   //--- S2: un evento de Liquidity de otro timeframe no crea unidades en este motor
   CSweepEngine m15;
   m15.Init(PERIOD_M15, 2, 0.01, 0);
   LiquidityEvent other[1];
   other[0] = MakeSwingEvent(PERIOD_H1, t0 + 60, t0 - 120, 2650.0);
   m15.OnBarClose(t0, t0 + 60, 2640.0, 2630.0, 2635.0, other, 1);
   Check(m15.UnitCount() == 0 && m15.Anomalies() == 1, "S2: evento de H1 rechazado por el motor de M15 (sin unidad, 1 anomalía)");

   //--- Orden cronológico: una vela repetida o anterior se rechaza
   CSweepEngine e;
   e.Init(PERIOD_M1, 2, 0.01, 0);
   LiquidityEvent one[1];
   one[0] = MakeSwingEvent(PERIOD_M1, t0 + 60, t0 - 120, 2650.0);
   Check(e.OnBarClose(t0, t0 + 60, 2660.0, 2630.0, 2640.0, one, 1) == 0 && e.UnitCount() == 1 && e.Crossings() == 0,
         "S3: la unidad creada en el cierre no se evalúa con su propia vela");
   Check(e.OnBarClose(t0, t0 + 60, 2640.0, 2630.0, 2635.0, none, 0) == -1, "vela repetida rechazada");
   Check(e.OnBarClose(t0 - 60, t0, 2640.0, 2630.0, 2635.0, none, 0) == -1, "vela anterior rechazada");

   //--- Igualdad con margen de medio punto (§3.7): 2650.004 no supera 2650; 2650.006 sí
   Check(e.OnBarClose(t0 + 60, t0 + 120, 2650.004, 2630.0, 2640.0, none, 0) == 0 && e.Crossings() == 0,
         "S4: High a menos de medio punto del nivel no es cruce");
   Check(e.OnBarClose(t0 + 120, t0 + 180, 2650.006, 2630.0, 2650.004, none, 0) == 1 && e.Crossings() == 1,
         "S1: High a más de medio punto y Close a menos de medio punto del nivel -> Sweep");
   SweepEvent ev;
   Check(e.GetEvent(0, ev) && MathAbs(ev.penetration - 0.01) < 1e-12 && !ev.hasAtr && ev.unitId == 1 && ev.barIndex == 2,
         "S1: penetración normalizada (0,01), sin ATR con 3 velas, índice de vela 2");
   Check(e.OnBarClose(t0 + 180, t0 + 240, 2660.0, 2630.0, 2640.0, none, 0) == 0 && e.Crossings() == 1,
         "S4: la unidad ya cruzada no vuelve a cruzarse");
   Check(e.Anomalies() == 0, "sin anomalías en el uso normal");

   //--- Reset
   e.Reset();
   Check(e.UnitCount() == 0 && e.EventCount() == 0 && e.BarsProcessed() == 0 && e.Crossings() == 0, "Reset vacía el motor");
  }

//+------------------------------------------------------------------+
//| Autocomprobaciones del framework                                 |
//+------------------------------------------------------------------+
void FrameworkSelfTests(void)
  {
   //--- Un caso con esperado incorrecto debe fallar (el framework no da falsos OK)
   CSwpCase wrong("wrong", "-", 2, 0.10, 500, +1);
   wrong.Bars("M+ F16@2620 R2650 R2630 F3@2630 B2630/2655/2625/2645 F5@2630");
   wrong.Out("24 SWP H s18 lv2650.00 pen4.00");
   string why;
   Check(!STestCheckCase(GetPointer(wrong), why), "framework: penetración incorrecta se detecta");

   CSwpCase missing("missing", "-", 2, 0.10, 500, +1);
   missing.Bars("M+ F16@2620 R2650 R2630 F3@2630 B2630/2655/2625/2645 F5@2630");
   Check(!STestCheckCase(GetPointer(missing), why), "framework: Sweep no esperado se detecta");

   CSwpCase flags("flags", "-", 2, 0.10, 500, +1);
   flags.Bars("M+ F16@2620 R2650 R2630 F3@2630 B2630/2655/2625/2645 F5@2630");
   flags.Out("24 SWP H s18 lv2650.00 pen5.00");
   flags.Warm("0");
   Check(!STestCheckCase(GetPointer(flags), why), "framework: bandera de calentamiento incorrecta se detecta");

   CSwpCase atr("atr", "-", 2, 0.10, 500, +1);
   atr.Bars("M+ F16@2620 R2650 R2630 F3@2630 B2630/2655/2625/2645 F5@2630");
   atr.Out("24 SWP H s18 lv2650.00 pen5.00");
   atr.SweepAtr(0, 20.0);
   Check(!STestCheckCase(GetPointer(atr), why), "framework: ATR incorrecto se detecta");

   CSwpCase units("units", "-", 2, 0.10, 500, +1);
   units.Bars("M+ F16@2620 R2650 R2630 F3@2630 B2630/2655/2625/2645 F5@2630");
   units.Out("24 SWP H s18 lv2650.00 pen5.00");
   units.Unit("u1 H s18 lv2650.00 from20 until- open");
   Check(!STestCheckCase(GetPointer(units), why), "framework: estado de unidad incorrecto se detecta");

   for(int i = 0; i < ArraySize(g_cases); i++)
      Check(g_cases[i].parseError == "" && g_cases[i].BarCount() > 0 && ArraySize(g_cases[i].expOut) > 0,
            "framework: notación válida y resultado esperado en " + g_cases[i].name);
  }

//+------------------------------------------------------------------+
void OnStart(void)
  {
   BuildCases();

   FrameworkSelfTests();
   const int fwOk = g_passed, fwFail = g_failed;

   RobustnessTests();
   const int rbOk = g_passed - fwOk, rbFail = g_failed - fwFail;

   int specOk = 0, specFail = 0;
   for(int i = 0; i < ArraySize(g_cases); i++)
     {
      string why;
      if(STestCheckCase(g_cases[i], why))
         specOk++;
      else
        {
         specFail++;
         PrintFormat("FAIL [%s] %s: %s", g_cases[i].rule, g_cases[i].name, why);
        }
     }

   PrintFormat("TestSweepRules framework: %d OK, %d FAIL", fwOk, fwFail);
   PrintFormat("TestSweepRules robustez: %d OK, %d FAIL", rbOk, rbFail);
   PrintFormat("TestSweepRules especificación: %d OK, %d FAIL de %d casos", specOk, specFail, ArraySize(g_cases));

   for(int i = 0; i < ArraySize(g_cases); i++)
      delete g_cases[i];
  }
//+------------------------------------------------------------------+
