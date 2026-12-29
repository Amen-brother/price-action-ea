//+------------------------------------------------------------------+
//| Risk.mqh - position sizing, exposure limits, daily loss guard    |
//+------------------------------------------------------------------+
#ifndef PA_RISK_MQH
#define PA_RISK_MQH

int    g_dayKey = 0;
double g_dayStartEquity = 0;
double g_startBalance = 0;

int VolumeDigits(const double step)
  {
   if(step <= 0)
      return 2;
   return (int)MathMax(0, MathCeil(-MathLog10(step) - 1e-9));
  }

double FloorLots(const string sym, const double lots)
  {
   double step = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(step <= 0)
      return 0;
   return NormalizeDouble(MathFloor(lots / step + 1e-9) * step, VolumeDigits(step));
  }

// Rounds down to the volume step; returns 0 if below the broker minimum
double NormalizeLots(const string sym, double lots)
  {
   lots = FloorLots(sym, lots);
   if(lots < SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN))
      return 0;
   return MathMin(lots, SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX));
  }

// Balance figure that risk % is applied to. Stepped mode only moves in InpStepPct increments.
double RiskBase()
  {
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   if(InpSizing != SIZE_STEPPED || g_startBalance <= 0 || InpStepPct <= 0)
      return bal;
   double g = 1.0 + InpStepPct / 100.0;
   double k = MathFloor(MathLog(bal / g_startBalance) / MathLog(g));
   return g_startBalance * MathPow(g, k);
  }

// Money at risk per trade. Profit boost: RiskPct of the starting balance plus ProfitRiskPct of
// profits above it - cautious with the deposit, pressing harder only with winnings.
double BaseRiskMoney()
  {
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   if(InpSizing == SIZE_PROFIT_BOOST && g_startBalance > 0)
     {
      if(bal <= g_startBalance)
         return bal * InpRiskPct / 100.0;
      return g_startBalance * InpRiskPct / 100.0 + (bal - g_startBalance) * InpProfitRiskPct / 100.0;
     }
   return RiskBase() * InpRiskPct / 100.0;
  }

// EXPERIMENT - martingale across the whole account: every closed loss (any symbol) multiplies the
// next trade's risk by InpMartiMult, a win resets it, a breakeven close leaves it unchanged.
int g_lossStreak = 0;

void MartingaleOnClose(const double netProfit)
  {
   double band = AccountInfoDouble(ACCOUNT_BALANCE) * 0.001;   // +-0.1% of balance counts as breakeven
   if(netProfit < -band)
      g_lossStreak++;
   else if(netProfit > band)
      g_lossStreak = 0;
  }

double RiskMoney()
  {
   double money = BaseRiskMoney();
   if(InpMartiMult <= 1.0 || g_lossStreak == 0)
      return money;
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   return MathMin(money * MathPow(InpMartiMult, g_lossStreak), bal * InpMartiCapPct / 100.0);
  }

double LossPerLot(const string sym, const int dir, const double entry, const double sl)
  {
   double loss = 0;
   ENUM_ORDER_TYPE type = dir > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   if(!OrderCalcProfit(type, sym, 1.0, entry, sl, loss))
      return 0;
   return MathAbs(loss);
  }

// Lots for a given money risk, capped at InpMaxRiskPct of balance and InpMaxLot.
// Small-account mode: use the broker minimum lot only if that stays within the cap.
double LotsForRisk(const string sym, const double lossPerLot, const double riskMoney)
  {
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double capLots = bal * InpMaxRiskPct / 100.0 / lossPerLot;
   double lots = MathMin(MathMin(riskMoney / lossPerLot, capLots), InpMaxLot);
   double vmin = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   if(FloorLots(sym, lots) < vmin)
      return vmin <= capLots ? vmin : 0;
   return NormalizeLots(sym, lots);
  }

// Lot size for a new setup trade from entry to sl, per the chosen sizing mode.
double CalcLots(const string sym, const int dir, const double entry, const double sl)
  {
   double lossPerLot = LossPerLot(sym, dir, entry, sl);
   if(lossPerLot <= 0)
      return 0;
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   if(InpSizing != SIZE_LOT_PER_BALANCE)
      return LotsForRisk(sym, lossPerLot, RiskMoney());
   double lots = MathFloor(bal / InpPerBalance) * InpLotPer;
   double capLots = bal * InpMaxRiskPct / 100.0 / lossPerLot;
   lots = MathMin(MathMin(lots, capLots), InpMaxLot);
   double vmin = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   if(FloorLots(sym, lots) < vmin)
      return vmin <= capLots ? vmin : 0;             // small-account mode: min lot only if within the cap
   return NormalizeLots(sym, lots);
  }

