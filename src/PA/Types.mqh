//+------------------------------------------------------------------+
//| Types.mqh - shared data structures for PriceActionEA             |
//+------------------------------------------------------------------+
#ifndef PA_TYPES_MQH
#define PA_TYPES_MQH

// A confirmed swing point on a chronological rates array (index 0 = oldest)
struct SwingPt
  {
   int               idx;
   datetime          time;
   double            price;
   bool              isHigh;
  };

// A horizontal key level built from clustered swing points
struct KeyLevel
  {
   double            price;
   int               touches;
   datetime          firstTime;
  };

// A fully specified trade setup: sweep -> CHoCH -> retracement entry
struct Setup
  {
   bool              valid;
   int               dir;           // +1 buy, -1 sell
   datetime          sweepTime;
   double            sweepExtreme;  // lowest low (buy) / highest high (sell) of the sweep
   double            sweptLevel;    // the swing level whose liquidity was taken
   datetime          sweptTime;
   datetime          chochTime;
   double            chochLevel;
   datetime          chochFromTime;
   double            entry;
   double            sl;
   double            tp;
   double            rr;
   double            zoneHi;
   double            zoneLo;
   datetime          zoneTime;
   string            zoneType;      // "FVG" or "OB"
   int               score;
   bool              momentum;      // CHoCH candle was a displacement or engulfing candle
   bool              isCont;        // trend-continuation setup (no sweep)
   string            reason;
  };

void ResetSetup(Setup &st)
  {
   st.valid = false;
   st.dir = 0;
   st.sweepTime = 0;
   st.sweepExtreme = 0;
   st.sweptLevel = 0;
   st.sweptTime = 0;
   st.chochTime = 0;
   st.chochLevel = 0;
   st.chochFromTime = 0;
   st.entry = 0;
   st.sl = 0;
   st.tp = 0;
   st.rr = 0;
   st.zoneHi = 0;
   st.zoneLo = 0;
   st.zoneTime = 0;
   st.zoneType = "";
   st.score = 0;
   st.momentum = false;
   st.isCont = false;
   st.reason = "";
  }

// Per-symbol runtime state
struct SymState
  {
   string            name;
   datetime          lastBar;
   datetime          lastSweepUsed;
   int               trend;         // higher-timeframe structure: +1 up, -1 down, 0 none
   string            status;
  };

#endif
