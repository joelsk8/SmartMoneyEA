//+------------------------------------------------------------------+
//|                                       StructureTestFramework.mqh |
//|                                                     SmartMoneyEA |
//|  Infraestructura de tests de la estructura de mercado (Fase 2).   |
//|  Especificación: docs/definitions.md §2.                          |
//|                                                                  |
//|  Un caso es una secuencia de pasos; cada paso es el CIERRE de una |
//|  vela del timeframe de la estructura:                            |
//|    - Close de la vela cerrada                                    |
//|    - swings brutos (§1) confirmados en ese mismo cierre          |
//|  y las expectativas: secuencia estructural final con etiquetas,  |
//|  lista exacta de eventos, tendencia final y vela de salida de    |
//|  UNDEFINED (calentamiento, §2.5).                                 |
//|                                                                  |
//|  Los "pasos" sustituyen a las horas de las velas: un swing se    |
//|  identifica por el paso en que se confirmó.                      |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_STRUCTURE_TEST_FRAMEWORK_MQH
#define SMARTMONEYEA_STRUCTURE_TEST_FRAMEWORK_MQH

#include <SmartMoneyEA\Types.mqh>

//--- Tendencia (§2.3)
enum ENUM_TEST_TREND
  {
   TEST_TREND_UNDEFINED = 0,
   TEST_TREND_UP,
   TEST_TREND_DOWN
  };

//--- Eventos (§2.3 y R3)
enum ENUM_TEST_EVENT
  {
   TEST_EVENT_BOS = 0,       // ruptura a favor de la tendencia previa
   TEST_EVENT_CONTRARY,      // ruptura contraria: invierte la tendencia
   TEST_EVENT_INITIAL,       // primera ruptura: fija la tendencia desde UNDEFINED
   TEST_EVENT_REPLACE        // reemplazo de swing estructural (§2.1, R3)
  };

struct TestSwingInput
  {
   int               step;
   ENUM_SWING_TYPE   type;
   double            price;
  };

struct TestStructSwing
  {
   ENUM_SWING_TYPE      type;
   double               price;
   ENUM_STRUCTURE_LABEL label;
   int                  step;          // paso en que se confirmó
  };

struct TestEvent
  {
   int               step;             // paso (vela) cuyo cierre generó el evento
   ENUM_TEST_EVENT   type;
   int               direction;        // +1 alcista / SH, -1 bajista / SL
   double            level;            // ruptura: nivel roto; reemplazo: precio del swing nuevo
   double            replacedLevel;    // reemplazo: precio del swing reemplazado; ruptura: 0
  };

//+------------------------------------------------------------------+
//| Resultado que debe producir el motor de estructura               |
//+------------------------------------------------------------------+
class CStructureResult
  {
public:
   TestStructSwing   sequence[];
   TestEvent         events[];
   ENUM_TEST_TREND   trend;
   int               warmupStep;       // paso de la ruptura inicial; -1 si sigue UNDEFINED

                     CStructureResult(void) : trend(TEST_TREND_UNDEFINED), warmupStep(-1) {}

   void              AddSwing(const ENUM_SWING_TYPE type, const double price,
                              const ENUM_STRUCTURE_LABEL label, const int step)
     {
      const int n = ArraySize(sequence);
      ArrayResize(sequence, n + 1);
      sequence[n].type  = type;
      sequence[n].price = price;
      sequence[n].label = label;
      sequence[n].step  = step;
     }

   void              AddEvent(const int step, const ENUM_TEST_EVENT type, const int direction,
                              const double level, const double replacedLevel)
     {
      const int n = ArraySize(events);
      ArrayResize(events, n + 1);
      events[n].step          = step;
      events[n].type          = type;
      events[n].direction     = direction;
      events[n].level         = level;
      events[n].replacedLevel = replacedLevel;
     }
  };

