//+------------------------------------------------------------------+
//|                                               TestRiskSizing.mq5 |
//|                                                     SmartMoneyEA |
//|  Tests de v0.11.0: tamaño de la posición (§13.1 y §13.3) en       |
//|  cuentas de $50 a $10.000, lote fijo con tope, validaciones y los  |
//|  textos y el control del panel (§14.6).                            |
//|                                                                  |
//|  Ejecutar como Script. Resultado en la pestaña "Expertos".        |
//|  Caso XAUUSD: 1 lote pierde 1 USD por punto, así que la pérdida   |
//|  por lote = distancia del SL en puntos.                           |
//+------------------------------------------------------------------+
#property script_show_inputs false

#include <SmartMoneyEA\RiskSizing.mqh>
#include <SmartMoneyEA\Panel.mqh>

int g_ok[4], g_fail[4];          // 0 riesgo %, 1 lote fijo, 2 validación, 3 panel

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

bool Near(const double a, const double b, const double tol = 1e-9) { return(MathAbs(a - b) <= tol); }

SizingResult Size(const ENUM_LOT_MODE mode, const double balance, const double lossPerLot, const double riskPct = 1.0,
                  const double fixedLot = 0.01, const double maxRisk = 2.0, const double step = 0.01, const double minLot = 0.01,
                  const double maxLot = 100.0)
  {
   SizingInput in;
   in.mode           = mode;
   in.balance        = balance;
   in.riskPercent    = riskPct;
   in.fixedLot       = fixedLot;
   in.maxRiskPercent = maxRisk;
   in.lossPerLot     = lossPerLot;
   in.step           = step;
   in.minLot         = minLot;
   in.maxLot         = maxLot;
   SizingResult r;
   SizePosition(in, r);
   return(r);
  }

//--- riesgo %: resultado esperado de la tabla de cuentas pequeñas
void Risk(const double balance, const double sl, const double lots, const string name, const double minLot = 0.01,
          const double step = 0.01)
  {
   const SizingResult r = Size(LOT_RISK_PERCENT, balance, sl, 1.0, 0.01, 2.0, step, minLot);
   if(lots <= 0.0)
     {
      Check(0, r.status == EXEC_LOT_BELOW_MIN && r.lots == 0.0 && r.riskRealMoney == 0.0, name + " -> LOT_BELOW_MIN");
      Check(0, Near(r.minLotRiskMoney, minLot * sl, 1e-9), name + " riesgo con el lote mínimo");
      return;
     }
   Check(0, r.status == EXEC_OPENED && Near(r.lots, lots, 1e-12), StringFormat("%s -> %.2f lotes (EA %.2f)", name, lots, r.lots));
   Check(0, Near(r.riskRealMoney, lots * sl, 1e-9) && Near(r.riskRealPct, lots * sl / balance * 100.0, 1e-9), name + " riesgo real");
   Check(0, r.riskRealMoney <= r.riskMoney + 1e-9, name + " riesgo real <= permitido");
  }

