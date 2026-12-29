//+------------------------------------------------------------------+
//| Setup.mqh - liquidity sweep -> CHoCH -> retracement entry model  |
//| Entry timeframe arrays (r, sw, mini) find the trigger;           |
//| level timeframe arrays (hr, hsw, lv) give location and targets.  |
//+------------------------------------------------------------------+
#ifndef PA_SETUP_MQH
#define PA_SETUP_MQH

#include "Analysis.mqh"

// Filter funnel: how many candidates survive each rule (printed when the EA stops)
#define F_SWEEP     0
#define F_FAILED    1
#define F_CHOCH     2
#define F_NOZONE    3
#define F_ENTRYSIDE 4
#define F_TIGHT     5
#define F_RR        6
#define F_SCORE     7
#define F_VALID     8
#define F_COUNT     9
int g_funnel[F_COUNT];
string g_funnelNames[F_COUNT] = {"sweeps", "sweep failed (closed through)", "CHoCH confirmed",
                                 "no FVG/OB zone", "entry not behind price", "stop too tight",
                                 "RR below minimum", "score/momentum filter", "VALID setups"};

bool Reject(const bool count, const int stage)
  {
   if(count)
      g_funnel[stage]++;
   return false;
  }

// Bar s swept a confirmed, untouched swing (low for buys, high for sells) and closed back inside
int FindSweptSwing(const MqlRates &r[], const SwingPt &sw[], const int swc, const int s, const int dir)
  {
   for(int j = swc - 1; j >= 0; j--)
     {
      if(sw[j].isHigh != (dir < 0))
         continue;
      if(sw[j].idx + InpSwingStrength >= s)
         continue;                                   // not confirmed before the sweep bar
      if(s - sw[j].idx > InpLiqLookback)
         break;
      double lvl = sw[j].price;
      bool swept = dir > 0 ? (r[s].low < lvl && r[s].close > lvl) : (r[s].high > lvl && r[s].close < lvl);
      if(!swept)
         continue;
      bool fresh = true;                             // level must not have been taken before
      for(int k = sw[j].idx + 1; k < s && fresh; k++)
         if(dir > 0 ? r[k].low < lvl : r[k].high > lvl)
            fresh = false;
      if(fresh)
         return j;
     }
   return -1;
  }

// The minor swing (opposite side) that price must break to confirm the change of character
int FindChochSwing(const SwingPt &mini[], const int mc, const int s, const int dir)
  {
   for(int j = mc - 1; j >= 0; j--)
     {
      if(mini[j].idx >= s)
         continue;
      if(s - mini[j].idx > 30)
         break;
      if(mini[j].isHigh == (dir > 0))
         return j;
     }
   return -1;
  }

// Entry zone inside the displacement leg [s..c]: fair value gap or order block
bool FindEntryZone(const MqlRates &r[], const int s, const int c, const int dir, Setup &st)
  {
   bool gotFvg = false, gotOb = false;
   double fHi = 0, fLo = 0, oHi = 0, oLo = 0, oOpen = 0;
   datetime fT = 0, oT = 0;
   for(int m = c - 1; m >= s + 1 && !gotFvg; m--)
     {
      if(dir > 0 && r[m - 1].high < r[m + 1].low)
        { fLo = r[m - 1].high; fHi = r[m + 1].low; fT = r[m - 1].time; gotFvg = true; }
      if(dir < 0 && r[m - 1].low > r[m + 1].high)
        { fHi = r[m - 1].low; fLo = r[m + 1].high; fT = r[m - 1].time; gotFvg = true; }
     }
   for(int k = c - 1; k >= s && !gotOb; k--)
     {
      bool opposite = dir > 0 ? r[k].close < r[k].open : r[k].close > r[k].open;
      if(!opposite)
         continue;
      oHi = r[k].high; oLo = r[k].low; oT = r[k].time; oOpen = r[k].open;
      gotOb = true;
     }
   bool useFvg = gotFvg && (InpEntryMode == ENTRY_FVG_FIRST || !gotOb);
   if(useFvg)
     {
      st.zoneHi = fHi; st.zoneLo = fLo; st.zoneTime = fT; st.zoneType = "FVG";
      double edge = dir > 0 ? fHi : fLo;
      st.entry = InpEntryAtEdge ? edge : (fHi + fLo) / 2.0;
     }
   else if(gotOb)
     {
      st.zoneHi = oHi; st.zoneLo = oLo; st.zoneTime = oT; st.zoneType = "OB";
      double edge = dir > 0 ? oHi : oLo;
      st.entry = InpEntryAtEdge ? edge : oOpen;
     }
   else
      return false;
   st.score += (gotFvg ? 1 : 0) + (gotOb ? 1 : 0);
   return true;
  }

