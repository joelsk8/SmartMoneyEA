//+------------------------------------------------------------------+
//|                                           SweepTestFramework.mqh |
//|                                                     SmartMoneyEA |
//|  Infraestructura de tests de Sweep (Fase 4).                      |
//|  Especificación: docs/definitions.md §4 (S1-S5).                  |
//|                                                                  |
//|  Reutiliza la notación de velas de LiquidityTestFramework.mqh.    |
//|  Cada caso pasa por la cadena real: swings (§1, IsSwingHigh/Low)  |
//|  -> CLiquidityEngine (§3) -> CSweepEngine (§4), vela a vela y con |
//|  los eventos de Liquidity de cada cierre, igual que en producción.|
//|                                                                  |
//|  Resultado comparado como texto canónico (el mismo que produce    |
//|  Python/analysis/sweep_oracle.py --case):                         |
//|    Primeros cruces, cronológicos (buy-side antes que sell-side):  |
//|      "<paso> SWP <H|L> <unidad> lv<nivel> pen<penetración>"       |
//|      "<paso> CRS <H|L> <unidad> lv<nivel>"   (cruce sin Sweep)    |
//|    Unidades (todas las versiones, en orden de creación):          |
//|      "u<id> <H|L> <unidad> lv<nivel> from<paso> until<paso|->     |
//|       <open|swept<paso>|crossed<paso>>"                           |
//|    <unidad> = s<pasoDelSwing> (individual) o p<id>v<versión>.     |
//|    from/until = paso cuyo cierre la creó / la sustituyó.          |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_SWEEP_TEST_FRAMEWORK_MQH
#define SMARTMONEYEA_SWEEP_TEST_FRAMEWORK_MQH

#include "LiquidityTestFramework.mqh"
#include <SmartMoneyEA\SweepEngine.mqh>

struct STestAtr
  {
   int               index;      // nº de Sweep (cronológico, tras el filtro)
   bool              hasAtr;
   double            atr;
  };

//+------------------------------------------------------------------+
class CSwpCase : public CLiqCase
  {
public:
   string            expOut[];
   string            expUnits[];
   string            expWarm;           // banderas in_warmup de los Sweeps, p. ej. "1,0" ("" = no se comprueba)
   STestAtr          expSweepAtr[];

                     CSwpCase(const string caseName, const string caseRule, const int n, const double kk,
                              const int h, const int typeFilter)
      : CLiqCase(caseName, caseRule, n, kk, h, typeFilter), expWarm("") {}

   void              Out(const string line)  { const int n = ArraySize(expOut); ArrayResize(expOut, n + 1); expOut[n] = line; }
   void              Unit(const string line) { const int n = ArraySize(expUnits); ArrayResize(expUnits, n + 1); expUnits[n] = line; }
   void              Warm(const string flags) { expWarm = flags; }
   void              SweepAtr(const int index, const double atr)
     {
      const int n = ArraySize(expSweepAtr);
      ArrayResize(expSweepAtr, n + 1);
      expSweepAtr[n].index  = index;
      expSweepAtr[n].hasAtr = true;
      expSweepAtr[n].atr    = atr;
     }
   void              SweepNoAtr(const int index)
     {
      const int n = ArraySize(expSweepAtr);
      ArrayResize(expSweepAtr, n + 1);
      expSweepAtr[n].index  = index;
      expSweepAtr[n].hasAtr = false;
      expSweepAtr[n].atr    = 0.0;
     }
  };

//+------------------------------------------------------------------+
string STestUnitTag(const SweepUnit &u)
  {
   if(u.kind == SWEEP_UNIT_SWING)
      return(StringFormat("s%d", LTestStep(u.swingTime)));
   return(StringFormat("p%dv%d", u.poolId, u.version));
  }

//--- Paso cuyo cierre es 't' (cierre del paso k = LTEST_BASE_TIME + (k+1) * LTEST_BAR_SECS)
int STestCloseStep(const datetime t) { return(LTestStep(t) - 1); }

