//+------------------------------------------------------------------+
//|                                            VisualDiagnostics.mqh |
//|                                               SmartMoneyEA v0.13.0|
//|                                                                  |
//|  Diagnóstico visual (definitions.md §14.8): dibuja los elementos   |
//|  de CDiagModel y el panel multi-timeframe. SOLO LECTURA.           |
//|  Un objeto por evento, con nombre fijo: se crea una vez, se        |
//|  actualiza si cambia y se borra al salir del historial. Al cambiar |
//|  de timeframe se conserva todo y solo cambia qué se muestra.       |
//+------------------------------------------------------------------+
#ifndef SMARTMONEYEA_VISUALDIAGNOSTICS_MQH
#define SMARTMONEYEA_VISUALDIAGNOSTICS_MQH

#include <Generic\HashMap.mqh>
#include "VisualModel.mqh"

#define DIAG_OBJ_PREFIX  "SMEA_DGO_"
#define DIAG_PNL_PREFIX  "SMEA_DGP_"
#define DIAG_PNL_W       332
#define DIAG_PNL_LINE_H  15
#define DIAG_PNL_LINES   16
#define DIAG_MIN_US      200000        // reloj real mínimo entre dos actualizaciones
#define DIAG_TABS_MIN_US 1000000       // ídem para las pestañas del Tester (y nunca más del 5 % del tiempo)
#define DIAG_AHEAD_BARS  8             // lo vigente se prolonga estas velas a la derecha
#define DIAG_INDICATOR   "SmartMoneyEA\\SmartMoneyDiag"

string DiagGlyph(const ENUM_DIAG_STATE s)
  {
   return(s == DS_WAIT ? "WAIT" : (s == DS_INVALID || s == DS_REJECTED ? "✗" : "✓"));
  }

class CVisualDiagnostics
  {
private:
   struct Drawn
     {
      DiagItem       it;
      datetime       end;
      long           gen;
     };
   DiagConfig        m_cfg;
   CDiagModel        m_model;
   bool              m_created;
   long              m_chart;
   string            m_symbol;
   int               m_digits;
   bool              m_tester;
   Drawn             m_draw[];
   int               m_drawn;
   CHashMap<string, int> m_index;
   long              m_gen;
   long              m_stamp;
   datetime          m_bar;
   ENUM_TIMEFRAMES   m_view;
   ulong             m_last;
   string            m_txt[DIAG_PNL_LINES + 24];  // textos ya escritos en el panel
   color             m_clr[DIAG_PNL_LINES + 24];
   int               m_tabs[DIAG_TF_COUNT];
   bool              m_hasTabs;
   long              m_seq;
   bool              m_tabsDue;                   // hay cambios sin enviar a las pestañas
   ulong             m_tabsNext;                  // no antes de este instante
   ulong             m_usMain, m_usTabs;          // tiempo gastado (se informa al terminar el test)
   int               m_nTabs;

   bool              SameSymbol(void) const { return(ChartSymbol(m_chart) == m_symbol); }
   void              Ensure(const string name, const ENUM_OBJECT type);
   void              Put(const DiagItem &d, const datetime end);
   void              Text(const string name, const DiagItem &d, const datetime t, const double p, const ENUM_ANCHOR_POINT anchor);
   void              Erase(const string id);
   void              Sync(const bool force);
   bool              CreatePanel(void);
   void              PanelLabel(const int i, const int x, const int y, const int size);
   void              PanelText(const int i, const string text, const color c);
   void              UpdatePanel(void);
   void              OpenTabs(void);
   void              WriteTabs(void);

public:
                     CVisualDiagnostics(void);
                    ~CVisualDiagnostics(void) {}
   CDiagModel       *Model(void) { return(GetPointer(m_model)); }
   bool              Create(const long chart, const string symbol, const int digits, const DiagConfig &cfg);
   bool              Created(void) const { return(m_created); }
   void              Update(const bool force = false);
   void              Destroy(void);
   int               Items(void) const { return(m_drawn); }
   int               Objects(void) const { return(ObjectsCount(DIAG_OBJ_PREFIX)); }
   int               ObjectsCount(const string prefix) const;
  };

