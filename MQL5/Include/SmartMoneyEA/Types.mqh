//+------------------------------------------------------------------+
//|                                                        Types.mqh |
//|                                               SmartMoneyEA v0.8.0 |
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

//--- Eventos de Liquidity (docs/definitions.md §3). Nunca se reescriben.
enum ENUM_LIQUIDITY_EVENT
  {
   LIQ_EVENT_SWING = 0,      // nace la unidad SWING_HIGH / SWING_LOW de un swing bruto (§3.1)
   LIQ_EVENT_POOL_FORMED,    // nace un EQH / EQL en el confirmedAt del segundo swing (§3.3)
   LIQ_EVENT_POOL_EXTENDED   // un swing nuevo entra en un pool existente (§3.3, §3.4)
  };

//--- Registro de un swing bruto en Liquidity (§3.5). Inmutable salvo la pertenencia,
//    que se fija una sola vez (permanente) cuando el swing entra en un pool.
struct LiquiditySwing
  {
   SwingPoint        swing;          // swing bruto de la §1
   long              barIndex;       // índice de su vela en la serie del timeframe (§3.7)
   bool              hasAtr;         // false: no había 15 velas cerradas (§3.2) -> no se evaluó
   double            atr;            // ATR(14) en confirmedAt (0 si !hasAtr)
   double            tol;            // k_TF × ATR (0 si !hasAtr)
   int               poolId;         // pool al que pertenece; -1 = suelto (unidad individual)
   datetime          joinedAt;       // confirmedAt del evento que lo metió en el pool; 0 = suelto
  };

//--- Pool EQH / EQL (§3.3)
struct LiquidityPool
  {
   int               id;                     // 1, 2, 3... por timeframe
   ENUM_SWING_TYPE   type;                   // SWING_HIGH = EQH, SWING_LOW = EQL
   ENUM_TIMEFRAMES   timeframe;
   double            level;                  // EQH: máximo de los miembros. EQL: mínimo
   double            zoneLow;                // mínimo de los miembros
   double            zoneHigh;               // máximo de los miembros
   int               memberCount;
   datetime          firstMemberTime;        // vela del primer miembro
   datetime          lastMemberTime;         // vela del último miembro
   long              lastMemberBarIndex;
   datetime          lastMemberConfirmedAt;  // criterio de "más reciente" (§3.4)
   datetime          formedAt;               // confirmedAt del segundo swing
   datetime          lastExtendedAt;         // confirmedAt de la última ampliación (0 = ninguna)
  };

//--- Evento de Liquidity (append-only)
struct LiquidityEvent
  {
   ENUM_LIQUIDITY_EVENT type;
   ENUM_SWING_TYPE      swingType;       // tipo del swing (EQH si SWING_HIGH, EQL si SWING_LOW)
   ENUM_TIMEFRAMES      timeframe;
   datetime             barTime;         // apertura de la vela cuyo cierre generó el evento
   datetime             confirmedAt;     // cierre de esa vela = confirmedAt del swing
   datetime             swingTime;       // vela del swing que provoca el evento
   double               swingPrice;
   long                 swingBarIndex;
   int                  poolId;          // -1 en LIQ_EVENT_SWING
   double               level;           // nivel del pool tras el evento (0 en SWING)
   double               levelBefore;     // EXTENDED: nivel previo. Resto: 0
   double               zoneLow;         // zona del pool tras el evento (0 en SWING)
   double               zoneHigh;
   int                  memberCount;     // miembros tras el evento (0 en SWING)
   datetime             prevMemberTime;  // FORMED: swing suelto emparejado. EXTENDED: último miembro previo. SWING: 0
   long                 prevMemberBarIndex;
   int                  ageBars;         // velas estrictamente entre prevMember y el swing (§3.6). SWING: -1
   bool                 hasAtr;
   double               atr;             // ATR y tol del swing que provoca el evento
   double               tol;
  };

//--- Sweep (docs/definitions.md §4). Tipo de unidad de liquidez evaluada.
enum ENUM_SWEEP_UNIT_KIND
  {
   SWEEP_UNIT_SWING = 0,     // unidad individual SWING_HIGH / SWING_LOW (swing suelto, §3.5)
   SWEEP_UNIT_POOL           // versión de un pool EQH / EQL (S5: cada FORMED / EXTENDED crea una versión)
  };

