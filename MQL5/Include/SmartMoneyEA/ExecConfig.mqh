//+------------------------------------------------------------------+
//|                                                   ExecConfig.mqh |
//|                                               SmartMoneyEA v0.12.0|
//|                                                                  |
//|  Parámetros de EJECUCIÓN de la entrada (definitions.md §14.7):     |
//|  los únicos que puede cambiar el panel de configuración. No        |
//|  contiene ningún parámetro de detección de señales (§1–§11).       |
//|  Validación, texto <-> valor y archivo, sin acceso al mercado.     |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_EXECCONFIG_MQH
#define SMARTMONEYEA_EXECCONFIG_MQH

#include "RiskSizing.mqh"

#define EXEC_CONFIG_FOLDER  "SmartMoneyEA\\panel"
#define EXEC_CONFIG_FORMAT  "1"

enum ENUM_CONFIG_SOURCE
  {
   CONFIG_PANEL = 0,         // Panel visual del EA (última configuración aplicada)
   CONFIG_INPUTS             // Inputs de MT5
  };

struct ExecConfig
  {
   ENUM_LOT_MODE     lotMode;
   double            riskPercent;
   double            fixedLot;
   double            maxRiskPercent;
   long              bufferPoints;
   long              maxSlPoints;
   ENUM_TP_MODE      tpMode;
   double            rr;
   double            liqMinRR;
   int               deviationPoints;
   int               maxDelaySeconds;
  };

enum ENUM_EXEC_FIELD
  {
   XF_NONE = -1,
   XF_RISK = 0,
   XF_FIXED_LOT,
   XF_MAX_RISK,
   XF_SL_BUFFER,
   XF_SL_MAX,
   XF_RR,
   XF_LIQ_MIN_RR,
   XF_DEVIATION,
   XF_DELAY,
   XF_COUNT
  };

string ExecFieldInput(const int f)
  {
   switch(f)
     {
      case XF_RISK:       return("InpRiskPercent");
      case XF_FIXED_LOT:  return("InpFixedLot");
      case XF_MAX_RISK:   return("InpMaxRiskPercent");
      case XF_SL_BUFFER:  return("InpSlBufferPoints");
      case XF_SL_MAX:     return("InpMaxSlPoints");
      case XF_RR:         return("InpTpRR");
      case XF_LIQ_MIN_RR: return("InpLiqMinRR");
      case XF_DEVIATION:  return("InpMaxDeviationPoints");
      case XF_DELAY:      return("InpSignalMaxDelaySec");
     }
   return("?");
  }

string ExecFieldLabel(const int f)
  {
   switch(f)
     {
      case XF_RISK:       return("Riesgo %");
      case XF_FIXED_LOT:  return("Lote fijo");
      case XF_MAX_RISK:   return("Riesgo máximo %");
      case XF_SL_BUFFER:  return("SL buffer (pts)");
      case XF_SL_MAX:     return("SL máx. (pts, 0 = sin)");
      case XF_RR:         return("TP fijo: RR");
      case XF_LIQ_MIN_RR: return("TP liquidez: RR mín.");
      case XF_DEVIATION:  return("Desviación (pts)");
      case XF_DELAY:      return("Retraso máx. (s)");
     }
   return("?");
  }

bool ExecFieldIsInteger(const int f) { return(f == XF_SL_BUFFER || f == XF_SL_MAX || f == XF_DEVIATION || f == XF_DELAY); }

//--- el campo interviene con los modos elegidos (los demás se muestran apagados)
bool ExecFieldActive(const int f, const ENUM_LOT_MODE lot, const ENUM_TP_MODE tp)
  {
   if(f == XF_RISK)
      return(lot == LOT_RISK_PERCENT);
   if(f == XF_FIXED_LOT || f == XF_MAX_RISK)
      return(lot == LOT_FIXED);
   if(f == XF_RR)
      return(tp == TP_FIXED_RR);
   if(f == XF_LIQ_MIN_RR)
      return(tp == TP_NEXT_LIQUIDITY);
   return(true);
  }

double ExecFieldGet(const ExecConfig &c, const int f)
  {
   switch(f)
     {
      case XF_RISK:       return(c.riskPercent);
      case XF_FIXED_LOT:  return(c.fixedLot);
      case XF_MAX_RISK:   return(c.maxRiskPercent);
      case XF_SL_BUFFER:  return((double)c.bufferPoints);
      case XF_SL_MAX:     return((double)c.maxSlPoints);
      case XF_RR:         return(c.rr);
      case XF_LIQ_MIN_RR: return(c.liqMinRR);
      case XF_DEVIATION:  return((double)c.deviationPoints);
      case XF_DELAY:      return((double)c.maxDelaySeconds);
     }
   return(0.0);
  }