// Nearest untaken opposing liquidity on the level timeframe (swing or previous-day extreme)
double FindLiquidityTarget(const MqlRates &hr[], const int hn, const SwingPt &hsw[], const int hswc,
                           const int dir, const double beyond, const double pdh, const double pdl)
  {
   double best = 0;
   for(int j = hswc - 1; j >= 0; j--)
     {
      if(hsw[j].isHigh != (dir > 0))
         continue;
      double p = hsw[j].price;
      if(dir > 0 ? p <= beyond : p >= beyond)
         continue;
      bool taken = false;
      for(int k = hsw[j].idx + 1; k < hn && !taken; k++)
         if(dir > 0 ? hr[k].high > p : hr[k].low < p)
            taken = true;
      if(taken)
         continue;
      if(best == 0 || (dir > 0 ? p < best : p > best))
         best = p;
     }
   double pd = dir > 0 ? pdh : pdl;
   if(pd > 0 && (dir > 0 ? pd > beyond : pd < beyond))
      if(best == 0 || (dir > 0 ? pd < best : pd > best))
         best = pd;
   return best;
  }

// TARGET_LIQUIDITY: next liquidity must be >= MinRR away.
// TARGET_HYBRID:    MinRR fixed, extended to the next liquidity beyond it (up to MaxRR).
// TARGET_FIXED_RR:  always FixedRR.
bool SetTargets(const MqlRates &hr[], const int hn, const SwingPt &hsw[], const int hswc,
                const double pdh, const double pdl, Setup &st)
  {
   double risk = MathAbs(st.entry - st.sl);
   double minTp = st.entry + st.dir * InpMinRR * risk;
   double tp = 0;
   if(InpTargetMode == TARGET_FIXED_RR)
      tp = st.entry + st.dir * InpFixedRR * risk;
   else if(InpTargetMode == TARGET_HYBRID)
     {
      double liq = FindLiquidityTarget(hr, hn, hsw, hswc, st.dir, minTp, pdh, pdl);
      tp = liq != 0 ? liq : minTp;
     }
   else
     {
      tp = FindLiquidityTarget(hr, hn, hsw, hswc, st.dir, st.entry, pdh, pdl);
      if(tp == 0)
         tp = minTp;                                 // open space: nothing to aim at
     }
   double rr = MathAbs(tp - st.entry) / risk;
   if(rr < InpMinRR - 1e-9)
      return false;
   if(rr > InpMaxRR)
     {
      tp = st.entry + st.dir * InpMaxRR * risk;
      rr = InpMaxRR;
     }
   st.tp = tp;
   st.rr = rr;
   return true;
  }

void ScoreConfluence(const MqlRates &r[], const int s, const int c, const KeyLevel &lv[], const int lvc,
                     const double tol, const double pdh, const double pdl, const double atr, Setup &st)
  {
   string parts = (st.isCont ? "Cont+BOS " : "Sweep+CHoCH ") + st.zoneType;
   double pd = st.dir > 0 ? pdl : pdh;
   if(NearLevel(lv, lvc, st.sweptLevel, tol) || (pd > 0 && MathAbs(st.sweptLevel - pd) <= tol))
     { st.score += 2; parts += " +KeyLvl"; }
   if(IsPinBar(r[s], st.dir))
     { st.score += 1; parts += " +Pin"; }
   if(IsEngulfing(r[c], r[c - 1], st.dir))
     { st.score += 1; parts += " +Engulf"; st.momentum = true; }
   if(MathAbs(r[c].close - r[c].open) >= InpDisplATR * atr)
     { st.score += 1; parts += " +Displ"; st.momentum = true; }
   st.reason = parts;
  }

// Common tail for every setup type: entry zone, stop, target, confluence and filters.
// Caller fills dir, sweptLevel/sweptTime, chochFromTime and isCont beforehand.
bool BuildSetup(const MqlRates &r[], const int n, const int s, const int c, const double ext, const double chochLvl,
                const MqlRates &hr[], const int hn, const SwingPt &hsw[], const int hswc,
                const KeyLevel &lv[], const int lvc, const double levelTol,
                const double atr, const double pdh, const double pdl, const bool fresh, Setup &st)
  {
   int last = n - 1;
   st.sweepTime = r[s].time;
   st.sweepExtreme = ext;
   st.chochTime = r[c].time;
   st.chochLevel = chochLvl;
   if(!FindEntryZone(r, s, c, st.dir, st))
      return Reject(fresh, F_NOZONE);
   if(st.dir > 0 ? st.entry >= r[last].close : st.entry <= r[last].close)
      return Reject(fresh, F_ENTRYSIDE);
   st.sl = ext - st.dir * InpSLBufferATR * atr;
   if(MathAbs(st.entry - st.sl) < InpMinRiskATR * atr)
      return Reject(fresh, F_TIGHT);
   if(!SetTargets(hr, hn, hsw, hswc, pdh, pdl, st))
      return Reject(fresh, F_RR);
   ScoreConfluence(r, s, c, lv, lvc, levelTol, pdh, pdl, atr, st);
   st.valid = st.score >= InpMinScore && (st.momentum || !InpRequireMomentum);
   if(fresh)
      g_funnel[st.valid ? F_VALID : F_SCORE]++;
   return st.valid;
  }

