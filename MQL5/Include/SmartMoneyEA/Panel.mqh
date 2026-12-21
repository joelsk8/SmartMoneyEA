//+------------------------------------------------------------------+
//|                                                        Panel.mqh |
//|                                               SmartMoneyEA v0.11.0|
//|                                                                  |
//|  Panel del gráfico (definitions.md §14.6). SOLO LECTURA: muestra   |
//|  un EntryStatus que rellena CEntryFeed y ofrece un único control,  |
//|  pausar / reanudar las entradas nuevas. No lee motores ni velas,   |
//|  no decide nada y nunca puede activar el trading.                  |
//|  Objetos simples (rectángulo, etiquetas, botón) con prefijo propio |
//|  en la esquina inferior izquierda (no tapa las velas recientes).    |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_PANEL_MQH
#define SMARTMONEYEA_PANEL_MQH

#include "EntryFeed.mqh"

#define PANEL_PREFIX      "SMEA_PNL_"
#define PANEL_LINES       13
#define PANEL_W           360
#define PANEL_LINE_H      16
#define PANEL_H           (8 + PANEL_LINES * PANEL_LINE_H + 34)
#define PANEL_MAX_CHARS   57      // caracteres de Consolas 8 que caben en una línea (OBJ_LABEL corta a los 63)
#define PANEL_CONFIRM_MS  5000
#define PANEL_BASELINE_DEPOSIT 10000.0   // depósito de D/T (research/configs/baseline.json)

enum ENUM_PANEL_ACTION
  {
   PANEL_NONE = 0,
   PANEL_PAUSE,
   PANEL_RESUME
  };

enum ENUM_PANEL_SEVERITY
  {
   PSEV_NONE = 0,
   PSEV_INFO,
   PSEV_BLOCK
  };

//+------------------------------------------------------------------+
//| Textos (funciones puras, testeadas en TestRiskSizing)              |
//+------------------------------------------------------------------+
string PanelMoney(const double v, const string ccy)
  {
   return(DoubleToString(v, 2) + " " + ccy);
  }

string PanelStateText(const EntryStatus &st)
  {
   if(!st.trading)
      return("SOLO SEÑALES");
   return(st.paused ? "PAUSADO" : "ACTIVO");
  }

//--- advertencia principal: por qué la última señal no se ejecutó, o el estado del trading
string PanelWarning(const EntryStatus &st, ENUM_PANEL_SEVERITY &sev)
  {
   sev = PSEV_BLOCK;
   if(st.hasSignal)
      switch(st.exec)
        {
         case EXEC_LOT_BELOW_MIN:
            if(st.minLotRiskMoney > 0.0 && st.balance > 0.0)
               return(StringFormat("Lote %.2f = %s (%.2f %% > %.2f %%): sin entrada", st.volMin,
                                   PanelMoney(st.minLotRiskMoney, st.currency), st.minLotRiskMoney / st.balance * 100.0,
                                   st.riskMoney > 0.0 ? st.riskMoney / st.balance * 100.0 : st.riskPercent));   // el de esa señal
            return("Lote por debajo del mínimo del bróker: sin entrada");
         case EXEC_RISK_ABOVE_MAX:
            return(StringFormat("Lote fijo %.2f = %.2f %% > tope %.2f %%: sin entrada", st.lots, st.riskRealPct,
                                st.riskMoney > 0.0 && st.riskRealMoney > 0.0 ? st.riskMoney / st.riskRealMoney * st.riskRealPct : st.maxRiskPercent));
         case EXEC_NO_MARGIN:
            return(StringFormat("Margen %s > libre %s: sin entrada", PanelMoney(st.marginRequired, st.currency),
                                PanelMoney(st.marginFree, st.currency)));
         case EXEC_PAUSED:
            return("Señal descartada: pausa activa");
         case EXEC_ORDER_FAILED:
            return("La orden falló en la ventana de reintento (ver diario)");
         default:
            break;
        }
   sev = PSEV_INFO;
   if(!st.trading)
      return("InpEnableTrading = false: solo señales, sin órdenes");
   if(st.paused)
      return("Pausa activa: no se abren operaciones nuevas");
   sev = PSEV_NONE;
   return("");
  }

