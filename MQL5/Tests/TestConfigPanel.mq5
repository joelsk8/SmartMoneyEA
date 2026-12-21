//+------------------------------------------------------------------+
//|                                              TestConfigPanel.mq5 |
//|                                                     SmartMoneyEA |
//|  Tests de v0.12.0 (§14.7): texto <-> valor, validación, archivo y  |
//|  borrador del panel de configuración de la entrada.               |
//|  Que los valores llegan al motor se prueba de extremo a extremo    |
//|  en el tester (docs/changelog.md).                                |
//+------------------------------------------------------------------+
#property script_show_inputs false

#include <SmartMoneyEA\EntryFeed.mqh>
#include <SmartMoneyEA\ConfigPanel.mqh>

int g_ok[4], g_fail[4];          // 0 texto, 1 validación, 2 archivo, 3 panel

void Check(const int group, const bool cond, const string name)
  {
   if(cond)
      g_ok[group]++;
   else
     {
      g_fail[group]++;
      PrintFormat("FAIL: %s", name);
     }
  }

ExecConfig Defaults(void)
  {
   ExecConfig c;
   c.lotMode = LOT_RISK_PERCENT;
   c.riskPercent = 1.0;
   c.fixedLot = 0.01;
   c.maxRiskPercent = 2.0;
   c.bufferPoints = 0;
   c.maxSlPoints = 0;
   c.tpMode = TP_FIXED_RR;
   c.rr = 2.0;
   c.liqMinRR = 1.0;
   c.deviationPoints = 50;
   c.maxDelaySeconds = 60;
   return(c);
  }

void Parse(const int f, const string t, const bool ok, const double want = 0.0)
  {
   double v = -1.0;
   const bool r = ExecFieldParse(f, t, v);
   Check(0, r == ok && (!ok || MathAbs(v - want) < 1e-12), StringFormat("parse '%s' en %s", t, ExecFieldInput(f)));
  }

void TestText(void)
  {
   Parse(XF_RISK, "2.75", true, 2.75);
   Parse(XF_RISK, "2,75", true, 2.75);
   Parse(XF_RISK, " 5 ", true, 5.0);
   Parse(XF_RISK, ".5", true, 0.5);
   Parse(XF_RISK, "3.", true, 3.0);
   Parse(XF_RISK, "0", true, 0.0);
   Parse(XF_RISK, "", false);
   Parse(XF_RISK, ".", false);
   Parse(XF_RISK, "-1", false);
   Parse(XF_RISK, "1.2.3", false);
   Parse(XF_RISK, "1e3", false);
   Parse(XF_RISK, "2%", false);
   Parse(XF_RISK, "abc", false);
   Parse(XF_RISK, "1234567890", false);
   Parse(XF_SL_MAX, "750", true, 750);
   Parse(XF_SL_MAX, "750.5", false);
   Parse(XF_SL_BUFFER, "1,5", false);
   Check(0, ExecFieldText(XF_RISK, 1.0) == "1.00" && ExecFieldText(XF_RISK, 0.125) == "0.125" && ExecFieldText(XF_FIXED_LOT, 0.01) == "0.01" &&
         ExecFieldText(XF_RR, 1.5) == "1.50" && ExecFieldText(XF_SL_MAX, 750) == "750" && ExecFieldText(XF_RISK, 10.0) == "10.00", "texto de los valores");
   //--- ida y vuelta exacta para lo que se puede escribir
   for(int i = 1; i <= 400; i++)
     {
      double v = 0.0;
      const double x = StringToDouble(DoubleToString(i * 0.025, 3));
      if(!ExecFieldParse(XF_RISK, ExecFieldText(XF_RISK, x), v) || v != x)
        {
         Check(0, false, "ida y vuelta " + DoubleToString(x, 3));
         return;
        }
     }
   Check(0, true, "ida y vuelta 0.025..10");
  }

string Err(const ExecConfig &c, int &f) { return(ExecConfigError(c, 0.01, 0.01, 50.0, f)); }

void Bad(const int field, const double v, const ENUM_LOT_MODE mode, const string name)
  {
   ExecConfig c = Defaults();
   c.lotMode = mode;
   ExecFieldSet(c, field, v);
   int f;
   Check(1, Err(c, f) != "" && f == field, name);
  }

void Good(const int field, const double v, const ENUM_LOT_MODE mode, const string name)
  {
   ExecConfig c = Defaults();
   c.lotMode = mode;
   ExecFieldSet(c, field, v);
   int f;
   Check(1, Err(c, f) == "" && f == XF_NONE, name);
  }