void TestRiskPercent(void)
  {
   //--- tabla de la fase: $50 ... $10.000, 1 %, mín 0,01, paso 0,01
   Risk(50, 61, 0, "$50 SL 61");
   Risk(50, 398, 0, "$50 SL 398");
   Risk(100, 61, 0.01, "$100 SL 61");
   Risk(100, 398, 0, "$100 SL 398");
   Risk(200, 150, 0.01, "$200 SL 150");
   Risk(200, 398, 0, "$200 SL 398");
   Risk(500, 398, 0.01, "$500 SL 398");
   Risk(1000, 398, 0.02, "$1000 SL 398");
   Risk(1000, 1800, 0, "$1000 SL 1800");
   Risk(10000, 398, 0.25, "$10000 SL 398");
   Risk(10000, 4260, 0.02, "$10000 SL 4260");
   //--- bróker con lote mínimo 0,10 y paso 0,1
   Risk(1000, 398, 0, "$1000 SL 398 con mínimo 0,10", 0.10);
   Risk(1000, 12, 0.8, "$1000 SL 12 con paso 0,1", 0.1, 0.1);
   Risk(1000, 120, 0, "$1000 SL 120 con paso 0,1 (0,083 < 0,1)", 0.1, 0.1);
   //--- nunca se sube el riesgo
   const SizingResult b = Size(LOT_RISK_PERCENT, 100, 398);
   Check(0, b.lots == 0.0, "riesgo %: bajo el mínimo no se sube al mínimo");
   const SizingResult z = Size(LOT_RISK_PERCENT, 0, 398);
   Check(0, z.status == EXEC_LOT_BELOW_MIN && z.riskRealPct == 0.0, "balance 0 -> LOT_BELOW_MIN sin división por cero");
   const SizingResult n = Size(LOT_RISK_PERCENT, 1000, 0);
   Check(0, n.status == EXEC_LOT_BELOW_MIN, "pérdida por lote 0 -> sin entrada");
   const SizingResult c = Size(LOT_RISK_PERCENT, 1e7, 1.0);
   Check(0, c.status == EXEC_OPENED && c.capped && Near(c.lots, 100.0), "por encima del máximo -> máximo y marca");
   //--- equivalencia con v0.10.0: la misma función y la misma expresión del riesgo en una rejilla
   const double balances[] = { 50, 99.99, 100, 200, 333.33, 500, 1000, 2500, 10000, 12345.67, 250000 };
   const double losses[]   = { 0, 1, 61, 100, 126, 238, 398, 399.5, 725, 1000, 1800, 4260 };
   const double steps[]    = { 0.01, 0.1, 1.0 };
   const double pcts[]     = { 0.25, 1.0, 2.0 };
   int mismatch = 0, total = 0, overRisk = 0;
   for(int i = 0; i < ArraySize(balances); i++)
      for(int j = 0; j < ArraySize(losses); j++)
         for(int k = 0; k < ArraySize(steps); k++)
            for(int q = 0; q < ArraySize(pcts); q++)
              {
               bool capped = false;
               const double risk = balances[i] * pcts[q] / 100.0;
               const double old = LotsForRisk(risk, losses[j], steps[k], steps[k], 50.0, capped);
               const SizingResult r = Size(LOT_RISK_PERCENT, balances[i], losses[j], pcts[q], 0.01, 2.0, steps[k], steps[k], 50.0);
               total++;
               if(r.lots != old || r.capped != capped || r.riskMoney != risk || (old > 0.0) != (r.status == EXEC_OPENED))
                  mismatch++;
               if(r.status == EXEC_OPENED && !r.capped && r.riskRealMoney > r.riskMoney + 1e-9)
                  overRisk++;
              }
   Check(0, mismatch == 0, StringFormat("riesgo %%: idéntico a LotsForRisk de v0.10.0 (%d/%d casos distintos)", mismatch, total));
   Check(0, overRisk == 0, StringFormat("riesgo %%: riesgo real nunca supera el permitido (%d casos)", overRisk));
  }

void Fixed(const double balance, const double sl, const double maxRisk, const bool opens, const string name)
  {
   const SizingResult r = Size(LOT_FIXED, balance, sl, 1.0, 0.01, maxRisk);
   Check(1, (r.status == EXEC_OPENED) == opens && r.status == (opens ? EXEC_OPENED : EXEC_RISK_ABOVE_MAX),
         StringFormat("%s -> %s (EA %s, %.4f%%)", name, opens ? "OPENED" : "RISK_ABOVE_MAX", ExecStatusToString(r.status), r.riskRealPct));
   Check(1, Near(r.lots, 0.01, 1e-12) && !r.capped, name + " lote = fijo, sin cambios");
   if(balance > 0.0 && sl > 0.0)
      Check(1, Near(r.riskRealMoney, 0.01 * sl, 1e-9) && Near(r.riskRealPct, 0.01 * sl / balance * 100.0, 1e-9) &&
               Near(r.riskMoney, balance * maxRisk / 100.0, 1e-9), name + " riesgo real y presupuesto");
  }

