//+------------------------------------------------------------------+
//| PriceActionEA.mq5  (v2)                                          |
//| Multi-symbol, multi-timeframe price action EA:                   |
//|   H4 structure (bias) -> H1 levels & targets ->                  |
//|   M15 liquidity sweep -> CHoCH -> FVG/OB retracement entry       |
//| Attach to one chart; it scans and trades every listed symbol.    |
//+------------------------------------------------------------------+
#property copyright "kwame"
#property version   "2.00"
#property description "Sweep + change of character + retracement entry, min 1:3 RR, multi-symbol"

enum ENUM_ENTRY_MODE  { ENTRY_FVG_FIRST = 0, ENTRY_OB_FIRST = 1 };
enum ENUM_TARGET_MODE { TARGET_HYBRID = 0, TARGET_LIQUIDITY = 1, TARGET_FIXED_RR = 2 };
enum ENUM_TREND_MODE  { TREND_HTF = 0, TREND_HTF_OR_LEVEL_TF = 1, TREND_OFF = 2 };
enum ENUM_SIZING      { SIZE_RISK_PCT = 0, SIZE_PROFIT_BOOST = 1, SIZE_STEPPED = 2, SIZE_LOT_PER_BALANCE = 3 };

input group "Symbols"
input string           InpSymbols         = "XAUUSD,EURUSD,GBPUSD,USDJPY,USDCHF,AUDUSD,USDCAD,NZDUSD,US30,BTCUSD";
input string           InpSuffix          = "auto";     // Broker suffix: "auto" detects it (c, m, none...)
input bool             InpChartSymbolOnly = false;      // Trade only the chart symbol (single-pair tests)

input group "Timeframes"
input ENUM_TIMEFRAMES  InpTF              = PERIOD_M15; // Entry timeframe (sweep + CHoCH)
input ENUM_TIMEFRAMES  InpLevelTF         = PERIOD_H1;  // Levels & targets timeframe
input ENUM_TIMEFRAMES  InpHTF             = PERIOD_H4;  // Bias (structure) timeframe
input ENUM_TREND_MODE  InpTrendMode       = TREND_HTF;  // Which structure must agree

input group "Structure"
input int              InpSwingStrength   = 3;          // Entry TF: bars each side for a liquidity swing
input int              InpMiniStrength    = 2;          // Entry TF: bars each side for a CHoCH swing
input int              InpLevelStrength   = 3;          // Level TF: bars each side for swings
input int              InpHTFStrength     = 3;          // Bias TF: bars each side for swings
input int              InpBars            = 400;        // Bars analysed per timeframe
input int              InpLevelMinTouches = 2;          // Touches for a key level
input double           InpLevelTolATR     = 0.30;       // Level tolerance (x level-TF ATR)

input group "Setup"
input int              InpSweepLookback   = 12;         // Bars back to look for the sweep
input int              InpLiqLookback     = 60;         // Max age of the swept swing (bars)
input int              InpMaxSweepToChoch = 10;         // Max bars from sweep to CHoCH
input int              InpChochMaxAge     = 2;          // CHoCH within the last N closed bars
input ENUM_ENTRY_MODE  InpEntryMode       = ENTRY_FVG_FIRST;
input bool             InpEntryAtEdge     = true;       // Limit at zone edge (more fills) vs middle
input int              InpMinScore        = 2;          // Min confluence score
input bool             InpRequireMomentum = true;       // CHoCH candle must be big-bodied (>=1 ATR) or engulfing
input double           InpDisplATR        = 1.0;        // Body size (x ATR) that counts as displacement
input bool             InpContinuation    = false;      // Also trade trend-continuation BOS setups (no sweep)

input group "Stops & targets"
input double           InpSLBufferATR     = 0.30;       // Stop beyond the sweep (x entry-TF ATR)
input double           InpMinRiskATR      = 0.40;       // Reject stops tighter than this (x ATR)
input ENUM_TARGET_MODE InpTargetMode      = TARGET_HYBRID;
input double           InpMinRR           = 3.0;        // Minimum reward:risk
input double           InpMaxRR           = 6.0;        // Cap reward:risk
input double           InpFixedRR         = 3.0;        // RR in fixed mode