//+------------------------------------------------------------------+
//| Caso de test: entradas + resultado esperado                      |
//+------------------------------------------------------------------+
class CStructureCase
  {
public:
   string            name;
   string            rule;             // sección de docs/definitions.md
   double            closes[];         // closes[k] = Close de la vela del paso k
   TestSwingInput    swings[];         // swings brutos, en orden de confirmación
   CStructureResult  expected;

                     CStructureCase(const string caseName, const string caseRule)
      : name(caseName), rule(caseRule) {}

   int               StepCount(void) const { return(ArraySize(closes)); }

   //--- Nuevo paso (cierre de vela)
   void              Step(const double close)
     {
      const int n = ArraySize(closes);
      ArrayResize(closes, n + 1);
      closes[n] = close;
     }

   //--- Swing bruto confirmado en el cierre del último paso
   void              Swing(const ENUM_SWING_TYPE type, const double price)
     {
      const int n = ArraySize(swings);
      ArrayResize(swings, n + 1);
      swings[n].step  = ArraySize(closes) - 1;
      swings[n].type  = type;
      swings[n].price = price;
     }

   void              ExpectSwing(const ENUM_SWING_TYPE type, const double price,
                                 const ENUM_STRUCTURE_LABEL label, const int step)
     { expected.AddSwing(type, price, label, step); }

   void              ExpectEvent(const int step, const ENUM_TEST_EVENT type, const int direction,
                                 const double level, const double replacedLevel)
     { expected.AddEvent(step, type, direction, level, replacedLevel); }

   void              ExpectFinal(const ENUM_TEST_TREND trend, const int warmupStep)
     {
      expected.trend      = trend;
      expected.warmupStep = warmupStep;
     }
  };

//+------------------------------------------------------------------+
//| Comparación resultado vs esperado                                |
//+------------------------------------------------------------------+
bool TestPriceEq(const double a, const double b) { return(MathAbs(a - b) < 1e-9); }

string TestSwingToStr(const TestStructSwing &s)
  {
   return(StringFormat("%s %.2f %s paso=%d", SwingTypeToString(s.type), s.price,
                       EnumToString(s.label), s.step));
  }

string TestEventToStr(const TestEvent &e)
  {
   return(StringFormat("paso=%d %s dir=%+d nivel=%.2f reemplazado=%.2f", e.step,
                       EnumToString(e.type), e.direction, e.level, e.replacedLevel));
  }

bool CompareStructureResult(CStructureResult *exp, CStructureResult *got, string &why)
  {
   const int ns = ArraySize(exp.sequence);
   if(ArraySize(got.sequence) != ns)
     {
      why = StringFormat("secuencia: esperados %d swings, obtenidos %d", ns, ArraySize(got.sequence));
      return(false);
     }
   for(int i = 0; i < ns; i++)
     {
      if(exp.sequence[i].type != got.sequence[i].type || !TestPriceEq(exp.sequence[i].price, got.sequence[i].price) ||
         exp.sequence[i].label != got.sequence[i].label || exp.sequence[i].step != got.sequence[i].step)
        {
         why = StringFormat("swing #%d: esperado [%s], obtenido [%s]", i,
                            TestSwingToStr(exp.sequence[i]), TestSwingToStr(got.sequence[i]));
         return(false);
        }
     }

   const int ne = ArraySize(exp.events);
   if(ArraySize(got.events) != ne)
     {
      why = StringFormat("eventos: esperados %d, obtenidos %d", ne, ArraySize(got.events));
      return(false);
     }
   for(int i = 0; i < ne; i++)
     {
      if(exp.events[i].step != got.events[i].step || exp.events[i].type != got.events[i].type ||
         exp.events[i].direction != got.events[i].direction ||
         !TestPriceEq(exp.events[i].level, got.events[i].level) ||
         !TestPriceEq(exp.events[i].replacedLevel, got.events[i].replacedLevel))
        {
         why = StringFormat("evento #%d: esperado [%s], obtenido [%s]", i,
                            TestEventToStr(exp.events[i]), TestEventToStr(got.events[i]));
         return(false);
        }
     }

   if(exp.trend != got.trend)
     {
      why = StringFormat("tendencia final: esperada %s, obtenida %s",
                         EnumToString(exp.trend), EnumToString(got.trend));
      return(false);
     }
   if(exp.warmupStep != got.warmupStep)
     {
      why = StringFormat("salida de UNDEFINED: esperado paso %d, obtenido %d",
                         exp.warmupStep, got.warmupStep);
      return(false);
     }
   return(true);
  }

#endif // SMARTMONEYEA_STRUCTURE_TEST_FRAMEWORK_MQH
//+------------------------------------------------------------------+
