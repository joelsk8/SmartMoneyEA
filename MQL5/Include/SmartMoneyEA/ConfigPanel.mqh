//+------------------------------------------------------------------+
//|                                                  ConfigPanel.mqh |
//|                                               SmartMoneyEA v0.12.0|
//|                                                                  |
//|  Panel de configuración de la entrada (definitions.md §14.7).      |
//|  Edita un BORRADOR de ExecConfig y pide aplicarlo; no aplica ni    |
//|  valida por su cuenta, no lee motores ni velas y no contiene       |
//|  parámetros de detección de señales.                               |
//|  - Gráfico normal: campos OBJ_EDIT (teclado) y eventos.            |
//|  - Tester visual: MT5 descarta lo escrito en un OBJ_EDIT, así que   |
//|    los campos son botones con un teclado numérico en pantalla y se  |
//|    leen por sondeo (también con el test retenido en un tick).       |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_CONFIGPANEL_MQH
#define SMARTMONEYEA_CONFIGPANEL_MQH

#include "ExecConfig.mqh"

#define CFGP_PREFIX   "SMEA_CFG_"
#define CFGP_COL      300      // ancho de una columna
#define CFGP_H        352      // una columna
#define CFGP_H_WIDE   232      // dos columnas (gráficos bajos)
#define CFGP_H_MIN    26
#define CFGP_TOP      16
#define CFGP_TABS     22       // pestañas de gráficos que el tester visual añade después de arrancar
#define CFGP_KEYS     12
#define CFGP_CONFIRM_MS 5000

enum ENUM_CFGP_STATE
  {
   CFGP_APPLIED = 0,         // el borrador es lo que usa el motor
   CFGP_DIRTY,               // cambios sin aplicar
   CFGP_ERROR
  };

class CConfigPanel
  {
private:
   long              m_chart;
   bool              m_created;
   bool              m_tester;           // campos con teclado en pantalla
   bool              m_waiting;          // test retenido hasta APLICAR
   bool              m_live;             // cuenta con trading activo: APLICAR pide confirmación
   bool              m_min;
   bool              m_wide;
   int               m_x;
   int               m_statusTop;        // alto y borde derecho del panel de estado (0 = no hay)
   int               m_statusRight;
   string            m_title;
   double            m_lotStep;
   string            m_text[XF_COUNT];
   ENUM_LOT_MODE     m_lotMode;
   ENUM_TP_MODE      m_tpMode;
   ExecConfig        m_applied;
   ExecConfig        m_defaults;
   int               m_sel;              // campo seleccionado (tester)
   bool              m_fresh;            // la próxima tecla sustituye el texto
   string            m_error;
   int               m_errorField;
   string            m_note;             // confirmación de lo aplicado
   uint              m_confirmUntil;
   string            m_buttons[];

   string            Name(const string id) const { return(CFGP_PREFIX + id); }
   string            KeyText(const int k) const;
   void              Object(const string id, const ENUM_OBJECT type, const int x, const int y, const int w, const int h);
   void              Box(const string id, const int x, const int y, const int w, const int h);
   void              Label(const string id, const int x, const int y, const int size = 8);
   void              Text(const string id, const string text, const color clr, const color bg = clrNONE);
   void              Changed(void);
   void              Build(void);
   int               FieldRow(const int f) const;
   int               FieldCol(const int f) const { return(m_wide && f >= XF_SL_BUFFER && f <= XF_LIQ_MIN_RR ? CFGP_COL : 0); }
   int               Width(void) const { return(m_wide ? 2 * CFGP_COL : CFGP_COL); }
   bool              Layout(void);

public:
                     CConfigPanel(void);
                    ~CConfigPanel(void) { Destroy(); }
   void              Setup(const ExecConfig &applied, const ExecConfig &defaults, const double lotStep, const bool tester, const bool live);
   bool              Create(const long chart, const string title, const int statusTop, const int statusRight);
   void              Destroy(void);
   bool              Created(void) const { return(m_created); }
   void              SetWaiting(const bool w) { m_waiting = w; }
   bool              Waiting(void) const { return(m_waiting); }

   //--- lógica del borrador (testeada en TestConfigPanel)
   bool              Press(const string id, const uint nowMs);      // true = hay que aplicar el borrador
   void              SetFieldText(const int f, const string text);
   string            FieldText(const int f) const { return(m_text[f]); }
   int               Selected(void) const { return(m_sel); }
   bool              Draft(ExecConfig &c, int &badField) const;
   ENUM_CFGP_STATE   State(void) const;
   void              Applied(const ExecConfig &c, const string note);
   void              Fail(const int field, const string msg);
   string            StatusText(void) const;
   bool              Confirming(const uint nowMs) const { return(m_confirmUntil != 0 && (int)(m_confirmUntil - nowMs) > 0); }

   //--- gráfico
   bool              OnObjectClick(const string objName, const uint nowMs);
   bool              OnEndEdit(const string objName);
   bool              Poll(const uint nowMs);                        // tester: botón pulsado desde la última vez
   void              Tick(const uint nowMs);                        // caduca la confirmación
   void              Place(void);                                   // recoloca si cambió el tamaño del gráfico
   void              Render(void);
  };

