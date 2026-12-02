//+------------------------------------------------------------------+
//|                                                        Types.mqh |
//|                                               SmartMoneyEA v0.1.0 |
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

//--- Clasificación estructural del swing.
//    RESERVADO PARA FASE 2: en v0.1.0 siempre vale STRUCTURE_NONE.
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