//--- Versión de una unidad de liquidez tal como la ve Sweep (S3, S5). Inmutable salvo
//    el resultado de su primer cruce (S4) y el fin de su vigencia (§3.5 / S5).
struct SweepUnit
  {
   int                  id;              // 1, 2, 3... por timeframe, en orden de creación
   ENUM_SWEEP_UNIT_KIND kind;
   ENUM_SWING_TYPE      side;            // SWING_HIGH = buy-side (SWING_HIGH / EQH), SWING_LOW = sell-side
   ENUM_TIMEFRAMES      timeframe;
   int                  poolId;          // linaje: id del pool (-1 en unidades individuales)
   int                  version;         // 1, 2, 3... dentro del pool (0 en unidades individuales)
   double               level;           // §3.3: swing = su precio; EQH = máximo; EQL = mínimo
   double               zoneLow;
   double               zoneHigh;
   int                  memberCount;
   string               members;         // horas de vela (epoch) de los miembros, cronológicas, separadas por ';'
   datetime             swingTime;       // individual: vela del swing. Pool: vela del miembro que creó la versión
   bool                 hasAtr;          // ATR / tol del evento de Liquidity que creó la versión
   double               atr;
   double               tol;
   datetime             activeFrom;      // confirmedAt del evento que la creó (elegible desde aquí, S3)
   datetime             activeUntil;     // 0 = vigente; si no, confirmedAt del evento que la sustituyó (§3.5, S5)
   bool                 crossed;         // S4: ya tuvo su primer cruce
   bool                 swept;           // S4: ese primer cruce fue Sweep (S1)
   datetime             crossBarTime;    // vela del primer cruce (0 = sin cruce)
  };

//--- Evento Sweep (S1-S5). Nunca se reescribe.
struct SweepEvent
  {
   ENUM_TIMEFRAMES      timeframe;
   ENUM_SWING_TYPE      side;            // SWING_HIGH = buy-side, SWING_LOW = sell-side
   int                  unitId;
   ENUM_SWEEP_UNIT_KIND unitKind;
   int                  poolId;          // linaje (-1 en unidades individuales)
   int                  version;         // versión del pool (0 en unidades individuales)
   double               level;
   double               zoneLow;
   double               zoneHigh;
   int                  memberCount;
   string               members;
   bool                 unitHasAtr;
   double               unitAtr;
   double               tol;             // tol de la versión barrida (§3.2)
   datetime             unitActiveFrom;
   datetime             barTime;         // apertura de la vela que barre
   datetime             confirmedAt;     // cierre de esa vela (= apertura de la siguiente)
   long                 barIndex;        // índice de la vela en la serie del timeframe (§3.7)
   double               high;
   double               low;
   double               close;
   double               penetration;     // buy-side: High - nivel; sell-side: nivel - Low (normalizado)
   bool                 hasAtr;          // ATR(14) de la vela que barre (informativo, no es filtro)
   double               atr;
   bool                 inWarmup;        // confirmedAt < fin del calentamiento
  };

//--- CHOCH (docs/definitions.md §5). Cada CHOCH es una ruptura contraria de la §2.3 del
//    mismo timeframe; copia solo los datos de esa ruptura. Nunca se reescribe (R3).
struct ChochEvent
  {
   ENUM_TIMEFRAMES      timeframe;
   int                  direction;         // +1 alcista (rompe el último SH) / -1 bajista (rompe el último SL)
   datetime             barTime;           // apertura de la vela cuyo cierre rompió
   datetime             confirmedAt;       // cierre de esa vela (= apertura de la siguiente)
   double               level;             // nivel roto (precio del swing estructural)
   datetime             brokenSwingTime;   // vela del swing estructural roto
   ENUM_STRUCTURE_LABEL brokenSwingLabel;  // su etiqueta estructural (HH/HL/LH/LL/NONE, §2.2)
   bool                 inWarmup;          // confirmedAt < fin del calentamiento de la §2.5
  };