//--- aviso de representatividad: con menos balance que D/T se ejecuta un subconjunto no validado
string PanelSubsetNote(const EntryStatus &st)
  {
   if(st.balance >= PANEL_BASELINE_DEPOSIT)
      return("");
   if(st.maxSlPoints > 0)
      return(StringFormat("Subconjunto no validado (bal. < 10 000): SL <= %I64d pts", st.maxSlPoints));
   return("Subconjunto no validado (balance < 10 000)");
  }

string PanelButtonText(const EntryStatus &st, const bool confirming)
  {
   if(!st.trading)
      return("Trading desactivado por input");
   if(st.paused)
      return(confirming ? "Pulsa otra vez para REANUDAR (5 s)" : "Reanudar nuevas entradas");
   return("Pausar nuevas entradas");
  }

//+------------------------------------------------------------------+
class CSmartPanel
  {
private:
   long              m_chart;
   int               m_margin;
   bool              m_created;
   uint              m_confirmUntil;     // GetTickCount() límite de la confirmación de reanudar (0 = no)
   string            m_title;

   string            Name(const string id) const { return(PANEL_PREFIX + id); }
   void              Label(const string id, const int relX, const int relY, const int size, const color clr);
   void              SetText(const string id, const string text, const color clr);

public:
                     CSmartPanel(void) : m_chart(0), m_margin(10), m_created(false), m_confirmUntil(0), m_title("") {}
                    ~CSmartPanel(void) { Destroy(); }
   bool              Create(const long chart, const string title);
   void              Destroy(void);
   bool              Created(void) const { return(m_created); }
   void              Update(const EntryStatus &st);
   //--- clic: Pausar actúa al primer clic; Reanudar exige un segundo clic en PANEL_CONFIRM_MS
   ENUM_PANEL_ACTION Click(const bool trading, const bool paused, const uint nowMs);
   bool              Confirming(const uint nowMs) const { return(m_confirmUntil != 0 && (int)(m_confirmUntil - nowMs) > 0); }
   bool              IsButton(const string objName) const { return(objName == Name("btn")); }
  };

ENUM_PANEL_ACTION CSmartPanel::Click(const bool trading, const bool paused, const uint nowMs)
  {
   if(!trading)
     {
      m_confirmUntil = 0;
      return(PANEL_NONE);
     }
   if(!paused)
     {
      m_confirmUntil = 0;
      return(PANEL_PAUSE);
     }
   if(Confirming(nowMs))
     {
      m_confirmUntil = 0;
      return(PANEL_RESUME);
     }
   m_confirmUntil = nowMs + PANEL_CONFIRM_MS;
   if(m_confirmUntil == 0)
      m_confirmUntil = 1;
   return(PANEL_NONE);
  }