void TestValidation(void)
  {
   Good(XF_RISK, 1.0, LOT_RISK_PERCENT, "valores por defecto");
   Bad(XF_RISK, 0.0, LOT_RISK_PERCENT, "riesgo 0");
   Bad(XF_RISK, 100.5, LOT_RISK_PERCENT, "riesgo > 100");
   Good(XF_RISK, 100.0, LOT_RISK_PERCENT, "riesgo 100");
   Bad(XF_RR, 0.0, LOT_RISK_PERCENT, "RR 0");
   Good(XF_LIQ_MIN_RR, 0.0, LOT_RISK_PERCENT, "RR mínimo 0");
   Bad(XF_SL_BUFFER, -1, LOT_RISK_PERCENT, "buffer negativo");
   Bad(XF_SL_MAX, -1, LOT_RISK_PERCENT, "SL máximo negativo");
   Bad(XF_MAX_RISK, 10.5, LOT_FIXED, "tope por encima del techo del 10 %");
   Good(XF_MAX_RISK, 10.0, LOT_FIXED, "tope 10 %");
   Bad(XF_FIXED_LOT, 0.015, LOT_FIXED, "lote fuera de paso");
   Bad(XF_FIXED_LOT, 0.0, LOT_FIXED, "lote 0");
   Bad(XF_FIXED_LOT, 51.0, LOT_FIXED, "lote sobre el máximo");
   Good(XF_FIXED_LOT, 0.015, LOT_RISK_PERCENT, "el lote fijo no se valida en modo riesgo %");
   CEntryFeed feed;
   int f;
   string e;
   Check(1, !feed.ApplyExec(Defaults(), true, f, e) && e != "", "un motor sin iniciar rechaza la configuración");
  }

void TestFile(void)
  {
   ExecConfig a = Defaults(), b;
   a.lotMode = LOT_FIXED;
   a.tpMode = TP_NEXT_LIQUIDITY;
   a.riskPercent = 0.1;
   a.fixedLot = 0.03;
   a.maxRiskPercent = 7.5;
   a.bufferPoints = 25;
   a.maxSlPoints = 750;
   a.rr = 1.333333;
   a.liqMinRR = 0.7;
   a.deviationPoints = 35;
   a.maxDelaySeconds = 45;
   string key;
   bool ex;
   const string text = ExecConfigSerialize(a, "clave x=1");
   Check(2, ExecConfigDeserialize(text, b, key) && ExecConfigEqual(a, b) && key == "clave x=1", "serializar y leer: exacto");
   const string file = "test_config_panel.cfg", path = EXEC_CONFIG_FOLDER + "\\" + file;
   Check(2, ExecConfigSave(file, a, "k") && ExecConfigLoad(file, b, key, ex) && ex && ExecConfigEqual(a, b) && key == "k", "guardar y cargar");
   Check(2, ExecConfigSave(file, Defaults(), "") && ExecConfigLoad(file, b, key, ex) && ExecConfigEqual(Defaults(), b), "sobrescribir");
   Check(2, !FileIsExist(path + ".tmp", FILE_COMMON), "sin temporal");
   FileDelete(path, FILE_COMMON);
   Check(2, !ExecConfigLoad(file, b, key, ex) && !ex, "sin archivo");
   Check(2, !ExecConfigDeserialize("", b, key), "vacío");
   Check(2, !ExecConfigDeserialize(StringSubstr(text, 0, StringLen(text) / 2), b, key), "cortado a la mitad");
   string t = text;
   StringReplace(t, "end=1\n", "");
   Check(2, !ExecConfigDeserialize(t, b, key), "sin marca de fin");
   t = text;
   StringReplace(t, "InpTpRR=1", "InpTpRR=x");
   Check(2, !ExecConfigDeserialize(t, b, key), "valor no numérico");
   t = text;
   StringReplace(t, "format=1", "format=2");
   Check(2, !ExecConfigDeserialize(t, b, key), "formato desconocido");
   t = text;
   StringReplace(t, "lot_mode=1", "lot_mode=2");
   Check(2, !ExecConfigDeserialize(t, b, key), "modo de lote desconocido");
  }

void Type(CConfigPanel &p, const int field, const string s)
  {
   const string keys = "789456123.0";
   p.Press("f_" + IntegerToString(field), 0);
   for(int i = 0; i < StringLen(s); i++)
      p.Press("k_" + IntegerToString(StringFind(keys, StringSubstr(s, i, 1))), 0);
   p.Press("f_" + IntegerToString(field), 0);
  }