//--- Displacement (docs/definitions.md §6). Vela cerrada con |Close - Open| >= k x ATR(14) de las
//    14 TR anteriores. Nunca se reescribe (R3), tampoco su vínculo con el CHOCH.
struct DisplacementEvent
  {
   ENUM_TIMEFRAMES      timeframe;
   int                  direction;          // +1 alcista (Close > Open) / -1 bajista (Close < Open)
   datetime             barTime;            // apertura de la vela
   datetime             confirmedAt;        // cierre de la vela (= apertura de la siguiente)
   long                 barIndex;           // índice de la vela en la serie entregada al motor
   double               open;
   double               close;
   double               body;               // |Close - Open| (normalizado a puntos)
   double               atr;                // ATR(14) de las 14 TR anteriores (sin la vela)
   long                 bodyPoints;         // cuerpo en puntos enteros
   long                 trSumPoints;        // suma de las 14 TR anteriores en puntos enteros
   double               k;
   double               bodyAtr;            // body / atr (informativo)
   bool                 linked;             // ligado al CHOCH vigente tras el cierre (§6 C3/C5)
   datetime             chochBarTime;       // CHOCH ligado (0 si no hay)
   int                  chochDirection;     // 0 si no hay
   datetime             chochConfirmedAt;   // 0 si no hay
   int                  ordinal;            // 1, 2, 3... dentro de la ventana del CHOCH (0 si no hay)
   int                  barsSinceChoch;     // velas desde la del CHOCH (0 = misma vela; -1 si no hay)
   bool                 inWarmup;           // confirmedAt < fin del calentamiento de la §2.5
  };

//+------------------------------------------------------------------+
//| FVG (§7): tres velas consecutivas por mechas. Inmutable.         |
//+------------------------------------------------------------------+
struct FvgEvent
  {
   ENUM_TIMEFRAMES      timeframe;
   int                  direction;          // +1 alcista (Low3 > High1) / -1 bajista (High3 < Low1)
   datetime             bar1Time;
   datetime             bar2Time;
   datetime             bar3Time;
   datetime             confirmedAt;        // cierre de la vela 3
   long                 barIndex;           // índice de la vela 3 (mismo índice que la §6, cebado incluido)
   double               top;                // límite superior de la zona
   double               bottom;             // límite inferior de la zona
   long                 topPoints;
   long                 bottomPoints;
   long                 sizePoints;         // top - bottom en puntos (>= 1)
   double               size;
   double               midpoint;           // (top + bottom) / 2 (informativo)
   bool                 atrValid;           // la vela 2 tenía 14 TR anteriores
   long                 trSumPoints;        // suma de las 14 TR anteriores a la vela 2 (0 si no)
   double               atr;                // ATR(14) de la vela 2, como en la §6 (dato)
   double               sizeAtr;            // tamaño / ATR (dato; 0 si ATR = 0 o no disponible)
   bool                 displacement;       // la vela 2 es un Displacement (§6) de la misma dirección
   double               dispBodyAtr;        // body/ATR de ese Displacement (0 si no)
   bool                 chochLinked;        // heredado del Displacement de la vela 2
   datetime             chochBarTime;       // 0 si no
   int                  chochDirection;     // 0 si no
   datetime             chochConfirmedAt;   // 0 si no
   int                  ordinal;            // ordinal del Displacement en su ventana (0 si no)
   int                  barsSinceChoch;     // del Displacement (vela 2) desde el CHOCH (-1 si no)
   bool                 inWarmup;           // confirmedAt < fin del calentamiento de la §2.5
  };

//+------------------------------------------------------------------+
//| Mitigation (§8): primer toque M1 del borde cercano de un FVG.    |
//+------------------------------------------------------------------+
struct MitigationEvent
  {
   long                 id;                 // 0, 1, 2... en orden de emisión
   ENUM_TIMEFRAMES      fvgTimeframe;
   int                  fvgDirection;
   datetime             fvgBar3Time;
   datetime             fvgConfirmedAt;
   long                 fvgTopPoints;
   long                 fvgBottomPoints;
   bool                 fvgDisplacement;    // copiados del FVG (para filtrar)
   bool                 fvgChochLinked;
   int                  fvgOrdinal;
   datetime             barTime;            // vela M1 que mitiga
   datetime             confirmedAt;        // su cierre
   double               open, high, low, close;
   long                 penetrationPoints;  // desde el borde cercano hasta el extremo de la vela (puede superar el tamaño)
   double               penetrationPct;     // 100 x penetración / tamaño de la zona (puede superar 100)
   bool                 reachedMidpoint;
   bool                 reachedFarEdge;     // "fill" (dato)
   bool                 closedInside;       // bottom <= Close <= top
   bool                 invalidatedSameBar; // la misma vela cierra más allá del borde lejano
   long                 ageSeconds;         // confirmedAt - confirmedAt del FVG
   long                 ageM1Bars;          // velas M1 evaluadas para el FVG, incluida esta
   long                 ageTfPeriods;       // ageSeconds / periodo del timeframe del FVG (nominal)
   bool                 inWarmup;           // confirmedAt < fin del calentamiento §2.5 del timeframe del FVG
  };

