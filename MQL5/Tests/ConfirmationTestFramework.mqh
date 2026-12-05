//+------------------------------------------------------------------+
//|                                    ConfirmationTestFramework.mqh |
//|                                                     SmartMoneyEA |
//|  Infraestructura de tests de Mitigation (§8) y Engulfing M5 (§9). |
//|                                                                  |
//|  Un caso: FVG sintéticos (cualquier timeframe), velas M1 y M5,    |
//|  CHOCH y fin del calentamiento por timeframe. Tiempos en minutos  |
//|  y precios en puntos (punto = 1, 0 dígitos). Se pasa por los      |
//|  motores reales en el orden del feed (en el mismo instante, M1    |
//|  antes que M5) y se compara, como texto, con los esperados y con  |
//|  una referencia de fuerza bruta (búsquedas directas, sin estado). |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_CONFIRMATION_TEST_FRAMEWORK_MQH
#define SMARTMONEYEA_CONFIRMATION_TEST_FRAMEWORK_MQH

#include <SmartMoneyEA\EngulfingEngine.mqh>

#define CF_T0 D'2026.01.05 00:00'

struct CfBar   { int minute; long o, h, l, c; bool primed; };
struct CfChoch { ENUM_TIMEFRAMES tf; int dir; int minute; };
struct CfWarm  { ENUM_TIMEFRAMES tf; int minute; };

class CCfCase
  {
public:
   string            name;
   string            rule;
   FvgEvent          fvgs[];             // en orden canónico (lo garantiza Fvg())
   CfBar             m1[];
   CfBar             m5[];
   CfChoch           chochs[];
   CfWarm            warms[];
   string            expected[];

                     CCfCase(const string n, const string r) : name(n), rule(r) {}

   void              Fvg(const ENUM_TIMEFRAMES tf, const int dir, const int confMinute, const long top, const long bottom)
     {
      FvgEvent f;
      ZeroMemory(f);
      f.timeframe    = tf;
      f.direction    = dir;
      f.confirmedAt  = CF_T0 + confMinute * 60;
      f.bar3Time     = f.confirmedAt - PeriodSeconds(tf);
      f.bar2Time     = f.bar3Time - PeriodSeconds(tf);
      f.bar1Time     = f.bar2Time - PeriodSeconds(tf);
      f.topPoints    = top;
      f.bottomPoints = bottom;
      f.top          = (double)top;
      f.bottom       = (double)bottom;
      f.sizePoints   = top - bottom;
      int pos = ArraySize(fvgs);
      ArrayResize(fvgs, pos + 1);
      while(pos > 0 && (fvgs[pos - 1].confirmedAt > f.confirmedAt ||
                        (fvgs[pos - 1].confirmedAt == f.confirmedAt && CfTfRank(fvgs[pos - 1].timeframe) > CfTfRank(tf))))
        {
         fvgs[pos] = fvgs[pos - 1];
         pos--;
        }
      fvgs[pos] = f;
     }
   void              M1(const int minute, const long o, const long h, const long l, const long c)
     { const int n = ArraySize(m1); ArrayResize(m1, n + 1); m1[n].minute = minute; m1[n].o = o; m1[n].h = h; m1[n].l = l; m1[n].c = c; m1[n].primed = false; }
   void              M5(const int minute, const long o, const long h, const long l, const long c, const bool primed = false)
     { const int n = ArraySize(m5); ArrayResize(m5, n + 1); m5[n].minute = minute; m5[n].o = o; m5[n].h = h; m5[n].l = l; m5[n].c = c; m5[n].primed = primed; }
   void              Choch(const ENUM_TIMEFRAMES tf, const int dir, const int minute)
     { const int n = ArraySize(chochs); ArrayResize(chochs, n + 1); chochs[n].tf = tf; chochs[n].dir = dir; chochs[n].minute = minute; }
   //--- Fin del calentamiento de un timeframe (sustituye al anterior). Por defecto (NoWarm) nadie está en calentamiento.
   void              Warm(const ENUM_TIMEFRAMES tf, const int minute)
     {
      for(int i = 0; i < ArraySize(warms); i++)
         if(warms[i].tf == tf) { warms[i].minute = minute; return; }
      const int n = ArraySize(warms); ArrayResize(warms, n + 1); warms[n].tf = tf; warms[n].minute = minute;
     }
   void              NoWarm(void)
     {
      Warm(PERIOD_H4, -100000); Warm(PERIOD_H1, -100000); Warm(PERIOD_M30, -100000);
      Warm(PERIOD_M15, -100000); Warm(PERIOD_M5, -100000); Warm(PERIOD_M1, -100000);
     }
   void              Expect(const string s) { const int n = ArraySize(expected); ArrayResize(expected, n + 1); expected[n] = s; }
  };