void TestPanel(void)
  {
   CConfigPanel p;
   ExecConfig c;
   int bad;
   p.Setup(Defaults(), Defaults(), 0.01, true, false);
   Check(3, p.State() == CFGP_APPLIED && p.Draft(c, bad) && ExecConfigEqual(c, Defaults()), "arranque: borrador = aplicado");
   Type(p, XF_RISK, "2.75");
   Check(3, p.FieldText(XF_RISK) == "2.75" && p.State() == CFGP_DIRTY && p.StatusText() == "CAMBIOS SIN APLICAR", "teclado: sustituye y queda sin aplicar");
   Check(3, p.Selected() == XF_NONE, "segundo clic en el campo cierra el teclado");
   p.Press("k_0", 0);
   Check(3, p.FieldText(XF_RISK) == "2.75", "sin campo elegido el teclado no hace nada");
   p.Press("f_0", 0);
   p.Press("k_11", 0);
   Check(3, p.FieldText(XF_RISK) == "2.7", "DEL borra un carácter");
   p.Press("f_0", 0);
   Type(p, XF_SL_MAX, "750");
   Type(p, XF_RR, "1.5");
   p.Press("p_3", 0);
   p.Press("p_3", 0);
   p.Press("m_7", 0);
   Check(3, p.Draft(c, bad) && c.riskPercent == 2.7 && c.maxSlPoints == 750 && c.rr == 1.5 && c.bufferPoints == 20 && c.deviationPoints == 40,
         "borrador con todos los cambios");
   for(int i = 0; i < 12; i++)
     {
      p.Press("m_0", 0);
      p.Press("m_3", 0);
      p.Press("m_1", 0);
     }
   Check(3, p.Draft(c, bad) && c.riskPercent > 0.0 && c.bufferPoints == 0 && c.fixedLot == 0.01, "el botón - no baja de los límites");
   p.Press("lot", 0);
   p.Press("tp", 0);
   Check(3, p.Draft(c, bad) && c.lotMode == LOT_FIXED && c.tpMode == TP_NEXT_LIQUIDITY, "selectores de modo");
   p.Press("p_1", 0);
   Check(3, p.FieldText(XF_FIXED_LOT) == "0.02", "lote: paso del símbolo");
   p.SetFieldText(XF_RR, "1.2.3");
   Check(3, !p.Draft(c, bad) && bad == XF_RR && p.State() == CFGP_DIRTY, "un texto no numérico no produce borrador");
   p.Fail(bad, "número no válido");
   Check(3, p.State() == CFGP_ERROR && StringFind(p.StatusText(), "NO APLICADO") == 0 && StringFind(p.StatusText(), "RR") > 0, "error visible");
   p.Press("reset", 0);
   Check(3, p.State() == CFGP_APPLIED && p.Draft(c, bad) && ExecConfigEqual(c, Defaults()), "POR DEFECTO vuelve a los inputs");
   Check(3, p.Press("apply", 0), "APLICAR sin cuenta activa: directo");
   c.riskPercent = 3.0;
   p.Applied(c, "APLICADO x");
   Check(3, p.State() == CFGP_APPLIED && p.StatusText() == "APLICADO x" && p.FieldText(XF_RISK) == "3.00", "aplicado: indicador");
   p.SetWaiting(true);
   Check(3, StringFind(p.StatusText(), "TEST EN ESPERA") == 0, "test en espera: indicador");
   //--- cuenta con trading activo: confirmación en 5 s
   CConfigPanel q;
   q.Setup(Defaults(), Defaults(), 0.01, false, true);
   q.SetFieldText(XF_RISK, "5");
   Check(3, !q.Press("apply", 1000) && q.Confirming(2000) && q.Press("apply", 3000), "cuenta activa: segundo clic confirma");
   CConfigPanel r;
   r.Setup(Defaults(), Defaults(), 0.01, false, true);
   r.SetFieldText(XF_RISK, "5");
   r.Press("apply", 1000);
   Check(3, !r.Press("apply", 7000), "cuenta activa: la confirmación caduca");
   r.SetFieldText(XF_RISK, "6");
   Check(3, !r.Press("apply", 7100), "cuenta activa: cambiar un valor anula la confirmación");
   r.Press("f_0", 0);
   Check(3, r.Selected() == XF_NONE, "gráfico normal: sin teclado en pantalla");
   //--- los textos caben en las etiquetas (63 caracteres)
   for(int f = 0; f < XF_COUNT; f++)
      r.Fail(f, "mín 0.01, paso 0.01, máx 50.00");
   r.Fail(XF_LIQ_MIN_RR, "debe estar en (0, 100]");
   Check(3, StringLen(r.StatusText()) <= 63, "el error cabe en la etiqueta");
   r.Fail(XF_FIXED_LOT, "mín 0.01, paso 0.01, máx 50.00");
   Check(3, StringLen(r.StatusText()) <= 63, "el error del lote cabe en la etiqueta");
  }

void OnStart(void)
  {
   ArrayInitialize(g_ok, 0);
   ArrayInitialize(g_fail, 0);
   TestText();
   TestValidation();
   TestFile();
   TestPanel();
   PrintFormat("TestConfigPanel texto: %d OK, %d FAIL", g_ok[0], g_fail[0]);
   PrintFormat("TestConfigPanel validación: %d OK, %d FAIL", g_ok[1], g_fail[1]);
   PrintFormat("TestConfigPanel archivo: %d OK, %d FAIL", g_ok[2], g_fail[2]);
   PrintFormat("TestConfigPanel panel: %d OK, %d FAIL", g_ok[3], g_fail[3]);
  }
//+------------------------------------------------------------------+