CConfigPanel::CConfigPanel(void)
   : m_chart(0), m_created(false), m_tester(false), m_waiting(false), m_live(false), m_min(false), m_wide(false), m_x(10),
     m_statusTop(0), m_statusRight(0), m_title(""),
     m_lotStep(0.01), m_lotMode(LOT_RISK_PERCENT), m_tpMode(TP_FIXED_RR), m_sel(XF_NONE), m_fresh(false), m_error(""),
     m_errorField(XF_NONE), m_note(""), m_confirmUntil(0)
  {
   ZeroMemory(m_applied);
   ZeroMemory(m_defaults);
  }

void CConfigPanel::Setup(const ExecConfig &applied, const ExecConfig &defaults, const double lotStep, const bool tester, const bool live)
  {
   m_defaults = defaults;
   m_lotStep  = lotStep;
   m_tester   = tester;
   m_live     = live;
   Applied(applied, "");
  }

//--- el borrador pasa a ser lo aplicado
void CConfigPanel::Applied(const ExecConfig &c, const string note)
  {
   m_applied = c;
   m_lotMode = c.lotMode;
   m_tpMode  = c.tpMode;
   for(int f = 0; f < XF_COUNT; f++)
      m_text[f] = ExecFieldText(f, ExecFieldGet(c, f));
   m_error = "";
   m_errorField = XF_NONE;
   m_note = note;
   m_sel = XF_NONE;
   m_confirmUntil = 0;
  }

void CConfigPanel::Fail(const int field, const string msg)
  {
   m_errorField = field;
   m_error = (field >= 0 ? ExecFieldLabel(field) + ": " : "") + msg;
   m_confirmUntil = 0;
  }

void CConfigPanel::Changed(void)
  {
   m_error = "";
   m_errorField = XF_NONE;
   m_note = "";
   m_confirmUntil = 0;
  }

bool CConfigPanel::Draft(ExecConfig &c, int &badField) const
  {
   ZeroMemory(c);
   c.lotMode = m_lotMode;
   c.tpMode  = m_tpMode;
   for(int f = 0; f < XF_COUNT; f++)
     {
      double v = 0.0;
      if(!ExecFieldParse(f, m_text[f], v))
        {
         badField = f;
         return(false);
        }
      ExecFieldSet(c, f, v);
     }
   badField = XF_NONE;
   return(true);
  }

ENUM_CFGP_STATE CConfigPanel::State(void) const
  {
   if(m_error != "")
      return(CFGP_ERROR);
   ExecConfig c;
   int bad;
   return(Draft(c, bad) && ExecConfigEqual(c, m_applied) ? CFGP_APPLIED : CFGP_DIRTY);
  }

string CConfigPanel::StatusText(void) const
  {
   switch(State())
     {
      case CFGP_ERROR: return("NO APLICADO · " + m_error);
      case CFGP_DIRTY: return("CAMBIOS SIN APLICAR");
      default:         break;
     }
   if(m_waiting)
      return("TEST EN ESPERA: revisa y pulsa APLICAR");
   return(m_note != "" ? m_note : "APLICADO");
  }