void ExecFieldSet(ExecConfig &c, const int f, const double v)
  {
   switch(f)
     {
      case XF_RISK:       c.riskPercent = v; break;
      case XF_FIXED_LOT:  c.fixedLot = v; break;
      case XF_MAX_RISK:   c.maxRiskPercent = v; break;
      case XF_SL_BUFFER:  c.bufferPoints = (long)v; break;
      case XF_SL_MAX:     c.maxSlPoints = (long)v; break;
      case XF_RR:         c.rr = v; break;
      case XF_LIQ_MIN_RR: c.liqMinRR = v; break;
      case XF_DEVIATION:  c.deviationPoints = (int)v; break;
      case XF_DELAY:      c.maxDelaySeconds = (int)v; break;
     }
  }

bool ExecConfigEqual(const ExecConfig &a, const ExecConfig &b)
  {
   if(a.lotMode != b.lotMode || a.tpMode != b.tpMode)
      return(false);
   for(int f = 0; f < XF_COUNT; f++)
      if(ExecFieldGet(a, f) != ExecFieldGet(b, f))
         return(false);
   return(true);
  }

//+------------------------------------------------------------------+
//| Única validación de estos parámetros (inputs, panel y archivo).    |
//| Devuelve la regla incumplida ("" = válido) y el campo.             |
//+------------------------------------------------------------------+
string ExecConfigError(const ExecConfig &c, const double step, const double minLot, const double maxLot, int &field)
  {
   field = XF_RR;
   if(!(c.rr > 0.0))
      return("debe ser > 0");
   field = XF_LIQ_MIN_RR;
   if(!(c.liqMinRR >= 0.0))
      return("debe ser >= 0");
   field = XF_RISK;
   if(!ValidRiskPercent(c.riskPercent))
      return("debe estar en (0, 100]");
   field = XF_SL_BUFFER;
   if(c.bufferPoints < 0)
      return("debe ser >= 0");
   field = XF_SL_MAX;
   if(c.maxSlPoints < 0)
      return("debe ser >= 0");
   field = XF_DEVIATION;
   if(c.deviationPoints < 0)
      return("debe ser >= 0");
   field = XF_DELAY;
   if(c.maxDelaySeconds < 0)
      return("debe ser >= 0");
   if(c.lotMode == LOT_FIXED)
     {
      field = XF_MAX_RISK;
      if(!ValidMaxRiskPercent(c.maxRiskPercent))
         return(StringFormat("debe estar en (0, %.0f]", RISK_MAX_RISK_CEILING));
      field = XF_FIXED_LOT;
      if(!ValidFixedLot(c.fixedLot, step, minLot, maxLot))
         return(StringFormat("mín %.2f, paso %.2f, máx %.2f", minLot, step, maxLot));
     }
   field = XF_NONE;
   return("");
  }

//+------------------------------------------------------------------+
//| Texto <-> valor. Solo dígitos y un separador decimal: "abc", "",  |
//| "-1" o "1.2.3" se rechazan, nunca se interpretan como otro número. |
//+------------------------------------------------------------------+
bool ExecFieldParse(const int f, const string text, double &v)
  {
   string t = text;
   StringTrimLeft(t);
   StringTrimRight(t);
   StringReplace(t, ",", ".");
   const int n = StringLen(t);
   if(n < 1 || n > 9)
      return(false);
   int dots = 0, digits = 0;
   for(int i = 0; i < n; i++)
     {
      const ushort ch = StringGetCharacter(t, i);
      if(ch == '.')
         dots++;
      else if(ch >= '0' && ch <= '9')
         digits++;
      else
         return(false);
     }
   if(digits == 0 || dots > (ExecFieldIsInteger(f) ? 0 : 1))
      return(false);
   v = StringToDouble(t);
   return(true);
  }

string ExecFieldText(const int f, const double v)
  {
   if(ExecFieldIsInteger(f))
      return(DoubleToString(v, 0));
   string s = DoubleToString(v, 6);                   // mínimo 2 decimales, sin ceros sobrantes
   while(StringLen(s) - StringFind(s, ".") > 3 && StringGetCharacter(s, StringLen(s) - 1) == '0')
      s = StringSubstr(s, 0, StringLen(s) - 1);
   return(s);
  }

