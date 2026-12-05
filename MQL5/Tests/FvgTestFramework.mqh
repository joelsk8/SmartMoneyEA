//+------------------------------------------------------------------+
//|                                             FvgTestFramework.mqh |
//|                                                     SmartMoneyEA |
//|  Infraestructura de tests del FVG (Fase 7, §7).                   |
//|                                                                  |
//|  Un caso es una serie de velas OHLC (las primeras 'primeCount'    |
//|  son de cebado) con CHOCH sintéticos por vela, como en los tests  |
//|  del Displacement. Se pasa por el motor REAL de Displacement y    |
//|  por el motor de FVG, en el mismo orden que el EA, y se compara   |
//|  con los esperados y con una referencia de fuerza bruta (la §6    |
//|  con RefDisplacements; los FVG recorriendo índices, sin estado).  |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_FVG_TEST_FRAMEWORK_MQH
#define SMARTMONEYEA_FVG_TEST_FRAMEWORK_MQH

#include "DisplacementTestFramework.mqh"
#include <SmartMoneyEA\FvgEngine.mqh>

struct TestFvg
  {
   int               bar3;
   int               direction;
   long              top;               // puntos
   long              bottom;
   long              size;
   bool              atrValid;
   long              trSum;
   bool              disp;
   int               chochBar;          // -1 si no hay
   int               ordinal;
   int               barsSince;
   bool              inWarmup;
  };

string TestFvgToStr(const TestFvg &f)
  {
   return(StringFormat("vela3=%d dir=%+d zona=%I64d-%I64d tam=%I64d atr=%d sumTR=%I64d disp=%d choch=%d ord=%d desde=%d warm=%d",
                       f.bar3, f.direction, f.bottom, f.top, f.size, f.atrValid ? 1 : 0, f.trSum, f.disp ? 1 : 0,
                       f.chochBar, f.ordinal, f.barsSince, f.inWarmup ? 1 : 0));
  }

bool TestFvgEq(const TestFvg &a, const TestFvg &b)
  {
   return(a.bar3 == b.bar3 && a.direction == b.direction && a.top == b.top && a.bottom == b.bottom &&
          a.size == b.size && a.atrValid == b.atrValid && a.trSum == b.trSum && a.disp == b.disp &&
          a.chochBar == b.chochBar && a.ordinal == b.ordinal && a.barsSince == b.barsSince && a.inWarmup == b.inWarmup);
  }

//+------------------------------------------------------------------+
class CFvgCase : public CDispCase
  {
public:
   int               primeCount;
   TestFvg           fexp[];

                     CFvgCase(const string n, const string r) : CDispCase(n, r), primeCount(0) {}

   void              Fvg(const int bar3, const int dir, const long bottom, const long top, const long trSum,
                         const bool disp = false, const int chochBar = -1, const int ordinal = 0, const int barsSince = -1,
                         const bool atrValid = true)
     {
      const int n = ArraySize(fexp);
      ArrayResize(fexp, n + 1);
      fexp[n].bar3      = bar3;
      fexp[n].direction = dir;
      fexp[n].top       = top;
      fexp[n].bottom    = bottom;
      fexp[n].size      = top - bottom;
      fexp[n].atrValid  = atrValid;
      fexp[n].trSum     = trSum;
      fexp[n].disp      = disp;
      fexp[n].chochBar  = chochBar;
      fexp[n].ordinal   = ordinal;
      fexp[n].barsSince = barsSince;
      fexp[n].inWarmup  = (warmupBar < 0 || bar3 < warmupBar);
     }
  };