void CConfigPanel::SetFieldText(const int f, const string text)
  {
   string t = text;
   StringTrimLeft(t);
   StringTrimRight(t);
   if(f < 0 || f >= XF_COUNT || t == m_text[f])
      return;
   m_text[f] = t;
   Changed();
  }

string CConfigPanel::KeyText(const int k) const
  {
   const string keys[CFGP_KEYS] = { "7", "8", "9", "4", "5", "6", "1", "2", "3", ".", "0", "DEL" };
   return(keys[k]);
  }

//+------------------------------------------------------------------+
//| Pulsación de un control. Solo cambia el borrador.                 |
//+------------------------------------------------------------------+
bool CConfigPanel::Press(const string id, const uint nowMs)
  {
   const string kind = StringSubstr(id, 0, 2);
   const int    n    = (int)StringToInteger(StringSubstr(id, 2));
   if(id == "apply")
     {
      if(m_live && State() != CFGP_APPLIED && !Confirming(nowMs))
        {
         m_confirmUntil = nowMs + CFGP_CONFIRM_MS;
         if(m_confirmUntil == 0)
            m_confirmUntil = 1;
         return(false);
        }
      return(true);
     }
   if(id == "min")
      m_min = !m_min;
   else if(id == "reset")
     {
      m_lotMode = m_defaults.lotMode;
      m_tpMode  = m_defaults.tpMode;
      for(int f = 0; f < XF_COUNT; f++)
         m_text[f] = ExecFieldText(f, ExecFieldGet(m_defaults, f));
      m_sel = XF_NONE;
      Changed();
     }
   else if(id == "lot")
     {
      m_lotMode = (m_lotMode == LOT_FIXED) ? LOT_RISK_PERCENT : LOT_FIXED;
      Changed();
     }
   else if(id == "tp")
     {
      m_tpMode = (m_tpMode == TP_FIXED_RR) ? TP_NEXT_LIQUIDITY : TP_FIXED_RR;
      Changed();
     }
   else if(kind == "f_" && m_tester && n >= 0 && n < XF_COUNT)
     {
      m_sel   = (m_sel == n) ? XF_NONE : n;
      m_fresh = true;
     }
   else if(kind == "k_" && m_sel >= 0 && n >= 0 && n < CFGP_KEYS)
     {
      const string key = KeyText(n);
      string t = m_text[m_sel];
      if(key == "DEL")
         t = StringSubstr(t, 0, MathMax(0, StringLen(t) - 1));
      else if(m_fresh)
         t = key;
      else if(StringLen(t) < 9)
         t += key;
      m_fresh = false;
      SetFieldText(m_sel, t);
     }
   else if((kind == "m_" || kind == "p_") && n >= 0 && n < XF_COUNT)
     {
      const double steps[XF_COUNT] = { 0.25, 0.01, 0.5, 10, 50, 0.25, 0.25, 10, 10 };
      const double step = (n == XF_FIXED_LOT && m_lotStep > 0.0) ? m_lotStep : steps[n];
      double v = 0.0;
      if(!ExecFieldParse(n, m_text[n], v))
         v = ExecFieldGet(m_applied, n);
      const double next = NormalizeDouble(v + (kind == "p_" ? step : -step), 8);
      const bool zeroOk = ExecFieldIsInteger(n) || n == XF_LIQ_MIN_RR;
      if(next > 0.0 || zeroOk)
         SetFieldText(n, ExecFieldText(n, MathMax(0.0, next)));
      m_fresh = true;
     }
   return(false);
  }