//--- Ejecuta la cadena §1 -> §3 -> §4 sobre las velas del caso
bool STestRun(CSwpCase *c, CLiquidityEngine &liq, CSweepEngine &sweep, string &why)
  {
   if(c.parseError != "")
     {
      why = "notación: " + c.parseError;
      return(false);
     }
   if(!liq.Init(PERIOD_M1, c.strength, c.k, c.horizon, LTEST_DIGITS, LTEST_POINT) ||
      !sweep.Init(PERIOD_M1, LTEST_DIGITS, LTEST_POINT, liq.WarmupBars()))
     {
      why = "Init falló";
      return(false);
     }
   const int n = c.BarCount();
   for(int step = 0; step < n; step++)
     {
      const datetime barTime   = LTEST_BASE_TIME + step * LTEST_BAR_SECS;
      const datetime closeTime = barTime + LTEST_BAR_SECS;

      //--- §1: la candidata confirmada en este cierre es la vela step - N
      SwingPoint batch[];
      int nb = 0;
      const int i = step - c.strength;
      if(i >= c.strength)
        {
         for(int pass = 0; pass < 2; pass++)
           {
            const bool isHigh = (pass == 0);
            const bool found  = isHigh ? CMarketStructure::IsSwingHigh(c.high, i, c.strength)
                                       : CMarketStructure::IsSwingLow(c.low, i, c.strength);
            if(!found)
               continue;
            ArrayResize(batch, nb + 1);
            batch[nb].type        = isHigh ? SWING_HIGH : SWING_LOW;
            batch[nb].timeframe   = PERIOD_M1;
            batch[nb].time        = LTEST_BASE_TIME + i * LTEST_BAR_SECS;
            batch[nb].price       = isHigh ? c.high[i] : c.low[i];
            batch[nb].strength    = c.strength;
            batch[nb].confirmedAt = closeTime;
            batch[nb].label       = STRUCTURE_NONE;
            nb++;
           }
        }
      const int r = liq.OnBarClose(barTime, closeTime, c.high[step], c.low[step], c.close[step], batch, nb);
      if(r < 0)
        {
         why = StringFormat("Liquidity rechazó el paso %d", step);
         return(false);
        }
      //--- Eventos de Liquidity de este cierre, en orden de emisión
      LiquidityEvent evs[];
      ArrayResize(evs, r);
      for(int e = 0; e < r; e++)
         liq.GetEvent(r - 1 - e, evs[e]);
      if(sweep.OnBarClose(barTime, closeTime, c.high[step], c.low[step], c.close[step], evs, r) < 0)
        {
         why = StringFormat("Sweep rechazó el paso %d", step);
         return(false);
        }
     }
   return(true);
  }

//--- Texto canónico de primeros cruces y de unidades (filtrado por lado)
void STestCanonical(CSwpCase *c, CSweepEngine &sweep, string &out[], string &units[])
  {
   ArrayResize(out, 0);
   ArrayResize(units, 0);
   const int nu = sweep.UnitCount();

   //--- Penetración de cada Sweep, por unidad
   double pen[];
   ArrayResize(pen, nu + 1);
   ArrayInitialize(pen, 0.0);
   for(int e = 0; e < sweep.EventCount(); e++)
     {
      SweepEvent ev;
      sweep.GetEvent(e, ev);
      if(ev.unitId >= 1 && ev.unitId <= nu)
         pen[ev.unitId] = ev.penetration;
     }

   //--- Primeros cruces ordenados por (paso, buy antes que sell, id)
   int order[];
   int no = 0;
   for(int id = 1; id <= nu; id++)
     {
      SweepUnit u;
      sweep.GetUnitById(id, u);
      if(!u.crossed || !LTestKeep(c.filter, u.side))
         continue;
      ArrayResize(order, no + 1);
      order[no++] = id;
     }
   for(int a = 1; a < no; a++)                                     // inserción (estable)
     {
      const int key = order[a];
      SweepUnit ku;
      sweep.GetUnitById(key, ku);
      int b = a - 1;
      while(b >= 0)
        {
         SweepUnit bu;
         sweep.GetUnitById(order[b], bu);
         const bool after = (bu.crossBarTime > ku.crossBarTime) ||
                            (bu.crossBarTime == ku.crossBarTime && bu.side == SWING_LOW && ku.side == SWING_HIGH);
         if(!after)
            break;
         order[b + 1] = order[b];
         b--;
        }
      order[b + 1] = key;
     }
   for(int k = 0; k < no; k++)
     {
      SweepUnit u;
      sweep.GetUnitById(order[k], u);
      const string head = StringFormat("%d %s %s %s lv%s", LTestStep(u.crossBarTime), u.swept ? "SWP" : "CRS",
                                       LTestType(u.side), STestUnitTag(u), DoubleToString(u.level, 2));
      const int m = ArraySize(out);
      ArrayResize(out, m + 1);
      out[m] = u.swept ? head + " pen" + DoubleToString(pen[u.id], 2) : head;
     }

   for(int id = 1; id <= nu; id++)
     {
      SweepUnit u;
      sweep.GetUnitById(id, u);
      if(!LTestKeep(c.filter, u.side))
         continue;
      const string until = (u.activeUntil == 0) ? "-" : IntegerToString(STestCloseStep(u.activeUntil));
      const string res   = !u.crossed ? "open" : (u.swept ? "swept" : "crossed") + IntegerToString(LTestStep(u.crossBarTime));
      const int m = ArraySize(units);
      ArrayResize(units, m + 1);
      units[m] = StringFormat("u%d %s %s lv%s from%d until%s %s", u.id, LTestType(u.side), STestUnitTag(u),
                              DoubleToString(u.level, 2), STestCloseStep(u.activeFrom), until, res);
     }
  }

