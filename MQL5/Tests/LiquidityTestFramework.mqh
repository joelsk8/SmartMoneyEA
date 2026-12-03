//+------------------------------------------------------------------+
//|                                       LiquidityTestFramework.mqh |
//|                                                     SmartMoneyEA |
//|  Infraestructura de tests de Liquidity (Fase 3, formación).       |
//|  Especificación: docs/definitions.md §3.                          |
//|                                                                  |
//|  Un caso es una serie de velas descrita con una notación compacta |
//|  (la misma que lee Python/analysis/liquidity_oracle.py). Los      |
//|  swings NO se escriben a mano: se detectan con la §1 real         |
//|  (CMarketStructure::IsSwingHigh/Low) y llegan al motor en su      |
//|  confirmedAt (vela i + N), igual que en producción.               |
//|                                                                  |
//|  Notación (precios en dólares, máximo 2 decimales):               |
//|    M+ / M-   modo: la serie marca el High (M+) o el Low (M-) de   |
//|              cada vela. Vela "marcada" v: M+ -> H=v, L=v-20,      |
//|              C=O=v-10; M- -> L=v, H=v+20, C=O=v+10. Con saltos    |
//|              <= 10 entre velas, TR = 20 y ATR(14) = 20 exactos.   |
//|    F<n>@<v>  n velas marcadas en v (sin swings: empates)          |
//|    R<v>      rampa hasta v en pasos <= 10 (termina en v)          |
//|    P<v>      una vela marcada en v                               |
//|    B<o>/<h>/<l>/<c>  vela explícita                              |
//|                                                                  |
//|  Resultado comparado como texto canónico (un paso = una vela):    |
//|    "<paso> SWH b<pasoSwing>"                       unidad nueva  |
//|    "<paso> PFH b<s> p<id> lv<nivel> z<min>-<max> n<m> prev<b> age<a>" |
//|    "<paso> PXH b<s> p<id> lv<nivel> was<antes> z.. n.. prev.. age.."  |
//|    (H = Swing High / EQH, L = Swing Low / EQL)                    |
//|  Estado final de cada swing: "b<s>H p<id> j<pasoEntrada>" o       |
//|  "b<s>H loose".                                                  |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_LIQUIDITY_TEST_FRAMEWORK_MQH
#define SMARTMONEYEA_LIQUIDITY_TEST_FRAMEWORK_MQH

#include <SmartMoneyEA\MarketStructure.mqh>
#include <SmartMoneyEA\LiquidityEngine.mqh>

#define LTEST_BASE_TIME D'2026.01.05 00:00'
#define LTEST_BAR_SECS  60
#define LTEST_DIGITS    2
#define LTEST_POINT     0.01
#define LTEST_NO_CHECK  (-2)

struct LTestAtr
  {
   string            swingKey;   // "b<s>H" / "b<s>L"
   bool              hasAtr;
   double            atr;
   double            tol;
  };

//+------------------------------------------------------------------+
class CLiqCase
  {
public:
   string            name;
   string            rule;
   int               strength;
   double            k;
   int               horizon;
   int               filter;            // 0 = todos; +1 solo Swing High/EQH; -1 solo Swing Low/EQL
   string            dsl;
   double            open[];
   double            high[];
   double            low[];
   double            close[];
   string            expEvents[];
   string            expStates[];
   LTestAtr          expAtr[];
   int               expWarmup;         // paso de fin de calentamiento; -1 = no termina; LTEST_NO_CHECK
   string            parseError;

                     CLiqCase(const string caseName, const string caseRule, const int n, const double kk,
                              const int h, const int typeFilter)
      : name(caseName), rule(caseRule), strength(n), k(kk), horizon(h), filter(typeFilter),
        expWarmup(LTEST_NO_CHECK), parseError("") {}

   int               BarCount(void) const { return(ArraySize(high)); }

   void              Bars(const string text);
   void              Expect(const string line)  { const int n = ArraySize(expEvents); ArrayResize(expEvents, n + 1); expEvents[n] = line; }
   void              State(const string line)   { const int n = ArraySize(expStates); ArrayResize(expStates, n + 1); expStates[n] = line; }
   void              Warmup(const int step)     { expWarmup = step; }
   void              Atr(const string key, const double atr, const double tol)
     {
      const int n = ArraySize(expAtr);
      ArrayResize(expAtr, n + 1);
      expAtr[n].swingKey = key;
      expAtr[n].hasAtr   = true;
      expAtr[n].atr      = atr;
      expAtr[n].tol      = tol;
     }
   void              NoAtr(const string key)
     {
      const int n = ArraySize(expAtr);
      ArrayResize(expAtr, n + 1);
      expAtr[n].swingKey = key;
      expAtr[n].hasAtr   = false;
      expAtr[n].atr      = 0.0;
      expAtr[n].tol      = 0.0;
     }

private:
   int               m_mode;
   long              m_cur;             // último valor marcado, en centavos
   bool              m_hasCur;

   void              AddBar(const long o, const long h, const long l, const long c)
     {
      const int n = ArraySize(high);
      ArrayResize(open, n + 1);
      ArrayResize(high, n + 1);
      ArrayResize(low, n + 1);
      ArrayResize(close, n + 1);
      open[n]  = o / 100.0;
      high[n]  = h / 100.0;
      low[n]   = l / 100.0;
      close[n] = c / 100.0;
     }
   void              Marked(const long v)
     {
      if(m_mode > 0)
         AddBar(v - 1000, v, v - 2000, v - 1000);
      else
         AddBar(v + 1000, v + 2000, v, v + 1000);
      m_cur    = v;
      m_hasCur = true;
     }
   static long       Cents(const string s) { return((long)MathRound(StringToDouble(s) * 100.0)); }
  };