//+------------------------------------------------------------------+
//| Objetos                                                           |
//+------------------------------------------------------------------+
void CConfigPanel::Object(const string id, const ENUM_OBJECT type, const int x, const int y, const int w, const int h)
  {
   const string n = Name(id);
   ObjectCreate(m_chart, n, type, 0, 0, 0);
   ObjectSetInteger(m_chart, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(m_chart, n, OBJPROP_XDISTANCE, m_x + x);
   ObjectSetInteger(m_chart, n, OBJPROP_YDISTANCE, CFGP_TOP + y);
   ObjectSetInteger(m_chart, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(m_chart, n, OBJPROP_HIDDEN, true);
   if(type != OBJ_LABEL)
     {
      ObjectSetInteger(m_chart, n, OBJPROP_XSIZE, w);
      ObjectSetInteger(m_chart, n, OBJPROP_YSIZE, h);
     }
   if(type == OBJ_BUTTON || type == OBJ_EDIT)
     {
      ObjectSetString(m_chart, n, OBJPROP_FONT, "Segoe UI");
      ObjectSetInteger(m_chart, n, OBJPROP_FONTSIZE, 8);
      ObjectSetInteger(m_chart, n, OBJPROP_BORDER_COLOR, C'80,92,110');
      ObjectSetInteger(m_chart, n, OBJPROP_ZORDER, 20);
     }
   if(type == OBJ_EDIT)
      ObjectSetInteger(m_chart, n, OBJPROP_ALIGN, ALIGN_CENTER);
   if(type == OBJ_BUTTON)
     {
      const int k = ArraySize(m_buttons);
      ArrayResize(m_buttons, k + 1, 64);
      m_buttons[k] = id;
     }
  }

void CConfigPanel::Box(const string id, const int x, const int y, const int w, const int h)
  {
   Object(id, OBJ_RECTANGLE_LABEL, x, y, w, h);
   ObjectSetInteger(m_chart, Name(id), OBJPROP_BGCOLOR, C'24,28,36');
   ObjectSetInteger(m_chart, Name(id), OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(m_chart, Name(id), OBJPROP_COLOR, C'70,80,96');
   ObjectSetInteger(m_chart, Name(id), OBJPROP_ZORDER, 5);
  }

void CConfigPanel::Label(const string id, const int x, const int y, const int size)
  {
   Object(id, OBJ_LABEL, x, y, 0, 0);
   ObjectSetString(m_chart, Name(id), OBJPROP_FONT, "Segoe UI");
   ObjectSetInteger(m_chart, Name(id), OBJPROP_FONTSIZE, size);
   ObjectSetInteger(m_chart, Name(id), OBJPROP_ZORDER, 10);
  }

void CConfigPanel::Text(const string id, const string text, const color clr, const color bg)
  {
   const string n = Name(id);
   ObjectSetString(m_chart, n, OBJPROP_TEXT, text == "" ? " " : text);
   ObjectSetInteger(m_chart, n, OBJPROP_COLOR, clr);
   if(bg != clrNONE)
      ObjectSetInteger(m_chart, n, OBJPROP_BGCOLOR, bg);
  }

int CConfigPanel::FieldRow(const int f) const
  {
   const int y[XF_COUNT]    = { 60, 80, 100, 138, 158, 198, 218, 242, 262 };
   const int wide[XF_COUNT] = { 60, 80, 100, 40, 60, 100, 120, 124, 144 };
   return(m_wide ? wide[f] : y[f]);
  }

void CConfigPanel::Build(void)
  {
   ObjectsDeleteAll(m_chart, CFGP_PREFIX);
   ArrayResize(m_buttons, 0);
   const int c2 = m_wide ? CFGP_COL : 0;               // x de la columna de SL y TP
   Box("bg", 0, 0, m_min ? CFGP_COL : Width(), m_min ? CFGP_H_MIN : (m_wide ? CFGP_H_WIDE : CFGP_H));
   Label("title", 8, 5, 9);
   Object("min", OBJ_BUTTON, CFGP_COL - 28, 4, 22, 18);
   if(m_min)
      return;
   Label("h1", 8, 25);
   Label("t_lot", 8, 42);
   Object("lot", OBJ_BUTTON, 150, 40, 142, 19);
   Label("h2", 8 + c2, m_wide ? 25 : 122);
   Label("t_tp", 8 + c2, m_wide ? 82 : 180);
   Object("tp", OBJ_BUTTON, 150 + c2, m_wide ? 80 : 178, 142, 19);
   for(int f = 0; f < XF_COUNT; f++)
     {
      const string i = IntegerToString(f);
      const int y = FieldRow(f), x = FieldCol(f);
      Label("l_" + i, x + 8, y + 2);
      Object("m_" + i, OBJ_BUTTON, x + 150, y, 24, 19);
      Object("f_" + i, m_tester ? OBJ_BUTTON : OBJ_EDIT, x + 176, y, 90, 19);
      Object("p_" + i, OBJ_BUTTON, x + 268, y, 24, 19);
     }
   const int foot = m_wide ? 165 : 284;
   Label("use", 8, foot);
   Object("apply", OBJ_BUTTON, 8, foot + 18, 186, 26);
   Object("reset", OBJ_BUTTON, 198, foot + 18, 94, 26);
   Label("status", 8, foot + 47);
   if(m_tester && m_sel >= 0)
     {
      Box("kbg", Width() + 4, 0, 130, 166);
      Label("kt", Width() + 12, 6);
      for(int k = 0; k < CFGP_KEYS; k++)
         Object("k_" + IntegerToString(k), OBJ_BUTTON, Width() + 11 + (k % 3) * 39, 26 + (k / 3) * 34, 37, 32);
     }
  }

bool CConfigPanel::Create(const long chart, const string title, const int statusTop, const int statusRight)
  {
   Destroy();
   m_chart = chart;
   m_title = title;
   m_statusTop   = statusTop;
   m_statusRight = statusRight;
   Layout();
   if(!ObjectCreate(m_chart, Name("bg"), OBJ_RECTANGLE_LABEL, 0, 0, 0))
      return(false);
   m_created = true;
   Build();
   Render();
   return(true);
  }

//+------------------------------------------------------------------+
//| Encima del panel de estado si cabe; si no, a su derecha; y en dos  |
//| columnas si el gráfico es más bajo que el panel. true = cambió.    |
//+------------------------------------------------------------------+
bool CConfigPanel::Layout(void)
  {
   const int height = (int)ChartGetInteger(m_chart, CHART_HEIGHT_IN_PIXELS) - (m_tester && !m_created ? CFGP_TABS : 0);
   if(height <= 0)
      return(false);
   const bool wide = (height < CFGP_TOP + CFGP_H);
   const int  x = (m_statusTop > 0 && height - m_statusTop < CFGP_TOP + (wide ? CFGP_H_WIDE : CFGP_H)) ? m_statusRight + 10 : 10;
   if(wide == m_wide && x == m_x)
      return(false);
   m_wide = wide;
   m_x    = x;
   return(true);
  }

void CConfigPanel::Place(void)
  {
   if(!m_created || !Layout())
      return;
   Build();
   Render();
  }

void CConfigPanel::Destroy(void)
  {
   if(!m_created)
      return;
   ObjectsDeleteAll(m_chart, CFGP_PREFIX);
   m_created = false;
   ChartRedraw(m_chart);
  }

void CConfigPanel::Render(void)
  {
   if(!m_created)
      return;
   //--- los objetos solo se rehacen si cambia la distribución (plegado o teclado en pantalla)
   const bool full = (ObjectFind(m_chart, Name("apply")) >= 0), keys = (ObjectFind(m_chart, Name("kbg")) >= 0);
   if(full == m_min || keys != (!m_min && m_tester && m_sel >= 0))
      Build();
   const color btn = C'52,60,74', dim = C'105,115,130', on = clrWhite, txt = C'205,212,222', head = C'120,170,230';
   const color ok = C'110,200,140', warn = C'240,190,70', bad = C'255,110,100';
   const ENUM_CFGP_STATE st = State();
   Text("title", m_title, clrWhite);
   Text("min", m_min ? "+" : "-", on, btn);
   for(int i = 0; i < ArraySize(m_buttons); i++)
      ObjectSetInteger(m_chart, Name(m_buttons[i]), OBJPROP_STATE, false);
   if(m_min)
     {
      ChartRedraw(m_chart);
      return;
     }
   Text("h1", "LOTE Y RIESGO", head);
   Text("h2", "STOP LOSS Y TAKE PROFIT", head);
   Text("t_lot", "Modo de lote", txt);
   Text("lot", m_lotMode == LOT_FIXED ? "LOTE FIJO" : "RIESGO %", on, C'44,88,140');
   Text("t_tp", "Modo de TP", txt);
   Text("tp", m_tpMode == TP_FIXED_RR ? "RR FIJO" : "SIG. LIQUIDEZ", on, C'44,88,140');
   for(int f = 0; f < XF_COUNT; f++)
     {
      const string i = IntegerToString(f);
      const bool act = ExecFieldActive(f, m_lotMode, m_tpMode);
      Text("l_" + i, ExecFieldLabel(f), act ? txt : dim);
      Text("m_" + i, "-", act ? on : dim, btn);
      Text("p_" + i, "+", act ? on : dim, btn);
      Text("f_" + i, m_text[f] + (m_sel == f ? "_" : ""), act ? on : dim,
           m_errorField == f ? C'130,40,40' : (m_sel == f ? C'110,85,20' : C'12,15,20'));
     }
   const string lot = (m_applied.lotMode == LOT_FIXED) ? ExecFieldText(XF_FIXED_LOT, m_applied.fixedLot) + " lotes (máx " +
                      ExecFieldText(XF_MAX_RISK, m_applied.maxRiskPercent) + "%)" : ExecFieldText(XF_RISK, m_applied.riskPercent) + "%";
   Text("use", "EN USO: " + lot + StringFormat(" · SL +%I64d/%s · TP ", m_applied.bufferPoints,
        m_applied.maxSlPoints > 0 ? IntegerToString(m_applied.maxSlPoints) : "sin máx") +
        (m_applied.tpMode == TP_FIXED_RR ? ExecFieldText(XF_RR, m_applied.rr) + "R" : "liq."), C'150,160,175');
   const bool confirm = (m_confirmUntil != 0);
   Text("apply", confirm ? "CONFIRMAR EN LA CUENTA" : (m_waiting ? "APLICAR E INICIAR" : "APLICAR"), on,
        confirm ? C'170,110,30' : (st == CFGP_APPLIED && !m_waiting ? btn : C'36,125,75'));
   Text("reset", "POR DEFECTO", on, btn);
   Text("status", StatusText(), st == CFGP_ERROR ? bad : (st == CFGP_DIRTY || m_waiting ? warn : ok));
   if(m_tester && m_sel >= 0)
     {
      Text("kt", ExecFieldLabel(m_sel), warn);
      for(int k = 0; k < CFGP_KEYS; k++)
         Text("k_" + IntegerToString(k), KeyText(k), on, btn);
     }
   ChartRedraw(m_chart);
  }

bool CConfigPanel::OnObjectClick(const string objName, const uint nowMs)
  {
   if(!m_created || m_tester || StringFind(objName, CFGP_PREFIX) != 0 || ObjectGetInteger(m_chart, objName, OBJPROP_TYPE) != OBJ_BUTTON)
      return(false);
   const string id = StringSubstr(objName, StringLen(CFGP_PREFIX));
   if(id == "apply")                                  // texto aún no confirmado con Intro
      for(int f = 0; f < XF_COUNT; f++)
         SetFieldText(f, ObjectGetString(m_chart, Name("f_" + IntegerToString(f)), OBJPROP_TEXT));
   const bool apply = Press(id, nowMs);
   Render();
   return(apply);
  }

bool CConfigPanel::OnEndEdit(const string objName)
  {
   if(!m_created || StringFind(objName, CFGP_PREFIX + "f_") != 0)
      return(false);
   SetFieldText((int)StringToInteger(StringSubstr(objName, StringLen(CFGP_PREFIX) + 2)), ObjectGetString(m_chart, objName, OBJPROP_TEXT));
   Render();
   return(true);
  }

bool CConfigPanel::Poll(const uint nowMs)
  {
   if(!m_created)
      return(false);
   for(int i = 0; i < ArraySize(m_buttons); i++)
      if(ObjectGetInteger(m_chart, Name(m_buttons[i]), OBJPROP_STATE))
        {
         const bool apply = Press(m_buttons[i], nowMs);
         Render();
         return(apply);
        }
   return(false);
  }

void CConfigPanel::Tick(const uint nowMs)
  {
   if(m_confirmUntil != 0 && !Confirming(nowMs))
     {
      m_confirmUntil = 0;
      Render();
     }
  }

#endif // SMARTMONEYEA_CONFIGPANEL_MQH
//+------------------------------------------------------------------+