//--- Textos de resultado (índice de FVG = posición canónica en el caso)
int CfFvgIndex(CCfCase *tc, const ENUM_TIMEFRAMES tf, const datetime bar3)
  {
   for(int i = 0; i < ArraySize(tc.fvgs); i++)
      if(tc.fvgs[i].timeframe == tf && tc.fvgs[i].bar3Time == bar3)
         return(i);
   return(-1);
  }
int CfMin(const datetime t) { return((int)((t - CF_T0) / 60)); }

string CfMitStr(const int fvg, const int bar, const long pen, const bool mid, const bool far, const bool inside,
                const bool inv, const long age, const long agePer, const bool warm)
  {
   return(StringFormat("M fvg=%d bar=%d pen=%I64d mid=%d far=%d in=%d inv=%d age=%I64d per=%I64d w=%d", fvg, bar, pen,
                       mid ? 1 : 0, far ? 1 : 0, inside ? 1 : 0, inv ? 1 : 0, age, agePer, warm ? 1 : 0));
  }
string CfInvStr(const long mit, const int bar, const bool same) { return(StringFormat("I mit=%I64d bar=%d same=%d", mit, bar, same ? 1 : 0)); }
string CfEngStr(const int dir, const int bar) { return(StringFormat("E dir=%+d bar=%d", dir, bar)); }
string CfLnkStr(const int bar, const long mit, const int ord, const int since, const bool inA, const bool ch, const bool fvg,
                const bool touch, const bool warm)
  {
   return(StringFormat("L eng=%d mit=%I64d ord=%d since=%d inA=%d ch=%d fvg=%d touch=%d w=%d", bar, mit, ord, since,
                       inA ? 1 : 0, ch ? 1 : 0, fvg ? 1 : 0, touch ? 1 : 0, warm ? 1 : 0));
  }
void CfPush(string &arr[], const string s) { const int n = ArraySize(arr); ArrayResize(arr, n + 1); arr[n] = s; }

//+------------------------------------------------------------------+
//| Motores reales. 'uptoClose' (minutos): solo velas que cierran     |
//| hasta ese instante (-1 = todas).                                  |
//+------------------------------------------------------------------+
bool RunCfCase(CCfCase *tc, string &out[], long &anomalies, const int uptoClose = -1)
  {
   ArrayResize(out, 0);
   CMitigationEngine mit;
   CEngulfingEngine eng;
   if(!mit.Init(0, 1.0) || !eng.Init(0, 1.0))
      return(false);
   for(int i = 0; i < ArraySize(tc.warms); i++)
     {
      mit.SetWarmupEnd(tc.warms[i].tf, CF_T0 + tc.warms[i].minute * 60);
      eng.SetWarmupEnd(tc.warms[i].tf, CF_T0 + tc.warms[i].minute * 60);
     }
   for(int i = 0; i < ArraySize(tc.fvgs); i++)
     {
      mit.AddFvg(tc.fvgs[i]);
      eng.AddFvgTime(tc.fvgs[i].timeframe, tc.fvgs[i].confirmedAt);
     }
   for(int i = 0; i < ArraySize(tc.chochs); i++)
     {
      ChochEvent ch;
      ZeroMemory(ch);
      ch.timeframe   = tc.chochs[i].tf;
      ch.direction   = tc.chochs[i].dir;
      ch.confirmedAt = CF_T0 + tc.chochs[i].minute * 60;
      ch.barTime     = ch.confirmedAt - PeriodSeconds(ch.timeframe);
      eng.AddChoch(ch);
     }
   int a = 0, b = 0;
   const int n1 = ArraySize(tc.m1), n5 = ArraySize(tc.m5);
   while(a < n1 || b < n5)
     {
      const int c1 = (a < n1) ? tc.m1[a].minute + 1 : INT_MAX;
      const int c5 = (b < n5) ? tc.m5[b].minute + 5 : INT_MAX;
      if(uptoClose >= 0 && MathMin(c1, c5) > uptoClose)
         break;
      if(c1 <= c5)
        {
         const CfBar x = tc.m1[a++];
         if(mit.OnM1Bar(CF_T0 + x.minute * 60, CF_T0 + c1 * 60, (double)x.o, (double)x.h, (double)x.l, (double)x.c) < 0)
            return(false);
        }
      else
        {
         const CfBar x = tc.m5[b++];
         if(eng.OnM5Bar(CF_T0 + x.minute * 60, CF_T0 + c5 * 60, (double)x.o, (double)x.h, (double)x.l, (double)x.c, x.primed,
                        GetPointer(mit)) < 0)
            return(false);
        }
     }
   for(int i = 0; i < mit.MitigationCount(); i++)
     {
      MitigationEvent e;
      mit.GetMitigation(i, e);
      CfPush(out, CfMitStr(CfFvgIndex(tc, e.fvgTimeframe, e.fvgBar3Time), CfMin(e.barTime), e.penetrationPoints,
                           e.reachedMidpoint, e.reachedFarEdge, e.closedInside, e.invalidatedSameBar, e.ageM1Bars,
                           e.ageTfPeriods, e.inWarmup));
     }
   for(int i = 0; i < mit.InvalidationCount(); i++)
     {
      InvalidationEvent v;
      mit.GetInvalidation(i, v);
      CfPush(out, CfInvStr(v.mitigationId, CfMin(v.barTime), v.sameBarAsMitigation));
     }
   for(int i = 0; i < eng.EngulfingCount(); i++)
     {
      EngulfingEvent g;
      eng.GetEngulfing(i, g);
      CfPush(out, CfEngStr(g.direction, CfMin(g.barTime)));
     }
   for(int i = 0; i < eng.LinkCount(); i++)
     {
      EngulfingLink k;
      eng.GetLink(i, k);
      CfPush(out, CfLnkStr(CfMin(k.engulfingBarTime), k.mitigationId, k.ordinal, k.m5BarsSinceMitigation, k.mitigationInsideA,
                           k.oppositeChochSince, k.newFvgSince, k.touchesZone, k.inWarmup));
     }
   anomalies = mit.Anomalies() + eng.Anomalies();
   return(true);
  }

