//+------------------------------------------------------------------+
//|                                                  VisualTypes.mqh |
//|                                               SmartMoneyEA v0.13.0|
//|                                                                  |
//|  Diagnóstico visual (definitions.md §14.8): elementos que se       |
//|  dibujan y archivo de intercambio con SmartMoneyDiag (pestañas del |
//|  Tester visual). Sin lógica de trading y sin leer motores.         |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_VISUALTYPES_MQH
#define SMARTMONEYEA_VISUALTYPES_MQH

#define DIAG_FILE     "SMEA_diag.csv"        // carpeta del agente del Tester
#define DIAG_SEQ      "SMEA_DIAG_SEQ"        // variable global: versión del archivo
#define DIAG_TF_COUNT 6
#define DIAG_ALL_TF   63

enum ENUM_DIAG_CLASS
  {
   DC_SWING = 0,             // etiqueta HH / HL / LH / LL
   DC_STRUCT_LEVEL,          // último SH / SL estructural
   DC_BOS,
   DC_LIQ,                   // liquidez vigente (dir +1 superior, -1 inferior)
   DC_SWEEP,
   DC_CHOCH,
   DC_DISP,
   DC_FVG,
   DC_MITIGATION,
   DC_ENGULFING,
   DC_LINK,                  // unión entre eslabones de una cadena
   DC_ENTRY,                 // marca de la señal o entrada
   DC_LEVEL_ENTRY,
   DC_LEVEL_SL,
   DC_LEVEL_TP
  };

enum ENUM_DIAG_SHAPE
  {
   DSH_SEGMENT = 0,
   DSH_ZONE,
   DSH_MARK,                 // punto con texto
   DSH_TEXT
  };

//--- Estado de un eslabón o de un elemento. Solo los que los motores pueden determinar.
enum ENUM_DIAG_STATE
  {
   DS_WAIT = 0,
   DS_DETECTED,
   DS_CONFIRMED,
   DS_MITIGATED,
   DS_INVALID,
   DS_EXECUTED,
   DS_SIGNAL_ONLY,
   DS_REJECTED
  };

struct DiagItem
  {
   string            id;                 // único y estable: identifica el evento del motor
   ENUM_DIAG_CLASS   cls;
   ENUM_DIAG_SHAPE   shape;
   ENUM_TIMEFRAMES   tf;                 // timeframe del evento
   int               mask;               // timeframes del gráfico donde se muestra (bit = DiagTfIndex)
   int               dir;                // +1 / -1 / 0
   ENUM_DIAG_STATE   state;
   bool              strong;             // pertenece a la cadena que muestra el panel
   datetime          t1, t2;             // t2 = 0: sigue vigente
   double            p1, p2;
   string            text;
   string            tip;
  };

int DiagTfIndex(const ENUM_TIMEFRAMES tf)
  {
   switch(tf)
     {
      case PERIOD_H4:  return(0);
      case PERIOD_H1:  return(1);
      case PERIOD_M30: return(2);
      case PERIOD_M15: return(3);
      case PERIOD_M5:  return(4);
      case PERIOD_M1:  return(5);
     }
   return(-1);
  }

ENUM_TIMEFRAMES DiagTf(const int i)
  {
   const ENUM_TIMEFRAMES tf[DIAG_TF_COUNT] = { PERIOD_H4, PERIOD_H1, PERIOD_M30, PERIOD_M15, PERIOD_M5, PERIOD_M1 };
   return(tf[i]);
  }

int    DiagBit(const ENUM_TIMEFRAMES tf) { const int i = DiagTfIndex(tf); return(i < 0 ? 0 : 1 << i); }
string DiagTfName(const ENUM_TIMEFRAMES tf) { return(StringSubstr(EnumToString(tf), 7)); }
string DiagArrow(const int dir) { return(dir > 0 ? "↑" : "↓"); }
string DiagSide(const int dir)  { return(dir > 0 ? "BUY" : "SELL"); }

//--- Un gráfico con un timeframe que la estrategia no usa (M2, D1...) muestra lo del más cercano por debajo
int DiagViewBit(const ENUM_TIMEFRAMES chartTf)
  {
   const int sec = PeriodSeconds(chartTf);
   for(int i = 0; i < DIAG_TF_COUNT; i++)
      if(PeriodSeconds(DiagTf(i)) <= sec)
         return(1 << i);
   return(1 << (DIAG_TF_COUNT - 1));
  }

