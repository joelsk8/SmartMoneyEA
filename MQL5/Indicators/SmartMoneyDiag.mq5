//+------------------------------------------------------------------+
//|                                               SmartMoneyDiag.mq5 |
//|                                               SmartMoneyEA v0.13.0|
//|                                                                  |
//|  Pestañas de otros timeframes en el Tester visual (§14.8). Pinta   |
//|  los elementos que el EA escribe en DIAG_FILE; no calcula nada.    |
//|  Usa buffers porque los objetos no se ven en esas pestañas: por    |
//|  eso aquí no hay textos ni panel (están en la pestaña del EA).     |
//|  Lo carga el EA; no hace falta ponerlo en un gráfico.              |
//+------------------------------------------------------------------+
#property copyright "SmartMoneyEA"
#property version   "1.00"
#property indicator_chart_window
#property indicator_buffers 66
#property indicator_plots   33

#include <SmartMoneyEA\VisualTypes.mqh>

#define N_LINES 24
#define N_MARKS 3                      // por tipo: flecha arriba, flecha abajo, punto
#define N_PLOTS (N_LINES + 3 * N_MARKS)
#define DRAW_BARS 1000

struct Slot
  {
   double            v[];
   double            c[];
   int               used;             // última vela ocupada (reparto de tramos entre plots)
  };
Slot   g_s[N_PLOTS];
double g_seq  = -1.0;
int    g_rows = 0;                     // velas con el último dibujo
int    g_from = 0;

int OnInit(void)
  {
   for(int i = 0; i < N_PLOTS; i++)
     {
      SetIndexBuffer(2 * i, g_s[i].v, INDICATOR_DATA);
      SetIndexBuffer(2 * i + 1, g_s[i].c, INDICATOR_COLOR_INDEX);
      const bool line = (i < N_LINES);
      const int  kind = line ? -1 : (i - N_LINES) / N_MARKS;
      PlotIndexSetInteger(i, PLOT_DRAW_TYPE, line ? DRAW_COLOR_LINE : DRAW_COLOR_ARROW);
      PlotIndexSetDouble(i, PLOT_EMPTY_VALUE, 0.0);
      PlotIndexSetInteger(i, PLOT_LINE_WIDTH, line ? 1 : 2);
      PlotIndexSetInteger(i, PLOT_COLOR_INDEXES, DIAG_COLORS);
      for(int k = 0; k < DIAG_COLORS; k++)
         PlotIndexSetInteger(i, PLOT_LINE_COLOR, k, DiagPalette(k));
      PlotIndexSetInteger(i, PLOT_SHOW_DATA, false);
      if(!line)
        {
         PlotIndexSetInteger(i, PLOT_ARROW, kind == 0 ? 233 : (kind == 1 ? 234 : 159));
         PlotIndexSetInteger(i, PLOT_ARROW_SHIFT, kind == 0 ? 10 : (kind == 1 ? -10 : 0));
        }
     }
   IndicatorSetString(INDICATOR_SHORTNAME, "SmartMoneyEA diagnóstico");
   return(INIT_SUCCEEDED);
  }

//--- vela que contiene t
int BarOf(const datetime &time[], const int rows, const datetime t)
  {
   int lo = 0, hi = rows - 1;
   while(lo < hi)
     {
      const int m = (lo + hi + 1) / 2;
      if(time[m] <= t)
         lo = m;
      else
         hi = m - 1;
     }
   return(lo);
  }

void Line(const int rows, const int a0, const int b0, const double p1, const double p2, const int clr)
  {
   const int from = MathMax(0, rows - DRAW_BARS);
   int a = a0, b = b0;
   if(b <= a)                                        // con una sola vela la línea no se ve
     {
      b = MathMin(rows - 1, a + 1);
      a = MathMax(0, b - 1);
     }
   if(b < from)
      return;
   for(int s = 0; s < N_LINES; s++)
     {
      bool free = true;
      for(int i = MathMax(from, a - 1); i <= MathMin(rows - 1, b + 1) && free; i++)
         free = (g_s[s].v[i] == 0.0);
      if(!free)
         continue;
      for(int i = MathMax(from, a); i <= b; i++)
        {
         g_s[s].v[i] = p1 + (p2 - p1) * (i - a) / (b - a);
         g_s[s].c[i] = clr;
        }
      return;
     }
  }

void Mark(const int rows, const int at, const double p, const int kind, const int clr)
  {
   if(at < rows - DRAW_BARS)
      return;
   for(int s = N_LINES + kind * N_MARKS; s < N_LINES + (kind + 1) * N_MARKS; s++)
      if(g_s[s].v[at] == 0.0)
        {
         g_s[s].v[at] = p;
         g_s[s].c[at] = clr;
         return;
        }
  }

void Draw(const datetime &time[], const int rows)
  {
   for(int s = 0; s < N_PLOTS; s++)
      for(int i = g_from; i < rows; i++)
        {
         g_s[s].v[i] = 0.0;
         g_s[s].c[i] = 0.0;
        }
   g_from = MathMax(0, rows - DRAW_BARS);
   const int f = FileOpen(DIAG_FILE, FILE_READ | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE);
   if(f == INVALID_HANDLE)
      return;
   const int bit = DiagBit(_Period);
   DiagItem list[];
   int n = 0;
   while(!FileIsEnding(f))
     {
      DiagItem d;
      if(!DiagDecode(FileReadString(f), d) || (d.mask & bit) == 0)
         continue;
      ArrayResize(list, n + 1, 256);
      list[n++] = d;
     }
   FileClose(f);
   for(int k = n - 1; k >= 0; k--)                     // lo último de la cadena (entradas, SL, TP) se coloca primero
     {
      const DiagItem d = list[k];
      const int a = BarOf(time, rows, d.t1), b = (d.t2 == 0) ? rows - 1 : BarOf(time, rows, d.t2);
      const int c = DiagColorIndex(d.cls, d.dir, d.state);
      switch(d.shape)
        {
         case DSH_SEGMENT:
            Line(rows, a, b, d.p1, d.p2, c);
            break;
         case DSH_ZONE:
            Line(rows, a, b, d.p1, d.p1, c);
            Line(rows, a, b, d.p2, d.p2, c);
            break;
         case DSH_MARK:
            Mark(rows, a, d.p1, d.cls == DC_ENTRY ? (d.dir > 0 ? 0 : 1) : 2, c);
            break;
         case DSH_TEXT:
            Mark(rows, a, d.p1, 2, c);
            break;
        }
     }
  }

int OnCalculate(const int rates_total, const int prev_calculated, const datetime &time[], const double &open[], const double &high[],
                const double &low[], const double &close[], const long &tick_volume[], const long &volume[], const int &spread[])
  {
   if(prev_calculated == 0)
     {
      g_from = 0;
      g_seq  = -1.0;
     }
   double seq = 0.0;
   if(!GlobalVariableGet(DIAG_SEQ, seq))
      seq = 0.0;
   if(seq == g_seq && rates_total == g_rows)
      return(rates_total);
   g_seq  = seq;
   g_rows = rates_total;
   Draw(time, rates_total);
   return(rates_total);
  }
//+------------------------------------------------------------------+