void TestFixedLot(void)
  {
   Fixed(50, 61, 2.0, true, "fijo $50 SL 61 (1,22 %)");
   Fixed(50, 398, 2.0, false, "fijo $50 SL 398 (7,96 %) tope 2");
   Fixed(50, 398, 10.0, true, "fijo $50 SL 398 (7,96 %) tope 10");
   Fixed(100, 398, 2.0, false, "fijo $100 SL 398 (3,98 %) tope 2");
   Fixed(100, 398, 5.0, true, "fijo $100 SL 398 (3,98 %) tope 5");
   Fixed(200, 398, 2.0, true, "fijo $200 SL 398 (1,99 %)");
   Fixed(500, 398, 2.0, true, "fijo $500 SL 398 (0,80 %)");
   Fixed(1000, 1800, 2.0, true, "fijo $1000 SL 1800 (1,80 %)");
   Fixed(10000, 4260, 2.0, true, "fijo $10000 SL 4260 (0,43 %)");
   //--- límite exacto del tope
   Fixed(200, 400, 2.0, true, "fijo justo en el tope (2,000 %) opera");
   Fixed(200, 400.02, 2.0, false, "fijo por encima del tope (2,0001 %) no opera");
   //--- riesgo no medible
   Fixed(1000, 0, 2.0, false, "fijo con pérdida por lote 0 -> RISK_ABOVE_MAX");
   Fixed(0, 398, 2.0, false, "fijo con balance 0 -> RISK_ABOVE_MAX");
   //--- el lote fijo no se recalcula con el balance (no sube ni baja)
   const SizingResult a = Size(LOT_FIXED, 100000, 398, 1.0, 0.05, 2.0);
   Check(1, Near(a.lots, 0.05, 1e-12) && a.status == EXEC_OPENED, "fijo 0,05 con $100000 sigue siendo 0,05");
   //--- con el modo fijo, InpRiskPercent no interviene
   const SizingResult b = Size(LOT_FIXED, 200, 398, 0.01, 0.01, 2.0);
   Check(1, b.status == EXEC_OPENED, "fijo: InpRiskPercent no limita (solo el tope)");
  }

void TestValidation(void)
  {
   Check(2, ValidFixedLot(0.01, 0.01, 0.01, 100), "lote fijo 0,01 válido");
   Check(2, ValidFixedLot(1.25, 0.01, 0.01, 100), "lote fijo 1,25 válido");
   Check(2, !ValidFixedLot(0.015, 0.01, 0.01, 100), "lote fijo 0,015 no es múltiplo del paso");
   Check(2, !ValidFixedLot(0.005, 0.001, 0.01, 100), "lote fijo por debajo del mínimo");
   Check(2, !ValidFixedLot(150, 0.01, 0.01, 100), "lote fijo por encima del máximo");
   Check(2, !ValidFixedLot(0, 0.01, 0.01, 100), "lote fijo 0");
   Check(2, ValidFixedLot(0.1, 0.1, 0.1, 100) && !ValidFixedLot(0.15, 0.1, 0.1, 100), "lote fijo con paso 0,1");
   Check(2, ValidMaxRiskPercent(2.0) && ValidMaxRiskPercent(10.0) && ValidMaxRiskPercent(0.1), "tope 0,1 / 2 / 10 válidos");
   Check(2, !ValidMaxRiskPercent(10.01) && !ValidMaxRiskPercent(0) && !ValidMaxRiskPercent(-1), "tope > 10, 0 o negativo inválido");
   Check(2, MaxExecutableSlPoints(0.50, 1.0, 0.01) == 50, "SL máx. $50 1 %: 50 pts");
   Check(2, MaxExecutableSlPoints(1.00, 1.0, 0.01) == 100, "SL máx. $100 1 %: 100 pts");
   Check(2, MaxExecutableSlPoints(10.0, 1.0, 0.01) == 1000, "SL máx. $1000 1 %: 1000 pts");
   Check(2, MaxExecutableSlPoints(100.0, 1.0, 0.01) == 10000, "SL máx. $10000 1 %: 10000 pts");
   Check(2, MaxExecutableSlPoints(4.0, 1.0, 0.01) == 400, "SL máx. fijo 0,01 $200 tope 2 %: 400 pts");
   Check(2, MaxExecutableSlPoints(0, 1.0, 0.01) == 0 && MaxExecutableSlPoints(1, 0, 0.01) == 0, "SL máx. no calculable -> 0");
   Check(2, ExecStatusToString(EXEC_RISK_ABOVE_MAX) == "RISK_ABOVE_MAX" && ExecStatusToString(EXEC_PAUSED) == "PAUSED",
         "nombres de los estados nuevos");
   Check(2, (int)EXEC_ORDER_FAILED == 14 && (int)EXEC_LOT_BELOW_MIN == 12 && (int)EXEC_NO_MARGIN == 13,
         "los códigos de los estados de v0.10.0 no cambian");
   Check(2, LotModeToString(LOT_RISK_PERCENT) == "RISK_PERCENT" && LotModeToString(LOT_FIXED) == "FIXED", "nombres de los modos");
  }