input group "Lot sizing"
input ENUM_SIZING      InpSizing          = SIZE_RISK_PCT;
input double           InpRiskPct         = 2.0;        // Risk per trade % (1-10)
input double           InpProfitRiskPct   = 10.0;       // Profit boost: extra risk as % of profits above start
input double           InpStepPct         = 10.0;       // Stepped: grow risk base every +N% balance
input double           InpLotPer          = 0.01;       // Lot-per-balance: lots ...
input double           InpPerBalance      = 1000;       // ... per this much balance (account currency)
input double           InpMartiMult       = 1.0;        // EXPERIMENT: risk x this after each loss (1 = off)
input double           InpMartiCapPct     = 20.0;       // EXPERIMENT: martingale risk cap % of balance
input bool             InpZoneRecovery    = false;      // EXPERIMENT: hedged zone recovery instead of stop losses
input double           InpZRTargetR       = 1.0;        // EXPERIMENT: zone recovery target (x zone width)
input int              InpZRMaxLevels     = 6;          // EXPERIMENT: close the cycle at a loss after N levels
input double           InpMaxRiskPct      = 10.0;       // Hard cap per trade % (also min-lot fallback)
input double           InpMaxLot          = 50.0;       // Never exceed this lot size

input group "Risk limits"
input int              InpMaxOpenTrades   = 4;          // Max trades + pending orders in total
input int              InpMaxPerSymbol    = 1;          // Max trades + pending orders per symbol
input int              InpMaxPerCurrency  = 2;          // Max trades on the same side of one currency
input double           InpDailyLossPct    = 8.0;        // Stop new trades after this daily loss % (0=off)
input double           InpMaxSpreadATR    = 0.20;       // Skip if spread > this x entry-TF ATR
input int              InpSkipHourFrom    = 23;         // Server hour: start of rollover window
input int              InpSkipHourTo      = 1;          // Server hour: end of rollover window
input bool             InpUseSessions     = true;       // Only open trades in the session window
input int              InpSessionFrom     = 7;          // Server hour: session start (London open)
input int              InpSessionTo       = 20;         // Server hour: session end (NY afternoon)

input group "Trade management"
input double           InpAddAtR          = 0.0;        // Add-to-winner at +R, original SL -> breakeven (0=off)
input double           InpAddRiskPct      = 2.0;        // Add-on risk % (its stop = original entry)
input int              InpPendingBars     = 16;         // Cancel unfilled limit after N entry-TF bars
input double           InpBE_R            = 0.0;        // Move SL to breakeven at +R (0=off)
input double           InpPartialR        = 0.0;        // Partial close at +R (0=off)
input double           InpPartialPct      = 50.0;       // Partial close size %
input double           InpTrailR          = 0.0;        // Start swing trailing at +R (0=off)
input double           InpTrailBufferATR  = 0.10;       // Trailing buffer (x ATR)

input group "Display"
input bool             InpDraw            = true;       // Draw structure, levels and setups
input bool             InpJournal         = true;       // Write every trade to Common\Files\PA_journal_<magic>.csv
input string           InpTag             = "";         // Test label added to the journal file name
input int              InpMaxSwingLabels  = 40;
input long             InpMagic           = 26100902;

#include "PA/Types.mqh"
#include "PA/Analysis.mqh"
#include "PA/Setup.mqh"
#include "PA/Risk.mqh"
#include "PA/Trade.mqh"
#include "PA/ZoneRecovery.mqh"
#include "PA/Draw.mqh"

SymState g_syms[];
int g_barsScanned = 0, g_barsNoTrend = 0, g_blocked = 0, g_placed = 0;

void PrintFunnel()
  {
   PrintFormat("FUNNEL bars scanned=%d  no trend=%d (%.0f%%)", g_barsScanned, g_barsNoTrend,
               g_barsScanned > 0 ? 100.0 * g_barsNoTrend / g_barsScanned : 0);
   for(int i = 0; i < F_COUNT; i++)
      PrintFormat("FUNNEL %-32s %d", g_funnelNames[i], g_funnel[i]);
   PrintFormat("FUNNEL blocked by risk rules=%d  orders placed=%d", g_blocked, g_placed);
  }

// Suffix of the chart symbol relative to any listed base name, e.g. "XAUUSDm" -> "m"
string ChartSuffix(const string &bases[])
  {
   for(int i = 0; i < ArraySize(bases); i++)
     {
      string b = bases[i];
      StringTrimLeft(b);
      StringTrimRight(b);
      if(b != "" && StringFind(_Symbol, b) == 0)
         return StringSubstr(_Symbol, StringLen(b));
     }
   return "";
  }

// Finds the broker's name for `base`: explicit suffix, or (auto) the chart's suffix then common ones
string ResolveSymbol(const string base, const string chartSuffix)
  {
   string cands[] = {"", "", "", "c", "m", "z", "pro", ".a", ".m", "#", "-ECN"};
   cands[0] = InpSuffix == "auto" ? chartSuffix : InpSuffix;
   for(int i = 0; i < ArraySize(cands); i++)
     {
      if(i > 0 && InpSuffix != "auto" && i > 1)
         break;                                      // explicit suffix: try it, then the bare name only
      string s = base + cands[i];
      if(SymbolSelect(s, true))
         return s;
     }
   return "";
  }

