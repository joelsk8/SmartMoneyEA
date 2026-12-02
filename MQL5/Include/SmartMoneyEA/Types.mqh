//+------------------------------------------------------------------+
//|                                                        Types.mqh |
//|                                               SmartMoneyEA v0.2.0 |
//|  Tipos compartidos entre módulos. Este archivo NO contiene lógica.|
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_TYPES_MQH
#define SMARTMONEYEA_TYPES_MQH

//--- Tipo de swing
enum ENUM_SWING_TYPE
  {
   SWING_HIGH =  1,
   SWING_LOW  = -1
  };

//--- Clasificación estructural del swing (docs/definitions.md §2.2).
//    Los swings brutos de MarketStructure siempre llevan STRUCTURE_NONE;
//    la etiqueta la asigna CStructureEngine al incorporarlos a la secuencia.
enum ENUM_STRUCTURE_LABEL
  {
   STRUCTURE_NONE = 0,
   STRUCTURE_HH,
   STRUCTURE_HL,
   STRUCTURE_LH,
   STRUCTURE_LL
  };

//--- Un swing confirmado (ver docs/definitions.md, sección 1)
struct SwingPoint
  {
   ENUM_SWING_TYPE      type;         // SWING_HIGH / SWING_LOW
   ENUM_TIMEFRAMES      timeframe;    // timeframe donde se detectó
   datetime             time;         // hora de apertura de la vela del swing (identificador estable)
   double               price;        // High (swing high) o Low (swing low) de esa vela
   int                  strength;     // SwingStrength usado al detectarlo
   datetime             confirmedAt;  // primer instante en que el swing es conocible (cierre de la N-ésima vela derecha)
   ENUM_STRUCTURE_LABEL label;        // Fase 2 (HH/HL/LH/LL)
  };

//--- Tendencia de un timeframe (§2.3)
enum ENUM_STRUCTURE_TREND
  {
   STRUCT_TREND_UNDEFINED = 0,
   STRUCT_TREND_UP,
   STRUCT_TREND_DOWN
  };

//--- Eventos de estructura (§2.3, R3)
enum ENUM_STRUCTURE_EVENT
  {
   STRUCT_EVENT_BOS = 0,     // ruptura a favor de la tendencia previa
   STRUCT_EVENT_CONTRARY,    // ruptura contraria: invierte la tendencia
   STRUCT_EVENT_INITIAL,     // primera ruptura: fija la tendencia desde UNDEFINED
   STRUCT_EVENT_REPLACE      // reemplazo del swing estructural vigente (§2.1)
  };

//--- Swing incorporado a la secuencia estructural (§2.1)
struct StructureSwing
  {
   SwingPoint        swing;          // swing bruto con su etiqueta estructural (swing.label)
   bool              broken;         // ya generó su ruptura (consumo de niveles, §2.3)
  };

//--- Evento emitido. Nunca se reescribe (R3).
struct StructureEvent
  {
   ENUM_STRUCTURE_EVENT type;
   int                  direction;     // +1 alcista / SH, -1 bajista / SL
   ENUM_TIMEFRAMES      timeframe;
   datetime             barTime;       // apertura de la vela cuyo cierre generó el evento
   datetime             confirmedAt;   // cierre de esa vela (= apertura de la siguiente)
   double               level;         // ruptura: nivel roto. Reemplazo: precio del swing nuevo
   datetime             levelTime;     // hora del swing roto / del swing nuevo
   ENUM_STRUCTURE_LABEL levelLabel;    // etiqueta del swing roto / del swing nuevo
   double               replacedLevel; // reemplazo: precio del swing reemplazado (0 en rupturas)
   datetime             replacedTime;  // reemplazo: hora del swing reemplazado (0 en rupturas)
   ENUM_STRUCTURE_LABEL replacedLabel; // reemplazo: etiqueta del swing reemplazado
   ENUM_STRUCTURE_TREND trendAfter;    // tendencia tras el evento
  };

//--- Helpers de texto (para logging)
string SwingTypeToString(const ENUM_SWING_TYPE type)
  {
   return(type == SWING_HIGH ? "SWING_HIGH" : "SWING_LOW");
  }

string SwingToString(const SwingPoint &swing, const int digits)
  {
   return(StringFormat("[%s] %s price=%s time=%s confirmedAt=%s N=%d",
                       EnumToString(swing.timeframe),
                       SwingTypeToString(swing.type),
                       DoubleToString(swing.price, digits),
                       TimeToString(swing.time, TIME_DATE | TIME_MINUTES),
                       TimeToString(swing.confirmedAt, TIME_DATE | TIME_MINUTES),
                       swing.strength));
  }

#endif // SMARTMONEYEA_TYPES_MQH
//+------------------------------------------------------------------+