//--- v0.11.1: riesgo admitido y aviso de lote que no cabe
void TestTesterReport(void)
  {
   Check(2, ValidRiskPercent(0.25) && ValidRiskPercent(1.0) && ValidRiskPercent(100.0), "InpRiskPercent válido: (0, 100]");
   Check(2, !ValidRiskPercent(0.0) && !ValidRiskPercent(-1.0) && !ValidRiskPercent(100.5), "InpRiskPercent inválido: 0, negativo, > 100");
   const string a = BlockedLotText(EXEC_LOT_BELOW_MIN, 0.01, 3.98, 50.0, 1.0, "USD");
   Check(2, StringFind(a, "LOT_BELOW_MIN") == 0 && StringFind(a, "3.98 USD = 7.96%") > 0 && StringFind(a, "InpRiskPercent 1.00%") > 0 &&
         StringFind(a, "SIN ENTRADA") > 0, "aviso LOT_BELOW_MIN: " + a);
   const string b = BlockedLotText(EXEC_RISK_ABOVE_MAX, 0.01, 3.98, 100.0, 2.0, "USD");
   Check(2, StringFind(b, "RISK_ABOVE_MAX") == 0 && StringFind(b, "= 3.98%") > 0 && StringFind(b, "InpMaxRiskPercent 2.00%") > 0,
         "aviso RISK_ABOVE_MAX: " + b);
  }