//+------------------------------------------------------------------+
//| Invalidación (§8): primer cierre M1 más allá del borde lejano.   |
//+------------------------------------------------------------------+
struct InvalidationEvent
  {
   long                 mitigationId;
   ENUM_TIMEFRAMES      fvgTimeframe;
   int                  fvgDirection;
   datetime             fvgBar3Time;
   datetime             fvgConfirmedAt;
   datetime             mitigationConfirmedAt;
   datetime             barTime;            // vela M1
   datetime             confirmedAt;
   double               close;
   bool                 sameBarAsMitigation;
   long                 ageSeconds;
   bool                 inWarmup;
  };

//+------------------------------------------------------------------+
//| Engulfing M5 (§9): evento base, dos velas M5 por cuerpos.         |
//+------------------------------------------------------------------+
struct EngulfingEvent
  {
   int                  direction;          // +1 alcista / -1 bajista
   datetime             prevBarTime;        // vela P
   datetime             barTime;            // vela A
   datetime             confirmedAt;        // cierre de A
   double               prevOpen, prevClose, open, close;
   double               prevHigh, prevLow, high, low;
   bool                 inWarmup;           // calentamiento §2.5 de M5
  };

//+------------------------------------------------------------------+
//| Confirmación (§9): Engulfing M5 dentro de la ventana de una       |
//| mitigación de su misma dirección.                                 |
//+------------------------------------------------------------------+
struct EngulfingLink
  {
   datetime             engulfingBarTime;   // vela A
   datetime             engulfingConfirmedAt;
   int                  direction;
   long                 mitigationId;
   ENUM_TIMEFRAMES      fvgTimeframe;
   datetime             fvgBar3Time;
   datetime             fvgConfirmedAt;
   datetime             mitigationConfirmedAt;
   int                  ordinal;            // 1, 2, 3... dentro de la ventana de la mitigación
   int                  m5BarsSinceMitigation; // velas M5 cerradas desde la mitigación antes de A (0 = la primera)
   bool                 mitigationInsideA;  // A abrió antes de la confirmación de la mitigación
   bool                 oppositeChochSince; // CHOCH contrario en el timeframe del FVG en (mitigación, A]
   bool                 newFvgSince;        // FVG nuevo del timeframe del FVG en (mitigación, A]
   bool                 touchesZone;        // P o A alcanzan la zona (Low <= top / High >= bottom)
   bool                 inWarmup;           // calentamiento §2.5 del timeframe del FVG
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

//+------------------------------------------------------------------+
//| Entry (§10–§12, v0.9.0)                                           |
//+------------------------------------------------------------------+
//--- §11.4: contexto HTF exigido en la entrada
enum ENUM_HTF_MODE
  {
   HTF_H4_AND_H1 = 0,        // H4 y H1 deben coincidir con la dirección
   HTF_H4_ONLY,              // solo H4
   HTF_H1_ONLY,              // solo H1
   HTF_OFF                   // sin filtro (solo informativo)
  };

//--- §12.2: modo del Take Profit
enum ENUM_TP_MODE
  {
   TP_FIXED_RR = 0,          // RR fijo
   TP_NEXT_LIQUIDITY         // siguiente liquidez contraria
  };

//--- §10: estado de un Sweep para el vínculo con el CHOCH M1
enum ENUM_SETUP_SWEEP_STATUS
  {
   SSW_ALIVE = 0,            // esperando su primer CHOCH M1 de la dirección correspondiente
   SSW_LINKED,               // vinculado a un setup abierto
   SSW_CONSUMED_DEAD,        // su primer CHOCH correspondiente ya no estaba abierto
   SSW_INVALIDATED,          // una mecha M1 superó su extremo antes del CHOCH
   SSW_BEFORE_START          // su vela empieza antes de la primera vela M1 del flujo
  };

struct SetupSweep
  {
   int                  seq;               // 1, 2, 3... en orden de llegada
   ENUM_TIMEFRAMES      timeframe;
   int                  unitId;
   int                  side;              // SWING_HIGH = buy-side, SWING_LOW = sell-side
   int                  direction;         // dirección de entrada: sell-side -> +1 (BUY), buy-side -> -1 (SELL)
   datetime             barTime;           // vela que barre
   datetime             confirmedAt;
   long                 levelPoints;       // nivel barrido (dato)
   long                 extremePoints;     // Low (sell-side) / High (buy-side) de la vela que barre
   datetime             extremeBarTime;    // vela M1 del extremo (§10.2)
   bool                 extremeExact;      // una vela M1 alcanza exactamente el extremo
   bool                 inWarmup;
   int                  htfH4;             // tendencia H4 / H1 en su confirmedAt (+1/-1/0, dato)
   int                  htfH1;
   ENUM_SETUP_SWEEP_STATUS status;
   datetime             statusTime;
   int                  setupId;           // setup que lo consumió (0 = ninguno)
  };

//--- §11.3: fin de un setup
enum ENUM_SETUP_END
  {
   SETUP_OPEN = 0,
   SETUP_SUPERSEDED,         // siguiente CHOCH M1
   SETUP_SWEEP_INVALIDATED,  // mecha M1 más allá del extremo de referencia
   SETUP_TRIGGERED           // primer disparo (con o sin operación)
  };

struct SetupRecord
  {
   int                  id;                // 1, 2, 3... = orden del CHOCH M1 en el flujo
   int                  direction;
   datetime             chochBarTime;
   datetime             chochConfirmedAt;
   double               chochLevel;
   bool                 chochInWarmup;
   int                  htfH4AtChoch;
   int                  htfH1AtChoch;
   bool                 linked;
   datetime             linkedAt;          // primer vínculo con un Sweep
   int                  sweepCount;
   int                  refSweepSeq;       // Sweep de referencia (§10.4)
   ENUM_TIMEFRAMES      refTimeframe;
   long                 refExtremePoints;
   int                  candidates;        // FVG M1 candidatos (§11.1)
   int                  candidatesInvalidated;
   int                  candidatesSpent;   // ordinal 1 antes del vínculo
   ENUM_SETUP_END       endReason;
   datetime             endTime;
   //--- v0.10.0, solo observación (Research): no intervienen en ninguna decisión
   int                  dispSeen;          // Displacement M1 ligados a su CHOCH, vistos con el setup abierto
   int                  fvgLinkedSeen;     // FVG M1 ligados a su CHOCH (con o sin Displacement en la vela 2)
   int                  candidatesMitigated; // candidatos mitigados mientras estaban activos
  };

//--- v0.10.0, solo observación (Research): historia de cada FVG candidato
enum ENUM_CANDIDATE_STATUS
  {
   CAND_ACTIVE = 0,      // seguía activo cuando terminó el setup
   CAND_INVALIDATED,     // §8.2 antes del disparo
   CAND_SPENT,           // ordinal 1 antes del vínculo (§11.2)
   CAND_TRIGGERED        // disparó el setup
  };

struct CandidateLog
  {
   int                  setupId;
   datetime             bar3Time;
   datetime             confirmedAt;
   long                 topPoints;
   long                 bottomPoints;
   bool                 inWarmup;
   long                 mitigationId;      // -1 si no se observó mitigación con el candidato activo
   datetime             mitigatedAt;
   datetime             ordinal1At;        // 0 si no llegó
   ENUM_CANDIDATE_STATUS status;
   datetime             statusTime;
  };

//--- §11.5–§11.6: resultado del disparo en el motor
enum ENUM_SIGNAL_STATUS
  {
   SIG_TRIGGERED = 0,
   SIG_REJECTED_WARMUP,
   SIG_REJECTED_HTF
  };

struct EntrySignal
  {
   int                  setupId;
   int                  direction;         // +1 BUY / -1 SELL
   ENUM_SIGNAL_STATUS   status;
   datetime             time;              // confirmedAt del Engulfing = instante de entrada
   datetime             engulfingBarTime;
   double               signalPrice;       // Close de la vela A (Bid)
   datetime             fvgBar3Time;
   datetime             fvgConfirmedAt;
   long                 fvgTopPoints;
   long                 fvgBottomPoints;
   long                 mitigationId;
   datetime             mitigationConfirmedAt;
   datetime             chochBarTime;
   datetime             chochConfirmedAt;
   int                  sweepCount;
   int                  refSweepSeq;
   ENUM_TIMEFRAMES      sweepTimeframe;
   int                  sweepUnitId;
   datetime             sweepBarTime;
   datetime             sweepConfirmedAt;
   long                 extremePoints;     // base del SL (§12.1)
   int                  htfH4;             // tendencia en el instante de entrada (congelada)
   int                  htfH1;
   bool                 inWarmup;
  };

#endif // SMARTMONEYEA_TYPES_MQH
//+------------------------------------------------------------------+