string DiagStateText(const ENUM_DIAG_STATE s)
  {
   switch(s)
     {
      case DS_WAIT:        return("ESPERANDO");
      case DS_DETECTED:    return("DETECTADO");
      case DS_CONFIRMED:   return("CONFIRMADO");
      case DS_MITIGATED:   return("MITIGADO");
      case DS_INVALID:     return("INVALIDADO");
      case DS_EXECUTED:    return("EJECUTADO");
      case DS_SIGNAL_ONLY: return("SOLO SEÑAL");
      case DS_REJECTED:    return("RECHAZADO");
     }
   return("?");
  }

bool DiagSame(const DiagItem &a, const DiagItem &b)
  {
   return(a.id == b.id && a.cls == b.cls && a.shape == b.shape && a.dir == b.dir && a.state == b.state && a.strong == b.strong &&
          a.t1 == b.t1 && a.t2 == b.t2 && a.p1 == b.p1 && a.p2 == b.p2 && a.text == b.text && a.tip == b.tip);
  }

//--- Línea del archivo de las pestañas del Tester: solo geometría (los plots no tienen textos)
string DiagEncode(const DiagItem &d)
  {
   return(StringFormat("%d,%d,%d,%d,%d,%I64d,%I64d,%.5f,%.5f", (int)d.cls, (int)d.shape, d.mask, d.dir, (int)d.state, (long)d.t1,
                       (long)d.t2, d.p1, d.p2));
  }

bool DiagDecode(const string line, DiagItem &d)
  {
   string f[];
   if(StringSplit(line, ',', f) != 9)
      return(false);
   d.id     = "";
   d.text   = "";
   d.tip    = "";
   d.tf     = PERIOD_CURRENT;
   d.strong = false;
   d.cls    = (ENUM_DIAG_CLASS)StringToInteger(f[0]);
   d.shape  = (ENUM_DIAG_SHAPE)StringToInteger(f[1]);
   d.mask   = (int)StringToInteger(f[2]);
   d.dir    = (int)StringToInteger(f[3]);
   d.state  = (ENUM_DIAG_STATE)StringToInteger(f[4]);
   d.t1     = (datetime)StringToInteger(f[5]);
   d.t2     = (datetime)StringToInteger(f[6]);
   d.p1     = StringToDouble(f[7]);
   d.p2     = StringToDouble(f[8]);
   return(true);
  }

//--- Colores por clase: los mismos en los objetos del gráfico y en las pestañas del Tester
#define DIAG_COLORS 13
color DiagPalette(const int i)
  {
   const color c[DIAG_COLORS] = { C'130,140,155', C'226,120,60', C'70,150,220', C'235,190,60', C'60,190,130', C'225,85,95',
                                  C'150,120,230', C'45,130,110', C'165,70,85', C'105,110,125', C'240,240,240', C'235,60,60', C'50,205,90' };
   return(c[i]);
  }

int DiagColorIndex(const ENUM_DIAG_CLASS cls, const int dir, const ENUM_DIAG_STATE state)
  {
   switch(cls)
     {
      case DC_LIQ:         return(dir > 0 ? 1 : 2);
      case DC_SWEEP:       return(state == DS_INVALID ? 9 : 3);
      case DC_CHOCH:       return(dir > 0 ? 4 : 5);
      case DC_BOS:         return(0);
      case DC_DISP:        return(6);
      case DC_FVG:         return(state == DS_INVALID ? 9 : (dir > 0 ? 7 : 8));
      case DC_MITIGATION:  return(6);
      case DC_ENGULFING:   return(dir > 0 ? 4 : 5);
      case DC_ENTRY:       return(state == DS_REJECTED ? 9 : (dir > 0 ? 12 : 11));
      case DC_LEVEL_ENTRY: return(10);
      case DC_LEVEL_SL:    return(11);
      case DC_LEVEL_TP:    return(12);
      default:             break;
     }
   return(0);
  }

#endif // SMARTMONEYEA_VISUALTYPES_MQH
//+------------------------------------------------------------------+