CVisualDiagnostics::CVisualDiagnostics(void)
   : m_created(false), m_chart(0), m_symbol(""), m_digits(0), m_tester(false), m_drawn(0), m_gen(0), m_stamp(-1), m_bar(0),
     m_view(PERIOD_CURRENT), m_last(0), m_hasTabs(false), m_seq(0), m_tabsDue(false), m_tabsNext(0),
     m_usMain(0), m_usTabs(0), m_nTabs(0)
  {
   ZeroMemory(m_cfg);
   ArrayInitialize(m_tabs, INVALID_HANDLE);
   ArrayInitialize(m_clr, clrNONE);
  }

bool CVisualDiagnostics::Create(const long chart, const string symbol, const int digits, const DiagConfig &cfg)
  {
   m_chart  = chart;
   m_symbol = symbol;
   m_digits = digits;
   m_cfg    = cfg;
   m_tester = (bool)MQLInfoInteger(MQL_TESTER);
   //--- restos de una sesión anterior (cierre brusco del terminal)
   ObjectsDeleteAll(m_chart, DIAG_OBJ_PREFIX);
   ObjectsDeleteAll(m_chart, DIAG_PNL_PREFIX);
   ArrayFree(m_draw);
   m_drawn = 0;
   m_index.Clear();
   m_stamp = -1;
   m_bar   = 0;
   m_last  = 0;
   m_view  = ChartPeriod(m_chart);
   for(int i = 0; i < ArraySize(m_txt); i++)
     {
      m_txt[i] = "";
      m_clr[i] = clrNONE;
     }
   if(m_cfg.panel && !CreatePanel())
      return(false);
   m_hasTabs = false;
   m_tabsDue = false;
   if(m_tester && m_cfg.testerTabs)
      OpenTabs();
   m_created = true;
   return(true);
  }

void CVisualDiagnostics::Destroy(void)
  {
   if(!m_created)
      return;
   m_created = false;
   if(m_tester)
      PrintFormat("SmartMoneyEA - VISUAL: %.1f s en el gráfico, %.1f s en %d envíos a las pestañas", m_usMain / 1e6, m_usTabs / 1e6, m_nTabs);
   if(m_tester)                                      // al terminar el test, el dibujo se queda para revisarlo
      return;
   ObjectsDeleteAll(m_chart, DIAG_OBJ_PREFIX);
   ObjectsDeleteAll(m_chart, DIAG_PNL_PREFIX);
   ArrayFree(m_draw);
   m_drawn = 0;
   m_index.Clear();
   ChartRedraw(m_chart);
  }

int CVisualDiagnostics::ObjectsCount(const string prefix) const
  {
   int n = 0;
   for(int i = ObjectsTotal(m_chart) - 1; i >= 0; i--)
      if(StringFind(ObjectName(m_chart, i), prefix) == 0)
         n++;
   return(n);
  }

//+------------------------------------------------------------------+
//| Se puede llamar en cada tick y en cada timer: sin nada nuevo no    |
//| recorre motores ni toca objetos, y como mucho actúa 5 veces/s.     |
//+------------------------------------------------------------------+
void CVisualDiagnostics::Update(const bool force)
  {
   if(!m_created)
      return;
   const ulong now = GetMicrosecondCount();
   if(!force && m_last != 0 && now - m_last < DIAG_MIN_US)
      return;
   m_last = now;
   const ENUM_TIMEFRAMES view = ChartPeriod(m_chart);
   const long stamp = m_model.Stamp();
   const datetime bar = iTime(m_symbol, view, 0);
   if(force || stamp != m_stamp || bar != m_bar || view != m_view)
     {
      const bool redo = force || view != m_view;
      const bool rebuilt = force || stamp != m_stamp;
      m_stamp = stamp;
      m_bar   = bar;
      m_view  = view;
      if(rebuilt)
         m_model.Build(SymbolInfoDouble(m_symbol, SYMBOL_BID));
      Sync(redo);
      m_tabsDue = m_tabsDue || rebuilt;
     }
   if(m_cfg.panel)
      UpdatePanel();
   ChartRedraw(m_chart);
   const ulong t = GetMicrosecondCount();
   m_usMain += t - now;
   if(m_hasTabs && m_tabsDue && (force || t >= m_tabsNext))
     {
      WriteTabs();
      m_tabsDue = false;
      const ulong cost = GetMicrosecondCount() - t;
      m_usTabs  += cost;
      m_nTabs++;
      m_tabsNext = t + MathMax((ulong)DIAG_TABS_MIN_US, cost * 20);
     }
  }