//+------------------------------------------------------------------+
//| Ejecuta un caso: Displacement real -> FVG, como el EA             |
//+------------------------------------------------------------------+
bool RunFvgCase(CFvgCase *tc, TestFvg &got[], FvgEvent &events[], long &anomalies, const int upto = -1)
  {
   CDisplacementEngine de;
   CFvgEngine fe;
   if(!de.Init(tc.timeframe, tc.k, DISP_TEST_DIGITS, DISP_TEST_POINT) ||
      !fe.Init(tc.timeframe, DISP_TEST_DIGITS, DISP_TEST_POINT))
      return(false);
   const int secs  = PeriodSeconds(tc.timeframe);
   const int nbars = (upto < 0) ? ArraySize(tc.bars) : MathMin(upto, ArraySize(tc.bars));
   ChochEvent none[];
   for(int i = 0; i < nbars; i++)
     {
      const datetime t = DISP_TEST_BASE_TIME + (datetime)i * secs;
      const TestBar b = tc.bars[i];
      if(i < tc.primeCount)
        {
         if(de.OnBarClose(t, t + secs, b.open, b.high, b.low, b.close, none, 0, 0) < 0 ||
            !fe.OnPrimeBar(t, t + secs, b.open, b.high, b.low, b.close))
            return(false);
         continue;
        }
      ChochEvent ch[];
      const int n = TestChochsOf(b.chochs, tc.timeframe, t, secs, ch);
      const datetime warm = (tc.warmupBar >= 0 && i >= tc.warmupBar)
                            ? DISP_TEST_BASE_TIME + (datetime)(tc.warmupBar + 1) * secs : 0;
      const int r = de.OnBarClose(t, t + secs, b.open, b.high, b.low, b.close, ch, n, warm);
      if(r < 0)
         return(false);
      DisplacementEvent d;
      const bool has = (r > 0) && de.GetEvent(0, d);
      if(fe.OnBarClose(t, t + secs, b.open, b.high, b.low, b.close, has, d, warm) < 0)
         return(false);
     }
   const int ne = fe.EventCount();
   ArrayResize(events, ne);
   ArrayResize(got, ne);
   for(int i = 0; i < ne; i++)
     {
      fe.GetEvent(ne - 1 - i, events[i]);
      got[i].bar3      = (int)events[i].barIndex;
      got[i].direction = events[i].direction;
      got[i].top       = events[i].topPoints;
      got[i].bottom    = events[i].bottomPoints;
      got[i].size      = events[i].sizePoints;
      got[i].atrValid  = events[i].atrValid;
      got[i].trSum     = events[i].trSumPoints;
      got[i].disp      = events[i].displacement;
      got[i].chochBar  = events[i].chochLinked ? (int)((events[i].chochBarTime - DISP_TEST_BASE_TIME) / secs) : -1;
      got[i].ordinal   = events[i].ordinal;
      got[i].barsSince = events[i].barsSinceChoch;
      got[i].inWarmup  = events[i].inWarmup;
     }
   anomalies = fe.Anomalies() + de.Anomalies();
   return(fe.TotalEvents() == ne);
  }

