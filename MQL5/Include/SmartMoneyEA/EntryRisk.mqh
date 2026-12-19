//+------------------------------------------------------------------+
//|                                                    EntryRisk.mqh |
//|                                               SmartMoneyEA v0.11.0|
//|                                                                  |
//|  Cálculo PURO de SL, TP y lote (definitions.md §12 y §13). Todo   |
//|  en puntos enteros; sin acceso al mercado ni a la cuenta.          |
//|  Convención: las velas son Bid. Una compra abre en Ask y cierra en |
//|  Bid; una venta abre en Bid y cierra en Ask.                       |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_ENTRYRISK_MQH
#define SMARTMONEYEA_ENTRYRISK_MQH

#include "Types.mqh"

enum ENUM_EXEC_STATUS
  {
   EXEC_OPENED = 0,          // orden ejecutada
   EXEC_SIGNAL_ONLY,         // plan válido con InpEnableTrading = false
   EXEC_NOT_TRIGGERED,       // el motor rechazó el disparo (calentamiento o HTF)
   EXEC_HISTORICAL,          // señal anterior al arranque del EA (§14.2)
   EXEC_STALE,               // procesada más de InpSignalMaxDelaySec después de su instante
   EXEC_POSITION_OPEN,       // ya hay una posición del EA en el símbolo
   EXEC_PRICE_BEYOND_SL,
   EXEC_SL_TOO_CLOSE,
   EXEC_SL_TOO_FAR,
   EXEC_TP_TOO_CLOSE,
   EXEC_NO_LIQUIDITY,
   EXEC_LIQ_TOO_CLOSE,
   EXEC_LOT_BELOW_MIN,
   EXEC_NO_MARGIN,
   EXEC_ORDER_FAILED,
   EXEC_RISK_ABOVE_MAX,      // v0.11.0 (§13.3): lote fijo con riesgo real por encima de InpMaxRiskPercent
   EXEC_PAUSED,              // v0.11.0 (§14.6): plan válido con el trading en pausa desde el panel
   EXEC_PENDING              // interno: reintento de orden en curso
  };

struct EntryQuote
  {
   long              bidPoints;
   long              askPoints;
   long              stopsLevelPoints;   // SYMBOL_TRADE_STOPS_LEVEL (0 = sin mínimo del bróker)
  };

struct EntryParams
  {
   int               direction;          // +1 BUY / -1 SELL
   long              extremePoints;      // extremo del Sweep de referencia
   long              bufferPoints;       // §12.1
   long              maxSlPoints;        // 0 = sin máximo
   ENUM_TP_MODE      tpMode;
   double            rr;                 // R del TP fijo
   double            liqMinRR;           // R mínimo del TP por liquidez
  };

struct LiqLevel
  {
   long              levelPoints;
   int               tfRank;             // H1 = 1, M30 = 2, M15 = 3
   ENUM_TIMEFRAMES   timeframe;
   int               unitId;
  };

struct EntryPlan
  {
   ENUM_EXEC_STATUS  status;             // EXEC_OPENED = plan válido
   long              spreadPoints;
   long              entryPoints;
   long              slPoints;
   long              tpPoints;
   long              slDistPoints;
   long              tpDistPoints;
   int               liqIndex;           // nivel elegido (TP por liquidez), -1 si no
  };

//+------------------------------------------------------------------+
//| Siguiente liquidez contraria más allá del precio (§12.3)          |
//| BUY: nivel buy-side > Ask, el más bajo. SELL: nivel sell-side con |
//| nivel + spread < Bid, el más alto. Empate: timeframe mayor, id.   |
//+------------------------------------------------------------------+
int SelectNextLiquidity(const int direction, const long bidPoints, const long askPoints, const LiqLevel &levels[])
  {
   const long spread = askPoints - bidPoints;
   int best = -1;
   for(int i = 0; i < ArraySize(levels); i++)
     {
      const long v = levels[i].levelPoints;
      if(direction > 0 ? (v <= askPoints) : (v + spread >= bidPoints))
         continue;
      if(best < 0)
        {
         best = i;
         continue;
        }
      const long b = levels[best].levelPoints;
      const bool nearer = (direction > 0) ? (v < b) : (v > b);
      const bool tie = (v == b) && (levels[i].tfRank < levels[best].tfRank ||
                                    (levels[i].tfRank == levels[best].tfRank && levels[i].unitId < levels[best].unitId));
      if(nearer || tie)
         best = i;
     }
   return(best);
  }