bool IsOurs(const long magic)
  {
   return magic == InpMagic;
  }

// Positions + pending orders of this EA; sym == "" counts all symbols
int CountOurs(const string sym)
  {
   int cnt = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      if(PositionGetTicket(i) == 0 || !IsOurs(PositionGetInteger(POSITION_MAGIC)))
         continue;
      if(sym == "" || PositionGetString(POSITION_SYMBOL) == sym)
         cnt++;
     }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      if(OrderGetTicket(i) == 0 || !IsOurs(OrderGetInteger(ORDER_MAGIC)))
         continue;
      if(sym == "" || OrderGetString(ORDER_SYMBOL) == sym)
         cnt++;
     }
   return cnt;
  }

// +1 if a trade in `dir` on `sym` is long currency `ccy`, -1 if short, 0 if unrelated
int CurrencySide(const string sym, const int dir, const string ccy)
  {
   string base = SymbolInfoString(sym, SYMBOL_CURRENCY_BASE);
   string quote = SymbolInfoString(sym, SYMBOL_CURRENCY_PROFIT);
   if(base == quote)
      return 0;                                      // indices etc.: no currency pair exposure
   if(base == ccy)
      return dir;
   if(quote == ccy)
      return -dir;
   return 0;
  }

int OrderDir(const long type)
  {
   return (type == ORDER_TYPE_BUY_LIMIT || type == ORDER_TYPE_BUY_STOP || type == ORDER_TYPE_BUY) ? 1 : -1;
  }

// Our trades already on the same side of `ccy` as the proposed trade (e.g. "short USD")
int SameSideExposure(const string sym, const int dir, const string ccy)
  {
   int side = CurrencySide(sym, dir, ccy);
   if(side == 0)
      return 0;
   int cnt = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      if(PositionGetTicket(i) == 0 || !IsOurs(PositionGetInteger(POSITION_MAGIC)))
         continue;
      int d = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? 1 : -1;
      if(CurrencySide(PositionGetString(POSITION_SYMBOL), d, ccy) == side)
         cnt++;
     }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      if(OrderGetTicket(i) == 0 || !IsOurs(OrderGetInteger(ORDER_MAGIC)))
         continue;
      int d = OrderDir(OrderGetInteger(ORDER_TYPE));
      if(CurrencySide(OrderGetString(ORDER_SYMBOL), d, ccy) == side)
         cnt++;
     }
   return cnt;
  }

bool CurrencyExposureFull(const string sym, const int dir)
  {
   string base = SymbolInfoString(sym, SYMBOL_CURRENCY_BASE);
   string quote = SymbolInfoString(sym, SYMBOL_CURRENCY_PROFIT);
   return SameSideExposure(sym, dir, base) >= InpMaxPerCurrency ||
          SameSideExposure(sym, dir, quote) >= InpMaxPerCurrency;
  }

void UpdateDay()
  {
   MqlDateTime t;
   TimeToStruct(TimeCurrent(), t);
   int key = t.year * 1000 + t.day_of_year;
   if(key != g_dayKey)
     {
      g_dayKey = key;
      g_dayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
     }
  }

double DayPnLPct()
  {
   if(g_dayStartEquity <= 0)
      return 0;
   return (AccountInfoDouble(ACCOUNT_EQUITY) - g_dayStartEquity) / g_dayStartEquity * 100.0;
  }

bool DailyLossHit()
  {
   return InpDailyLossPct > 0 && DayPnLPct() <= -InpDailyLossPct;
  }

bool HourInWindow(const int from, const int to)
  {
   if(from == to)
      return false;
   MqlDateTime t;
   TimeToStruct(TimeCurrent(), t);
   if(from < to)
      return t.hour >= from && t.hour < to;
   return t.hour >= from || t.hour < to;            // window wraps midnight
  }

// Returns "" when a new trade is allowed, otherwise the reason it is blocked
string TradeBlockReason(const string sym, const int dir, const double atr)
  {
   if(DailyLossHit())
      return "daily loss limit";
   if(HourInWindow(InpSkipHourFrom, InpSkipHourTo))
      return "rollover hours";
   if(InpUseSessions && !HourInWindow(InpSessionFrom, InpSessionTo))
      return "outside session";
   if(CountOurs(sym) >= InpMaxPerSymbol)
      return "already in trade";
   if(CountOurs("") >= InpMaxOpenTrades)
      return "max open trades";
   if(CurrencyExposureFull(sym, dir))
      return "currency exposure";
   double spread = SymbolInfoDouble(sym, SYMBOL_ASK) - SymbolInfoDouble(sym, SYMBOL_BID);
   if(atr > 0 && spread > InpMaxSpreadATR * atr)
      return "spread too wide";
   return "";
  }

#endif