//+------------------------------------------------------------------+
//| Referencia de fuerza bruta                                       |
//+------------------------------------------------------------------+
bool RefWarm(CCfCase *tc, const ENUM_TIMEFRAMES tf, const int minute)
  {
   for(int i = 0; i < ArraySize(tc.warms); i++)
      if(tc.warms[i].tf == tf)
         return(minute < tc.warms[i].minute);
   return(true);
  }

void RefCf(CCfCase *tc, string &out[], const int uptoClose = -1)
  {
   ArrayResize(out, 0);
   const int nf = ArraySize(tc.fvgs);
   //--- velas que se procesarían
   int n1 = 0, n5 = 0;
   for(int i = 0; i < ArraySize(tc.m1); i++)
      if(uptoClose < 0 || tc.m1[i].minute + 1 <= uptoClose) n1 = i + 1;
   for(int i = 0; i < ArraySize(tc.m5); i++)
      if(uptoClose < 0 || tc.m5[i].minute + 5 <= uptoClose) n5 = i + 1;
   int mj[], mk[], order[];
   ArrayResize(mj, nf); ArrayResize(mk, nf);
   for(int f = 0; f < nf; f++)
     {
      mj[f] = -1; mk[f] = -1;
      const int conf = CfMin(tc.fvgs[f].confirmedAt), d = tc.fvgs[f].direction;
      const long T = tc.fvgs[f].topPoints, B = tc.fvgs[f].bottomPoints;
      for(int j = 0; j < n1 && mj[f] < 0; j++)
         if(tc.m1[j].minute >= conf && ((d > 0) ? tc.m1[j].l <= T : tc.m1[j].h >= B))
            mj[f] = j;
      for(int k = MathMax(mj[f], 0); mj[f] >= 0 && k < n1 && mk[f] < 0; k++)
         if((d > 0) ? tc.m1[k].c < B : tc.m1[k].c > T)
            mk[f] = k;
     }
   //--- ids: orden (cierre de la vela que mitiga, orden canónico del FVG)
   int ids[];
   ArrayResize(ids, nf);
   ArrayInitialize(ids, -1);
   int nm = 0;
   for(int pass = 0; pass < nf; pass++)
     {
      int best = -1;
      for(int f = 0; f < nf; f++)
         if(mj[f] >= 0 && ids[f] < 0 && (best < 0 || tc.m1[mj[f]].minute < tc.m1[mj[best]].minute))
            best = f;
      if(best < 0)
         break;
      ids[best] = nm++;
      ArrayResize(order, nm);
      order[nm - 1] = best;
     }
   for(int i = 0; i < nm; i++)
     {
      const int f = order[i], j = mj[f], d = tc.fvgs[f].direction;
      const long T = tc.fvgs[f].topPoints, B = tc.fvgs[f].bottomPoints;
      const CfBar x = tc.m1[j];
      int evaluated = 0;
      for(int q = 0; q <= j; q++)
         if(tc.m1[q].minute >= CfMin(tc.fvgs[f].confirmedAt)) evaluated++;
      const long ageSec = (long)(x.minute + 1 - CfMin(tc.fvgs[f].confirmedAt)) * 60;
      CfPush(out, CfMitStr(f, x.minute, (d > 0) ? T - x.l : x.h - B, (d > 0) ? 2 * x.l <= T + B : 2 * x.h >= T + B,
                           (d > 0) ? x.l <= B : x.h >= T, x.c >= B && x.c <= T, mk[f] == j, evaluated,
                           ageSec / PeriodSeconds(tc.fvgs[f].timeframe), RefWarm(tc, tc.fvgs[f].timeframe, x.minute + 1)));
     }
   //--- invalidaciones: orden (vela, orden canónico)
   for(int q = 0; q < n1; q++)
      for(int f = 0; f < nf; f++)
         if(mk[f] == q)
            CfPush(out, CfInvStr(ids[f], tc.m1[q].minute, mk[f] == mj[f]));
   //--- Engulfings
   int engBar[], engDir[];
   for(int i = 1; i < n5; i++)
     {
      const CfBar P = tc.m5[i - 1], A = tc.m5[i];
      if(A.primed)
         continue;
      int d = 0;
      if(P.c < P.o && A.c > A.o && A.o <= P.c && A.c > P.o) d = +1;
      else if(P.c > P.o && A.c < A.o && A.o >= P.c && A.c < P.o) d = -1;
      if(d == 0)
         continue;
      CfPush(out, CfEngStr(d, A.minute));
      const int n = ArraySize(engBar);
      ArrayResize(engBar, n + 1); ArrayResize(engDir, n + 1);
      engBar[n] = i; engDir[n] = d;
     }
   //--- Confirmaciones: por Engulfing, mitigaciones en orden canónico del FVG
   int ord[];
   ArrayResize(ord, nf);
   ArrayInitialize(ord, 0);
   for(int e = 0; e < ArraySize(engBar); e++)
     {
      const CfBar P = tc.m5[engBar[e] - 1], A = tc.m5[engBar[e]];
      const int ec = A.minute + 5;
      for(int f = 0; f < nf; f++)
        {
         if(mj[f] < 0 || tc.fvgs[f].direction != engDir[e])
            continue;
         const int mc = tc.m1[mj[f]].minute + 1;
         if(mc > ec || (mk[f] >= 0 && tc.m1[mk[f]].minute + 1 <= ec))
            continue;
         int since = 0;
         for(int q = 0; q < engBar[e]; q++)
            if(!tc.m5[q].primed && tc.m5[q].minute + 5 >= mc) since++;
         bool ch = false, nfv = false;
         for(int q = 0; q < ArraySize(tc.chochs); q++)
            if(tc.chochs[q].tf == tc.fvgs[f].timeframe && tc.chochs[q].dir == -engDir[e] &&
               tc.chochs[q].minute > mc && tc.chochs[q].minute <= ec) ch = true;
         for(int q = 0; q < nf; q++)
            if(tc.fvgs[q].timeframe == tc.fvgs[f].timeframe && CfMin(tc.fvgs[q].confirmedAt) > mc &&
               CfMin(tc.fvgs[q].confirmedAt) <= ec) nfv = true;
         const bool touch = (engDir[e] > 0) ? MathMin(P.l, A.l) <= tc.fvgs[f].topPoints
                                            : MathMax(P.h, A.h) >= tc.fvgs[f].bottomPoints;
         CfPush(out, CfLnkStr(A.minute, ids[f], ++ord[f], since, A.minute < mc, ch, nfv, touch,
                              RefWarm(tc, tc.fvgs[f].timeframe, ec)));
        }
     }
  }

bool CfSame(const string &a[], const string &b[], string &why)
  {
   if(ArraySize(a) != ArraySize(b))
     {
      why = StringFormat("%d frente a %d resultados", ArraySize(a), ArraySize(b));
      for(int i = 0; i < MathMax(ArraySize(a), ArraySize(b)); i++)
         if(i >= ArraySize(a) || i >= ArraySize(b) || a[i] != b[i])
           {
            why += StringFormat("; #%d [%s] vs [%s]", i, i < ArraySize(a) ? a[i] : "-", i < ArraySize(b) ? b[i] : "-");
            break;
           }
      return(false);
     }
   for(int i = 0; i < ArraySize(a); i++)
      if(a[i] != b[i])
        {
         why = StringFormat("#%d [%s] vs [%s]", i, a[i], b[i]);
         return(false);
        }
   return(true);
  }

#endif // SMARTMONEYEA_CONFIRMATION_TEST_FRAMEWORK_MQH
//+------------------------------------------------------------------+
