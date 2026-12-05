//+------------------------------------------------------------------+
//|                                    DisplacementTestFramework.mqh |
//|                                                     SmartMoneyEA |
//|  Infraestructura de tests del Displacement (Fase 6, §6).          |
//|                                                                  |
//|  Un caso es una serie de velas OHLC del timeframe; en cada vela   |
//|  se pueden marcar los CHOCH emitidos en su cierre ("U", "D" o     |
//|  "UD" = dos CHOCH en ese orden). Se pasa por el motor real y se   |
//|  compara con los esperados y con una referencia de fuerza bruta   |
//|  (formulación distinta: ATR recalculado desde cero en cada vela y |
//|  CHOCH vigente buscado hacia atrás).                              |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_DISPLACEMENT_TEST_FRAMEWORK_MQH
#define SMARTMONEYEA_DISPLACEMENT_TEST_FRAMEWORK_MQH

#include <SmartMoneyEA\DisplacementEngine.mqh>

#define DISP_TEST_BASE_TIME D'2026.01.05 00:00'
#define DISP_TEST_DIGITS    2
#define DISP_TEST_POINT     0.01

struct TestBar
  {
   double            open, high, low, close;
   string            chochs;            // "", "U", "D", "UD", "DU"
  };

struct TestDisp
  {
   int               bar;               // índice de vela
   int               direction;
   bool              linked;
   int               chochBar;          // -1 si no hay
   int               chochDirection;
   int               ordinal;
   int               barsSince;
   bool              inWarmup;
   long              bodyPoints;
   long              trSumPoints;
  };

string TestDispToStr(const TestDisp &d)
  {
   return(StringFormat("vela=%d dir=%+d ligado=%d choch=%d(%+d) ord=%d desde=%d warm=%d cuerpo=%I64d sumTR=%I64d",
                       d.bar, d.direction, d.linked ? 1 : 0, d.chochBar, d.chochDirection, d.ordinal, d.barsSince,
                       d.inWarmup ? 1 : 0, d.bodyPoints, d.trSumPoints));
  }

bool TestDispEq(const TestDisp &a, const TestDisp &b, const bool checkPoints)
  {
   return(a.bar == b.bar && a.direction == b.direction && a.linked == b.linked && a.chochBar == b.chochBar &&
          a.chochDirection == b.chochDirection && a.ordinal == b.ordinal && a.barsSince == b.barsSince &&
          a.inWarmup == b.inWarmup &&
          (!checkPoints || (a.bodyPoints == b.bodyPoints && a.trSumPoints == b.trSumPoints)));
  }

//+------------------------------------------------------------------+
class CDispCase
  {
public:
   string            name;
   string            rule;
   ENUM_TIMEFRAMES   timeframe;
   double            k;
   int               warmupBar;         // vela cuyo cierre termina el calentamiento de la §2.5 (-1 = nunca)
   TestBar           bars[];
   TestDisp          expected[];
   bool              checkPoints;       // comparar también cuerpo y suma de TR

                     CDispCase(const string n, const string r)
      : name(n), rule(r), timeframe(PERIOD_M1), k(1.0), warmupBar(0), checkPoints(false) {}

   void              Bar(const double o, const double h, const double l, const double c, const string chochs = "")
     {
      const int n = ArraySize(bars);
      ArrayResize(bars, n + 1);
      bars[n].open = o; bars[n].high = h; bars[n].low = l; bars[n].close = c; bars[n].chochs = chochs;
     }
   void              Repeat(const int count, const double o, const double h, const double l, const double c)
     { for(int i = 0; i < count; i++) Bar(o, h, l, c); }
   //--- 15 velas de TR = 10,00 (la primera sin TR): la vela 15 tiene 14 TR anteriores de 1 000 puntos
   void              Base(void) { Repeat(15, 2000.0, 2005.0, 1995.0, 2000.0); }

   void              Expect(const int bar, const int dir, const int chochBar = -1, const int ordinal = 0,
                            const int barsSince = -1, const long body = 0, const long trSum = 0)
     {
      const int n = ArraySize(expected);
      ArrayResize(expected, n + 1);
      expected[n].bar            = bar;
      expected[n].direction      = dir;
      expected[n].linked         = (chochBar >= 0);
      expected[n].chochBar       = chochBar;
      expected[n].chochDirection = (chochBar >= 0) ? dir : 0;
      expected[n].ordinal        = ordinal;
      expected[n].barsSince      = barsSince;
      expected[n].inWarmup       = (warmupBar < 0 || bar < warmupBar);
      expected[n].bodyPoints     = body;
      expected[n].trSumPoints    = trSum;
     }
  };