//+------------------------------------------------------------------+
void CLiqCase::Bars(const string text)
  {
   dsl      = text;
   m_mode   = +1;
   m_hasCur = false;
   string tokens[];
   const int nt = StringSplit(text, ' ', tokens);
   for(int t = 0; t < nt; t++)
     {
      const string tok = tokens[t];
      if(tok == "")
         continue;
      const ushort head = StringGetCharacter(tok, 0);
      const string rest = StringSubstr(tok, 1);
      if(tok == "M+")
         m_mode = +1;
      else if(tok == "M-")
         m_mode = -1;
      else if(head == 'F')
        {
         const int at = StringFind(rest, "@");
         const int count = (int)StringToInteger(StringSubstr(rest, 0, at));
         const long v = Cents(StringSubstr(rest, at + 1));
         for(int i = 0; i < count; i++)
            Marked(v);
        }
      else if(head == 'P')
         Marked(Cents(rest));
      else if(head == 'R')
        {
         if(!m_hasCur)
           {
            parseError = "rampa sin valor inicial";
            return;
           }
         const long target = Cents(rest);
         const long d      = target - m_cur;
         const long ad     = (d < 0) ? -d : d;
         const long steps  = (ad + 999) / 1000;               // ceil(|d| / 10 dólares)
         const long from   = m_cur;
         for(long i = 1; i <= steps; i++)
           {
            const long off = (ad * i) / steps;
            Marked(d < 0 ? from - off : from + off);
           }
        }
      else if(head == 'B')
        {
         string p[];
         if(StringSplit(rest, '/', p) != 4)
           {
            parseError = "vela explícita mal escrita: " + tok;
            return;
           }
         const long o = Cents(p[0]), h = Cents(p[1]), l = Cents(p[2]), c = Cents(p[3]);
         AddBar(o, h, l, c);
         m_cur    = (m_mode > 0) ? h : l;
         m_hasCur = true;
        }
      else
        {
         parseError = "token desconocido: " + tok;
         return;
        }
     }
  }

//+------------------------------------------------------------------+
//| Ejecución con el motor real                                      |
//+------------------------------------------------------------------+
int LTestStep(const datetime t) { return((int)((t - LTEST_BASE_TIME) / LTEST_BAR_SECS)); }

string LTestType(const ENUM_SWING_TYPE t) { return(t == SWING_HIGH ? "H" : "L"); }

string LTestEventText(const LiquidityEvent &e)
  {
   const string head = StringFormat("%d %s%s b%d", LTestStep(e.barTime),
                                    e.type == LIQ_EVENT_SWING ? "SW" : (e.type == LIQ_EVENT_POOL_FORMED ? "PF" : "PX"),
                                    LTestType(e.swingType), LTestStep(e.swingTime));
   if(e.type == LIQ_EVENT_SWING)
      return(head);
   string s = head + StringFormat(" p%d lv%s", e.poolId, DoubleToString(e.level, 2));
   if(e.type == LIQ_EVENT_POOL_EXTENDED)
      s += " was" + DoubleToString(e.levelBefore, 2);
   return(s + StringFormat(" z%s-%s n%d prev%d age%d", DoubleToString(e.zoneLow, 2), DoubleToString(e.zoneHigh, 2),
                           e.memberCount, LTestStep(e.prevMemberTime), e.ageBars));
  }

string LTestStateText(const LiquiditySwing &s)
  {
   const string key = StringFormat("b%d%s", LTestStep(s.swing.time), LTestType(s.swing.type));
   if(s.poolId < 0)
      return(key + " loose");
   return(key + StringFormat(" p%d j%d", s.poolId, LTestStep(s.joinedAt) - 1));   // joinedAt = cierre del paso
  }