string ExecConfigText(const ExecConfig &c)
  {
   string s = (c.lotMode == LOT_FIXED) ? "Lote fijo " + ExecFieldText(XF_FIXED_LOT, c.fixedLot) + ", tope " +
              ExecFieldText(XF_MAX_RISK, c.maxRiskPercent) + "%" : "Riesgo " + ExecFieldText(XF_RISK, c.riskPercent) + "%";
   s += StringFormat(" | SL buffer %I64d, máx %s", c.bufferPoints, c.maxSlPoints > 0 ? IntegerToString(c.maxSlPoints) : "sin");
   s += (c.tpMode == TP_FIXED_RR) ? " | TP " + ExecFieldText(XF_RR, c.rr) + " R"
                                  : " | TP liquidez, mín " + ExecFieldText(XF_LIQ_MIN_RR, c.liqMinRR) + " R";
   return(s + StringFormat(" | desv %d pts, retraso %d s", c.deviationPoints, c.maxDelaySeconds));
  }

//+------------------------------------------------------------------+
//| Archivo (Common\Files, compartido con los agentes locales)        |
//+------------------------------------------------------------------+
string ExecConfigSerialize(const ExecConfig &c, const string inputsKey)
  {
   string s = "format=" + EXEC_CONFIG_FORMAT + "\n" + StringFormat("lot_mode=%d\ntp_mode=%d\n", (int)c.lotMode, (int)c.tpMode);
   for(int f = 0; f < XF_COUNT; f++)
      s += ExecFieldInput(f) + "=" + StringFormat("%.17g", ExecFieldGet(c, f)) + "\n";
   return(s + "inputs=" + inputsKey + "\nend=1\n");
  }

//--- todo o nada: si falta una clave o un valor no es un número, no se usa el archivo
bool ExecConfigDeserialize(const string text, ExecConfig &out, string &inputsKey)
  {
   string lines[];
   const int n = StringSplit(text, '\n', lines);
   ExecConfig c;
   ZeroMemory(c);
   bool seen[XF_COUNT];
   ArrayInitialize(seen, false);
   bool okFormat = false, okLot = false, okTp = false, okEnd = false;
   inputsKey = "";
   for(int i = 0; i < n; i++)
     {
      string ln = lines[i];
      StringReplace(ln, "\r", "");
      const int p = StringFind(ln, "=");
      if(p <= 0)
         continue;
      const string k = StringSubstr(ln, 0, p), v = StringSubstr(ln, p + 1);
      if(k == "format")
         okFormat = (v == EXEC_CONFIG_FORMAT);
      else if(k == "end")
         okEnd = true;
      else if(k == "inputs")
         inputsKey = v;
      else if(k == "lot_mode" || k == "tp_mode")
        {
         if(v != "0" && v != "1")
            return(false);
         if(k == "lot_mode")
           {
            c.lotMode = (v == "1") ? LOT_FIXED : LOT_RISK_PERCENT;
            okLot = true;
           }
         else
           {
            c.tpMode = (v == "1") ? TP_NEXT_LIQUIDITY : TP_FIXED_RR;
            okTp = true;
           }
        }
      else
         for(int f = 0; f < XF_COUNT; f++)
            if(k == ExecFieldInput(f))
              {
               const ushort ch = (StringLen(v) > 0) ? StringGetCharacter(v, 0) : 0;
               if(ch < '0' || ch > '9')
                  return(false);
               ExecFieldSet(c, f, StringToDouble(v));
               seen[f] = true;
              }
     }
   for(int f = 0; f < XF_COUNT; f++)
      if(!seen[f])
         return(false);
   if(!okFormat || !okLot || !okTp || !okEnd)
      return(false);
   out = c;
   return(true);
  }

//--- se escribe en un temporal y se renombra: un corte nunca deja el archivo a medias
bool ExecConfigSave(const string file, const ExecConfig &c, const string inputsKey)
  {
   const string path = EXEC_CONFIG_FOLDER + "\\" + file, tmp = path + ".tmp";
   const int h = FileOpen(tmp, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h == INVALID_HANDLE)
      return(false);
   FileWriteString(h, ExecConfigSerialize(c, inputsKey));
   FileClose(h);
   return(FileMove(tmp, FILE_COMMON, path, FILE_COMMON | FILE_REWRITE));
  }

bool ExecConfigLoad(const string file, ExecConfig &c, string &inputsKey, bool &exists)
  {
   const string path = EXEC_CONFIG_FOLDER + "\\" + file;
   exists = FileIsExist(path, FILE_COMMON);
   if(!exists)
      return(false);
   const int h = FileOpen(path, FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON | FILE_SHARE_READ);
   if(h == INVALID_HANDLE)
      return(false);
   string s = "";
   while(!FileIsEnding(h))
      s += FileReadString(h) + "\n";
   FileClose(h);
   return(ExecConfigDeserialize(s, c, inputsKey));
  }

#endif // SMARTMONEYEA_EXECCONFIG_MQH
//+------------------------------------------------------------------+