void TestPanel(void)
  {
   CSmartPanel p;
   Check(3, p.Click(false, false, 1000) == PANEL_NONE && p.Click(false, true, 1000) == PANEL_NONE,
         "sin InpEnableTrading el botón no hace nada (nunca activa el trading)");
   Check(3, p.Click(true, false, 1000) == PANEL_PAUSE, "Pausar actúa al primer clic");
   Check(3, p.Click(true, true, 2000) == PANEL_NONE && p.Confirming(2500), "Reanudar: el primer clic solo pide confirmación");
   Check(3, p.Click(true, true, 6500) == PANEL_RESUME, "Reanudar: segundo clic dentro de 5 s");
   Check(3, p.Click(true, true, 10000) == PANEL_NONE, "Reanudar: un clic nuevo vuelve a pedir confirmación");
   Check(3, p.Click(true, true, 16000) == PANEL_NONE, "Reanudar: confirmación caducada (> 5 s) no reanuda");
   Check(3, p.Click(true, true, 17000) == PANEL_RESUME, "Reanudar tras una confirmación nueva");

   EntryStatus st;
   ZeroMemory(st);
   st.currency = "USD";
   st.balance = 100;
   st.riskPercent = 1.0;
   st.volMin = 0.01;
   st.maxSlPoints = 100;
   ENUM_PANEL_SEVERITY sev;
   Check(3, PanelStateText(st) == "SOLO SEÑALES", "estado sin trading: SOLO SEÑALES");
   Check(3, StringFind(PanelWarning(st, sev), "InpEnableTrading = false") >= 0 && sev == PSEV_INFO, "aviso de solo señales");
   Check(3, PanelButtonText(st, false) == "Trading desactivado por input", "botón desactivado sin trading");
   st.trading = true;
   Check(3, PanelStateText(st) == "ACTIVO" && PanelWarning(st, sev) == "" && sev == PSEV_NONE, "estado activo sin avisos");
   st.paused = true;
   Check(3, PanelStateText(st) == "PAUSADO" && StringFind(PanelWarning(st, sev), "Pausa activa") >= 0, "estado en pausa");
   Check(3, StringFind(PanelButtonText(st, true), "REANUDAR") >= 0, "botón en confirmación");
   st.paused = false;
   st.hasSignal = true;
   st.exec = EXEC_LOT_BELOW_MIN;
   st.minLotRiskMoney = 3.98;
   const string w = PanelWarning(st, sev);
   Check(3, sev == PSEV_BLOCK && StringFind(w, "3.98 USD") >= 0 && StringFind(w, "3.98 %") >= 0 && StringFind(w, "sin entrada") >= 0,
         "aviso LOT_BELOW_MIN con riesgo real del lote mínimo: " + w);
   st.exec = EXEC_RISK_ABOVE_MAX;
   st.lots = 0.01;
   st.riskRealMoney = 3.98;
   st.riskRealPct = 3.98;
   st.maxRiskPercent = 2.0;
   Check(3, StringFind(PanelWarning(st, sev), "tope 2.00 %") >= 0 && sev == PSEV_BLOCK, "aviso RISK_ABOVE_MAX");
   st.exec = EXEC_NO_MARGIN;
   st.marginRequired = 86.67;
   st.marginFree = 50;
   Check(3, StringFind(PanelWarning(st, sev), "86.67 USD") >= 0 && sev == PSEV_BLOCK, "aviso NO_MARGIN");
   st.exec = EXEC_OPENED;
   Check(3, PanelWarning(st, sev) == "" && sev == PSEV_NONE, "operación abierta: sin aviso");
   Check(3, StringFind(PanelSubsetNote(st), "SL <= 100 pts") >= 0, "aviso de subconjunto con balance < 10 000");
   st.balance = 10000;
   Check(3, PanelSubsetNote(st) == "", "sin aviso de subconjunto con 10 000");

   //--- los avisos caben enteros en el panel ("! " + texto) con el SL más largo de B-D (4 260 pts) y 50 USD
   st.balance = 50;
   st.maxSlPoints = 9999;
   Check(3, StringLen(PanelSubsetNote(st)) + 2 <= PANEL_MAX_CHARS, "cabe: subconjunto no validado con SL máximo");
   st.maxSlPoints = 0;
   Check(3, StringLen(PanelSubsetNote(st)) + 2 <= PANEL_MAX_CHARS, "cabe: subconjunto no validado sin SL máximo");
   st.riskPercent = 10.0;
   st.maxRiskPercent = 10.0;
   st.minLotRiskMoney = 42.60;
   st.riskRealMoney = 42.60;
   st.riskRealPct = 85.20;
   st.marginRequired = 1234.56;
   st.marginFree = 1000.00;
   const ENUM_EXEC_STATUS fit[] = {EXEC_LOT_BELOW_MIN, EXEC_RISK_ABOVE_MAX, EXEC_NO_MARGIN, EXEC_PAUSED, EXEC_ORDER_FAILED};
   for(int i = 0; i < ArraySize(fit); i++)
     {
      st.exec = fit[i];
      const string t = PanelWarning(st, sev);
      Check(3, t != "" && StringLen(t) + 2 <= PANEL_MAX_CHARS, StringFormat("cabe (%d): %s", StringLen(t) + 2, t));
     }
  }

void OnStart(void)
  {
   ArrayInitialize(g_ok, 0);
   ArrayInitialize(g_fail, 0);
   TestRiskPercent();
   TestFixedLot();
   TestValidation();
   TestTesterReport();
   TestPanel();
   PrintFormat("TestRiskSizing riesgo: %d OK, %d FAIL", g_ok[0], g_fail[0]);
   PrintFormat("TestRiskSizing lote fijo: %d OK, %d FAIL", g_ok[1], g_fail[1]);
   PrintFormat("TestRiskSizing validación: %d OK, %d FAIL", g_ok[2], g_fail[2]);
   PrintFormat("TestRiskSizing panel: %d OK, %d FAIL", g_ok[3], g_fail[3]);
  }
//+------------------------------------------------------------------+