bool AddSymbol(const string raw, const string chartSuffix, string &missing)
  {
   string base = raw;
   StringTrimLeft(base);
   StringTrimRight(base);
   if(base == "")
      return false;
   string s = ResolveSymbol(base, chartSuffix);
   if(s == "")
     {
      missing += (missing == "" ? "" : ", ") + base;
      return false;
     }
   if(InpChartSymbolOnly && s != _Symbol)
      return false;
   int k = ArraySize(g_syms);
   ArrayResize(g_syms, k + 1);
   g_syms[k].name = s;
   g_syms[k].lastBar = 0;
   g_syms[k].lastSweepUsed = 0;
   g_syms[k].trend = 0;
   g_syms[k].status = "waiting";
   return true;
  }

int OnInit()
  {
   if(InpRiskPct <= 0 || InpRiskPct > 10 || InpMaxRiskPct < InpRiskPct)
     {
      Alert("PriceActionEA: InpRiskPct must be between 0 and 10, and InpMaxRiskPct must not be below it");
      return INIT_PARAMETERS_INCORRECT;
     }
   string parts[];
   int n = StringSplit(InpSymbols, ',', parts);
   string chartSuffix = ChartSuffix(parts);
   string missing = "";
   ArrayResize(g_syms, 0);
   for(int i = 0; i < n; i++)
      AddSymbol(parts[i], chartSuffix, missing);
   if(missing != "")
      PrintFormat("PriceActionEA: not available on this account - skipped: %s", missing);
   if(ArraySize(g_syms) == 0)
     {
      Alert(StringFormat("PriceActionEA: none of the symbols were found on this account (tried suffix '%s'). "
                         "Check the names in Market Watch and set InpSuffix.", InpSuffix == "auto" ? chartSuffix : InpSuffix));
      return INIT_PARAMETERS_INCORRECT;
     }
   string names = "";
   for(int i = 0; i < ArraySize(g_syms); i++)
      names += (i > 0 ? ", " : "") + g_syms[i].name;
   PrintFormat("PriceActionEA: trading %d symbols: %s", ArraySize(g_syms), names);
   string startKey = StringFormat("PA_%I64d_START", InpMagic);
   if(!GlobalVariableCheck(startKey) || MQLInfoInteger(MQL_TESTER))
      GlobalVariableSet(startKey, AccountInfoDouble(ACCOUNT_BALANCE));
   g_startBalance = GlobalVariableGet(startKey);
   g_trade.SetExpertMagicNumber((ulong)InpMagic);
   g_trade.SetDeviationInPoints(30);
   UpdateDay();
   JournalInit();
   EventSetTimer(5);
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   PrintFunnel();
   ObjectsDeleteAll(0, PA_PREFIX);
   Comment("");
  }

void OnTick()  { Run(); }

void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request,
                        const MqlTradeResult &result)
  {
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD)
      return;
   JournalOnDeal(trans.deal);
   if(InpMartiMult > 1.0 && HistoryDealSelect(trans.deal) && HistoryDealGetInteger(trans.deal, DEAL_MAGIC) == InpMagic)
     {
      long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
      if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY)
         MartingaleOnClose(HistoryDealGetDouble(trans.deal, DEAL_PROFIT) + HistoryDealGetDouble(trans.deal, DEAL_SWAP) +
                           HistoryDealGetDouble(trans.deal, DEAL_COMMISSION));
     }
  }
void OnTimer() { Run(); }

void Run()
  {
   UpdateDay();
   ManagePending();
   if(InpZoneRecovery)
      ZoneRecoveryManage();
   else
      ManagePositions();
   for(int i = 0; i < ArraySize(g_syms); i++)
     {
      datetime bt = iTime(g_syms[i].name, InpTF, 0);
      if(bt == 0 || bt == g_syms[i].lastBar)
         continue;
      g_syms[i].lastBar = bt;
      ProcessSymbol(g_syms[i]);
     }
   if(InpDraw)
      UpdateDashboard();
  }

int TrendOn(const string sym, const ENUM_TIMEFRAMES tf, const int strength)
  {
   MqlRates h[];
   int n = CopyRates(sym, tf, 1, 300, h);
   if(n < 50)
      return 0;
   SwingPt sw[];
   int c = FindSwings(h, n, strength, sw);
   return StructureTrend(sw, c, h[n - 1].close);
  }

int Bias(const string sym, const int levelTrend)
  {
   if(InpTrendMode == TREND_OFF)
      return 0;
   int htf = TrendOn(sym, InpHTF, InpHTFStrength);
   if(htf == 0 && InpTrendMode == TREND_HTF_OR_LEVEL_TF)
      return levelTrend;
   return htf;
  }