//+------------------------------------------------------------------+
//| Referencia de fuerza bruta                                       |
//+------------------------------------------------------------------+
void RefFvgs(CFvgCase *tc, TestFvg &out[])
  {
   ArrayResize(out, 0);
   TestDisp disp[];
   RefDisplacements(tc, disp);           // (sin CHOCH en las velas de cebado, como el feed)
   const int nb = ArraySize(tc.bars);
   for(int i = tc.primeCount + 2; i < nb; i++)
     {
      const long h1 = RefPts(tc.bars[i - 2].high), l1 = RefPts(tc.bars[i - 2].low);
      const long h3 = RefPts(tc.bars[i].high),     l3 = RefPts(tc.bars[i].low);
      int dir = 0;
      long top = 0, bottom = 0;
      if(l3 > h1)      { dir = +1; top = l3; bottom = h1; }
      else if(h3 < l1) { dir = -1; top = l1; bottom = h3; }
      if(dir == 0)
         continue;
      const int j = i - 1;
      const bool valid = (j >= 15);
      long sum = 0;
      for(int q = j - 14; valid && q <= j - 1; q++)
        {
         const long h = RefPts(tc.bars[q].high), l = RefPts(tc.bars[q].low), pc = RefPts(tc.bars[q - 1].close);
         sum += MathMax(h - l, MathMax(MathAbs(h - pc), MathAbs(l - pc)));
        }
      int di = -1;
      for(int q = 0; q < ArraySize(disp); q++)
         if(disp[q].bar == j)
            di = q;
      const bool has = (di >= 0 && disp[di].direction == dir);
      const bool lk  = has && disp[di].linked;
      const int n = ArraySize(out);
      ArrayResize(out, n + 1);
      out[n].bar3      = i;
      out[n].direction = dir;
      out[n].top       = top;
      out[n].bottom    = bottom;
      out[n].size      = top - bottom;
      out[n].atrValid  = valid;
      out[n].trSum     = sum;
      out[n].disp      = has;
      out[n].chochBar  = lk ? disp[di].chochBar : -1;
      out[n].ordinal   = lk ? disp[di].ordinal : 0;
      out[n].barsSince = lk ? disp[di].barsSince : -1;
      out[n].inWarmup  = (tc.warmupBar < 0 || i < tc.warmupBar);
     }
  }

//+------------------------------------------------------------------+
//| Invariantes de la §7 sobre una ejecución                         |
//+------------------------------------------------------------------+
bool CheckFvgInvariants(CFvgCase *tc, const TestFvg &got[], const FvgEvent &ev[], const long anomalies, string &why)
  {
   if(anomalies != 0)
     {
      why = StringFormat("%I64d anomalías", anomalies);
      return(false);
     }
   const int secs = PeriodSeconds(tc.timeframe);
   TestFvg ref[];
   RefFvgs(tc, ref);
   if(ArraySize(ref) != ArraySize(got))
     {
      why = StringFormat("referencia de fuerza bruta: %d, motor: %d", ArraySize(ref), ArraySize(got));
      return(false);
     }
   for(int i = 0; i < ArraySize(got); i++)
     {
      if(!TestFvgEq(ref[i], got[i]))
        {
         why = StringFormat("#%d referencia [%s] motor [%s]", i, TestFvgToStr(ref[i]), TestFvgToStr(got[i]));
         return(false);
        }
      const FvgEvent e = ev[i];
      if(e.timeframe != tc.timeframe || e.confirmedAt != e.bar3Time + secs || e.bar2Time != e.bar3Time - secs ||
         e.bar1Time != e.bar2Time - secs || (e.chochLinked && (e.chochBarTime > e.bar2Time || !e.displacement)))
        {
         why = StringFormat("#%d: timeframe, velas, confirmedAt o CHOCH posterior (look-ahead)", i);
         return(false);
        }
      if(i > 0 && e.bar3Time <= ev[i - 1].bar3Time)
        {
         why = StringFormat("#%d: orden o duplicado", i);
         return(false);
        }
      if(e.sizePoints < 1 || e.sizePoints != e.topPoints - e.bottomPoints ||
         MathAbs(e.top - e.topPoints * DISP_TEST_POINT) > 1e-9 || MathAbs(e.bottom - e.bottomPoints * DISP_TEST_POINT) > 1e-9 ||
         MathAbs(e.midpoint - (e.top + e.bottom) / 2.0) > 1e-9 ||
         MathAbs(e.atr - e.trSumPoints * DISP_TEST_POINT / 14.0) > 1e-9 ||
         MathAbs(e.sizeAtr - (e.trSumPoints > 0 ? e.sizePoints * 14.0 / e.trSumPoints : 0.0)) > 1e-9)
        {
         why = StringFormat("#%d: zona, tamaño, punto medio o ATR incoherentes", i);
         return(false);
        }
     }
   return(true);
  }

#endif // SMARTMONEYEA_FVG_TEST_FRAMEWORK_MQH
//+------------------------------------------------------------------+