void CSmartPanel::Label(const string id, const int relX, const int relY, const int size, const color clr)
  {
   const string n = Name(id);
   ObjectCreate(m_chart, n, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(m_chart, n, OBJPROP_CORNER, CORNER_LEFT_LOWER);
   ObjectSetInteger(m_chart, n, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
   ObjectSetInteger(m_chart, n, OBJPROP_XDISTANCE, m_margin + relX);
   ObjectSetInteger(m_chart, n, OBJPROP_YDISTANCE, m_margin + PANEL_H - relY);
   ObjectSetInteger(m_chart, n, OBJPROP_FONTSIZE, size);
   ObjectSetString(m_chart, n, OBJPROP_FONT, "Consolas");
   ObjectSetInteger(m_chart, n, OBJPROP_COLOR, clr);
   ObjectSetInteger(m_chart, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(m_chart, n, OBJPROP_HIDDEN, true);
   ObjectSetInteger(m_chart, n, OBJPROP_ZORDER, 10);
   ObjectSetString(m_chart, n, OBJPROP_TEXT, " ");
  }

void CSmartPanel::SetText(const string id, const string text, const color clr)
  {
   const string n = Name(id);
   ObjectSetString(m_chart, n, OBJPROP_TEXT, text == "" ? " " : text);
   ObjectSetInteger(m_chart, n, OBJPROP_COLOR, clr);
  }

bool CSmartPanel::Create(const long chart, const string title)
  {
   Destroy();
   m_chart = chart;
   m_title = title;
   const string bg = Name("bg");
   if(!ObjectCreate(m_chart, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0))
      return(false);
   ObjectSetInteger(m_chart, bg, OBJPROP_CORNER, CORNER_LEFT_LOWER);
   ObjectSetInteger(m_chart, bg, OBJPROP_XDISTANCE, m_margin);
   ObjectSetInteger(m_chart, bg, OBJPROP_YDISTANCE, m_margin + PANEL_H);
   ObjectSetInteger(m_chart, bg, OBJPROP_XSIZE, PANEL_W);
   ObjectSetInteger(m_chart, bg, OBJPROP_YSIZE, PANEL_H);
   ObjectSetInteger(m_chart, bg, OBJPROP_BGCOLOR, C'24,28,36');
   ObjectSetInteger(m_chart, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(m_chart, bg, OBJPROP_COLOR, C'70,80,96');
   ObjectSetInteger(m_chart, bg, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(m_chart, bg, OBJPROP_HIDDEN, true);
   ObjectSetInteger(m_chart, bg, OBJPROP_BACK, false);
   ObjectSetInteger(m_chart, bg, OBJPROP_ZORDER, 5);
   for(int i = 0; i < PANEL_LINES; i++)
      Label(StringFormat("l%02d", i), 8, 6 + i * PANEL_LINE_H, i == 0 ? 9 : 8, clrGainsboro);
   Label("state", PANEL_W - 110, 6, 9, clrSilver);
   const string b = Name("btn");
   ObjectCreate(m_chart, b, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(m_chart, b, OBJPROP_CORNER, CORNER_LEFT_LOWER);
   ObjectSetInteger(m_chart, b, OBJPROP_XDISTANCE, m_margin + 8);
   ObjectSetInteger(m_chart, b, OBJPROP_YDISTANCE, m_margin + PANEL_H - (8 + PANEL_LINES * PANEL_LINE_H));
   ObjectSetInteger(m_chart, b, OBJPROP_XSIZE, PANEL_W - 16);
   ObjectSetInteger(m_chart, b, OBJPROP_YSIZE, 24);
   ObjectSetString(m_chart, b, OBJPROP_FONT, "Segoe UI");
   ObjectSetInteger(m_chart, b, OBJPROP_FONTSIZE, 9);
   ObjectSetInteger(m_chart, b, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(m_chart, b, OBJPROP_HIDDEN, true);
   ObjectSetInteger(m_chart, b, OBJPROP_ZORDER, 20);
   m_created = true;
   return(true);
  }

void CSmartPanel::Destroy(void)
  {
   if(!m_created)
      return;
   ObjectsDeleteAll(m_chart, PANEL_PREFIX);
   m_created = false;
   ChartRedraw(m_chart);
  }

void CSmartPanel::Update(const EntryStatus &st)
  {
   if(!m_created)
      return;
   const uint now = GetTickCount();
   if(m_confirmUntil != 0 && !Confirming(now))
      m_confirmUntil = 0;
   const string ccy = st.currency;
   const color dim = C'150,160,175', ok = C'110,200,140', warn = C'240,180,70', bad = C'240,100,90';
   SetText("l00", m_title, clrWhite);
   SetText("state", PanelStateText(st), !st.trading ? warn : (st.paused ? bad : ok));
   SetText("l01", StringFormat("Balance %s   Equity %s", PanelMoney(st.balance, ccy), PanelMoney(st.equity, ccy)), clrGainsboro);
   if(st.lotMode == LOT_FIXED)
      SetText("l02", StringFormat("Lote fijo %.2f · tope %.2f %% = %s", st.fixedLot, st.maxRiskPercent, PanelMoney(st.budget, ccy)),
              warn);
   else
      SetText("l02", StringFormat("Lote por riesgo %.2f %% = %s", st.riskPercent, PanelMoney(st.budget, ccy)), clrGainsboro);
   SetText("l03", StringFormat("Volumen: mín %.2f · paso %.2f · máx %.2f", st.volMin, st.volStep, st.volMax), dim);
   SetText("l04", st.maxSlPoints > 0 ? StringFormat("SL máx. ejecutable (lote %.2f): %I64d pts", st.sizingLot, st.maxSlPoints)
                                     : StringFormat("SL máx. ejecutable (lote %.2f): ninguno", st.sizingLot), dim);
   SetText("l05", "────────────────────────────────────────", C'70,80,96');
   if(st.hasSignal)
     {
      SetText("l06", StringFormat("Última señal #%d %s %s -> %s", st.setupId, st.direction > 0 ? "BUY" : "SELL",
                                  TimeToString(st.signalTime, TIME_DATE | TIME_MINUTES), ExecStatusToString(st.exec)),
              st.exec == EXEC_OPENED || st.exec == EXEC_SIGNAL_ONLY ? ok : clrGainsboro);
      if(st.quoted)
         SetText("l07", StringFormat("Entrada %s  SL %s  TP %s (%.2f R)", DoubleToString(st.entry, st.digits),
                                     DoubleToString(st.sl, st.digits), DoubleToString(st.tp, st.digits), st.tpR), clrGainsboro);
      else
         SetText("l07", "Sin precio de mercado", dim);
      if(st.lots > 0.0)
         SetText("l08", StringFormat("Lote %.2f   Riesgo real %s = %.2f %%", st.lots, PanelMoney(st.riskRealMoney, ccy),
                                     st.riskRealPct), clrGainsboro);
      else
         SetText("l08", StringFormat("Lote 0   Riesgo permitido %s", PanelMoney(st.riskMoney, ccy)), dim);
     }
   else
     {
      SetText("l06", "Última señal: ninguna desde el arranque", dim);
      SetText("l07", "", dim);
      SetText("l08", "", dim);
     }
   if(st.hasTrade)
      SetText("l09", StringFormat("Posición #%I64u %s · MFE %+.2f R", st.ticket, st.tradeDirection > 0 ? "BUY" : "SELL", st.tradeMfeR),
              ok);
   else
      SetText("l09", "Posición: ninguna", dim);
   SetText("l10", "────────────────────────────────────────", C'70,80,96');
   ENUM_PANEL_SEVERITY sev;
   const string w = PanelWarning(st, sev);
   SetText("l11", w == "" ? "" : "! " + w, sev == PSEV_BLOCK ? bad : warn);
   const string note = PanelSubsetNote(st);
   SetText("l12", note == "" ? "" : "! " + note, warn);
   const string b = Name("btn");
   const bool confirming = Confirming(now);
   ObjectSetString(m_chart, b, OBJPROP_TEXT, PanelButtonText(st, confirming));
   ObjectSetInteger(m_chart, b, OBJPROP_STATE, false);
   ObjectSetInteger(m_chart, b, OBJPROP_COLOR, st.trading ? clrWhite : dim);
   ObjectSetInteger(m_chart, b, OBJPROP_BGCOLOR, !st.trading ? C'50,55,65' : (st.paused ? (confirming ? C'170,110,30' : C'40,110,70')
                                                                                         : C'150,55,50'));
   ObjectSetInteger(m_chart, b, OBJPROP_BORDER_COLOR, C'70,80,96');
   ChartRedraw(m_chart);
  }

#endif // SMARTMONEYEA_PANEL_MQH
//+------------------------------------------------------------------+
