//+------------------------------------------------------------------+
//| Draw.mqh - chart objects: structure, levels, setups, dashboard   |
//+------------------------------------------------------------------+
#ifndef PA_DRAW_MQH
#define PA_DRAW_MQH

#include "Types.mqh"

#define PA_PREFIX "PA_"

void DrawText(const string name, const datetime t, const double p, const string txt,
              const color clr, const ENUM_ANCHOR_POINT anchor, const int size = 7)
  {
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_TEXT, 0, t, p);
   ObjectSetInteger(0, name, OBJPROP_TIME, 0, t);
   ObjectSetDouble(0, name, OBJPROP_PRICE, 0, p);
   ObjectSetString(0, name, OBJPROP_TEXT, txt);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, size);
   ObjectSetInteger(0, name, OBJPROP_ANCHOR, anchor);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
  }

void DrawRect(const string name, const datetime t1, const double p1, const datetime t2, const double p2,
              const color clr)
  {
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_RECTANGLE, 0, t1, p1, t2, p2);
   ObjectSetInteger(0, name, OBJPROP_TIME, 0, t1);
   ObjectSetDouble(0, name, OBJPROP_PRICE, 0, p1);
   ObjectSetInteger(0, name, OBJPROP_TIME, 1, t2);
   ObjectSetDouble(0, name, OBJPROP_PRICE, 1, p2);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_FILL, true);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
  }

void DrawSegment(const string name, const datetime t1, const datetime t2, const double p,
                 const color clr, const ENUM_LINE_STYLE style)
  {
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_TREND, 0, t1, p, t2, p);
   ObjectSetInteger(0, name, OBJPROP_TIME, 0, t1);
   ObjectSetDouble(0, name, OBJPROP_PRICE, 0, p);
   ObjectSetInteger(0, name, OBJPROP_TIME, 1, t2);
   ObjectSetDouble(0, name, OBJPROP_PRICE, 1, p);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
  }

// HH / HL / LH / LL labels on the most recent swings
void DrawStructure(const SwingPt &sw[], const int cnt, const int maxLabels)
  {
   ObjectsDeleteAll(0, PA_PREFIX + "SW_");
   double prevHi = 0, prevLo = 0;
   int from = MathMax(0, cnt - maxLabels);
   for(int i = 0; i < cnt; i++)
     {
      bool hi = sw[i].isHigh;
      double prev = hi ? prevHi : prevLo;
      if(hi) prevHi = sw[i].price; else prevLo = sw[i].price;
      if(i < from || prev == 0)
         continue;
      string txt = hi ? (sw[i].price > prev ? "HH" : "LH") : (sw[i].price > prev ? "HL" : "LL");
      color clr = (txt == "HH" || txt == "HL") ? clrMediumSeaGreen : clrTomato;
      DrawText(PA_PREFIX + "SW_" + IntegerToString(i), sw[i].time, sw[i].price, txt, clr,
               hi ? ANCHOR_LOWER : ANCHOR_UPPER);
     }
  }

// Support/resistance zones from clustered swings
void DrawLevels(const KeyLevel &lv[], const int cnt, const double halfWidth, const datetime rightTime)
  {
   ObjectsDeleteAll(0, PA_PREFIX + "LVL_");
   for(int i = 0; i < cnt; i++)
     {
      string name = PA_PREFIX + "LVL_" + IntegerToString(i);
      DrawRect(name, lv[i].firstTime, lv[i].price + halfWidth, rightTime, lv[i].price - halfWidth, C'60,60,90');
      ObjectSetString(0, name, OBJPROP_TOOLTIP, StringFormat("Key level %.5f (%d touches)", lv[i].price, lv[i].touches));
     }
  }

// Sweep marker, CHoCH line, entry zone and trade plan for a taken setup
void DrawSetup(const Setup &st, const datetime rightTime)
  {
   string id = PA_PREFIX + "SET_" + IntegerToString((long)st.sweepTime) + "_";
   bool buy = st.dir > 0;
   color zoneClr = buy ? C'20,70,50' : C'90,30,30';
   DrawSegment(id + "liq", st.sweptTime, st.sweepTime, st.sweptLevel, clrGold, STYLE_DOT);
   DrawText(id + "x", st.sweepTime, st.sweepExtreme, "x sweep", clrGold, buy ? ANCHOR_UPPER : ANCHOR_LOWER, 8);
   DrawSegment(id + "choch", st.chochFromTime, st.chochTime, st.chochLevel, clrDeepSkyBlue, STYLE_DASH);
   DrawText(id + "chochT", st.chochTime, st.chochLevel, "CHoCH", clrDeepSkyBlue, buy ? ANCHOR_LOWER : ANCHOR_UPPER);
   DrawRect(id + "zone", st.zoneTime, st.zoneHi, rightTime, st.zoneLo, zoneClr);
   DrawSegment(id + "entry", st.chochTime, rightTime, st.entry, clrWhite, STYLE_SOLID);
   DrawSegment(id + "sl", st.chochTime, rightTime, st.sl, clrRed, STYLE_SOLID);
   DrawSegment(id + "tp", st.chochTime, rightTime, st.tp, clrLime, STYLE_SOLID);
   DrawText(id + "info", rightTime, st.tp, StringFormat("%s | score %d | 1:%.1f", st.reason, st.score, st.rr),
            clrWhite, ANCHOR_RIGHT_LOWER, 8);
  }

void DashLine(const int row, const string txt, const color clr)
  {
   string name = PA_PREFIX + "DASH_" + IntegerToString(row);
   if(ObjectFind(0, name) < 0)
     {
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_XDISTANCE, 10);
      ObjectSetString(0, name, OBJPROP_FONT, "Consolas");
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 9);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
     }
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, 20 + row * 15);
   ObjectSetString(0, name, OBJPROP_TEXT, txt);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
  }

#endif
