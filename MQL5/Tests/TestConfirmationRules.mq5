//+------------------------------------------------------------------+
//|                                        TestConfirmationRules.mq5 |
//|                                                     SmartMoneyEA |
//|  Tests de Mitigation (§8: D1–D5) y Engulfing M5 (§9: E1–E4),      |
//|  aprobados 2026-12-04.                                            |
//|                                                                  |
//|  Ejecutar como Script. Resultado en la pestaña "Expertos".        |
//|                                                                  |
//|  1. Autocomprobaciones del framework.                            |
//|  2. Casos de especificación por los motores reales, con           |
//|     referencia de fuerza bruta en cada caso. Esperados calculados |
//|     a mano y contrastados con                                     |
//|     Python/analysis/confirmation_oracle.py --case.                |
//|  3. Robustez: entradas tardías o fuera de orden, R2, cebado,      |
//|     sin look-ahead, inmutabilidad, Reset, propiedad aleatoria     |
//|     contra la referencia y capacidad.                             |
//+------------------------------------------------------------------+
#property script_show_inputs false

#include "ConfirmationTestFramework.mqh"

CCfCase *g_cases[];
int      g_passed = 0;
int      g_failed = 0;

CCfCase *NewCase(const string name, const string rule)
  {
   CCfCase *c = new CCfCase(name, rule);
   c.NoWarm();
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
//| Casos de especificación. Tiempos en minutos, precios en puntos.   |
//| FVG alcista M5 de referencia: zona 100..110, confirmado en el 10. |
//+------------------------------------------------------------------+
void BuildCases(void)
  {
   //--- D1: toque exacto del borde cercano cuenta
     {
      CCfCase *c = NewCase("Toque exacto Low = top", "D1");
      c.Fvg(PERIOD_M5, +1, 10, 110, 100);
      c.M1(10, 120, 125, 110, 121);
      c.Expect("M fvg=0 bar=10 pen=0 mid=0 far=0 in=0 inv=0 age=1 per=0 w=0");
     }
   //--- D1: sin toque
     {
      CCfCase *c = NewCase("Low un punto por encima de top: no mitiga", "D1");
      c.Fvg(PERIOD_M5, +1, 10, 110, 100);
      c.M1(10, 120, 125, 111, 121);
     }
   //--- D4: solo velas que abren desde el confirmedAt; antigüedad
     {
      CCfCase *c = NewCase("Vela anterior al confirmedAt no mitiga; antigüedad en velas M1", "D4/D5");
      c.Fvg(PERIOD_M5, +1, 10, 110, 100);
      c.M1(9, 120, 121, 105, 120);
      c.M1(10, 120, 121, 115, 120);
      c.M1(11, 120, 121, 108, 120);
      c.Expect("M fvg=0 bar=11 pen=2 mid=0 far=0 in=0 inv=0 age=2 per=0 w=0");
     }
   //--- D1: datos de profundidad
     {
      CCfCase *c = NewCase("Penetración, punto medio y cierre dentro", "D1");
      c.Fvg(PERIOD_M5, +1, 10, 110, 100);
      c.M1(10, 120, 121, 104, 106);
      c.Expect("M fvg=0 bar=10 pen=6 mid=1 far=0 in=1 inv=0 age=1 per=0 w=0");
     }
   //--- D1: punto medio exacto (2 x Low = top + bottom)
     {
      CCfCase *c = NewCase("Punto medio exacto cuenta como alcanzado", "D1");
      c.Fvg(PERIOD_M5, +1, 10, 110, 100);
      c.M1(10, 120, 121, 105, 120);
      c.Expect("M fvg=0 bar=10 pen=5 mid=1 far=0 in=0 inv=0 age=1 per=0 w=0");
     }
   //--- D2: atraviesa la zona y cierra más allá: mitigación + invalidación en la misma vela
     {
      CCfCase *c = NewCase("Atraviesa la zona: mitigación e invalidación en la misma vela", "D2");
      c.Fvg(PERIOD_M5, +1, 10, 110, 100);
      c.M1(10, 120, 120, 95, 98);
      c.Expect("M fvg=0 bar=10 pen=15 mid=1 far=1 in=0 inv=1 age=1 per=0 w=0");
      c.Expect("I mit=0 bar=10 same=1");
     }
   //--- D1: apertura con hueco por debajo de la zona
     {
      CCfCase *c = NewCase("Apertura con hueco más allá de la zona", "D1/D2");
      c.Fvg(PERIOD_M5, +1, 10, 110, 100);
      c.M1(10, 90, 92, 88, 91);
      c.Expect("M fvg=0 bar=10 pen=22 mid=1 far=1 in=0 inv=1 age=1 per=0 w=0");
      c.Expect("I mit=0 bar=10 same=1");
     }
   //--- D2 + D3: una sola mitigación; invalidación posterior
     {
      CCfCase *c = NewCase("Una sola mitigación; invalidación en una vela posterior", "D2/D3");
      c.Fvg(PERIOD_M5, +1, 10, 110, 100);
      c.M1(10, 120, 121, 105, 108);
      c.M1(11, 108, 109, 101, 103);
      c.M1(12, 103, 104, 98, 99);
      c.Expect("M fvg=0 bar=10 pen=5 mid=1 far=0 in=1 inv=0 age=1 per=0 w=0");
      c.Expect("I mit=0 bar=12 same=0");
     }
   //--- D2: cierre exactamente en el borde lejano no invalida
     {
      CCfCase *c = NewCase("Close = bottom no invalida", "D2");
      c.Fvg(PERIOD_M5, +1, 10, 110, 100);
      c.M1(10, 120, 121, 100, 100);
      c.M1(11, 100, 101, 99, 100);
      c.Expect("M fvg=0 bar=10 pen=10 mid=1 far=1 in=1 inv=0 age=1 per=0 w=0");
     }
   //--- D1 bajista: toque exacto High = bottom
     {
      CCfCase *c = NewCase("Bajista: toque exacto High = bottom", "D1");
      c.Fvg(PERIOD_M5, -1, 10, 110, 100);
      c.M1(10, 90, 100, 85, 95);
      c.Expect("M fvg=0 bar=10 pen=0 mid=0 far=0 in=0 inv=0 age=1 per=0 w=0");
     }
   //--- D2 bajista: Close > top invalida
     {
      CCfCase *c = NewCase("Bajista: atraviesa y cierra por encima de top", "D2");
      c.Fvg(PERIOD_M5, -1, 10, 110, 100);
      c.M1(10, 90, 112, 89, 111);
      c.Expect("M fvg=0 bar=10 pen=12 mid=1 far=1 in=0 inv=1 age=1 per=0 w=0");
      c.Expect("I mit=0 bar=10 same=1");
     }
   //--- Derivada: FVG solapados de distinto timeframe, independientes y en orden canónico
     {
      CCfCase *c = NewCase("FVG solapados de M5 y M1: independientes, orden canónico", "derivada");
      c.Fvg(PERIOD_M1, +1, 10, 108, 105);
      c.Fvg(PERIOD_M5, +1, 10, 110, 100);
      c.M1(10, 120, 121, 106, 120);
      c.Expect("M fvg=0 bar=10 pen=4 mid=0 far=0 in=0 inv=0 age=1 per=0 w=0");
      c.Expect("M fvg=1 bar=10 pen=2 mid=1 far=0 in=0 inv=0 age=1 per=1 w=0");
     }
   //--- D4/D5: FVG de H4 medido con velas M1; antigüedad en periodos de H4
     {
      CCfCase *c = NewCase("FVG H4 medido con M1; antigüedad nominal en periodos H4", "D4/D5");
      c.Fvg(PERIOD_H4, +1, 240, 110, 100);
      c.M1(239, 120, 121, 100, 120);
      c.M1(240, 120, 121, 115, 120);
      c.M1(480, 120, 121, 109, 120);
      c.Expect("M fvg=0 bar=480 pen=1 mid=0 far=0 in=0 inv=0 age=2 per=1 w=0");
     }
   //--- Calentamiento del timeframe del FVG
     {
      CCfCase *c = NewCase("in_warmup con el calentamiento del timeframe del FVG", "técnica");
      c.Warm(PERIOD_M5, 12);
      c.Fvg(PERIOD_M5, +1, 10, 110, 100);
      c.M1(10, 120, 121, 105, 108);
      c.Expect("M fvg=0 bar=10 pen=5 mid=1 far=0 in=1 inv=0 age=1 per=0 w=1");
     }
   //--- E1: Engulfing alcista básico (O_A = C_P permitido)
     {
      CCfCase *c = NewCase("Engulfing alcista con O_A = C_P", "E1");
      c.M5(0, 110, 111, 99, 100);
      c.M5(5, 100, 112, 99, 111);
      c.Expect("E dir=+1 bar=5");
     }
   //--- E1: C_A = O_P no envuelve
     {
      CCfCase *c = NewCase("C_A = O_P no es Engulfing", "E1");
      c.M5(0, 110, 111, 99, 100);
      c.M5(5, 100, 112, 99, 110);
     }
   //--- E1: O_A > C_P no envuelve
     {
      CCfCase *c = NewCase("O_A por encima de C_P no es Engulfing alcista", "E1");
      c.M5(0, 110, 111, 99, 100);
      c.M5(5, 101, 112, 99, 111);
     }
   //--- E1: O_A < C_P sí
     {
      CCfCase *c = NewCase("O_A por debajo de C_P es Engulfing alcista", "E1");
      c.M5(0, 110, 111, 99, 100);
      c.M5(5, 99, 112, 98, 111);
      c.Expect("E dir=+1 bar=5");
     }
   //--- E1: P Doji no genera Engulfing
     {
      CCfCase *c = NewCase("P Doji no genera Engulfing", "E1");
      c.M5(0, 105, 111, 99, 105);
      c.M5(5, 105, 112, 99, 111);
     }
   //--- E1: bajista
     {
      CCfCase *c = NewCase("Engulfing bajista con O_A = C_P", "E1");
      c.M5(0, 100, 111, 99, 110);
      c.M5(5, 110, 111, 98, 99);
      c.Expect("E dir=-1 bar=5");
     }
   //--- E1: bajista con C_A = O_P no
     {
      CCfCase *c = NewCase("Bajista con C_A = O_P no es Engulfing", "E1");
      c.M5(0, 100, 111, 99, 110);
      c.M5(5, 110, 111, 98, 100);
     }
   //--- Técnica: la vela de cebado sirve como P, nunca como A
     {
      CCfCase *c = NewCase("Vela de cebado como P", "técnica");
      c.M5(0, 110, 111, 99, 100, true);
      c.M5(5, 100, 112, 99, 111);
      c.Expect("E dir=+1 bar=5");
     }
   //--- E2/E3/E4: ventana completa
     {
      CCfCase *c = NewCase("Ventana: dentro de A, ordinales, datos, dirección contraria e invalidación", "E2/E3/E4");
      c.Fvg(PERIOD_M5, +1, 10, 110, 100);
      c.Fvg(PERIOD_M5, -1, 25, 210, 200);                    // FVG nuevo del mismo timeframe (nunca se toca)
      c.Choch(PERIOD_M5, -1, 22);                             // CHOCH contrario después de la mitigación
      for(int m = 10; m <= 14; m++)
         c.M1(m, 120, 121, 115, 120);
      c.M1(15, 120, 121, 108, 112);                           // mitigación, confirmada en el 16
      c.M1(33, 112, 113, 98, 99);                             // invalidación, confirmada en el 34
      c.M5(5, 120, 121, 119, 120);
      c.M5(10, 120, 121, 111, 112);
      c.M5(15, 112, 122, 107, 121);                           // Engulfing alcista (cierra en el 20): ordinal 1, dentro de A
      c.M5(20, 121, 122, 114, 115);
      c.M5(25, 115, 123, 114, 122);                           // Engulfing alcista (cierra en el 30): ordinal 2
      c.M5(30, 122, 123, 113, 114);                           // Engulfing bajista: no confirma un FVG alcista
      c.M5(35, 114, 124, 113, 123);                           // Engulfing alcista tras la invalidación: fuera de ventana
      c.Expect("M fvg=0 bar=15 pen=2 mid=0 far=0 in=0 inv=0 age=6 per=1 w=0");
      c.Expect("I mit=0 bar=33 same=0");
      c.Expect("E dir=+1 bar=15");
      c.Expect("E dir=+1 bar=25");
      c.Expect("E dir=-1 bar=30");
      c.Expect("E dir=+1 bar=35");
      c.Expect("L eng=15 mit=0 ord=1 since=0 inA=1 ch=0 fvg=0 touch=1 w=0");
      c.Expect("L eng=25 mit=0 ord=2 since=2 inA=0 ch=1 fvg=1 touch=0 w=0");
     }
   //--- E4: la zona la toca P, no A (dato touch = 1)
     {
      CCfCase *c = NewCase("Toca la zona solo la vela P", "E4");
      c.Fvg(PERIOD_M5, +1, 10, 110, 100);
      c.M1(10, 120, 121, 109, 115);
      c.M5(10, 116, 117, 108, 112);                           // P toca (Low 108 <= 110)
      c.M5(15, 112, 125, 111, 124);                           // A no toca (Low 111)
      c.Expect("M fvg=0 bar=10 pen=1 mid=0 far=0 in=0 inv=0 age=1 per=0 w=0");
      c.Expect("E dir=+1 bar=15");
      c.Expect("L eng=15 mit=0 ord=1 since=1 inA=0 ch=0 fvg=0 touch=1 w=0");
     }
   //--- Técnica: dos velas de cebado nunca forman Engulfing entre ellas
     {
      CCfCase *c = NewCase("Dos velas de cebado no forman Engulfing", "técnica");
      c.M5(0, 110, 111, 99, 100, true);
      c.M5(5, 100, 112, 99, 111, true);
     }
   //--- E2: invalidación en el mismo instante que el Engulfing: cierra antes la ventana
     {
      CCfCase *c = NewCase("Invalidación y Engulfing en el mismo instante: sin confirmación", "E2");
      c.Fvg(PERIOD_M5, +1, 10, 110, 100);
      c.M1(10, 120, 121, 105, 106);
      c.M1(14, 106, 107, 98, 99);                             // invalidación confirmada en el 15
      c.M5(5, 110, 111, 105, 106);
      c.M5(10, 106, 112, 105, 111);                           // Engulfing confirmado en el 15
      c.Expect("M fvg=0 bar=10 pen=5 mid=1 far=0 in=1 inv=0 age=1 per=0 w=0");
      c.Expect("I mit=0 bar=14 same=0");
      c.Expect("E dir=+1 bar=10");
     }
   //--- E2: control, invalidación un minuto después
     {
      CCfCase *c = NewCase("Invalidación posterior al Engulfing: confirmación", "E2");
      c.Fvg(PERIOD_M5, +1, 10, 110, 100);
      c.M1(10, 120, 121, 105, 106);
      c.M1(15, 106, 107, 98, 99);                             // invalidación confirmada en el 16
      c.M5(5, 110, 111, 105, 106);
      c.M5(10, 106, 112, 105, 111);
      c.Expect("M fvg=0 bar=10 pen=5 mid=1 far=0 in=1 inv=0 age=1 per=0 w=0");
      c.Expect("I mit=0 bar=15 same=0");
      c.Expect("E dir=+1 bar=10");
      c.Expect("L eng=10 mit=0 ord=1 since=0 inA=1 ch=0 fvg=0 touch=1 w=0");
     }
   //--- E2: un Engulfing confirma varias mitigaciones (distinto timeframe), en orden canónico
     {
      CCfCase *c = NewCase("Un Engulfing confirma dos mitigaciones", "E2");
      c.Fvg(PERIOD_M5, +1, 10, 110, 100);
      c.Fvg(PERIOD_M15, +1, 15, 112, 104);
      c.M1(15, 120, 121, 106, 111);
      c.M5(15, 115, 116, 110, 111);
      c.M5(20, 111, 122, 110, 121);
      c.Expect("M fvg=0 bar=15 pen=4 mid=0 far=0 in=0 inv=0 age=1 per=1 w=0");
      c.Expect("M fvg=1 bar=15 pen=6 mid=1 far=0 in=1 inv=0 age=1 per=0 w=0");
      c.Expect("E dir=+1 bar=20");
      c.Expect("L eng=20 mit=0 ord=1 since=1 inA=0 ch=0 fvg=0 touch=1 w=0");
      c.Expect("L eng=20 mit=1 ord=1 since=1 inA=0 ch=0 fvg=0 touch=1 w=0");
     }
  }

//+------------------------------------------------------------------+
void FrameworkSelfTests(void)
  {
   CCfCase *ref = NULL;
   for(int i = 0; i < ArraySize(g_cases); i++)
      if(ArraySize(g_cases[i].expected) >= 8)
         ref = g_cases[i];
   Check(ref != NULL, "framework: existe un caso con 8 o más esperados");
   if(ref == NULL)
      return;
   string why;
   Check(CfSame(ref.expected, ref.expected, why), "framework: resultado idéntico se acepta");
   for(int m = 0; m < 4; m++)
     {
      string r[];
      ArrayCopy(r, ref.expected);
      if(m == 0)      StringReplace(r[0], "pen=2", "pen=3");
      else if(m == 1) StringReplace(r[7], "ch=1", "ch=0");
      else if(m == 2) ArrayResize(r, ArraySize(r) - 1);
      else            { ArrayResize(r, ArraySize(r) + 1); r[ArraySize(r) - 1] = r[0]; }
      Check(!CfSame(ref.expected, r, why), StringFormat("framework: detecta la alteración %d", m));
     }
   for(int i = 0; i < ArraySize(g_cases); i++)
     {
      string r[];
      RefCf(g_cases[i], r);
      Check(CfSame(g_cases[i].expected, r, why), "framework: referencia = esperados en " + g_cases[i].name + " " + why);
     }
  }

//+------------------------------------------------------------------+
//| Robustez                                                         |
//+------------------------------------------------------------------+
CCfCase *RandomCase(const int seed, const int minutes)
  {
   MathSrand(seed);
   CCfCase *c = new CCfCase("aleatorio", "propiedad");
   const ENUM_TIMEFRAMES tfs[6] = { PERIOD_H4, PERIOD_H1, PERIOD_M30, PERIOD_M15, PERIOD_M5, PERIOD_M1 };
   for(int t = 0; t < 6; t++)
      c.Warm(tfs[t], MathRand() % minutes);
   long p = 10000;
   for(int m = 0; m < minutes; m++)
     {
      if(MathRand() % 50 == 0)
         continue;                                            // hueco de datos
      const long o = p + MathRand() % 21 - 10, cl = o + MathRand() % 61 - 30;
      c.M1(m, o, MathMax(o, cl) + MathRand() % 15, MathMin(o, cl) - MathRand() % 15, cl);
      p = cl;
     }
   p = 10000;
   for(int m = 0; m < minutes; m += 5)
     {
      const long o = p + MathRand() % 11 - 5, cl = o + MathRand() % 81 - 40;
      c.M5(m, o, MathMax(o, cl) + MathRand() % 20, MathMin(o, cl) - MathRand() % 20, cl, m == 0 && seed % 2 == 0);
      p = (MathRand() % 3 == 0) ? cl : o + MathRand() % 41 - 20;
     }
   for(int t = 0; t < 6; t++)
     {
      const int per = PeriodSeconds(tfs[t]) / 60;
      for(int m = per; m < minutes; m += per)
        {
         if(MathRand() % 6 != 0)
            continue;
         const int dir = (MathRand() % 2 == 0) ? +1 : -1;
         const long mid = 10000 + MathRand() % 801 - 400, half = 1 + MathRand() % 40;
         c.Fvg(tfs[t], dir, m, mid + half, mid - half);
         if(MathRand() % 3 == 0)
            c.Choch(tfs[t], (MathRand() % 2 == 0) ? +1 : -1, m);
        }
     }
   return(c);
  }

int CountPrefix(const string &arr[], const string letter)
  {
   int n = 0;
   for(int i = 0; i < ArraySize(arr); i++)
      if(StringSubstr(arr[i], 0, 1) == letter) n++;
   return(n);
  }

void RobustnessTests(void)
  {
   string why;
   FvgEvent f;
   ZeroMemory(f);
   f.timeframe = PERIOD_M5; f.direction = +1; f.topPoints = 110; f.bottomPoints = 100;

   //--- FVG tardío, repetido o de otro timeframe
     {
      CMitigationEngine m;
      m.Init(0, 1.0);
      f.confirmedAt = CF_T0 + 600; f.bar3Time = CF_T0 + 300;
      const bool a1 = m.AddFvg(f);
      const bool a2 = m.AddFvg(f);                                        // repetido
      m.OnM1Bar(CF_T0 + 1200, CF_T0 + 1260, 120, 121, 115, 120);
      FvgEvent g = f;
      g.timeframe = PERIOD_M1; g.confirmedAt = CF_T0 + 1200; g.bar3Time = CF_T0 + 1140;
      const bool a3 = m.AddFvg(g);                                        // tardío: la vela del 20 ya se procesó
      g.timeframe = PERIOD_D1; g.confirmedAt = CF_T0 + 6000; g.bar3Time = CF_T0 + 5000;
      const bool a4 = m.AddFvg(g);                                        // fuera del sistema
      Check(a1 && !a2 && !a3 && !a4 && m.Anomalies() == 3 && m.FvgsRegistered() == 1,
            "robustez: FVG repetido, tardío o de otro timeframe se rechaza (anomalía)");
     }
   //--- CHOCH y FVG tardíos para el Engulfing
     {
      CMitigationEngine m;
      CEngulfingEngine e;
      m.Init(0, 1.0);
      e.Init(0, 1.0);
      e.OnM5Bar(CF_T0, CF_T0 + 300, 100, 101, 99, 100, false, GetPointer(m));
      ChochEvent ch;
      ZeroMemory(ch);
      ch.timeframe = PERIOD_M5; ch.direction = +1; ch.confirmedAt = CF_T0 + 300;
      const bool b1 = e.AddChoch(ch);
      const bool b2 = e.AddFvgTime(PERIOD_M5, CF_T0 + 300);
      ch.confirmedAt = CF_T0 + 600;
      const bool b3 = e.AddChoch(ch);
      Check(!b1 && !b2 && b3 && e.Anomalies() == 2, "robustez: CHOCH o FVG que llegan después de su instante se rechazan");
     }
   //--- R2 en M1 y M5, y cebado tardío
     {
      CMitigationEngine m;
      CEngulfingEngine e;
      m.Init(0, 1.0);
      e.Init(0, 1.0);
      m.OnM1Bar(CF_T0 + 600, CF_T0 + 660, 100, 101, 99, 100);
      const int r1 = m.OnM1Bar(CF_T0 + 600, CF_T0 + 660, 100, 101, 99, 100);   // repetida
      const int r2 = m.OnM1Bar(CF_T0 + 630, CF_T0 + 690, 100, 101, 99, 100);   // solapada
      const int r3 = m.OnM1Bar(CF_T0 + 720, CF_T0 + 720, 100, 101, 99, 100);   // sin cerrar
      e.OnM5Bar(CF_T0, CF_T0 + 300, 100, 101, 99, 100, true, GetPointer(m));
      e.OnM5Bar(CF_T0 + 300, CF_T0 + 600, 100, 101, 99, 100, false, GetPointer(m));
      const int r4 = e.OnM5Bar(CF_T0 + 300, CF_T0 + 600, 100, 101, 99, 100, false, GetPointer(m));
      const int r5 = e.OnM5Bar(CF_T0 + 600, CF_T0 + 900, 100, 101, 99, 100, true, GetPointer(m));   // cebado tardío
      Check(r1 == -1 && r2 == -1 && r3 == -1 && r4 == -1 && r5 == -1 && m.BarsProcessed() == 1 && e.BarsProcessed() == 2,
            "robustez R2: velas M1/M5 repetidas, solapadas, sin cerrar o cebado tardío se rechazan");
     }
   //--- Propiedad y anti-lookahead
     {
      bool ok = true, prefixOk = true;
      long nm = 0, ni = 0, ne = 0, nl = 0, same = 0, ord2 = 0, inA = 0, ch = 0, nf = 0, touch0 = 0, warm = 0;
      for(int seed = 1; seed <= 25; seed++)
        {
         CCfCase *c = RandomCase(seed, 1500);
         string got[], ref[];
         long an = 0;
         why = "";
         if(!RunCfCase(c, got, an) || an != 0)
           {
            ok = false;
            PrintFormat("   semilla %d: el motor rechazó una entrada o hubo %I64d anomalías", seed, an);
           }
         RefCf(c, ref);
         if(!CfSame(got, ref, why))
           {
            ok = false;
            PrintFormat("   semilla %d: %s", seed, why);
           }
         for(int i = 0; i < ArraySize(got); i++)
           {
            const string s = got[i];
            if(StringSubstr(s, 0, 1) == "M") { nm++; if(StringFind(s, "inv=1") >= 0) same++; }
            if(StringSubstr(s, 0, 1) == "I") ni++;
            if(StringSubstr(s, 0, 1) == "E") ne++;
            if(StringSubstr(s, 0, 1) == "L")
              {
               nl++;
               if(StringFind(s, "ord=1 ") < 0) ord2++;
               if(StringFind(s, "inA=1") >= 0) inA++;
               if(StringFind(s, "ch=1") >= 0) ch++;
               if(StringFind(s, "fvg=1") >= 0) nf++;
               if(StringFind(s, "touch=0") >= 0) touch0++;
               if(StringFind(s, "w=1") >= 0) warm++;
              }
           }
         //--- sin look-ahead: con las velas que cierran hasta t, cada tipo de evento es un prefijo del completo
         for(int t = 100; seed <= 5 && t < 1500; t += 137)
           {
            string part[], refp[];
            RunCfCase(c, part, an, t);
            RefCf(c, refp, t);
            if(!CfSame(part, refp, why))
               prefixOk = false;
            const string letters[4] = { "M", "I", "E", "L" };
            for(int L = 0; L < 4 && prefixOk; L++)
              {
               string a[], b[];
               for(int i = 0; i < ArraySize(part); i++) if(StringSubstr(part[i], 0, 1) == letters[L]) CfPush(a, part[i]);
               for(int i = 0; i < ArraySize(got); i++)  if(StringSubstr(got[i], 0, 1) == letters[L])  CfPush(b, got[i]);
               if(ArraySize(a) > ArraySize(b)) { prefixOk = false; break; }
               for(int i = 0; i < ArraySize(a); i++)
                  if(a[i] != b[i]) { prefixOk = false; break; }
              }
           }
         delete c;
        }
      PrintFormat("   propiedad: 25 series -> %I64d mitigaciones (%I64d invalidadas en la misma vela), %I64d invalidaciones, "
                  "%I64d engulfings, %I64d confirmaciones (%I64d con ordinal >= 2, %I64d dentro de A, %I64d con CHOCH contrario, "
                  "%I64d con FVG nuevo, %I64d sin tocar la zona, %I64d en calentamiento)", nm, same, ni, ne, nl, ord2, inA, ch, nf,
                  touch0, warm);
      Check(ok, "robustez propiedad: motores = referencia de fuerza bruta en 25 series aleatorias");
      Check(prefixOk, "robustez anti-lookahead: el resultado hasta t es prefijo del completo y coincide con la referencia");
      Check(nm > 0 && same > 0 && ni > same && ne > 0 && nl > 0 && ord2 > 0 && inA > 0 && ch > 0 && nf > 0 && touch0 > 0 &&
            warm > 0 && nl > warm, "robustez propiedad: cobertura de todos los datos");
     }
   //--- Inmutabilidad: lo leído a mitad no cambia al seguir procesando
     {
      CCfCase *c = RandomCase(77, 1500);
      CMitigationEngine m;
      CEngulfingEngine e;
      m.Init(0, 1.0);
      e.Init(0, 1.0);
      for(int i = 0; i < ArraySize(c.fvgs); i++) { m.AddFvg(c.fvgs[i]); e.AddFvgTime(c.fvgs[i].timeframe, c.fvgs[i].confirmedAt); }
      MitigationEvent snapM[];
      EngulfingLink snapL[];
      int a = 0, b = 0;
      const int n1 = ArraySize(c.m1), n5 = ArraySize(c.m5);
      while(a < n1 || b < n5)
        {
         const int c1 = (a < n1) ? c.m1[a].minute + 1 : INT_MAX, c5 = (b < n5) ? c.m5[b].minute + 5 : INT_MAX;
         if(c1 <= c5) { const CfBar x = c.m1[a++]; m.OnM1Bar(CF_T0 + x.minute * 60, CF_T0 + c1 * 60, (double)x.o, (double)x.h, (double)x.l, (double)x.c); }
         else         { const CfBar x = c.m5[b++]; e.OnM5Bar(CF_T0 + x.minute * 60, CF_T0 + c5 * 60, (double)x.o, (double)x.h, (double)x.l, (double)x.c, x.primed, GetPointer(m)); }
         if(a == n1 / 2 && ArraySize(snapM) == 0)
           {
            ArrayResize(snapM, m.MitigationCount());
            for(int i = 0; i < ArraySize(snapM); i++) m.GetMitigation(i, snapM[i]);
            ArrayResize(snapL, e.LinkCount());
            for(int i = 0; i < ArraySize(snapL); i++) e.GetLink(i, snapL[i]);
           }
        }
      bool ok = ArraySize(snapM) > 0 && ArraySize(snapL) > 0;
      for(int i = 0; ok && i < ArraySize(snapM); i++)
        {
         MitigationEvent x;
         m.GetMitigation(i, x);
         ok = x.barTime == snapM[i].barTime && x.fvgBar3Time == snapM[i].fvgBar3Time && x.penetrationPoints == snapM[i].penetrationPoints &&
              x.invalidatedSameBar == snapM[i].invalidatedSameBar && x.ageM1Bars == snapM[i].ageM1Bars;
        }
      for(int i = 0; ok && i < ArraySize(snapL); i++)
        {
         EngulfingLink x;
         e.GetLink(i, x);
         ok = x.engulfingBarTime == snapL[i].engulfingBarTime && x.mitigationId == snapL[i].mitigationId &&
              x.ordinal == snapL[i].ordinal && x.m5BarsSinceMitigation == snapL[i].m5BarsSinceMitigation &&
              x.oppositeChochSince == snapL[i].oppositeChochSince;
        }
      delete c;
      Check(ok, "robustez R3: mitigaciones y confirmaciones ya emitidas no se reescriben");
     }
   //--- Normalización: precios con ruido de coma flotante se redondean a puntos (punto 0,01)
     {
      CMitigationEngine m;
      CEngulfingEngine e;
      m.Init(2, 0.01);
      e.Init(2, 0.01);
      FvgEvent g;
      ZeroMemory(g);
      g.timeframe = PERIOD_M5; g.direction = +1; g.topPoints = 200512; g.bottomPoints = 200412;
      g.confirmedAt = CF_T0 + 600; g.bar3Time = CF_T0 + 300;
      m.AddFvg(g);
      //--- 2005,12 / 0,01 = 200511,99999…: truncar daría 200511 (penetración 1 y sin Engulfing)
      m.OnM1Bar(CF_T0 + 600, CF_T0 + 660, 2006.0, 2006.5, 2005.12, 2006.0);
      e.OnM5Bar(CF_T0, CF_T0 + 300, 2005.11, 2005.5, 2004.0, 2004.50, false, GetPointer(m));
      e.OnM5Bar(CF_T0 + 300, CF_T0 + 600, 2004.50, 2006.0, 2004.0, 2005.12, false, GetPointer(m));
      MitigationEvent x;
      Check(m.MitigationCount() == 1 && m.GetMitigation(0, x) && x.penetrationPoints == 0 && e.EngulfingCount() == 1,
            "robustez: normalización a puntos (toque exacto y Engulfing con precios no representables)");
     }
   //--- Reset
     {
      CMitigationEngine m;
      CEngulfingEngine e;
      m.Init(0, 1.0);
      e.Init(0, 1.0);
      f.confirmedAt = CF_T0 + 600; f.bar3Time = CF_T0 + 300;
      m.AddFvg(f);
      m.OnM1Bar(CF_T0 + 600, CF_T0 + 660, 120, 121, 105, 108);
      e.OnM5Bar(CF_T0 + 600, CF_T0 + 900, 110, 111, 99, 100, false, GetPointer(m));
      m.Reset();
      e.Reset();
      const bool clean = m.MitigationCount() == 0 && m.FvgsRegistered() == 0 && m.ActiveCount() == 0 && m.BarsProcessed() == 0 &&
                         e.EngulfingCount() == 0 && e.LinkCount() == 0 && e.BarsProcessed() == 0;
      //--- tras Reset se acepta de nuevo el mismo FVG y la vela anterior del Engulfing no cuenta como P
      const bool again = m.AddFvg(f);
      e.OnM5Bar(CF_T0 + 900, CF_T0 + 1200, 100, 112, 99, 111, false, GetPointer(m));
      CMitigationEngine bad;
      Check(clean && again && e.EngulfingCount() == 0 && !bad.Init(0, 0.0), "robustez Reset y punto inválido");
     }
   //--- Capacidad: 60 000 FVG mitigados por una vela, 60 000 confirmaciones de un Engulfing y 60 000 invalidaciones
     {
      CMitigationEngine m;
      CEngulfingEngine e;
      m.Init(0, 1.0);
      e.Init(0, 1.0);
      const int N = 60000;
      FvgEvent g;
      ZeroMemory(g);
      g.timeframe = PERIOD_M1; g.direction = +1; g.topPoints = 110; g.bottomPoints = 100;
      bool ok = true;
      for(int i = 1; i <= N && ok; i++)
        {
         g.confirmedAt = CF_T0 + i * 60;
         g.bar3Time    = g.confirmedAt - 60;
         ok = m.AddFvg(g);
        }
      const datetime t = CF_T0 + (N + 1) * 60;
      m.OnM1Bar(t, t + 60, 120, 121, 105, 108);                              // mitiga los 60 000
      e.OnM5Bar(t - 240, t + 60, 110, 111, 104, 106, false, GetPointer(m));  // P (cierra con la mitigación)
      e.OnM5Bar(t + 60, t + 360, 106, 112, 104, 111, false, GetPointer(m));  // A alcista: confirma los 60 000
      m.OnM1Bar(t + 360, t + 420, 108, 109, 95, 99);                         // invalida los 60 000
      Check(ok && m.MitigationCount() == N && e.LinkCount() == N && m.InvalidationCount() == N && m.ActiveCount() == 0 &&
            m.Anomalies() == 0 && e.Anomalies() == 0,
            StringFormat("robustez capacidad: %d mitigaciones, %d confirmaciones, %d invalidaciones sin recorte",
                         m.MitigationCount(), e.LinkCount(), m.InvalidationCount()));
     }
  }

//+------------------------------------------------------------------+
void OnStart(void)
  {
   BuildCases();

   FrameworkSelfTests();
   const int frameworkOk = g_passed, frameworkFail = g_failed;

   int specOk = 0, specFail = 0;
   for(int i = 0; i < ArraySize(g_cases); i++)
     {
      string got[], ref[], why = "";
      long an = 0;
      bool ok = RunCfCase(g_cases[i], got, an);
      if(!ok)
         why = "un motor rechazó una entrada";
      else if(an != 0)
        {
         ok = false;
         why = StringFormat("%I64d anomalías", an);
        }
      ok = ok && CfSame(g_cases[i].expected, got, why);
      if(ok)
        {
         RefCf(g_cases[i], ref);
         ok = CfSame(ref, got, why);
         if(!ok)
            why = "referencia de fuerza bruta: " + why;
        }
      if(ok)
         specOk++;
      else
        {
         specFail++;
         PrintFormat("FAIL [%s] %s: %s", g_cases[i].rule, g_cases[i].name, why);
        }
     }

   const int beforeOk = g_passed, beforeFail = g_failed;
   RobustnessTests();

   PrintFormat("TestConfirmationRules framework: %d OK, %d FAIL", frameworkOk, frameworkFail);
   PrintFormat("TestConfirmationRules robustez: %d OK, %d FAIL", g_passed - beforeOk, g_failed - beforeFail);
   PrintFormat("TestConfirmationRules especificación: %d OK, %d FAIL de %d casos", specOk, specFail, ArraySize(g_cases));

   for(int i = 0; i < ArraySize(g_cases); i++)
      delete g_cases[i];
  }
//+------------------------------------------------------------------+
