//+------------------------------------------------------------------+
//| Analysis.mqh - ATR, swing points, market structure, key levels   |
//| All arrays are chronological: index 0 = oldest, n-1 = newest     |
//+------------------------------------------------------------------+
#ifndef PA_ANALYSIS_MQH
#define PA_ANALYSIS_MQH

#include "Types.mqh"

double CalcATR(const MqlRates &r[], const int period, const int endIdx)
  {
   if(endIdx < period)
      return 0.0;
   double sum = 0.0;
   for(int i = endIdx - period + 1; i <= endIdx; i++)
      sum += MathMax(r[i].high, r[i - 1].close) - MathMin(r[i].low, r[i - 1].close);
   return sum / period;
  }

void AddSwing(SwingPt &out[], const int idx, const datetime t, const double price, const bool isHigh)
  {
   int k = ArraySize(out);
   ArrayResize(out, k + 1);
   out[k].idx = idx;
   out[k].time = t;
   out[k].price = price;
   out[k].isHigh = isHigh;
  }

// Fractal swings: a high above `strength` bars on each side (only confirmed swings are returned)
int FindSwings(const MqlRates &r[], const int n, const int strength, SwingPt &out[])
  {
   ArrayResize(out, 0);
   for(int i = strength; i < n - strength; i++)
     {
      bool isHi = true, isLo = true;
      for(int k = 1; k <= strength; k++)
        {
         if(r[i].high <= r[i - k].high || r[i].high < r[i + k].high)
            isHi = false;
         if(r[i].low >= r[i - k].low || r[i].low > r[i + k].low)
            isLo = false;
        }
      if(isHi)
         AddSwing(out, i, r[i].time, r[i].high, true);
      if(isLo)
         AddSwing(out, i, r[i].time, r[i].low, false);
     }
   return ArraySize(out);
  }

// +1 = higher highs & higher lows, -1 = lower highs & lower lows, 0 = range/unclear
int StructureTrend(const SwingPt &sw[], const int cnt, const double lastClose)
  {
   double h1 = 0, h2 = 0, l1 = 0, l2 = 0;
   int fh = 0, fl = 0;
   for(int i = cnt - 1; i >= 0 && (fh < 2 || fl < 2); i--)
     {
      if(sw[i].isHigh && fh < 2)
        {
         if(fh == 0) h1 = sw[i].price; else h2 = sw[i].price;
         fh++;
        }
      if(!sw[i].isHigh && fl < 2)
        {
         if(fl == 0) l1 = sw[i].price; else l2 = sw[i].price;
         fl++;
        }
     }
   if(fh < 2 || fl < 2)
      return 0;
   if(h1 > h2 && l1 > l2 && lastClose > l1)
      return 1;
   if(h1 < h2 && l1 < l2 && lastClose < h1)
      return -1;
   return 0;
  }

// Cluster swing prices into horizontal levels (support/resistance, equal highs/lows)
int BuildLevels(const SwingPt &sw[], const int cnt, const double tol, const int minTouches, KeyLevel &out[])
  {
   KeyLevel tmp[];
   ArrayResize(tmp, 0);
   for(int i = 0; i < cnt; i++)
     {
      bool merged = false;
      for(int j = 0; j < ArraySize(tmp); j++)
        {
         if(MathAbs(tmp[j].price - sw[i].price) <= tol)
           {
            tmp[j].price = (tmp[j].price * tmp[j].touches + sw[i].price) / (tmp[j].touches + 1);
            tmp[j].touches++;
            merged = true;
            break;
           }
        }
      if(!merged)
        {
         int k = ArraySize(tmp);
         ArrayResize(tmp, k + 1);
         tmp[k].price = sw[i].price;
         tmp[k].touches = 1;
         tmp[k].firstTime = sw[i].time;
        }
     }
   ArrayResize(out, 0);
   for(int j = 0; j < ArraySize(tmp); j++)
     {
      if(tmp[j].touches < minTouches)
         continue;
      int k = ArraySize(out);
      ArrayResize(out, k + 1);
      out[k] = tmp[j];
     }
   return ArraySize(out);
  }

bool NearLevel(const KeyLevel &lv[], const int cnt, const double price, const double tol)
  {
   for(int i = 0; i < cnt; i++)
      if(MathAbs(lv[i].price - price) <= tol)
         return true;
   return false;
  }

bool IsPinBar(const MqlRates &b, const int dir)
  {
   double range = b.high - b.low;
   if(range <= 0)
      return false;
   double body = MathAbs(b.close - b.open);
   double wick = dir > 0 ? MathMin(b.open, b.close) - b.low : b.high - MathMax(b.open, b.close);
   return wick >= 2.0 * body && wick >= 0.5 * range;
  }

bool IsEngulfing(const MqlRates &cur, const MqlRates &prev, const int dir)
  {
   bool curDir = dir > 0 ? cur.close > cur.open : cur.close < cur.open;
   if(!curDir)
      return false;
   double curHi = MathMax(cur.open, cur.close), curLo = MathMin(cur.open, cur.close);
   double prvHi = MathMax(prev.open, prev.close), prvLo = MathMin(prev.open, prev.close);
   return curHi >= prvHi && curLo <= prvLo;
  }

#endif