//+------------------------------------------------------------------+
//| SL y TP (§12)                                                     |
//+------------------------------------------------------------------+
bool PlanEntry(const EntryParams &p, const EntryQuote &q, const LiqLevel &levels[], EntryPlan &plan)
  {
   ZeroMemory(plan);
   plan.liqIndex     = -1;
   plan.spreadPoints = q.askPoints - q.bidPoints;
   const long stops  = MathMax(0, q.stopsLevelPoints);
   if(p.direction > 0)
     {
      plan.entryPoints = q.askPoints;
      plan.slPoints    = p.extremePoints - p.bufferPoints;
      if(q.bidPoints <= plan.slPoints)
         plan.status = EXEC_PRICE_BEYOND_SL;
      else if(q.bidPoints - plan.slPoints < stops)
         plan.status = EXEC_SL_TOO_CLOSE;
      plan.slDistPoints = plan.entryPoints - plan.slPoints;
     }
   else
     {
      plan.entryPoints = q.bidPoints;
      plan.slPoints    = p.extremePoints + plan.spreadPoints + p.bufferPoints;
      if(q.askPoints >= plan.slPoints)
         plan.status = EXEC_PRICE_BEYOND_SL;
      else if(plan.slPoints - q.askPoints < stops)
         plan.status = EXEC_SL_TOO_CLOSE;
      plan.slDistPoints = plan.slPoints - plan.entryPoints;
     }
   if(plan.status != EXEC_OPENED)
      return(false);
   if(p.maxSlPoints > 0 && plan.slDistPoints > p.maxSlPoints)
     {
      plan.status = EXEC_SL_TOO_FAR;
      return(false);
     }

   if(p.tpMode == TP_FIXED_RR)
     {
      plan.tpDistPoints = (long)MathFloor(p.rr * (double)plan.slDistPoints + 0.5);
      plan.tpPoints     = plan.entryPoints + p.direction * plan.tpDistPoints;
     }
   else
     {
      const int k = SelectNextLiquidity(p.direction, q.bidPoints, q.askPoints, levels);
      if(k < 0)
        {
         plan.status = EXEC_NO_LIQUIDITY;
         return(false);
        }
      plan.liqIndex     = k;
      plan.tpPoints     = (p.direction > 0) ? levels[k].levelPoints : levels[k].levelPoints + plan.spreadPoints;
      plan.tpDistPoints = p.direction * (plan.tpPoints - plan.entryPoints);
      if((double)plan.tpDistPoints < p.liqMinRR * (double)plan.slDistPoints - 1e-9)
        {
         plan.status = EXEC_LIQ_TOO_CLOSE;
         return(false);
        }
     }
   const long tpGap = (p.direction > 0) ? plan.tpPoints - q.bidPoints : q.askPoints - plan.tpPoints;
   if(plan.tpDistPoints <= 0 || tpGap < MathMax(stops, 1))
     {
      plan.status = EXEC_TP_TOO_CLOSE;
      return(false);
     }
   return(true);
  }

//+------------------------------------------------------------------+
//| Lote (§13.1): riesgo / pérdida por lote, hacia abajo al paso.     |
//| Devuelve 0 si queda por debajo del mínimo. capped = se limitó al  |
//| máximo.                                                           |
//+------------------------------------------------------------------+
double LotsForRisk(const double riskMoney, const double lossPerLot, const double step, const double minLot,
                   const double maxLot, bool &capped)
  {
   capped = false;
   if(riskMoney <= 0.0 || lossPerLot <= 0.0 || step <= 0.0)
      return(0.0);
   const double steps = MathFloor(riskMoney / lossPerLot / step + 1e-9);
   double lots = steps * step;
   if(lots < minLot - 1e-12)
      return(0.0);
   if(lots > maxLot + 1e-12)
     {
      lots   = MathFloor(maxLot / step + 1e-9) * step;
      capped = true;
     }
   int d = 0;
   while(d < 8 && MathAbs(step * MathPow(10, d) - MathRound(step * MathPow(10, d))) > 1e-9)
      d++;
   return(NormalizeDouble(lots, d));
  }

//+------------------------------------------------------------------+
//| Operación virtual (v0.10.0, solo Research): sigue un plan de       |
//| §12 hasta su SL o TP con los mismos precios que una posición real  |
//| (BUY sale a Bid, SELL a Ask). No envía órdenes ni cambia nada.     |
//| En el tick que la cierra cuenta el precio de salida (el nivel), no |
//| el del tick, igual que la posición real.                           |
//+------------------------------------------------------------------+
enum ENUM_VIRTUAL_EXIT
  {
   VEXIT_NONE = 0,
   VEXIT_SL,
   VEXIT_TP,
   VEXIT_END                 // abierta al terminar los datos (censurada)
  };

struct VirtualTrade
  {
   int               direction;
   long              entryPoints;
   long              slPoints;
   long              tpPoints;
   long              slDistPoints;
   datetime          openTime;
   bool              open;
   datetime          exitTime;
   long              exitPoints;
   ENUM_VIRTUAL_EXIT exitReason;
   long              mfePoints;
   long              maePoints;
   datetime          mfeTime;
   datetime          maeTime;
  };