void CVisualDiagnostics::Sync(const bool force)
  {
   m_gen++;
   const int bit = DiagViewBit(m_view);
   const datetime ahead = m_bar + DIAG_AHEAD_BARS * PeriodSeconds(m_view);
   const int n = SameSymbol() ? m_model.Count() : 0;     // los precios de otro símbolo no se dibujan
   for(int i = 0; i < n; i++)
     {
      DiagItem d;
      m_model.Get(i, d);
      if((d.mask & bit) == 0)
         continue;
      const datetime end = (d.t2 == 0) ? ahead : d.t2;
      int k = -1;
      if(!m_index.TryGetValue(d.id, k))
        {
         k = m_drawn++;
         if(k >= ArraySize(m_draw))
            ArrayResize(m_draw, k + 128);
         m_index.Add(d.id, k);
         Put(d, end);
        }
      else if(force || m_draw[k].end != end || !DiagSame(m_draw[k].it, d))
         Put(d, end);
      m_draw[k].it  = d;
      m_draw[k].end = end;
      m_draw[k].gen = m_gen;
     }
   for(int k = m_drawn - 1; k >= 0; k--)
     {
      if(m_draw[k].gen == m_gen)
         continue;
      Erase(m_draw[k].it.id);
      m_index.Remove(m_draw[k].it.id);
      m_drawn--;
      if(k != m_drawn)
        {
         m_draw[k] = m_draw[m_drawn];
         m_index.TrySetValue(m_draw[k].it.id, k);
        }
     }
  }

void CVisualDiagnostics::Erase(const string id)
  {
   ObjectDelete(m_chart, DIAG_OBJ_PREFIX + id);
   ObjectDelete(m_chart, DIAG_OBJ_PREFIX + id + "_t");
  }

