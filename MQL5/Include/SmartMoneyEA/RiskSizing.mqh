//+------------------------------------------------------------------+
//|                                                   RiskSizing.mqh |
//|                                               SmartMoneyEA v0.11.0|
//|                                                                  |
//|  Tamaño de la posición PURO (definitions.md §13.1 y §13.3), sin   |
//|  acceso al mercado ni a la cuenta:                                 |
//|  - LOT_RISK_PERCENT (por defecto): exactamente la §13.1 de v0.10.0 |
//|    (LotsForRisk), más el riesgo real resultante como dato;         |
//|  - LOT_FIXED (explícito): lote fijo con tope duro de riesgo real.  |
//|  Nunca sube el riesgo: si el lote no cabe, no hay entrada.         |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_RISKSIZING_MQH
#define SMARTMONEYEA_RISKSIZING_MQH

#include "EntryRisk.mqh"

#define RISK_MAX_RISK_CEILING 10.0      // §13.3: techo absoluto de InpMaxRiskPercent (D5)

enum ENUM_LOT_MODE
  {
   LOT_RISK_PERCENT = 0,     // Riesgo % del balance (§13.1)
   LOT_FIXED                 // Lote fijo con tope de riesgo real (§13.3)
  };

struct SizingInput
  {
   ENUM_LOT_MODE     mode;
   double            balance;
   double            riskPercent;        // LOT_RISK_PERCENT
   double            fixedLot;           // LOT_FIXED
   double            maxRiskPercent;     // LOT_FIXED: tope del riesgo real (% del balance)
   double            lossPerLot;         // pérdida de 1 lote entre la entrada y el SL (dinero, > 0)
   double            step;
   double            minLot;
   double            maxLot;
  };

struct SizingResult
  {
   ENUM_EXEC_STATUS  status;             // EXEC_OPENED = lote válido; EXEC_LOT_BELOW_MIN; EXEC_RISK_ABOVE_MAX
   double            lots;               // lote calculado (en RISK_ABOVE_MAX, el lote fijo que no se abre)
   bool              capped;
   double            riskMoney;          // presupuesto: balance x % (riesgo %) o balance x tope (lote fijo)
   double            riskRealMoney;      // lots x lossPerLot
   double            riskRealPct;        // riskRealMoney / balance x 100
   double            minLotRiskMoney;    // riesgo con el lote mínimo (dato para las advertencias)
  };

//--- decimales del paso de volumen (igual que LotsForRisk)
int VolumeDigits(const double step)
  {
   int d = 0;
   while(d < 8 && MathAbs(step * MathPow(10, d) - MathRound(step * MathPow(10, d))) > 1e-9)
      d++;
   return(d);
  }

//+------------------------------------------------------------------+
//| §13.3: el lote fijo debe ser un volumen válido del símbolo. No se  |
//| redondea ni se limita en silencio: si no lo es, el EA no arranca.  |
//+------------------------------------------------------------------+
bool ValidFixedLot(const double lot, const double step, const double minLot, const double maxLot)
  {
   if(lot <= 0.0 || step <= 0.0 || lot < minLot - 1e-9 || lot > maxLot + 1e-9)
      return(false);
   const double k = lot / step;
   return(MathAbs(k - MathRound(k)) < 1e-6);
  }

bool ValidMaxRiskPercent(const double pct)
  {
   return(pct > 0.0 && pct <= RISK_MAX_RISK_CEILING + 1e-12);
  }

bool ValidRiskPercent(const double pct)
  {
   return(pct > 0.0 && pct <= 100.0);
  }

//+------------------------------------------------------------------+
//| v0.11.1: texto de un lote que no se abre (diario del tester).     |
//| Solo informa: el riesgo nunca se aumenta.                          |
//+------------------------------------------------------------------+
string BlockedLotText(const ENUM_EXEC_STATUS s, const double lot, const double riskMoney, const double balance, const double limitPct,
                      const string ccy)
  {
   const double pct = (balance > 0.0) ? riskMoney / balance * 100.0 : 0.0;
   return(StringFormat("%s: %s %.2f arriesga %.2f %s = %.2f%% del balance %.2f > %s %.2f%% -> SIN ENTRADA (el riesgo no se aumenta)",
                       ExecStatusToString(s), s == EXEC_LOT_BELOW_MIN ? "el lote mínimo" : "el lote fijo", lot, riskMoney, ccy, pct,
                       balance, s == EXEC_LOT_BELOW_MIN ? "InpRiskPercent" : "InpMaxRiskPercent", limitPct));
  }

//+------------------------------------------------------------------+
//| Tamaño de la posición                                             |
//+------------------------------------------------------------------+
bool SizePosition(const SizingInput &in, SizingResult &r)
  {
   ZeroMemory(r);
   r.status = EXEC_OPENED;
   if(in.lossPerLot > 0.0)
      r.minLotRiskMoney = in.minLot * in.lossPerLot;
   if(in.mode == LOT_FIXED)
     {
      r.riskMoney = in.balance * in.maxRiskPercent / 100.0;
      r.lots      = NormalizeDouble(in.fixedLot, VolumeDigits(in.step));
      if(in.lossPerLot > 0.0)
         r.riskRealMoney = r.lots * in.lossPerLot;
      if(in.balance > 0.0)
         r.riskRealPct = r.riskRealMoney / in.balance * 100.0;
      //--- riesgo no medible o por encima del tope: sin entrada (exactamente en el tope sí opera)
      if(in.lossPerLot <= 0.0 || in.balance <= 0.0 || r.riskRealMoney > r.riskMoney + 1e-9)
         r.status = EXEC_RISK_ABOVE_MAX;
      return(r.status == EXEC_OPENED);
     }
   //--- LOT_RISK_PERCENT: la misma expresión y la misma función que v0.10.0
   r.riskMoney = in.balance * in.riskPercent / 100.0;
   r.lots      = LotsForRisk(r.riskMoney, in.lossPerLot, in.step, in.minLot, in.maxLot, r.capped);
   if(r.lots <= 0.0)
     {
      r.status = EXEC_LOT_BELOW_MIN;
      return(false);
     }
   r.riskRealMoney = r.lots * in.lossPerLot;
   if(in.balance > 0.0)
      r.riskRealPct = r.riskRealMoney / in.balance * 100.0;
   return(true);
  }

//+------------------------------------------------------------------+
//| Distancia de SL máxima (puntos) que cabe en 'budget' con 'lot'.   |
//| lossPerPointPerLot = pérdida de 1 lote por punto. 0 = ninguna.    |
//+------------------------------------------------------------------+
long MaxExecutableSlPoints(const double budget, const double lossPerPointPerLot, const double lot)
  {
   if(budget <= 0.0 || lossPerPointPerLot <= 0.0 || lot <= 0.0)
      return(0);
   return((long)MathFloor(budget / (lossPerPointPerLot * lot) + 1e-9));
  }

string LotModeToString(const ENUM_LOT_MODE m)
  {
   return(m == LOT_FIXED ? "FIXED" : "RISK_PERCENT");
  }

#endif // SMARTMONEYEA_RISKSIZING_MQH
//+------------------------------------------------------------------+