//+------------------------------------------------------------------+
//| CHOCH sintéticos de una vela                                     |
//+------------------------------------------------------------------+
int TestChochsOf(const string spec, const ENUM_TIMEFRAMES tf, const datetime barTime, const int secs, ChochEvent &out[])
  {
   const int n = StringLen(spec);
   ArrayResize(out, n);
   for(int i = 0; i < n; i++)
     {
      out[i].timeframe        = tf;
      out[i].direction        = (StringGetCharacter(spec, i) == 'U') ? +1 : -1;
      out[i].barTime          = barTime;
      out[i].confirmedAt      = barTime + secs;
      out[i].level            = 2000.0;
      out[i].brokenSwingTime  = barTime - secs;
      out[i].brokenSwingLabel = STRUCTURE_NONE;
      out[i].inWarmup         = false;
     }
   return(n);
  }

//+------------------------------------------------------------------+
//| Ejecuta un caso por el motor real. Devuelve también los eventos  |
//| completos para comprobar invariantes.                            |
//+------------------------------------------------------------------+
bool RunDispCase(CDispCase *tc, TestDisp &got[], DisplacementEvent &events[], long &anomalies, const int upto = -1)
  {
   CDisplacementEngine e;
   if(!e.Init(tc.timeframe, tc.k, DISP_TEST_DIGITS, DISP_TEST_POINT))
      return(false);
   const int secs  = PeriodSeconds(tc.timeframe);
   const int nbars = (upto < 0) ? ArraySize(tc.bars) : MathMin(upto, ArraySize(tc.bars));
   for(int i = 0; i < nbars; i++)
     {
      const datetime t = DISP_TEST_BASE_TIME + (datetime)i * secs;
      ChochEvent ch[];
      const int n = TestChochsOf(tc.bars[i].chochs, tc.timeframe, t, secs, ch);
      const datetime warm = (tc.warmupBar >= 0 && i >= tc.warmupBar)
                            ? DISP_TEST_BASE_TIME + (datetime)(tc.warmupBar + 1) * secs : 0;
      if(e.OnBarClose(t, t + secs, tc.bars[i].open, tc.bars[i].high, tc.bars[i].low, tc.bars[i].close, ch, n, warm) < 0)
         return(false);
     }
   const int ne = e.EventCount();
   ArrayResize(events, ne);
   ArrayResize(got, ne);
   for(int i = 0; i < ne; i++)
     {
      e.GetEvent(ne - 1 - i, events[i]);
      got[i].bar            = (int)events[i].barIndex;
      got[i].direction      = events[i].direction;
      got[i].linked         = events[i].linked;
      got[i].chochBar       = events[i].linked ? (int)((events[i].chochBarTime - DISP_TEST_BASE_TIME) / secs) : -1;
      got[i].chochDirection = events[i].chochDirection;
      got[i].ordinal        = events[i].ordinal;
      got[i].barsSince      = events[i].barsSinceChoch;
      got[i].inWarmup       = events[i].inWarmup;
      got[i].bodyPoints     = events[i].bodyPoints;
      got[i].trSumPoints    = events[i].trSumPoints;
     }
   anomalies = e.Anomalies();
   return(e.TotalEvents() == ne);
  }

//+------------------------------------------------------------------+
//| Referencia de fuerza bruta (formulación independiente del motor) |
//+------------------------------------------------------------------+
long RefPts(const double x) { return((long)MathRound(x / DISP_TEST_POINT)); }