void VirtualOpen(VirtualTrade &v, const EntryPlan &plan, const int direction, const datetime t)
  {
   ZeroMemory(v);
   v.direction    = direction;
   v.entryPoints  = plan.entryPoints;
   v.slPoints     = plan.slPoints;
   v.tpPoints     = plan.tpPoints;
   v.slDistPoints = plan.slDistPoints;
   v.openTime     = t;
   v.open         = true;
   v.exitReason   = VEXIT_NONE;
   v.mfeTime      = t;
   v.maeTime      = t;
  }

void VirtualExcursion(VirtualTrade &v, const long fav, const datetime t)
  {
   if(fav > v.mfePoints)
     {
      v.mfePoints = fav;
      v.mfeTime   = t;
     }
   if(-fav > v.maePoints)
     {
      v.maePoints = -fav;
      v.maeTime   = t;
     }
  }

//--- Devuelve true si este tick la cierra
bool VirtualUpdate(VirtualTrade &v, const long bidPoints, const long askPoints, const datetime t)
  {
   if(!v.open)
      return(false);
   const long px = (v.direction > 0) ? bidPoints : askPoints;
   ENUM_VIRTUAL_EXIT r = VEXIT_NONE;
   if(v.direction > 0)
      r = (px <= v.slPoints) ? VEXIT_SL : ((px >= v.tpPoints) ? VEXIT_TP : VEXIT_NONE);
   else
      r = (px >= v.slPoints) ? VEXIT_SL : ((px <= v.tpPoints) ? VEXIT_TP : VEXIT_NONE);
   if(r == VEXIT_NONE)
     {
      VirtualExcursion(v, v.direction * (px - v.entryPoints), t);
      return(false);
     }
   v.exitPoints = (r == VEXIT_SL) ? v.slPoints : v.tpPoints;
   VirtualExcursion(v, v.direction * (v.exitPoints - v.entryPoints), t);
   v.exitReason = r;
   v.exitTime   = t;
   v.open       = false;
   return(true);
  }

void VirtualClose(VirtualTrade &v, const long bidPoints, const long askPoints, const datetime t)
  {
   if(!v.open)
      return;
   v.exitPoints = (v.direction > 0) ? bidPoints : askPoints;
   VirtualExcursion(v, v.direction * (v.exitPoints - v.entryPoints), t);
   v.exitReason = VEXIT_END;
   v.exitTime   = t;
   v.open       = false;
  }

double VirtualR(const VirtualTrade &v)
  {
   return(v.slDistPoints > 0 ? (double)(v.direction * (v.exitPoints - v.entryPoints)) / v.slDistPoints : 0.0);
  }

string VirtualExitToString(const ENUM_VIRTUAL_EXIT e)
  {
   switch(e)
     {
      case VEXIT_NONE: return("NONE");
      case VEXIT_SL:   return("SL");
      case VEXIT_TP:   return("TP");
      case VEXIT_END:  return("END");
     }
   return("?");
  }

string ExecStatusToString(const ENUM_EXEC_STATUS s)
  {
   switch(s)
     {
      case EXEC_OPENED:          return("OPENED");
      case EXEC_SIGNAL_ONLY:     return("SIGNAL_ONLY");
      case EXEC_NOT_TRIGGERED:   return("NOT_TRIGGERED");
      case EXEC_HISTORICAL:      return("HISTORICAL");
      case EXEC_STALE:           return("STALE");
      case EXEC_POSITION_OPEN:   return("POSITION_OPEN");
      case EXEC_PRICE_BEYOND_SL: return("PRICE_BEYOND_SL");
      case EXEC_SL_TOO_CLOSE:    return("SL_TOO_CLOSE");
      case EXEC_SL_TOO_FAR:      return("SL_TOO_FAR");
      case EXEC_TP_TOO_CLOSE:    return("TP_TOO_CLOSE");
      case EXEC_NO_LIQUIDITY:    return("NO_LIQUIDITY");
      case EXEC_LIQ_TOO_CLOSE:   return("LIQ_TOO_CLOSE");
      case EXEC_LOT_BELOW_MIN:   return("LOT_BELOW_MIN");
      case EXEC_NO_MARGIN:       return("NO_MARGIN");
      case EXEC_ORDER_FAILED:    return("ORDER_FAILED");
      case EXEC_RISK_ABOVE_MAX:  return("RISK_ABOVE_MAX");
      case EXEC_PAUSED:          return("PAUSED");
      case EXEC_PENDING:         return("PENDING");
     }
   return("?");
  }

#endif // SMARTMONEYEA_ENTRYRISK_MQH
//+------------------------------------------------------------------+