// Trend continuation: the last closed bar breaks the latest minor swing (BOS) in the bias
// direction - no liquidity sweep required. Stop goes beyond the pullback extreme before the break.
bool DetectContinuation(const MqlRates &r[], const int n, const SwingPt &mini[], const int mc,
                        const MqlRates &hr[], const int hn, const SwingPt &hsw[], const int hswc,
                        const KeyLevel &lv[], const int lvc, const double levelTol,
                        const double atr, const double pdh, const double pdl, const int dir, Setup &st)
  {
   int last = n - 1;
   int cj = FindChochSwing(mini, mc, last, dir);
   if(cj < 0)
      return false;
   double lvl = mini[cj].price;
   bool broke = dir > 0 ? (r[last].close > lvl && r[last - 1].close <= lvl)
                        : (r[last].close < lvl && r[last - 1].close >= lvl);
   if(!broke)
      return false;
   int s = mini[cj].idx;                             // pullback extreme between the swing and the break
   for(int k = mini[cj].idx + 1; k < last; k++)
      if(dir > 0 ? r[k].low < r[s].low : r[k].high > r[s].high)
         s = k;
   if(s >= last || last - s > InpMaxSweepToChoch)
      return false;
   double ext = dir > 0 ? r[s].low : r[s].high;
   ResetSetup(st);
   st.dir = dir;
   st.isCont = true;
   st.sweptLevel = ext;
   st.sweptTime = r[s].time;
   st.chochFromTime = mini[cj].time;
   return BuildSetup(r, n, s, last, ext, lvl, hr, hn, hsw, hswc, lv, lvc, levelTol, atr, pdh, pdl, true, st);
  }

// Scan recent entry-TF bars for the newest complete setup in direction `dir`
bool DetectSetup(const MqlRates &r[], const int n, const SwingPt &sw[], const int swc,
                 const SwingPt &mini[], const int mc,
                 const MqlRates &hr[], const int hn, const SwingPt &hsw[], const int hswc,
                 const KeyLevel &lv[], const int lvc, const double levelTol,
                 const double atr, const double pdh, const double pdl, const int dir, Setup &st)
  {
   int last = n - 1;
   for(int s = last - 1; s >= last - InpSweepLookback && s > 1; s--)
     {
      int j = FindSweptSwing(r, sw, swc, s, dir);
      if(j < 0)
         continue;
      if(s == last - 1)
         g_funnel[F_SWEEP]++;
      int cj = FindChochSwing(mini, mc, s, dir);
      if(cj < 0)
         continue;
      double chochLvl = mini[cj].price;
      double ext = dir > 0 ? r[s].low : r[s].high;
      int c = -1;
      bool failed = false;
      for(int k = s + 1; k <= last && c < 0 && !failed; k++)
        {
         ext = dir > 0 ? MathMin(ext, r[k].low) : MathMax(ext, r[k].high);
         if(dir > 0 ? r[k].close < sw[j].price : r[k].close > sw[j].price)
            failed = true;                          // sweep turned into a real breakdown
         else if(dir > 0 ? r[k].close > chochLvl : r[k].close < chochLvl)
            c = k;
        }
      if(failed && last - s <= 1)
         g_funnel[F_FAILED]++;
      if(failed || c < 0 || last - c >= InpChochMaxAge || c - s > InpMaxSweepToChoch)
         continue;
      bool fresh = c == last;                       // count each CHoCH event once
      if(fresh)
         g_funnel[F_CHOCH]++;

      ResetSetup(st);
      st.dir = dir;
      st.sweptLevel = sw[j].price;
      st.sweptTime = sw[j].time;
      st.chochFromTime = mini[cj].time;
      return BuildSetup(r, n, s, c, ext, chochLvl, hr, hn, hsw, hswc, lv, lvc, levelTol, atr, pdh, pdl, fresh, st);
     }
   return false;
  }

#endif
