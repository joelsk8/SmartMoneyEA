//+------------------------------------------------------------------+
//|                                           TestLiquidityRules.mq5 |
//|                                                     SmartMoneyEA |
//|  Tests de la formación de Liquidity (Fase 3, v0.3.0).             |
//|  Especificación: docs/definitions.md §3 (aprobada 2026-12-02).    |
//|  Notación de los casos: ver LiquidityTestFramework.mqh.           |
//|                                                                  |
//|  Ejecutar como Script. Resultado en la pestaña "Expertos".        |
//|                                                                  |
//|  Los resultados esperados se contrastaron con un oráculo          |
//|  independiente (Python/analysis/liquidity_oracle.py).             |
//|  Salvo que se indique otra cosa: N=2, k=0,10 y ATR = 20 exacto    |
//|  (velas de rango 20 con saltos <= 10), así que tol = 2,00.        |
//+------------------------------------------------------------------+
#property script_show_inputs false

#include "LiquidityTestFramework.mqh"

CLiqCase *g_cases[];
int       g_passed = 0;
int       g_failed = 0;

CLiqCase *NewCase(const string name, const string rule, const int n, const double k, const int h, const int filter)
  {
   CLiqCase *c = new CLiqCase(name, rule, n, k, h, filter);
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
   CLiqCase *c;

   //=== §3.3 Tolerancia, rango, precio representativo y nacimiento (Decisión 3) ===
   c = NewCase("EQH basico: SH1=2650, SH2=2651 -> nivel 2651, zona [2650,2651], nace con SH2", "3.3", 2, 0.10, 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 R2651 R2630 F3@2630");
   c.Expect("20 SWH b18");
   c.Expect("25 SWH b23");
   c.Expect("25 PFH b23 p1 lv2651.00 z2650.00-2651.00 n2 prev18 age4");
   c.State("b18H p1 j25");
   c.State("b23H p1 j25");
   c.Atr("b23H", 20.0, 2.0);

   c = NewCase("EQL basico: SL1=2600, SL2=2599 -> nivel 2599, zona [2599,2600]", "3.3", 2, 0.10, 500, -1);
   c.Bars("M- F16@2620 R2600 R2620 R2599 R2620 F3@2620");
   c.Expect("19 SWL b17");
   c.Expect("24 SWL b22");
   c.Expect("24 PFL b22 p1 lv2599.00 z2599.00-2600.00 n2 prev17 age4");
   c.State("b17L p1 j24");
   c.State("b22L p1 j24");

   c = NewCase("Rango inclusivo: 2650 y 2652 (rango = tol) forman EQH", "3.3", 2, 0.10, 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 R2652 R2630 F3@2630");
   c.Expect("20 SWH b18");
   c.Expect("25 SWH b23");
   c.Expect("25 PFH b23 p1 lv2652.00 z2650.00-2652.00 n2 prev18 age4");
   c.State("b18H p1 j25");
   c.State("b23H p1 j25");

   c = NewCase("Rango > tol: 2650 y 2652.01 no forman EQH", "3.3", 2, 0.10, 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 R2652.01 R2630 F3@2630");
   c.Expect("20 SWH b18");
   c.Expect("25 SWH b23");
   c.State("b18H loose");
   c.State("b23H loose");

   c = NewCase("Normalizacion: k=0,09 -> tol=1,7999999999999998; 2640.00 y 2641.80 (1,800000000000182 en coma flotante) forman EQH", "3.7", 2, 0.09, 500, +1);
   c.Bars("M+ F16@2620 R2640 R2620 R2641.8 R2620 F3@2620");
   c.Expect("19 SWH b17");
   c.Expect("24 SWH b22");
   c.Expect("24 PFH b22 p1 lv2641.80 z2640.00-2641.80 n2 prev17 age4");
   c.State("b17H p1 j24");
   c.State("b22H p1 j24");
   c.Atr("b22H", 20.0, 0.09 * 20.0);

   c = NewCase("Sin deriva: 2650, 2651.8, 2653.6, 2655.4 -> dos pools, no uno", "3.3", 2, 0.10, 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 R2651.8 R2630 R2653.6 R2630 R2655.4 R2630 F3@2630");
   c.Expect("20 SWH b18");
   c.Expect("25 SWH b23");
   c.Expect("25 PFH b23 p1 lv2651.80 z2650.00-2651.80 n2 prev18 age4");
   c.Expect("31 SWH b29");
   c.Expect("37 SWH b35");
   c.Expect("37 PFH b35 p3 lv2655.40 z2653.60-2655.40 n2 prev29 age5");
   c.State("b18H p1 j25");
   c.State("b23H p1 j25");
   c.State("b29H p3 j37");
   c.State("b35H p3 j37");

   c = NewCase("Ampliacion que sube el nivel: 2650, 2651, 2652 -> nivel 2652 (antes 2651)", "3.3", 2, 0.10, 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 R2651 R2630 R2652 R2630 F3@2630");
   c.Expect("20 SWH b18");
   c.Expect("25 SWH b23");
   c.Expect("25 PFH b23 p1 lv2651.00 z2650.00-2651.00 n2 prev18 age4");
   c.Expect("31 SWH b29");
   c.Expect("31 PXH b29 p1 lv2652.00 was2651.00 z2650.00-2652.00 n3 prev23 age5");
   c.State("b18H p1 j25");
   c.State("b23H p1 j25");
   c.State("b29H p1 j31");

   c = NewCase("Cuatro miembros: 2650, 2651, 2650.5, 2651.5", "3.3", 2, 0.10, 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 R2651 R2630 R2650.5 R2630 R2651.5 R2630 F3@2630");
   c.Expect("20 SWH b18");
   c.Expect("25 SWH b23");
   c.Expect("25 PFH b23 p1 lv2651.00 z2650.00-2651.00 n2 prev18 age4");
   c.Expect("31 SWH b29");
   c.Expect("31 PXH b29 p1 lv2651.00 was2651.00 z2650.00-2651.00 n3 prev23 age5");
   c.Expect("37 SWH b35");
   c.Expect("37 PXH b35 p1 lv2651.50 was2651.00 z2650.00-2651.50 n4 prev29 age5");
   c.State("b18H p1 j25");
   c.State("b23H p1 j25");
   c.State("b29H p1 j31");
   c.State("b35H p1 j37");

   //=== §3.3 Nivel intacto ===
   c = NewCase("Ejemplo aprobado: SH1=2650, SH2=2651, max 2660, SH3=2651 suelto, SH4=2652 -> EQH#2", "3.3", 2, 0.10, 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 R2651 R2630 R2660 R2630 R2651 R2630 R2652 R2630 F3@2630");
   c.Expect("20 SWH b18");
   c.Expect("25 SWH b23");
   c.Expect("25 PFH b23 p1 lv2651.00 z2650.00-2651.00 n2 prev18 age4");
   c.Expect("31 SWH b29");
   c.Expect("37 SWH b35");
   c.Expect("43 SWH b41");
   c.Expect("43 PFH b41 p3 lv2652.00 z2651.00-2652.00 n2 prev35 age5");
   c.State("b18H p1 j25");
   c.State("b23H p1 j25");
   c.State("b29H loose");
   c.State("b35H p3 j43");
   c.State("b41H p3 j43");

   c = NewCase("Formacion bloqueada: 2650, max 2660 entre ambos, 2650.5 -> sin pool", "3.3", 2, 0.10, 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 R2660 R2630 R2650.5 R2630 F3@2630");
   c.Expect("20 SWH b18");
   c.Expect("25 SWH b23");
   c.Expect("31 SWH b29");
   c.State("b18H loose");
   c.State("b23H loose");
   c.State("b29H loose");

   c = NewCase("Igualar el extremo no excluye: meseta 2650 entre SH1=2650 y SH2=2649", "3.3", 2, 0.10, 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 R2640 P2650 P2650 R2630 R2649 R2630 F3@2630");
   c.Expect("20 SWH b18");
   c.Expect("29 SWH b27");
   c.Expect("29 PFH b27 p2 lv2650.00 z2649.00-2650.00 n2 prev18 age8");
   c.State("b18H p2 j29");
   c.State("b27H p2 j29");

   c = NewCase("Superar el extremo excluye: meseta 2650.5 entre SH1=2650 y SH2=2649", "3.3", 2, 0.10, 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 R2641 P2650.5 P2650.5 R2630 R2649 R2630 F3@2630");
   c.Expect("20 SWH b18");
   c.Expect("31 SWH b29");
   c.State("b18H loose");
   c.State("b29H loose");

   c = NewCase("EQL nivel intacto: 2600, 2599, min 2590, 2599.5 suelto", "3.3", 2, 0.10, 500, -1);
   c.Bars("M- F16@2620 R2600 R2620 R2599 R2620 R2590 R2620 R2599.5 R2620 F3@2620");
   c.Expect("19 SWL b17");
   c.Expect("24 SWL b22");
   c.Expect("24 PFL b22 p1 lv2599.00 z2599.00-2600.00 n2 prev17 age4");
   c.Expect("30 SWL b28");
   c.Expect("36 SWL b34");
   c.State("b17L p1 j24");
   c.State("b22L p1 j24");
   c.State("b28L loose");
   c.State("b34L loose");

   //=== §3.4 Asignación (Decisión 4) ===
   c = NewCase("Pool antes que suelto: 2650, 2651, SHa=2648.5, SHb=2650.5 -> SHb entra en el pool", "3.4", 2, 0.10, 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 R2651 R2630 R2648.5 R2630 R2650.5 R2630 F3@2630");
   c.Expect("20 SWH b18");
   c.Expect("25 SWH b23");
   c.Expect("25 PFH b23 p1 lv2651.00 z2650.00-2651.00 n2 prev18 age4");
   c.Expect("30 SWH b28");
   c.Expect("35 SWH b33");
   c.Expect("35 PXH b33 p1 lv2651.00 was2651.00 z2650.00-2651.00 n3 prev23 age9");
   c.State("b18H p1 j25");
   c.State("b23H p1 j25");
   c.State("b28H loose");
   c.State("b33H p1 j35");

   c = NewCase("Entre pools, el de ultimo miembro mas reciente: P1=[2650,2651], P2=[2647,2648], S=2649 -> P2", "3.4", 2, 0.10, 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 R2651 R2630 R2647 R2630 R2648 R2630 R2649 R2630 F3@2630");
   c.Expect("20 SWH b18");
   c.Expect("25 SWH b23");
   c.Expect("25 PFH b23 p1 lv2651.00 z2650.00-2651.00 n2 prev18 age4");
   c.Expect("30 SWH b28");
   c.Expect("34 SWH b32");
   c.Expect("34 PFH b32 p3 lv2648.00 z2647.00-2648.00 n2 prev28 age3");
   c.Expect("38 SWH b36");
   c.Expect("38 PXH b36 p3 lv2649.00 was2648.00 z2647.00-2649.00 n3 prev32 age3");
   c.State("b18H p1 j25");
   c.State("b23H p1 j25");
   c.State("b28H p3 j34");
   c.State("b32H p3 j34");
   c.State("b36H p3 j38");

   c = NewCase("Entre sueltos, el mas reciente: A=2650.6, B=2648.5, S=2649.6 -> pool {B,S}, A suelto", "3.4", 2, 0.10, 500, +1);
   c.Bars("M+ F16@2620 R2650.6 R2630 R2648.5 R2630 R2649.6 R2630 F3@2630");
   c.Expect("21 SWH b19");
   c.Expect("26 SWH b24");
   c.Expect("30 SWH b28");
   c.Expect("30 PFH b28 p2 lv2649.60 z2648.50-2649.60 n2 prev24 age3");
   c.State("b19H loose");
   c.State("b24H p2 j30");
   c.State("b28H p2 j30");

   //=== §3.5 Relación swing <-> pool (Decisión 5) ===
   c = NewCase("Relacion: SH1 suelto hasta que nace el pool; SH2 y SH3 con periodo individual vacio", "3.5", 2, 0.10, 500, +1);
   c.Bars("M+ F16@2620 R2650 R2630 R2651 R2630 R2650.5 R2630 F3@2630");
   c.Expect("20 SWH b18");
   c.Expect("25 SWH b23");
   c.Expect("25 PFH b23 p1 lv2651.00 z2650.00-2651.00 n2 prev18 age4");
   c.Expect("31 SWH b29");
   c.Expect("31 PXH b29 p1 lv2651.00 was2651.00 z2650.00-2651.00 n3 prev23 age5");
   c.State("b18H p1 j25");
   c.State("b23H p1 j25");
   c.State("b29H p1 j31");

   //=== §3.6 Horizonte (Decisión 6) y calentamiento (§3.7) ===
   c = NewCase("H=10: exactamente 10 velas entre SH1 y SH2 -> EQH (age10); calentamiento en el paso 15", "3.6", 2, 0.10, 10, +1);
   c.Bars("M+ F16@2620 R2650 R2630 F7@2630 R2650 R2630 F3@2630");
   c.Expect("20 SWH b18");
   c.Expect("31 SWH b29");
   c.Expect("31 PFH b29 p1 lv2650.00 z2650.00-2650.00 n2 prev18 age10");
   c.State("b18H p1 j31");
   c.State("b29H p1 j31");
   c.Warmup(15);

   c = NewCase("H=10: 11 velas entre SH1 y SH2 -> sin pool; SH1 sigue existiendo como unidad", "3.6", 2, 0.10, 10, +1);
   c.Bars("M+ F16@2620 R2650 R2630 F8@2630 R2650 R2630 F3@2630");
   c.Expect("20 SWH b18");
   c.Expect("32 SWH b30");
   c.State("b18H loose");
   c.State("b30H loose");

   c = NewCase("H=10 se mide desde el ultimo miembro: 15 velas desde SH1, 10 desde SH2 -> amplia", "3.6", 2, 0.10, 10, +1);
   c.Bars("M+ F16@2620 R2650 R2630 R2651 R2630 F5@2630 R2650.5 R2630 F3@2630");
   c.Expect("20 SWH b18");
   c.Expect("25 SWH b23");
   c.Expect("25 PFH b23 p1 lv2651.00 z2650.00-2651.00 n2 prev18 age4");
   c.Expect("36 SWH b34");
   c.Expect("36 PXH b34 p1 lv2651.00 was2651.00 z2650.00-2651.00 n3 prev23 age10");
   c.State("b18H p1 j25");
   c.State("b23H p1 j25");
   c.State("b34H p1 j36");

   c = NewCase("H=10: pool con su ultimo miembro a 11 velas no acepta el swing (el pool sigue existiendo)", "3.6", 2, 0.10, 10, +1);
   c.Bars("M+ F16@2620 R2650 R2630 R2651 R2630 F6@2630 R2650.5 R2630 F3@2630");
   c.Expect("20 SWH b18");
   c.Expect("25 SWH b23");
   c.Expect("25 PFH b23 p1 lv2651.00 z2650.00-2651.00 n2 prev18 age4");
   c.Expect("37 SWH b35");
   c.State("b18H p1 j25");
   c.State("b23H p1 j25");
   c.State("b35H loose");

   c = NewCase("Calentamiento con H=500: 50 velas no bastan (no termina)", "3.7", 2, 0.10, 500, +1);
   c.Bars("M+ F50@2620");
   c.Warmup(-1);

   //=== §3.2 ATR (Decisión 7) ===
   c = NewCase("Limite del ATR: SH2 confirmado con 14 velas cerradas -> sin ATR, queda suelto", "3.2", 2, 0.10, 500, +1);
   c.Bars("M+ F2@2620 R2650 R2630 F3@2630 R2650 R2630 F3@2630");
   c.Expect("6 SWH b4");
   c.Expect("13 SWH b11");
   c.State("b4H loose");
   c.State("b11H loose");
   c.NoAtr("b11H");

   c = NewCase("Limite del ATR: SH2 confirmado con 15 velas cerradas -> ATR = 20, forma EQH", "3.2", 2, 0.10, 500, +1);
   c.Bars("M+ F2@2620 R2650 R2630 F4@2630 R2650 R2630 F3@2630");
   c.Expect("6 SWH b4");
   c.Expect("14 SWH b12");
   c.Expect("14 PFH b12 p1 lv2650.00 z2650.00-2650.00 n2 prev4 age7");
   c.State("b4H p1 j14");
   c.State("b12H p1 j14");
   c.Atr("b12H", 20.0, 2.0);

   c = NewCase("Menos de 15 velas: SH2 sin ATR queda suelto; despues forma pool con SH3", "3.2", 2, 0.10, 500, +1);
   c.Bars("M+ F2@2620 R2650 R2630 R2650.5 R2630 F6@2630 R2651 R2630 F3@2630");
   c.Expect("6 SWH b4");
   c.Expect("11 SWH b9");
   c.Expect("23 SWH b21");
   c.Expect("23 PFH b21 p1 lv2651.00 z2650.50-2651.00 n2 prev9 age11");
   c.State("b4H loose");
   c.State("b9H p1 j23");
   c.State("b21H p1 j23");
   c.NoAtr("b9H");
   c.Atr("b21H", 20.0, 2.0);

   c = NewCase("ATR exacto: media simple de 14 TR con hueco (|High - Close_prev|)", "3.2", 2, 0.10, 500, +1);
   c.Bars("M+ F12@2620 B2625/2645/2622/2640 B2640/2660/2638/2655 B2655/2670/2650/2652 B2652/2662/2640/2645 B2645/2650/2630.5/2633 F3@2620");
   c.Expect("16 SWH b14");
   c.State("b14H loose");
   c.Atr("b14H", 298.5 / 14.0, 0.10 * (298.5 / 14.0));   // TR: 9x20 + 35 (hueco) + 22 + 20 + 22 + 19.5

   //=== §3.7 Outside bar ===
   c = NewCase("Outside bar: SH y SL en la misma vela; EQH y EQL independientes, orden SH -> SL", "3.7", 2, 0.10, 500, 0);
   c.Bars("M+ F16@2620 B2610/2625/2590/2615 B2615/2640/2605/2630 B2630/2632/2600/2605 B2605/2615/2598/2610 B2610/2640.5/2590.5/2620 B2620/2630/2605/2615 B2615/2625/2600/2610 F3@2620");
   c.Expect("18 SWL b16");
   c.Expect("19 SWH b17");
   c.Expect("22 SWH b20");
   c.Expect("22 PFH b20 p1 lv2640.50 z2640.00-2640.50 n2 prev17 age2");
   c.Expect("22 SWL b20");
   c.Expect("22 PFL b20 p2 lv2590.00 z2590.00-2590.50 n2 prev16 age3");
   c.State("b16L p2 j22");
   c.State("b17H p1 j22");
   c.State("b20H p1 j22");
   c.State("b20L p2 j22");
   c.Atr("b20H", 359.0 / 14.0, 0.10 * (359.0 / 14.0));
   c.Atr("b20L", 359.0 / 14.0, 0.10 * (359.0 / 14.0));

   //=== §3.6 Capacidad: el buffer de velas del motor cubre H=500 (con recortes previos) ===
   c = NewCase("Capacidad H=500: 500 velas entre SH1 y SH2 tras 1200 velas previas -> EQH (age500)", "3.6", 2, 0.10, 500, +1);
   c.Bars("M+ F1200@2620 R2650 R2630 F497@2630 R2650 R2630 F3@2630");
   c.Expect("1204 SWH b1202");
   c.Expect("1705 SWH b1703");
   c.Expect("1705 PFH b1703 p1 lv2650.00 z2650.00-2650.00 n2 prev1202 age500");
   c.State("b1202H p1 j1705");
   c.State("b1703H p1 j1705");

   c = NewCase("Capacidad H=500: 501 velas entre SH1 y SH2 -> sin pool", "3.6", 2, 0.10, 500, +1);
   c.Bars("M+ F1200@2620 R2650 R2630 F498@2630 R2650 R2630 F3@2630");
   c.Expect("1204 SWH b1202");
   c.Expect("1706 SWH b1704");
   c.State("b1202H loose");
   c.State("b1704H loose");
  }

//+------------------------------------------------------------------+
//| Capacidad del buffer de swings brutos (§3.6)                     |
//+------------------------------------------------------------------+
void CapacityTests(void)
  {
   Check(CLiquidityEngine::RequiredSwingCapacity(500, 2) == 334, "capacidad(500, N=2) = 2*ceil(500/3) = 334");
   Check(CLiquidityEngine::RequiredSwingCapacity(3, 2) == 2, "capacidad(3, N=2) = 2");
   Check(CLiquidityEngine::RequiredSwingCapacity(4, 2) == 4, "capacidad(4, N=2) = 4");
   Check(CLiquidityEngine::RequiredSwingCapacity(500, 1) == 500, "capacidad(500, N=1) = 500");
   Check(CLiquidityEngine::RequiredSwingCapacity(0, 2) == 0, "capacidad sin velas = 0");

   //--- Serie densa del peor caso con N=2: un SH y un SL cada 3 velas
   const int bars = 500;
   double h[], l[];
   ArrayResize(h, bars);
   ArrayResize(l, bars);
   const double hp[3] = {10.0, 4.0, 6.0};
   const double lp[3] = {3.0, 0.0, 2.0};
   for(int i = 0; i < bars; i++)
     {
      h[i] = hp[i % 3];
      l[i] = lp[i % 3];
     }
   int swings = 0;
   for(int i = 0; i < bars; i++)
     {
      if(CMarketStructure::IsSwingHigh(h, i, 2))
         swings++;
      if(CMarketStructure::IsSwingLow(l, i, 2))
         swings++;
     }
   Check(swings > 200, StringFormat("peor caso N=2: %d swings en 500 velas superan el buffer de 200", swings));
   Check(swings <= CLiquidityEngine::RequiredSwingCapacity(bars, 2),
         StringFormat("peor caso N=2: %d swings <= capacidad calculada %d", swings, CLiquidityEngine::RequiredSwingCapacity(bars, 2)));
  }

//+------------------------------------------------------------------+
//| Autocomprobaciones del framework                                 |
//+------------------------------------------------------------------+
void FrameworkSelfTests(void)
  {
   CLiqCase probe("probe", "-", 2, 0.10, 500, 0);
   probe.Bars("M+ F2@2620 R2650 P2650.5 M- B1/2/0.5/1.5 R0.5");
   Check(probe.parseError == "", "framework: notación válida se acepta");
   Check(probe.BarCount() == 2 + 3 + 1 + 1, "framework: F2 + R(3 pasos) + P + B; R0.5 desde 0.5 no añade velas");
   Check(MathAbs(probe.high[4] - 2650.0) < 1e-9 && MathAbs(probe.low[4] - 2630.0) < 1e-9 &&
         MathAbs(probe.close[4] - 2640.0) < 1e-9, "framework: vela marcada M+ (H=v, L=v-20, C=v-10)");
   Check(MathAbs(probe.high[2] - 2630.0) < 1e-9 && MathAbs(probe.high[3] - 2640.0) < 1e-9, "framework: rampa en pasos de 10");

   CLiqCase bad("bad", "-", 2, 0.10, 500, 0);
   bad.Bars("M+ X12");
   Check(bad.parseError != "", "framework: token desconocido se rechaza");

   string a[] = {"1 SWH b0", "2 PFH b1"};
   string b[] = {"1 SWH b0", "2 PFH b1"};
   string d[] = {"1 SWH b0"};
   string e[] = {"1 SWH b0", "2 PFH b2"};
   string why;
   Check(LTestSameList(a, b, "x", why), "framework: listas iguales se aceptan");
   Check(!LTestSameList(a, d, "x", why), "framework: detecta evento que falta");
   Check(!LTestSameList(d, a, "x", why), "framework: detecta evento sobrante");
   Check(!LTestSameList(a, e, "x", why), "framework: detecta evento distinto");

   //--- Cada caso con resultado esperado tiene al menos un evento y notación válida
   for(int i = 0; i < ArraySize(g_cases); i++)
      Check(g_cases[i].parseError == "" && g_cases[i].BarCount() > 0,
            "framework: notación válida en " + g_cases[i].name);
  }

//+------------------------------------------------------------------+
void OnStart(void)
  {
   BuildCases();

   FrameworkSelfTests();
   const int fwOk = g_passed, fwFail = g_failed;

   CapacityTests();
   const int capOk = g_passed - fwOk, capFail = g_failed - fwFail;

   int specOk = 0, specFail = 0;
   for(int i = 0; i < ArraySize(g_cases); i++)
     {
      string why;
      if(LTestCheckCase(g_cases[i], why))
         specOk++;
      else
        {
         specFail++;
         PrintFormat("FAIL [%s] %s: %s", g_cases[i].rule, g_cases[i].name, why);
        }
     }

   PrintFormat("TestLiquidityRules framework: %d OK, %d FAIL", fwOk, fwFail);
   PrintFormat("TestLiquidityRules capacidad: %d OK, %d FAIL", capOk, capFail);
   PrintFormat("TestLiquidityRules especificación: %d OK, %d FAIL de %d casos", specOk, specFail, ArraySize(g_cases));

   for(int i = 0; i < ArraySize(g_cases); i++)
      delete g_cases[i];
  }
//+------------------------------------------------------------------+