void CVisualDiagnostics::Ensure(const string name, const ENUM_OBJECT type)
  {
   if(ObjectFind(m_chart, name) >= 0)
      return;
   ObjectCreate(m_chart, name, type, 0, 0, 0.0);
   ObjectSetInteger(m_chart, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(m_chart, name, OBJPROP_HIDDEN, true);
   ObjectSetInteger(m_chart, name, OBJPROP_BACK, true);      // al fondo: nunca tapa los paneles
  }

void CVisualDiagnostics::Text(const string name, const DiagItem &d, const datetime t, const double p, const ENUM_ANCHOR_POINT anchor)
  {
   Ensure(name, OBJ_TEXT);
   ObjectMove(m_chart, name, 0, t, p);
   ObjectSetString(m_chart, name, OBJPROP_TEXT, d.text);
   ObjectSetString(m_chart, name, OBJPROP_FONT, "Segoe UI");
   ObjectSetInteger(m_chart, name, OBJPROP_FONTSIZE, d.strong ? 8 : 7);
   ObjectSetInteger(m_chart, name, OBJPROP_ANCHOR, anchor);
   ObjectSetInteger(m_chart, name, OBJPROP_COLOR, DiagPalette(DiagColorIndex(d.cls, d.dir, d.state)));
   ObjectSetString(m_chart, name, OBJPROP_TOOLTIP, d.tip);
  }

void CVisualDiagnostics::Put(const DiagItem &d, const datetime end)
  {
   const string n = DIAG_OBJ_PREFIX + d.id, tn = n + "_t";
   const color c = DiagPalette(DiagColorIndex(d.cls, d.dir, d.state));
   const datetime at = (d.t2 == 0) ? m_bar : end;     // rótulo de lo vigente: en la vela actual, siempre a la vista
   switch(d.shape)
     {
      case DSH_SEGMENT:
        {
         Ensure(n, OBJ_TREND);
         ObjectMove(m_chart, n, 0, d.t1, d.p1);
         ObjectMove(m_chart, n, 1, end, d.p2);
         ObjectSetInteger(m_chart, n, OBJPROP_RAY_RIGHT, false);
         ObjectSetInteger(m_chart, n, OBJPROP_COLOR, c);
         const bool level = (d.cls == DC_LEVEL_ENTRY || d.cls == DC_LEVEL_SL || d.cls == DC_LEVEL_TP);
         ObjectSetInteger(m_chart, n, OBJPROP_STYLE, d.cls == DC_LINK || d.cls == DC_LIQ ? STYLE_DOT : (d.cls == DC_BOS || d.cls == DC_STRUCT_LEVEL ? STYLE_DASH : STYLE_SOLID));
         ObjectSetInteger(m_chart, n, OBJPROP_WIDTH, level || (d.strong && d.cls != DC_LINK) ? 2 : 1);
         ObjectSetString(m_chart, n, OBJPROP_TOOLTIP, d.tip);
         if(d.text == "")
            break;
         const bool up = (d.cls == DC_CHOCH || d.cls == DC_BOS) ? d.dir > 0 : d.p1 >= SymbolInfoDouble(m_symbol, SYMBOL_BID);
         Text(tn, d, at, d.p2, up || level ? ANCHOR_RIGHT_LOWER : ANCHOR_RIGHT_UPPER);
         break;
        }
      case DSH_ZONE:
        {
         Ensure(n, OBJ_RECTANGLE);
         ObjectMove(m_chart, n, 0, d.t1, d.p1);
         ObjectMove(m_chart, n, 1, end, d.p2);
         ObjectSetInteger(m_chart, n, OBJPROP_COLOR, c);
         ObjectSetInteger(m_chart, n, OBJPROP_FILL, d.state == DS_DETECTED);   // activa: rellena; mitigada o invalidada: contorno
         ObjectSetInteger(m_chart, n, OBJPROP_STYLE, d.state == DS_INVALID ? STYLE_DOT : STYLE_SOLID);
         ObjectSetInteger(m_chart, n, OBJPROP_WIDTH, d.strong && d.state != DS_DETECTED ? 2 : 1);
         ObjectSetString(m_chart, n, OBJPROP_TOOLTIP, d.tip);
         Text(tn, d, at, d.dir > 0 ? d.p2 : d.p1, d.dir > 0 ? ANCHOR_RIGHT_UPPER : ANCHOR_RIGHT_LOWER);
         break;
        }
      case DSH_MARK:
        {
         Ensure(n, OBJ_ARROW);
         ObjectMove(m_chart, n, 0, d.t1, d.p1);
         const bool tri = (d.cls == DC_ENTRY);
         ObjectSetInteger(m_chart, n, OBJPROP_ARROWCODE, tri ? (d.dir > 0 ? 233 : 234) : 159);
         ObjectSetInteger(m_chart, n, OBJPROP_ANCHOR, d.dir > 0 ? ANCHOR_TOP : ANCHOR_BOTTOM);
         ObjectSetInteger(m_chart, n, OBJPROP_COLOR, c);
         ObjectSetInteger(m_chart, n, OBJPROP_WIDTH, tri ? 1 : (d.strong ? 3 : 2));
         ObjectSetString(m_chart, n, OBJPROP_TOOLTIP, d.tip);
         Text(tn, d, d.t1, d.p1, d.dir > 0 ? ANCHOR_RIGHT_UPPER : ANCHOR_RIGHT_LOWER);
         break;
        }
      case DSH_TEXT:
         Text(tn, d, d.t1, d.p1, d.dir > 0 ? ANCHOR_LOWER : ANCHOR_UPPER);
         break;
     }
  }

//+------------------------------------------------------------------+
//| Panel multi-timeframe (esquina superior derecha)                  |
//+------------------------------------------------------------------+
void CVisualDiagnostics::PanelLabel(const int i, const int x, const int y, const int size)
  {
   const string n = DIAG_PNL_PREFIX + IntegerToString(i, 2, '0');
   ObjectCreate(m_chart, n, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(m_chart, n, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
   ObjectSetInteger(m_chart, n, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
   ObjectSetInteger(m_chart, n, OBJPROP_XDISTANCE, 10 + DIAG_PNL_W - x);
   ObjectSetInteger(m_chart, n, OBJPROP_YDISTANCE, 18 + y);
   ObjectSetInteger(m_chart, n, OBJPROP_FONTSIZE, size);
   ObjectSetString(m_chart, n, OBJPROP_FONT, "Consolas");
   ObjectSetInteger(m_chart, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(m_chart, n, OBJPROP_HIDDEN, true);
   ObjectSetInteger(m_chart, n, OBJPROP_ZORDER, 10);
   ObjectSetString(m_chart, n, OBJPROP_TEXT, " ");
  }

void CVisualDiagnostics::PanelText(const int i, const string text, const color c)
  {
   if(m_txt[i] == text && m_clr[i] == c)
      return;
   m_txt[i] = text;
   m_clr[i] = c;
   const string n = DIAG_PNL_PREFIX + IntegerToString(i, 2, '0');
   ObjectSetString(m_chart, n, OBJPROP_TEXT, text == "" ? " " : text);
   ObjectSetInteger(m_chart, n, OBJPROP_COLOR, c);
  }

//--- etiquetas: 0 título; 1-18 filas (timeframe, nombre, valor); 19-22 depuración; 23 cabecera de la cadena; 24-31 eslabones; 32 nota
bool CVisualDiagnostics::CreatePanel(void)
  {
   const string bg = DIAG_PNL_PREFIX + "bg";
   if(!ObjectCreate(m_chart, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0))
      return(false);
   ObjectSetInteger(m_chart, bg, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
   ObjectSetInteger(m_chart, bg, OBJPROP_XDISTANCE, 10 + DIAG_PNL_W);
   ObjectSetInteger(m_chart, bg, OBJPROP_YDISTANCE, 18);
   ObjectSetInteger(m_chart, bg, OBJPROP_XSIZE, DIAG_PNL_W);
   ObjectSetInteger(m_chart, bg, OBJPROP_YSIZE, 20 + DIAG_PNL_LINES * DIAG_PNL_LINE_H);
   ObjectSetInteger(m_chart, bg, OBJPROP_BGCOLOR, C'24,28,36');
   ObjectSetInteger(m_chart, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(m_chart, bg, OBJPROP_COLOR, C'70,80,96');
   ObjectSetInteger(m_chart, bg, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(m_chart, bg, OBJPROP_HIDDEN, true);
   ObjectSetInteger(m_chart, bg, OBJPROP_ZORDER, 5);
   int y = 5;
   PanelLabel(0, 8, y, 9);
   y += 3;
   for(int i = 0; i < DIAG_TF_COUNT; i++)
     {
      y += DIAG_PNL_LINE_H;
      PanelLabel(1 + i * 3, 8, y, 8);
      PanelLabel(2 + i * 3, 36, y, 8);
      PanelLabel(3 + i * 3, 104, y, 8);
     }
   y += 3;
   for(int i = 19; i <= 22; i++)
     {
      y += DIAG_PNL_LINE_H;
      PanelLabel(i, 8, y, 8);
     }
   y += 3;
   y += DIAG_PNL_LINE_H;
   PanelLabel(23, 8, y, 8);
   for(int i = 0; i < DIAG_STEPS; i++)
      PanelLabel(24 + i, 8 + (i % 3) * 106, y + (1 + i / 3) * DIAG_PNL_LINE_H, 8);
   PanelLabel(32, 8, y + 4 * DIAG_PNL_LINE_H, 8);
   return(true);
  }

void CVisualDiagnostics::UpdatePanel(void)
  {
   const color dim = C'150,160,175', ok = C'110,200,140', warn = C'240,180,70', bad = C'240,100,90', info = C'120,180,235';
   DiagPanelData p;
   m_model.GetPanel(p);
   PanelText(0, "SMARTMONEYEA — DIAGNÓSTICO", clrWhite);
   const int cur = DiagViewBit(m_view);
   for(int i = 0; i < DIAG_TF_COUNT; i++)
     {
      const ENUM_DIAG_STATE s = p.rows[i].state;
      const bool here = ((cur >> i) & 1) != 0;
      PanelText(1 + i * 3, DiagTfName(DiagTf(i)), here ? clrWhite : dim);
      PanelText(2 + i * 3, p.rows[i].name, here ? clrWhite : dim);
      PanelText(3 + i * 3, p.rows[i].value, s == DS_WAIT ? dim : (s == DS_INVALID || s == DS_REJECTED ? bad : (s == DS_DETECTED ? info : ok)));
     }
   PanelText(19, StringFormat("%s  gráfico %s  %s", m_symbol, DiagTfName(m_view), TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS)), clrGainsboro);
   PanelText(20, "Precio " + DoubleToString(SymbolInfoDouble(m_symbol, SYMBOL_BID), m_digits) + "  Filtro HTF: " + p.htfMode, dim);
   PanelText(21, "Último: " + p.last.text + (p.last.dir != 0 ? " " + DiagArrow(p.last.dir) : ""), p.last.dir > 0 ? ok : (p.last.dir < 0 ? bad : dim));
   PanelText(22, p.last.time == 0 ? "" : StringFormat("        %s a las %s", DoubleToString(p.last.price, m_digits), TimeToString(p.last.time, TIME_DATE | TIME_MINUTES)), dim);
   string head = "CADENA: ninguna";
   if(p.chain.has)
      head = "CADENA " + DiagSide(p.chain.dir) + (p.chain.setupId > 0 ? StringFormat(" #%d", p.chain.setupId) : "") + "  Sweep " +
             DiagTfName(p.chain.sweepTf) + (p.chain.open ? "  EN CURSO" : "  TERMINADA");
   PanelText(23, head, p.chain.open ? clrWhite : clrGainsboro);
   for(int i = 0; i < DIAG_STEPS; i++)
     {
      const ENUM_DIAG_STATE s = p.chain.st[i];
      PanelText(24 + i, DiagStepName(i) + " " + DiagGlyph(s), s == DS_WAIT ? dim : (s == DS_INVALID || s == DS_REJECTED ? bad : ok));
     }
   PanelText(32, p.chain.note, warn);
  }

//+------------------------------------------------------------------+
//| Tester visual: su gráfico no permite cambiar de timeframe. Cada    |
//| iCustom de otro timeframe abre una pestaña, y SmartMoneyDiag pinta |
//| en ella lo mismo (los objetos no llegan a esas pestañas).          |
//+------------------------------------------------------------------+
void CVisualDiagnostics::OpenTabs(void)
  {
   m_hasTabs = false;
   for(int i = 0; i < DIAG_TF_COUNT; i++)
     {
      m_tabs[i] = INVALID_HANDLE;
      if(DiagTf(i) == m_view)
         continue;
      m_tabs[i] = iCustom(m_symbol, DiagTf(i), DIAG_INDICATOR);
      if(m_tabs[i] == INVALID_HANDLE)
        {
         PrintFormat("SmartMoneyEA - VISUAL: sin pestañas de otros timeframes en el tester (falta compilar %s, error %d)", DIAG_INDICATOR, GetLastError());
         return;
        }
      m_hasTabs = true;
     }
  }

void CVisualDiagnostics::WriteTabs(void)
  {
   const int f = FileOpen(DIAG_FILE, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ);
   if(f == INVALID_HANDLE)
      return;
   DiagItem d;
   for(int i = 0; i < m_model.Count(); i++)
     {
      m_model.Get(i, d);
      FileWriteString(f, DiagEncode(d) + "\n");
     }
   FileClose(f);
   GlobalVariableSet(DIAG_SEQ, (double)++m_seq);
   //--- el tester solo recalcula un indicador cuando alguien lee sus datos
   double v[];
   for(int i = 0; i < DIAG_TF_COUNT; i++)
      if(m_tabs[i] != INVALID_HANDLE)
         CopyBuffer(m_tabs[i], 0, 0, 1, v);
  }

#endif // SMARTMONEYEA_VISUALDIAGNOSTICS_MQH
//+------------------------------------------------------------------+