void ProcessSymbol(SymState &ss)
  {
   string sym = ss.name;
   MqlRates r[], hr[];
   int n = CopyRates(sym, InpTF, 1, InpBars, r);       // closed bars only, oldest first
   int hn = CopyRates(sym, InpLevelTF, 1, InpBars, hr);
   if(n < 100 || hn < 100)
     {
      ss.status = "loading data";
      return;
     }
   double atr = CalcATR(r, 14, n - 1);
   double hatr = CalcATR(hr, 14, hn - 1);
   SwingPt sw[], mini[], hsw[];
   int swc = FindSwings(r, n, InpSwingStrength, sw);
   int mc = FindSwings(r, n, InpMiniStrength, mini);
   int hswc = FindSwings(hr, hn, InpLevelStrength, hsw);
   KeyLevel lv[];
   double levelTol = InpLevelTolATR * hatr;
   int lvc = BuildLevels(hsw, hswc, levelTol, InpLevelMinTouches, lv);
   double pdh = iHigh(sym, PERIOD_D1, 1), pdl = iLow(sym, PERIOD_D1, 1);
   ss.trend = Bias(sym, StructureTrend(hsw, hswc, hr[hn - 1].close));
   datetime right = r[n - 1].time + PeriodSeconds(InpTF) * 12;

   bool onChart = InpDraw && sym == _Symbol;
   if(onChart)
     {
      DrawStructure(hsw, hswc, InpMaxSwingLabels);
      DrawLevels(lv, lvc, levelTol / 2.0, right);
     }
   TrailPositions(sym, mini, mc, atr);

   g_barsScanned++;
   if(InpTrendMode != TREND_OFF && ss.trend == 0)
     {
      g_barsNoTrend++;
      ss.status = "no trend";
      return;
     }
   ss.status = "scanning";
   for(int d = 1; d >= -1; d -= 2)
     {
      if(InpTrendMode != TREND_OFF && d != ss.trend)
         continue;
      Setup st;
      ResetSetup(st);
      bool found = DetectSetup(r, n, sw, swc, mini, mc, hr, hn, hsw, hswc, lv, lvc, levelTol, atr, pdh, pdl, d, st);
      if(!found && InpContinuation)
         found = DetectContinuation(r, n, mini, mc, hr, hn, hsw, hswc, lv, lvc, levelTol, atr, pdh, pdl, d, st);
      if(!found)
         continue;
      if(st.sweepTime == ss.lastSweepUsed)
         continue;
      ss.lastSweepUsed = st.sweepTime;
      HandleSetup(ss, st, atr, onChart, right);
     }
  }

void HandleSetup(SymState &ss, const Setup &st, const double atr, const bool onChart, const datetime right)
  {
   string side = st.dir > 0 ? "BUY" : "SELL";
   string block = TradeBlockReason(ss.name, st.dir, atr);
   if(block != "")
     {
      ss.status = "setup skipped: " + block;
      g_blocked++;
      PrintFormat("%s %s setup skipped (%s): %s", ss.name, side, block, st.reason);
      return;
     }
   bool ok = PlaceSetup(ss.name, st);
   if(ok)
     {
      g_placed++;
      JournalAdd((long)g_trade.ResultOrder(), ss.name, st, atr);
      if(InpZoneRecovery)
         ZRRemember((long)g_trade.ResultOrder(), MathAbs(st.entry - st.sl));
     }
   ss.status = ok ? StringFormat("%s placed 1:%.1f", side, st.rr) : "order failed/invalid";
   PrintFormat("%s %s %s entry=%.5f sl=%.5f tp=%.5f 1:%.2f score=%d %s", ss.name, side,
               ok ? "PLACED" : "REJECTED", st.entry, st.sl, st.tp, st.rr, st.score, st.reason);
   if(onChart)
      DrawSetup(st, right);
  }

void UpdateDashboard()
  {
   DashLine(0, StringFormat("PriceActionEA v2 | Bal %.2f  Eq %.2f  Day %+.2f%%  | Open %d/%d | Risk %.1f%% of %.0f",
                            AccountInfoDouble(ACCOUNT_BALANCE), AccountInfoDouble(ACCOUNT_EQUITY), DayPnLPct(),
                            CountOurs(""), InpMaxOpenTrades, InpRiskPct, RiskBase()), clrWhite);
   for(int i = 0; i < ArraySize(g_syms); i++)
     {
      string tr = g_syms[i].trend > 0 ? "UP  " : (g_syms[i].trend < 0 ? "DOWN" : "--  ");
      color clr = g_syms[i].trend > 0 ? clrMediumSeaGreen : (g_syms[i].trend < 0 ? clrTomato : clrSilver);
      DashLine(i + 1, StringFormat("%-10s %s  %s%s", g_syms[i].name, tr,
                                   CountOurs(g_syms[i].name) > 0 ? "[IN TRADE] " : "", g_syms[i].status), clr);
     }
  }
//+------------------------------------------------------------------+
