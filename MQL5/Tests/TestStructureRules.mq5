//+------------------------------------------------------------------+
//|                                           TestStructureRules.mq5 |
//|                                                     SmartMoneyEA |
//|  Tests unitarios de la estructura de mercado (Fase 2).            |
//|  Especificación: docs/definitions.md §2 (aprobada 2026-12-02).    |
//|                                                                  |
//|  Ejecutar como Script. Resultado en la pestaña "Expertos".        |
//|                                                                  |
//|  - Autocomprobaciones del framework: se ejecutan siempre.         |
//|  - Casos de especificación: PENDIENTE hasta que exista el motor   |
//|    (ver StructureEngineAdapter.mqh). Nunca cuentan como OK.       |
//|                                                                  |
//|  Los resultados esperados se validaron contra un oráculo          |
//|  independiente de la especificación antes de escribirlos aquí.    |
//+------------------------------------------------------------------+
#property script_show_inputs false

#include "StructureTestFramework.mqh"
#include "StructureEngineAdapter.mqh"

CStructureCase *g_cases[];
int             g_passed  = 0;
int             g_failed  = 0;
int             g_pending = 0;

CStructureCase *NewCase(const string name, const string rule)
  {
   CStructureCase *c = new CStructureCase(name, rule);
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
//| Casos de especificación (docs/definitions.md §2)                 |
//| Un paso = cierre de una vela: c.Step(Close) y, en la misma línea,|
//| los swings brutos confirmados en ese cierre.                     |
//+------------------------------------------------------------------+
void BuildCases(void)
  {
   //--- [2.2] Clasificacion basica HH/HL
     {
      CStructureCase *c = NewCase("Clasificacion basica HH/HL", "2.2");
      c.Step(2610.00); c.Swing(SWING_LOW, 2600.00);   // paso 0
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 1
      c.Step(2630.00); c.Swing(SWING_LOW, 2620.00);   // paso 2
      c.Step(2645.00); c.Swing(SWING_HIGH, 2670.00);   // paso 3
      c.Step(2640.00); c.Swing(SWING_LOW, 2630.00);   // paso 4
      c.ExpectSwing(SWING_LOW, 2600.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_HIGH, 2650.00, STRUCTURE_NONE, 1);
      c.ExpectSwing(SWING_LOW, 2620.00, STRUCTURE_HL, 2);
      c.ExpectSwing(SWING_HIGH, 2670.00, STRUCTURE_HH, 3);
      c.ExpectSwing(SWING_LOW, 2630.00, STRUCTURE_HL, 4);
      c.ExpectFinal(TEST_TREND_UNDEFINED, -1);
     }

   //--- [2.2] Clasificacion basica LH/LL
     {
      CStructureCase *c = NewCase("Clasificacion basica LH/LL", "2.2");
      c.Step(2690.00); c.Swing(SWING_HIGH, 2700.00);   // paso 0
      c.Step(2660.00); c.Swing(SWING_LOW, 2650.00);   // paso 1
      c.Step(2670.00); c.Swing(SWING_HIGH, 2680.00);   // paso 2
      c.Step(2660.00); c.Swing(SWING_LOW, 2655.00);   // paso 3
      c.Step(2662.00); c.Swing(SWING_HIGH, 2675.00);   // paso 4
      c.Step(2660.00); c.Swing(SWING_LOW, 2652.00);   // paso 5
      c.ExpectSwing(SWING_HIGH, 2700.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_LOW, 2650.00, STRUCTURE_NONE, 1);
      c.ExpectSwing(SWING_HIGH, 2680.00, STRUCTURE_LH, 2);
      c.ExpectSwing(SWING_LOW, 2655.00, STRUCTURE_HL, 3);
      c.ExpectSwing(SWING_HIGH, 2675.00, STRUCTURE_LH, 4);
      c.ExpectSwing(SWING_LOW, 2652.00, STRUCTURE_LL, 5);
      c.ExpectFinal(TEST_TREND_UNDEFINED, -1);
     }

   //--- [2.2] Igualdad: SH igual = LH, SL igual = HL
     {
      CStructureCase *c = NewCase("Igualdad: SH igual = LH, SL igual = HL", "2.2");
      c.Step(2610.00); c.Swing(SWING_LOW, 2600.00);   // paso 0
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 1
      c.Step(2620.00); c.Swing(SWING_LOW, 2600.00);   // paso 2
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 3
      c.ExpectSwing(SWING_LOW, 2600.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_HIGH, 2650.00, STRUCTURE_NONE, 1);
      c.ExpectSwing(SWING_LOW, 2600.00, STRUCTURE_HL, 2);
      c.ExpectSwing(SWING_HIGH, 2650.00, STRUCTURE_LH, 3);
      c.ExpectFinal(TEST_TREND_UNDEFINED, -1);
     }

   //--- [2.1/2.2/R3] SH consecutivo mas alto reemplaza y se reclasifica vs SH_prev
     {
      CStructureCase *c = NewCase("SH consecutivo mas alto reemplaza y se reclasifica vs SH_prev", "2.1/2.2/R3");
      c.Step(2640.00); c.Swing(SWING_HIGH, 2660.00);   // paso 0
      c.Step(2620.00); c.Swing(SWING_LOW, 2600.00);   // paso 1
      c.Step(2630.00); c.Swing(SWING_HIGH, 2650.00);   // paso 2
      c.Step(2640.00); c.Swing(SWING_HIGH, 2665.00);   // paso 3
      c.ExpectSwing(SWING_HIGH, 2660.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_LOW, 2600.00, STRUCTURE_NONE, 1);
      c.ExpectSwing(SWING_HIGH, 2665.00, STRUCTURE_HH, 3);
      c.ExpectEvent(3, TEST_EVENT_REPLACE, +1, 2665.00, 2650.00);
      c.ExpectFinal(TEST_TREND_UNDEFINED, -1);
     }

   //--- [2.1] SH consecutivo mas bajo se ignora
     {
      CStructureCase *c = NewCase("SH consecutivo mas bajo se ignora", "2.1");
      c.Step(2640.00); c.Swing(SWING_HIGH, 2660.00);   // paso 0
      c.Step(2620.00); c.Swing(SWING_LOW, 2600.00);   // paso 1
      c.Step(2630.00); c.Swing(SWING_HIGH, 2650.00);   // paso 2
      c.Step(2630.00); c.Swing(SWING_HIGH, 2645.00);   // paso 3
      c.ExpectSwing(SWING_HIGH, 2660.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_LOW, 2600.00, STRUCTURE_NONE, 1);
      c.ExpectSwing(SWING_HIGH, 2650.00, STRUCTURE_LH, 2);
      c.ExpectFinal(TEST_TREND_UNDEFINED, -1);
     }

   //--- [2.1] SH consecutivo igual: se conserva el primero
     {
      CStructureCase *c = NewCase("SH consecutivo igual: se conserva el primero", "2.1");
      c.Step(2640.00); c.Swing(SWING_HIGH, 2660.00);   // paso 0
      c.Step(2620.00); c.Swing(SWING_LOW, 2600.00);   // paso 1
      c.Step(2630.00); c.Swing(SWING_HIGH, 2650.00);   // paso 2
      c.Step(2630.00); c.Swing(SWING_HIGH, 2650.00);   // paso 3
      c.ExpectSwing(SWING_HIGH, 2660.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_LOW, 2600.00, STRUCTURE_NONE, 1);
      c.ExpectSwing(SWING_HIGH, 2650.00, STRUCTURE_LH, 2);
      c.ExpectFinal(TEST_TREND_UNDEFINED, -1);
     }

   //--- [2.1/2.2] SL consecutivo mas bajo reemplaza; mas alto o igual se ignora
     {
      CStructureCase *c = NewCase("SL consecutivo mas bajo reemplaza; mas alto o igual se ignora", "2.1/2.2");
      c.Step(2610.00); c.Swing(SWING_LOW, 2600.00);   // paso 0
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 1
      c.Step(2620.00); c.Swing(SWING_LOW, 2610.00);   // paso 2
      c.Step(2620.00); c.Swing(SWING_LOW, 2615.00);   // paso 3
      c.Step(2620.00); c.Swing(SWING_LOW, 2610.00);   // paso 4
      c.Step(2620.00); c.Swing(SWING_LOW, 2590.00);   // paso 5
      c.ExpectSwing(SWING_LOW, 2600.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_HIGH, 2650.00, STRUCTURE_NONE, 1);
      c.ExpectSwing(SWING_LOW, 2590.00, STRUCTURE_LL, 5);
      c.ExpectEvent(5, TEST_EVENT_REPLACE, -1, 2590.00, 2610.00);
      c.ExpectFinal(TEST_TREND_UNDEFINED, -1);
     }

   //--- [2.3/2.5] Ruptura inicial alcista; cierre igual no rompe; nivel consumido; BOS alcista
     {
      CStructureCase *c = NewCase("Ruptura inicial alcista; cierre igual no rompe; nivel consumido; BOS alcista", "2.3/2.5");
      c.Step(2610.00); c.Swing(SWING_LOW, 2600.00);   // paso 0
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 1
      c.Step(2650.00);   // paso 2
      c.Step(2652.00);   // paso 3
      c.Step(2660.00);   // paso 4
      c.Step(2655.00); c.Swing(SWING_LOW, 2640.00);   // paso 5
      c.Step(2665.00); c.Swing(SWING_HIGH, 2670.00);   // paso 6
      c.Step(2672.00);   // paso 7
      c.ExpectSwing(SWING_LOW, 2600.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_HIGH, 2650.00, STRUCTURE_NONE, 1);
      c.ExpectSwing(SWING_LOW, 2640.00, STRUCTURE_HL, 5);
      c.ExpectSwing(SWING_HIGH, 2670.00, STRUCTURE_HH, 6);
      c.ExpectEvent(3, TEST_EVENT_INITIAL, +1, 2650.00, 0.00);
      c.ExpectEvent(7, TEST_EVENT_BOS, +1, 2670.00, 0.00);
      c.ExpectFinal(TEST_TREND_UP, 3);
     }

   //--- [2.3/2.5] Ruptura inicial bajista y BOS bajista
     {
      CStructureCase *c = NewCase("Ruptura inicial bajista y BOS bajista", "2.3/2.5");
      c.Step(2610.00); c.Swing(SWING_LOW, 2600.00);   // paso 0
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 1
      c.Step(2598.00);   // paso 2
      c.Step(2620.00); c.Swing(SWING_LOW, 2590.00);   // paso 3
      c.Step(2589.00);   // paso 4
      c.ExpectSwing(SWING_LOW, 2600.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_HIGH, 2650.00, STRUCTURE_NONE, 1);
      c.ExpectSwing(SWING_LOW, 2590.00, STRUCTURE_LL, 3);
      c.ExpectEvent(2, TEST_EVENT_INITIAL, -1, 2600.00, 0.00);
      c.ExpectEvent(4, TEST_EVENT_BOS, -1, 2590.00, 0.00);
      c.ExpectFinal(TEST_TREND_DOWN, 2);
     }

   //--- [2.3] Ruptura contraria alcista invierte DOWN->UP; luego BOS alcista
     {
      CStructureCase *c = NewCase("Ruptura contraria alcista invierte DOWN->UP; luego BOS alcista", "2.3");
      c.Step(2690.00); c.Swing(SWING_HIGH, 2700.00);   // paso 0
      c.Step(2660.00); c.Swing(SWING_LOW, 2650.00);   // paso 1
      c.Step(2648.00);   // paso 2
      c.Step(2660.00); c.Swing(SWING_HIGH, 2680.00);   // paso 3
      c.Step(2685.00);   // paso 4
      c.Step(2670.00); c.Swing(SWING_LOW, 2660.00);   // paso 5
      c.Step(2690.00); c.Swing(SWING_HIGH, 2695.00);   // paso 6
      c.Step(2696.00);   // paso 7
      c.ExpectSwing(SWING_HIGH, 2700.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_LOW, 2650.00, STRUCTURE_NONE, 1);
      c.ExpectSwing(SWING_HIGH, 2680.00, STRUCTURE_LH, 3);
      c.ExpectSwing(SWING_LOW, 2660.00, STRUCTURE_HL, 5);
      c.ExpectSwing(SWING_HIGH, 2695.00, STRUCTURE_HH, 6);
      c.ExpectEvent(2, TEST_EVENT_INITIAL, -1, 2650.00, 0.00);
      c.ExpectEvent(4, TEST_EVENT_CONTRARY, +1, 2680.00, 0.00);
      c.ExpectEvent(7, TEST_EVENT_BOS, +1, 2695.00, 0.00);
      c.ExpectFinal(TEST_TREND_UP, 2);
     }

   //--- [2.3] Ruptura contraria bajista invierte UP->DOWN
     {
      CStructureCase *c = NewCase("Ruptura contraria bajista invierte UP->DOWN", "2.3");
      c.Step(2610.00); c.Swing(SWING_LOW, 2600.00);   // paso 0
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 1
      c.Step(2651.00);   // paso 2
      c.Step(2630.00); c.Swing(SWING_LOW, 2620.00);   // paso 3
      c.Step(2619.00);   // paso 4
      c.ExpectSwing(SWING_LOW, 2600.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_HIGH, 2650.00, STRUCTURE_NONE, 1);
      c.ExpectSwing(SWING_LOW, 2620.00, STRUCTURE_HL, 3);
      c.ExpectEvent(2, TEST_EVENT_INITIAL, +1, 2650.00, 0.00);
      c.ExpectEvent(4, TEST_EVENT_CONTRARY, -1, 2620.00, 0.00);
      c.ExpectFinal(TEST_TREND_DOWN, 2);
     }

   //--- [2.3 consumo] BOS encadenado sin retroceso via reemplazo del SH roto
     {
      CStructureCase *c = NewCase("BOS encadenado sin retroceso via reemplazo del SH roto", "2.3 consumo");
      c.Step(2610.00); c.Swing(SWING_LOW, 2600.00);   // paso 0
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 1
      c.Step(2652.00);   // paso 2
      c.Step(2660.00);   // paso 3
      c.Step(2665.00); c.Swing(SWING_HIGH, 2670.00);   // paso 4
      c.Step(2672.00);   // paso 5
      c.ExpectSwing(SWING_LOW, 2600.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_HIGH, 2670.00, STRUCTURE_NONE, 4);
      c.ExpectEvent(2, TEST_EVENT_INITIAL, +1, 2650.00, 0.00);
      c.ExpectEvent(4, TEST_EVENT_REPLACE, +1, 2670.00, 2650.00);
      c.ExpectEvent(5, TEST_EVENT_BOS, +1, 2670.00, 0.00);
      c.ExpectFinal(TEST_TREND_UP, 2);
     }

   //--- [R4] R4: ruptura antes que el swing confirmado en el mismo cierre
     {
      CStructureCase *c = NewCase("R4: ruptura antes que el swing confirmado en el mismo cierre", "R4");
      c.Step(2610.00); c.Swing(SWING_LOW, 2600.00);   // paso 0
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 1
      c.Step(2655.00); c.Swing(SWING_HIGH, 2660.00);   // paso 2
      c.Step(2661.00);   // paso 3
      c.ExpectSwing(SWING_LOW, 2600.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_HIGH, 2660.00, STRUCTURE_NONE, 2);
      c.ExpectEvent(2, TEST_EVENT_INITIAL, +1, 2650.00, 0.00);
      c.ExpectEvent(2, TEST_EVENT_REPLACE, +1, 2660.00, 2650.00);
      c.ExpectEvent(3, TEST_EVENT_BOS, +1, 2660.00, 0.00);
      c.ExpectFinal(TEST_TREND_UP, 2);
     }

   //--- [2.3] Sin niveles no hay ruptura
     {
      CStructureCase *c = NewCase("Sin niveles no hay ruptura", "2.3");
      c.Step(9999.00);   // paso 0
      c.Step(1.00);   // paso 1
      c.ExpectFinal(TEST_TREND_UNDEFINED, -1);
     }

   //--- [2.6] 2.6 ultimo estructural SL + vela SH+SL: entra solo el SH
     {
      CStructureCase *c = NewCase("2.6 ultimo estructural SL + vela SH+SL: entra solo el SH", "2.6");
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 0
      c.Step(2620.00); c.Swing(SWING_LOW, 2600.00);   // paso 1
      c.Step(2630.00); c.Swing(SWING_HIGH, 2660.00); c.Swing(SWING_LOW, 2590.00);   // paso 2
      c.Step(2595.00);   // paso 3
      c.Step(2589.00);   // paso 4
      c.ExpectSwing(SWING_HIGH, 2650.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_LOW, 2600.00, STRUCTURE_NONE, 1);
      c.ExpectSwing(SWING_HIGH, 2660.00, STRUCTURE_HH, 2);
      c.ExpectEvent(3, TEST_EVENT_INITIAL, -1, 2600.00, 0.00);
      c.ExpectFinal(TEST_TREND_DOWN, 3);
     }

   //--- [2.6] 2.6 ultimo estructural SL + vela SL+SH (orden inverso): mismo resultado
     {
      CStructureCase *c = NewCase("2.6 ultimo estructural SL + vela SL+SH (orden inverso): mismo resultado", "2.6");
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 0
      c.Step(2620.00); c.Swing(SWING_LOW, 2600.00);   // paso 1
      c.Step(2630.00); c.Swing(SWING_LOW, 2590.00); c.Swing(SWING_HIGH, 2660.00);   // paso 2
      c.Step(2595.00);   // paso 3
      c.Step(2589.00);   // paso 4
      c.ExpectSwing(SWING_HIGH, 2650.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_LOW, 2600.00, STRUCTURE_NONE, 1);
      c.ExpectSwing(SWING_HIGH, 2660.00, STRUCTURE_HH, 2);
      c.ExpectEvent(3, TEST_EVENT_INITIAL, -1, 2600.00, 0.00);
      c.ExpectFinal(TEST_TREND_DOWN, 3);
     }

   //--- [2.6] 2.6 ultimo estructural SH + vela SH+SL: entra solo el SL
     {
      CStructureCase *c = NewCase("2.6 ultimo estructural SH + vela SH+SL: entra solo el SL", "2.6");
      c.Step(2610.00); c.Swing(SWING_LOW, 2600.00);   // paso 0
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 1
      c.Step(2630.00); c.Swing(SWING_HIGH, 2660.00); c.Swing(SWING_LOW, 2610.00);   // paso 2
      c.Step(2655.00);   // paso 3
      c.Step(2661.00);   // paso 4
      c.ExpectSwing(SWING_LOW, 2600.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_HIGH, 2650.00, STRUCTURE_NONE, 1);
      c.ExpectSwing(SWING_LOW, 2610.00, STRUCTURE_HL, 2);
      c.ExpectEvent(3, TEST_EVENT_INITIAL, +1, 2650.00, 0.00);
      c.ExpectFinal(TEST_TREND_UP, 3);
     }

   //--- [2.6/R4] 2.6 + R4: ruptura con niveles previos y despues solo el swing esperado
     {
      CStructureCase *c = NewCase("2.6 + R4: ruptura con niveles previos y despues solo el swing esperado", "2.6/R4");
      c.Step(2610.00); c.Swing(SWING_LOW, 2600.00);   // paso 0
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 1
      c.Step(2652.00); c.Swing(SWING_HIGH, 2670.00); c.Swing(SWING_LOW, 2620.00);   // paso 2
      c.Step(2671.00);   // paso 3
      c.ExpectSwing(SWING_LOW, 2600.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_HIGH, 2650.00, STRUCTURE_NONE, 1);
      c.ExpectSwing(SWING_LOW, 2620.00, STRUCTURE_HL, 2);
      c.ExpectEvent(2, TEST_EVENT_INITIAL, +1, 2650.00, 0.00);
      c.ExpectFinal(TEST_TREND_UP, 2);
     }

   //--- [2.6 vacia] 2.6 secuencia vacia + vela SH+SL: entran ambos como SH->SL; siguiente esperado SH
     {
      CStructureCase *c = NewCase("2.6 secuencia vacia + vela SH+SL: entran ambos como SH->SL; siguiente esperado SH", "2.6 vacia");
      c.Step(2630.00); c.Swing(SWING_HIGH, 2650.00); c.Swing(SWING_LOW, 2600.00);   // paso 0
      c.Step(2640.00); c.Swing(SWING_HIGH, 2660.00); c.Swing(SWING_LOW, 2590.00);   // paso 1
      c.Step(2595.00);   // paso 2
      c.ExpectSwing(SWING_HIGH, 2650.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_LOW, 2600.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_HIGH, 2660.00, STRUCTURE_HH, 1);
      c.ExpectEvent(2, TEST_EVENT_INITIAL, -1, 2600.00, 0.00);
      c.ExpectFinal(TEST_TREND_DOWN, 2);
     }

   //--- [2.6 vacia] 2.6 secuencia vacia + vela SL+SH (orden inverso): mismo resultado
     {
      CStructureCase *c = NewCase("2.6 secuencia vacia + vela SL+SH (orden inverso): mismo resultado", "2.6 vacia");
      c.Step(2630.00); c.Swing(SWING_LOW, 2600.00); c.Swing(SWING_HIGH, 2650.00);   // paso 0
      c.Step(2640.00); c.Swing(SWING_LOW, 2590.00); c.Swing(SWING_HIGH, 2660.00);   // paso 1
      c.Step(2595.00);   // paso 2
      c.ExpectSwing(SWING_HIGH, 2650.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_LOW, 2600.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_HIGH, 2660.00, STRUCTURE_HH, 1);
      c.ExpectEvent(2, TEST_EVENT_INITIAL, -1, 2600.00, 0.00);
      c.ExpectFinal(TEST_TREND_DOWN, 2);
     }

   //--- [2.6 vacia] 2.6 secuencia vacia: tras SH->SL un SL suelto no se anade (reemplaza al SL vigente)
     {
      CStructureCase *c = NewCase("2.6 secuencia vacia: tras SH->SL un SL suelto no se anade (reemplaza al SL vigente)", "2.6 vacia");
      c.Step(2630.00); c.Swing(SWING_HIGH, 2650.00); c.Swing(SWING_LOW, 2600.00);   // paso 0
      c.Step(2620.00); c.Swing(SWING_LOW, 2590.00);   // paso 1
      c.ExpectSwing(SWING_HIGH, 2650.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_LOW, 2590.00, STRUCTURE_NONE, 1);
      c.ExpectEvent(1, TEST_EVENT_REPLACE, -1, 2590.00, 2600.00);
      c.ExpectFinal(TEST_TREND_UNDEFINED, -1);
     }

   //--- [2.3 doble] Doble ruptura con UNDEFINED: inicial UP y despues contraria DOWN
     {
      CStructureCase *c = NewCase("Doble ruptura con UNDEFINED: inicial UP y despues contraria DOWN", "2.3 doble");
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 0
      c.Step(2645.00); c.Swing(SWING_LOW, 2660.00);   // paso 1
      c.Step(2655.00);   // paso 2
      c.Step(2655.00);   // paso 3
      c.ExpectSwing(SWING_HIGH, 2650.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_LOW, 2660.00, STRUCTURE_NONE, 1);
      c.ExpectEvent(2, TEST_EVENT_INITIAL, +1, 2650.00, 0.00);
      c.ExpectEvent(2, TEST_EVENT_CONTRARY, -1, 2660.00, 0.00);
      c.ExpectFinal(TEST_TREND_DOWN, 2);
     }

   //--- [2.3 doble] Doble ruptura con UP: BOS UP y despues contraria DOWN
     {
      CStructureCase *c = NewCase("Doble ruptura con UP: BOS UP y despues contraria DOWN", "2.3 doble");
      c.Step(2610.00); c.Swing(SWING_LOW, 2600.00);   // paso 0
      c.Step(2640.00); c.Swing(SWING_HIGH, 2650.00);   // paso 1
      c.Step(2651.00);   // paso 2
      c.Step(2655.00); c.Swing(SWING_LOW, 2652.00);   // paso 3
      c.Step(2655.00); c.Swing(SWING_HIGH, 2654.00);   // paso 4
      c.Step(2653.00); c.Swing(SWING_LOW, 2656.00);   // paso 5
      c.Step(2655.00);   // paso 6
      c.Step(2655.00);   // paso 7
      c.ExpectSwing(SWING_LOW, 2600.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_HIGH, 2650.00, STRUCTURE_NONE, 1);
      c.ExpectSwing(SWING_LOW, 2652.00, STRUCTURE_HL, 3);
      c.ExpectSwing(SWING_HIGH, 2654.00, STRUCTURE_HH, 4);
      c.ExpectSwing(SWING_LOW, 2656.00, STRUCTURE_HL, 5);
      c.ExpectEvent(2, TEST_EVENT_INITIAL, +1, 2650.00, 0.00);
      c.ExpectEvent(6, TEST_EVENT_BOS, +1, 2654.00, 0.00);
      c.ExpectEvent(6, TEST_EVENT_CONTRARY, -1, 2656.00, 0.00);
      c.ExpectFinal(TEST_TREND_DOWN, 2);
     }

   //--- [2.3 doble] Doble ruptura con DOWN: contraria UP y despues contraria DOWN
     {
      CStructureCase *c = NewCase("Doble ruptura con DOWN: contraria UP y despues contraria DOWN", "2.3 doble");
      c.Step(2690.00); c.Swing(SWING_HIGH, 2700.00);   // paso 0
      c.Step(2660.00); c.Swing(SWING_LOW, 2650.00);   // paso 1
      c.Step(2648.00);   // paso 2
      c.Step(2649.00); c.Swing(SWING_HIGH, 2652.00);   // paso 3
      c.Step(2651.00); c.Swing(SWING_LOW, 2654.00);   // paso 4
      c.Step(2653.00);   // paso 5
      c.Step(2653.00);   // paso 6
      c.ExpectSwing(SWING_HIGH, 2700.00, STRUCTURE_NONE, 0);
      c.ExpectSwing(SWING_LOW, 2650.00, STRUCTURE_NONE, 1);
      c.ExpectSwing(SWING_HIGH, 2652.00, STRUCTURE_LH, 3);
      c.ExpectSwing(SWING_LOW, 2654.00, STRUCTURE_HL, 4);
      c.ExpectEvent(2, TEST_EVENT_INITIAL, -1, 2650.00, 0.00);
      c.ExpectEvent(5, TEST_EVENT_CONTRARY, +1, 2652.00, 0.00);
      c.ExpectEvent(5, TEST_EVENT_CONTRARY, -1, 2654.00, 0.00);
      c.ExpectFinal(TEST_TREND_DOWN, 2);
     }

  }

//+------------------------------------------------------------------+
//| Validez de los datos de un caso                                  |
//+------------------------------------------------------------------+
bool CaseDataIsValid(CStructureCase *c, string &why)
  {
   if(c.StepCount() < 1)
     {
      why = "sin pasos";
      return(false);
     }
   int lastStep = -1;
   for(int i = 0; i < ArraySize(c.swings); i++)
     {
      if(c.swings[i].step < 0 || c.swings[i].step >= c.StepCount() || c.swings[i].step < lastStep)
        {
         why = StringFormat("swing de entrada #%d con paso inválido", i);
         return(false);
        }
      lastStep = c.swings[i].step;
     }
   for(int i = 0; i < ArraySize(c.expected.sequence); i++)
     {
      if(i > 0 && c.expected.sequence[i].type == c.expected.sequence[i - 1].type)
        {
         why = StringFormat("secuencia esperada no alterna en #%d (§2.1)", i);
         return(false);
        }
      if(c.expected.sequence[i].step < 0 || c.expected.sequence[i].step >= c.StepCount())
        {
         why = StringFormat("swing esperado #%d con paso inválido", i);
         return(false);
        }
     }
   for(int i = 0; i < ArraySize(c.expected.events); i++)
     {
      if(c.expected.events[i].step < 0 || c.expected.events[i].step >= c.StepCount() ||
         (i > 0 && c.expected.events[i].step < c.expected.events[i - 1].step))
        {
         why = StringFormat("evento esperado #%d con paso inválido o desordenado", i);
         return(false);
        }
     }
   if(c.expected.warmupStep >= c.StepCount())
     {
      why = "paso de calentamiento fuera de rango";
      return(false);
     }
   return(true);
  }

//+------------------------------------------------------------------+
//| Autocomprobaciones del comparador                                |
//+------------------------------------------------------------------+
void CopyResult(CStructureResult *src, CStructureResult *dst)
  {
   for(int i = 0; i < ArraySize(src.sequence); i++)
      dst.AddSwing(src.sequence[i].type, src.sequence[i].price, src.sequence[i].label, src.sequence[i].step);
   for(int i = 0; i < ArraySize(src.events); i++)
      dst.AddEvent(src.events[i].step, src.events[i].type, src.events[i].direction,
                   src.events[i].level, src.events[i].replacedLevel);
   dst.trend      = src.trend;
   dst.warmupStep = src.warmupStep;
  }

void FrameworkSelfTests(void)
  {
   //--- Referencia: un caso con secuencia y eventos
   CStructureCase *ref = NULL;
   for(int i = 0; i < ArraySize(g_cases); i++)
     {
      if(ArraySize(g_cases[i].expected.events) > 0 && ArraySize(g_cases[i].expected.sequence) > 0)
        {
         ref = g_cases[i];
         break;
        }
     }
   Check(ref != NULL, "framework: existe un caso con secuencia y eventos");
   if(ref == NULL)
      return;

   CStructureResult *exp = GetPointer(ref.expected);
   string why;

   CStructureResult same;
   CopyResult(exp, GetPointer(same));
   Check(CompareStructureResult(exp, GetPointer(same), why), "framework: resultado idéntico se acepta");

   CStructureResult r1;
   CopyResult(exp, GetPointer(r1));
   r1.sequence[0].label = (r1.sequence[0].label == STRUCTURE_HH ? STRUCTURE_LH : STRUCTURE_HH);
   Check(!CompareStructureResult(exp, GetPointer(r1), why), "framework: detecta etiqueta distinta");

   CStructureResult r2;
   CopyResult(exp, GetPointer(r2));
   r2.sequence[0].price += 0.01;
   Check(!CompareStructureResult(exp, GetPointer(r2), why), "framework: detecta precio distinto");

   CStructureResult r3;
   CopyResult(exp, GetPointer(r3));
   r3.events[0].type = (r3.events[0].type == TEST_EVENT_BOS ? TEST_EVENT_CONTRARY : TEST_EVENT_BOS);
   Check(!CompareStructureResult(exp, GetPointer(r3), why), "framework: detecta tipo de evento distinto");

   CStructureResult r4;
   CopyResult(exp, GetPointer(r4));
   r4.events[0].step += 1;
   Check(!CompareStructureResult(exp, GetPointer(r4), why), "framework: detecta paso de evento distinto");

   CStructureResult r5;
   CopyResult(exp, GetPointer(r5));
   r5.AddEvent(ref.StepCount() - 1, TEST_EVENT_BOS, +1, 1.0, 0.0);
   Check(!CompareStructureResult(exp, GetPointer(r5), why), "framework: detecta evento sobrante");

   CStructureResult r6;
   CopyResult(exp, GetPointer(r6));
   r6.trend = (r6.trend == TEST_TREND_UP ? TEST_TREND_DOWN : TEST_TREND_UP);
   Check(!CompareStructureResult(exp, GetPointer(r6), why), "framework: detecta tendencia distinta");

   CStructureResult r7;
   CopyResult(exp, GetPointer(r7));
   r7.warmupStep += 1;
   Check(!CompareStructureResult(exp, GetPointer(r7), why), "framework: detecta paso de calentamiento distinto");

   //--- Datos de todos los casos
   for(int i = 0; i < ArraySize(g_cases); i++)
     {
      why = "";
      const bool valid = CaseDataIsValid(g_cases[i], why);
      Check(valid, StringFormat("datos válidos: %s %s", g_cases[i].name, why));
     }
  }

//+------------------------------------------------------------------+
void OnStart(void)
  {
   BuildCases();

   //--- 1. Framework
   FrameworkSelfTests();
   const int frameworkOk   = g_passed;
   const int frameworkFail = g_failed;

   //--- 2. Especificación §2
   for(int i = 0; i < ArraySize(g_cases); i++)
     {
      CStructureResult got;
      if(!RunStructureEngine(g_cases[i], GetPointer(got)))
        {
         g_pending++;
         continue;
        }
      string why;
      if(CompareStructureResult(GetPointer(g_cases[i].expected), GetPointer(got), why))
         g_passed++;
      else
        {
         g_failed++;
         PrintFormat("FAIL [%s] %s: %s", g_cases[i].rule, g_cases[i].name, why);
        }
     }

   PrintFormat("TestStructureRules framework: %d OK, %d FAIL", frameworkOk, frameworkFail);
   PrintFormat("TestStructureRules especificación: %d OK, %d FAIL, %d PENDIENTE de %d casos%s",
               g_passed - frameworkOk, g_failed - frameworkFail, g_pending, ArraySize(g_cases),
               g_pending > 0 ? " (motor de estructura aún no implementado)" : "");

   for(int i = 0; i < ArraySize(g_cases); i++)
      delete g_cases[i];
  }
//+------------------------------------------------------------------+
