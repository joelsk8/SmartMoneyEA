//+------------------------------------------------------------------+
//|                                          TestMarketStructure.mq5 |
//|                                               SmartMoneyEA v0.1.0 |
//|  Tests unitarios de la definición de swing (sin datos de mercado).|
//|  Ejecutar como Script. Resultado en la pestaña "Expertos".        |
//+------------------------------------------------------------------+
#property script_show_inputs false

#include <SmartMoneyEA\MarketStructure.mqh>

int g_passed = 0;
int g_failed = 0;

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
void OnStart(void)
  {
   //--- 1. Pico claro con N=2
     {
      double h[] = {1, 2, 5, 2, 1};
      Check(CMarketStructure::IsSwingHigh(h, 2, 2), "pico claro N=2 es swing high");
      Check(!CMarketStructure::IsSwingHigh(h, 1, 1), "vela 1 no es swing high");
     }

   //--- 2. Empates: comparación estricta invalida ambos máximos iguales
     {
      double h[] = {1, 5, 5, 1};
      Check(!CMarketStructure::IsSwingHigh(h, 1, 1), "empate: primer máximo NO es swing");
      Check(!CMarketStructure::IsSwingHigh(h, 2, 1), "empate: segundo máximo NO es swing");
     }
     {
      double l[] = {5, 1, 1, 5};
      Check(!CMarketStructure::IsSwingLow(l, 1, 1), "empate: primer mínimo NO es swing");
      Check(!CMarketStructure::IsSwingLow(l, 2, 1), "empate: segundo mínimo NO es swing");
     }

   //--- 3. Empate con una vecina lejana (k = N) también invalida
     {
      double h[] = {5, 2, 5, 2, 1};
      Check(!CMarketStructure::IsSwingHigh(h, 2, 2), "empate en k=N invalida");
      Check(CMarketStructure::IsSwingHigh(h, 2, 1), "con N=1 la vecina lejana no cuenta");
     }

   //--- 4. Bordes: sin N velas a cada lado no hay swing
     {
      double h[] = {9, 1, 1, 1, 9};
      Check(!CMarketStructure::IsSwingHigh(h, 0, 1), "borde izquierdo");
      Check(!CMarketStructure::IsSwingHigh(h, 4, 1), "borde derecho");
      Check(!CMarketStructure::IsSwingHigh(h, 2, 3), "N mayor que la ventana disponible");
      Check(!CMarketStructure::IsSwingHigh(h, 2, 0), "N=0 inválido");
     }

   //--- 5. Swing low claro
     {
      double l[] = {5, 4, 1, 4, 5};
      Check(CMarketStructure::IsSwingLow(l, 2, 2), "valle claro N=2 es swing low");
     }

   //--- 6. Outside bar: misma vela swing high y swing low
     {
      double h[] = {2, 3, 2};
      double l[] = {1, 0, 1};
      Check(CMarketStructure::IsSwingHigh(h, 1, 1) && CMarketStructure::IsSwingLow(l, 1, 1),
            "outside bar es swing high y swing low a la vez");
     }

   //--- 7. N mayor exige más velas
     {
      double h[] = {6, 1, 2, 5, 2, 1, 1};
      Check(CMarketStructure::IsSwingHigh(h, 3, 2), "N=2 válido");
      Check(!CMarketStructure::IsSwingHigh(h, 3, 3), "N=3 inválido: la vela a distancia 3 (6) supera al pivote (5)");
     }

   PrintFormat("TestMarketStructure: %d OK, %d FAIL", g_passed, g_failed);
  }
//+------------------------------------------------------------------+