void RefDisplacements(CDispCase *tc, TestDisp &out[])
  {
   ArrayResize(out, 0);
   const int nb = ArraySize(tc.bars);
   for(int i = 15; i < nb; i++)
     {
      long sum = 0;
      for(int j = i - 14; j <= i - 1; j++)                     // las 14 TR anteriores, sin la vela i
        {
         const long h = RefPts(tc.bars[j].high), l = RefPts(tc.bars[j].low), pc = RefPts(tc.bars[j - 1].close);
         sum += MathMax(h - l, MathMax(MathAbs(h - pc), MathAbs(l - pc)));
        }
      const long o = RefPts(tc.bars[i].open), c = RefPts(tc.bars[i].close);
      const long body = MathAbs(c - o);
      if(body == 0 || !((double)body * 14 >= tc.k * (double)sum * (1.0 - 1e-9)))
         continue;
      const int dir = (c > o) ? +1 : -1;
      //--- CHOCH vigente tras el cierre de i: el último emitido en las velas <= i
      int chochBar = -1, chochDir = 0;
      for(int j = i; j >= 0 && chochBar < 0; j--)
         if(StringLen(tc.bars[j].chochs) > 0)
           {
            chochBar = j;
            chochDir = (StringGetCharacter(tc.bars[j].chochs, StringLen(tc.bars[j].chochs) - 1) == 'U') ? +1 : -1;
           }
      const bool linked = (chochBar >= 0 && chochDir == dir);
      int ordinal = 0;
      if(linked)
        {
         ordinal = 1;
         for(int q = 0; q < ArraySize(out); q++)
            if(out[q].linked && out[q].chochBar == chochBar)
               ordinal++;
        }
      const int n = ArraySize(out);
      ArrayResize(out, n + 1);
      out[n].bar            = i;
      out[n].direction      = dir;
      out[n].linked         = linked;
      out[n].chochBar       = linked ? chochBar : -1;
      out[n].chochDirection = linked ? dir : 0;
      out[n].ordinal        = ordinal;
      out[n].barsSince      = linked ? i - chochBar : -1;
      out[n].inWarmup       = (tc.warmupBar < 0 || i < tc.warmupBar);
      out[n].bodyPoints     = body;
      out[n].trSumPoints    = sum;
     }
  }

//+------------------------------------------------------------------+
//| Invariantes de la §6 sobre una ejecución                         |
//+------------------------------------------------------------------+
bool CheckDispInvariants(CDispCase *tc, const TestDisp &got[], const DisplacementEvent &ev[], const long anomalies,
                         string &why)
  {
   if(anomalies != 0)
     {
      why = StringFormat("%I64d anomalías", anomalies);
      return(false);
     }
   const int secs = PeriodSeconds(tc.timeframe);
   TestDisp ref[];
   RefDisplacements(tc, ref);
   if(ArraySize(ref) != ArraySize(got))
     {
      why = StringFormat("referencia de fuerza bruta: %d, motor: %d", ArraySize(ref), ArraySize(got));
      return(false);
     }
   for(int i = 0; i < ArraySize(got); i++)
     {
      if(!TestDispEq(ref[i], got[i], true))
        {
         why = StringFormat("#%d referencia [%s] motor [%s]", i, TestDispToStr(ref[i]), TestDispToStr(got[i]));
         return(false);
        }
      if(ev[i].timeframe != tc.timeframe || ev[i].confirmedAt != ev[i].barTime + secs ||
         (ev[i].linked && (ev[i].chochConfirmedAt > ev[i].confirmedAt || ev[i].chochBarTime > ev[i].barTime)))
        {
         why = StringFormat("#%d: timeframe, confirmedAt o CHOCH posterior (look-ahead)", i);
         return(false);
        }
      if(i > 0 && ev[i].barTime <= ev[i - 1].barTime)
        {
         why = StringFormat("#%d: orden o duplicado", i);
         return(false);
        }
      const long o = RefPts(ev[i].open), c = RefPts(ev[i].close);
      if(MathAbs(ev[i].atr - ev[i].trSumPoints * DISP_TEST_POINT / 14.0) > 1e-9 || ev[i].k != tc.k ||
         ev[i].bodyPoints != MathAbs(c - o) || MathAbs(ev[i].body - ev[i].bodyPoints * DISP_TEST_POINT) > 1e-9)
        {
         why = StringFormat("#%d: ATR, k o cuerpo incoherentes", i);
         return(false);
        }
     }
   return(true);
  }

#endif // SMARTMONEYEA_DISPLACEMENT_TEST_FRAMEWORK_MQH
//+------------------------------------------------------------------+