bool LTestKeep(const int filter, const ENUM_SWING_TYPE t)
  {
   return(filter == 0 || (filter > 0 && t == SWING_HIGH) || (filter < 0 && t == SWING_LOW));
  }

//--- Ejecuta el caso. gotEvents/gotStates en formato canónico (filtrados por tipo).
bool LTestRun(CLiqCase *c, string &gotEvents[], string &gotStates[], CLiquidityEngine &engine, string &why)
  {
   ArrayResize(gotEvents, 0);
   ArrayResize(gotStates, 0);
   if(c.parseError != "")
     {
      why = "notación: " + c.parseError;
      return(false);
     }
   if(!engine.Init(PERIOD_M1, c.strength, c.k, c.horizon, LTEST_DIGITS, LTEST_POINT))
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
      if(engine.OnBarClose(barTime, closeTime, c.high[step], c.low[step], c.close[step], batch, nb) < 0)
        {
         why = StringFormat("OnBarClose rechazó el paso %d", step);
         return(false);
        }
     }

   for(int e = engine.EventCount() - 1; e >= 0; e--)            // cronológico
     {
      LiquidityEvent ev;
      engine.GetEvent(e, ev);
      if(!LTestKeep(c.filter, ev.swingType))
         continue;
      const int m = ArraySize(gotEvents);
      ArrayResize(gotEvents, m + 1);
      gotEvents[m] = LTestEventText(ev);
     }
   for(int s = engine.SwingCount() - 1; s >= 0; s--)
     {
      LiquiditySwing rec;
      engine.GetSwing(s, rec);
      if(!LTestKeep(c.filter, rec.swing.type))
         continue;
      const int m = ArraySize(gotStates);
      ArrayResize(gotStates, m + 1);
      gotStates[m] = LTestStateText(rec);
     }
   return(true);
  }

//--- Compara dos listas de texto; describe la primera diferencia
bool LTestSameList(const string &exp[], const string &got[], const string what, string &why)
  {
   const int ne = ArraySize(exp), ng = ArraySize(got);
   for(int i = 0; i < MathMax(ne, ng); i++)
     {
      const string a = (i < ne) ? exp[i] : "(nada)";
      const string b = (i < ng) ? got[i] : "(nada)";
      if(a != b)
        {
         why = StringFormat("%s #%d: esperado [%s], obtenido [%s] (esperados %d, obtenidos %d)", what, i, a, b, ne, ng);
         return(false);
        }
     }
   return(true);
  }

//--- Comprueba un caso completo
bool LTestCheckCase(CLiqCase *c, string &why)
  {
   string gotEvents[], gotStates[];
   CLiquidityEngine engine;
   if(!LTestRun(c, gotEvents, gotStates, engine, why))
      return(false);
   if(!LTestSameList(c.expEvents, gotEvents, "evento", why))
      return(false);
   if(ArraySize(c.expStates) > 0 && !LTestSameList(c.expStates, gotStates, "estado", why))
      return(false);

   for(int a = 0; a < ArraySize(c.expAtr); a++)
     {
      bool found = false;
      for(int s = 0; s < engine.SwingCount() && !found; s++)
        {
         LiquiditySwing rec;
         engine.GetSwing(s, rec);
         const string key = StringFormat("b%d%s", LTestStep(rec.swing.time), LTestType(rec.swing.type));
         if(key != c.expAtr[a].swingKey)
            continue;
         found = true;
         if(rec.hasAtr != c.expAtr[a].hasAtr ||
            (rec.hasAtr && (MathAbs(rec.atr - c.expAtr[a].atr) > 1e-9 || MathAbs(rec.tol - c.expAtr[a].tol) > 1e-9)))
           {
            why = StringFormat("ATR de %s: esperado %s, obtenido hasAtr=%s atr=%.12f tol=%.12f", key,
                               c.expAtr[a].hasAtr ? StringFormat("atr=%.12f tol=%.12f", c.expAtr[a].atr, c.expAtr[a].tol) : "sin ATR",
                               rec.hasAtr ? "sí" : "no", rec.atr, rec.tol);
            return(false);
           }
        }
      if(!found)
        {
         why = "ATR: no existe el swing " + c.expAtr[a].swingKey;
         return(false);
        }
     }

   if(c.expWarmup != LTEST_NO_CHECK)
     {
      const int got = (engine.WarmupBarTime() == 0) ? -1 : LTestStep(engine.WarmupBarTime());
      if(got != c.expWarmup)
        {
         why = StringFormat("fin de calentamiento: esperado paso %d, obtenido %d", c.expWarmup, got);
         return(false);
        }
     }
   return(true);
  }

#endif // SMARTMONEYEA_LIQUIDITY_TEST_FRAMEWORK_MQH
//+------------------------------------------------------------------+