//--- Invariantes que deben cumplirse en TODOS los casos
bool STestInvariants(CSwpCase *c, CSweepEngine &sweep, string &why)
  {
   if(sweep.Anomalies() != 0)
     {
      why = StringFormat("el motor registró %I64d anomalías", sweep.Anomalies());
      return(false);
     }
   const int ne = sweep.EventCount();
   for(int e = 0; e < ne; e++)
     {
      SweepEvent ev;
      sweep.GetEvent(e, ev);
      //--- Anti-lookahead: la unidad era conocible antes de que abriera la vela que la barre
      if(ev.unitActiveFrom > ev.barTime)
        {
         why = StringFormat("look-ahead: unidad #%d elegible desde el paso %d y barrida en el paso %d",
                            ev.unitId, STestCloseStep(ev.unitActiveFrom), LTestStep(ev.barTime));
         return(false);
        }
      if(ev.confirmedAt != ev.barTime + LTEST_BAR_SECS)
        {
         why = "confirmedAt distinto del cierre de la vela que barre";
         return(false);
        }
      //--- S4/S5: como mucho un Sweep por versión
      for(int f = e + 1; f < ne; f++)
        {
         SweepEvent other;
         sweep.GetEvent(f, other);
         if(other.unitId == ev.unitId)
           {
            why = StringFormat("la unidad #%d tiene dos Sweeps", ev.unitId);
            return(false);
           }
        }
      //--- El Sweep coincide con el estado de su unidad
      SweepUnit u;
      if(!sweep.GetUnitById(ev.unitId, u) || !u.crossed || !u.swept || u.crossBarTime != ev.barTime)
        {
         why = StringFormat("el Sweep de la unidad #%d no coincide con su estado", ev.unitId);
         return(false);
        }
     }
   return(true);
  }

//--- Comprueba un caso completo
bool STestCheckCase(CSwpCase *c, string &why)
  {
   CLiquidityEngine liq;
   CSweepEngine     sweep;
   if(!STestRun(c, liq, sweep, why))
      return(false);
   if(!STestInvariants(c, sweep, why))
      return(false);

   string out[], units[];
   STestCanonical(c, sweep, out, units);
   if(!LTestSameList(c.expOut, out, "cruce", why))
      return(false);
   if(ArraySize(c.expUnits) > 0 && !LTestSameList(c.expUnits, units, "unidad", why))
      return(false);

   //--- Sweeps filtrados, cronológicos (para banderas y ATR)
   SweepEvent evs[];
   int ns = 0;
   for(int e = sweep.EventCount() - 1; e >= 0; e--)
     {
      SweepEvent ev;
      sweep.GetEvent(e, ev);
      if(!LTestKeep(c.filter, ev.side))
         continue;
      ArrayResize(evs, ns + 1);
      evs[ns++] = ev;
     }

   //--- Orden de emisión: los Sweeps salen en el mismo orden que las líneas SWP esperadas
   int k = 0;
   for(int i = 0; i < ArraySize(c.expOut); i++)
     {
      if(StringFind(c.expOut[i], " SWP ") < 0)
         continue;
      SweepUnit u;
      const string got = (k < ns && sweep.GetUnitById(evs[k].unitId, u))
                         ? StringFormat("%d SWP %s %s ", LTestStep(evs[k].barTime), LTestType(u.side), STestUnitTag(u)) : "(nada)";
      if(StringFind(c.expOut[i], got) != 0)
        {
         why = StringFormat("orden de emisión: Sweep #%d esperado [%s], emitido [%s]", k, c.expOut[i], got);
         return(false);
        }
      k++;
     }

   if(c.expWarm != "")
     {
      string flags = "";
      for(int s = 0; s < ns; s++)
         flags += (s > 0 ? "," : "") + (evs[s].inWarmup ? "1" : "0");
      if(flags != c.expWarm)
        {
         why = StringFormat("banderas de calentamiento: esperado [%s], obtenido [%s]", c.expWarm, flags);
         return(false);
        }
     }

   for(int a = 0; a < ArraySize(c.expSweepAtr); a++)
     {
      const int idx = c.expSweepAtr[a].index;
      if(idx < 0 || idx >= ns)
        {
         why = StringFormat("ATR: no existe el Sweep #%d", idx);
         return(false);
        }
      if(evs[idx].hasAtr != c.expSweepAtr[a].hasAtr ||
         (evs[idx].hasAtr && MathAbs(evs[idx].atr - c.expSweepAtr[a].atr) > 1e-9))
        {
         why = StringFormat("ATR del Sweep #%d: esperado %s, obtenido hasAtr=%s atr=%.12f", idx,
                            c.expSweepAtr[a].hasAtr ? StringFormat("%.12f", c.expSweepAtr[a].atr) : "sin ATR",
                            evs[idx].hasAtr ? "sí" : "no", evs[idx].atr);
         return(false);
        }
     }

   if(c.expWarmup != LTEST_NO_CHECK)
     {
      const int got = (sweep.WarmupBarTime() == 0) ? -1 : LTestStep(sweep.WarmupBarTime());
      if(got != c.expWarmup)
        {
         why = StringFormat("fin de calentamiento: esperado paso %d, obtenido %d", c.expWarmup, got);
         return(false);
        }
     }
   return(true);
  }

#endif // SMARTMONEYEA_SWEEP_TEST_FRAMEWORK_MQH
//+------------------------------------------------------------------+
