//+------------------------------------------------------------------+
//| Trade.mqh - order placement and open-trade management            |
//+------------------------------------------------------------------+
#ifndef PA_TRADE_MQH
#define PA_TRADE_MQH

#include <Trade/Trade.mqh>
#include "Risk.mqh"
#include "Journal.mqh"

CTrade g_trade;

double RoundToTick(const string sym, const double price)
  {
   double ts = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   if(ts > 0)
      return NormalizeDouble(MathRound(price / ts) * ts, digits);
   return NormalizeDouble(price, digits);
  }

// Places a limit order at the setup entry, or a market order if price is already there.
bool PlaceSetup(const string sym, const Setup &st)
  {
   MqlTick tk;
   if(!SymbolInfoTick(sym, tk))
      return false;
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   double minDist = (double)SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL) * pt;
   double entry = RoundToTick(sym, st.entry);
   double sl = RoundToTick(sym, st.sl);
   double tp = RoundToTick(sym, st.tp);
   string cmt = StringFormat("PA %s 1:%.1f", st.zoneType, st.rr);
   double osl = InpZoneRecovery ? 0 : sl;           // zone recovery manages exits itself
   double otp = InpZoneRecovery ? 0 : tp;
   g_trade.SetTypeFillingBySymbol(sym);

   if(st.dir > 0)
     {
      if(tk.bid <= sl || tk.bid >= tp)
         return false;
      if(entry < tk.ask - minDist)
        {
         double lots = CalcLots(sym, 1, entry, sl);
         return lots > 0 && g_trade.BuyLimit(lots, entry, sym, osl, otp, ORDER_TIME_GTC, 0, cmt);
        }
      if((tp - tk.ask) / (tk.ask - sl) < InpMinRR)
         return false;
      double mLots = CalcLots(sym, 1, tk.ask, sl);
      return mLots > 0 && g_trade.Buy(mLots, sym, 0, osl, otp, cmt);
     }
   if(tk.ask >= sl || tk.ask <= tp)
      return false;
   if(entry > tk.bid + minDist)
     {
      double lots = CalcLots(sym, -1, entry, sl);
      return lots > 0 && g_trade.SellLimit(lots, entry, sym, osl, otp, ORDER_TIME_GTC, 0, cmt);
     }
   if((tk.bid - tp) / (sl - tk.bid) < InpMinRR)
      return false;
   double sLots = CalcLots(sym, -1, tk.bid, sl);
   return sLots > 0 && g_trade.Sell(sLots, sym, 0, osl, otp, cmt);
  }

// Cancel limit orders that are too old or whose move already reached the target
void ManagePending()
  {
   int maxAge = InpPendingBars * PeriodSeconds(InpTF);
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0 || !IsOurs(OrderGetInteger(ORDER_MAGIC)))
         continue;
      string sym = OrderGetString(ORDER_SYMBOL);
      long type = OrderGetInteger(ORDER_TYPE);
      double tp = OrderGetDouble(ORDER_TP);
      bool expired = TimeCurrent() - (datetime)OrderGetInteger(ORDER_TIME_SETUP) > maxAge;
      bool missed = tp > 0 &&
                    ((type == ORDER_TYPE_BUY_LIMIT && SymbolInfoDouble(sym, SYMBOL_BID) >= tp) ||
                     (type == ORDER_TYPE_SELL_LIMIT && SymbolInfoDouble(sym, SYMBOL_ASK) <= tp));
      if(expired || missed)
         g_trade.OrderDelete(ticket);
     }
  }

string GvKey(const string what, const long id)
  {
   return StringFormat("PA_%I64d_%s_%I64d", InpMagic, what, id);
  }

// Original risk distance, remembered the first time the position is seen
double InitialRisk(const long id, const double open, const double sl)
  {
   string key = GvKey("R", id);
   if(GlobalVariableCheck(key))
      return GlobalVariableGet(key);
   double r = MathAbs(open - sl);
   if(r > 0)
      GlobalVariableSet(key, r);
   return r;
  }

// Breakeven and partial close, evaluated every tick
void ManagePositions()
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !IsOurs(PositionGetInteger(POSITION_MAGIC)))
         continue;
      string sym = PositionGetString(POSITION_SYMBOL);
      long id = PositionGetInteger(POSITION_IDENTIFIER);
      int dir = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? 1 : -1;
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP);
      double vol = PositionGetDouble(POSITION_VOLUME);
      double risk = InitialRisk(id, open, sl);
      if(risk <= 0)
         continue;
      double px = dir > 0 ? SymbolInfoDouble(sym, SYMBOL_BID) : SymbolInfoDouble(sym, SYMBOL_ASK);
      double profitR = dir * (px - open) / risk;
      JournalTrack(id, open, sl, px);

      string pKey = GvKey("P", id);
      if(InpPartialR > 0 && profitR >= InpPartialR && !GlobalVariableCheck(pKey))
        {
         double part = NormalizeLots(sym, vol * InpPartialPct / 100.0);
         if(part > 0 && part < vol && g_trade.PositionClosePartial(ticket, part))
            GlobalVariableSet(pKey, 1);
        }
      if(InpBE_R > 0 && profitR >= InpBE_R && dir * (sl - open) < 0)
         g_trade.PositionModify(ticket, RoundToTick(sym, open), tp);
      if(InpAddAtR > 0 && profitR >= InpAddAtR && !IsAddOn())
         TryAddToWinner(ticket, sym, id, dir, open, sl, tp);
     }
  }

bool IsAddOn()
  {
   return StringFind(PositionGetString(POSITION_COMMENT), "PA ADD") == 0;
  }

// Pyramid: once the original trade is +InpAddAtR, lock it at breakeven and open an add-on
// whose stop is the original entry. Worst case after this: the add-on loses InpAddRiskPct.
void TryAddToWinner(const ulong ticket, const string sym, const long id, const int dir,
                    const double open, const double sl, const double tp)
  {
   string aKey = GvKey("A", id);
   if(GlobalVariableCheck(aKey))
      return;
   double be = RoundToTick(sym, open);
   if(dir * (sl - open) < 0 && !g_trade.PositionModify(ticket, be, tp))
      return;
   double px = dir > 0 ? SymbolInfoDouble(sym, SYMBOL_ASK) : SymbolInfoDouble(sym, SYMBOL_BID);
   double lossPerLot = LossPerLot(sym, dir, px, be);
   if(lossPerLot <= 0)
      return;
   double riskMoney = AccountInfoDouble(ACCOUNT_BALANCE) * InpAddRiskPct / 100.0;
   double lots = LotsForRisk(sym, lossPerLot, riskMoney);
   GlobalVariableSet(aKey, 1);                       // one add-on per original trade, even if it fails
   if(lots <= 0)
      return;
   g_trade.SetTypeFillingBySymbol(sym);
   bool ok = dir > 0 ? g_trade.Buy(lots, sym, 0, be, tp, "PA ADD") : g_trade.Sell(lots, sym, 0, be, tp, "PA ADD");
   PrintFormat("%s add-to-winner %s %.2f lots sl=%.5f tp=%.5f", sym, ok ? "OPENED" : "FAILED", lots, be, tp);
  }

// Trail the stop behind the latest confirmed minor swing (called once per new bar)
void TrailPositions(const string sym, const SwingPt &mini[], const int mc, const double atr)
  {
   if(InpTrailR <= 0)
      return;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !IsOurs(PositionGetInteger(POSITION_MAGIC)) || PositionGetString(POSITION_SYMBOL) != sym)
         continue;
      int dir = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? 1 : -1;
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP);
      double risk = InitialRisk(PositionGetInteger(POSITION_IDENTIFIER), open, sl);
      double px = dir > 0 ? SymbolInfoDouble(sym, SYMBOL_BID) : SymbolInfoDouble(sym, SYMBOL_ASK);
      if(risk <= 0 || dir * (px - open) / risk < InpTrailR)
         continue;
      for(int j = mc - 1; j >= 0; j--)
        {
         if(mini[j].isHigh == (dir > 0))
            continue;
         double newSl = RoundToTick(sym, mini[j].price - dir * InpTrailBufferATR * atr);
         if(dir * (newSl - sl) > 0 && dir * (px - newSl) > 0)
            g_trade.PositionModify(ticket, newSl, tp);
         break;
        }
     }
  }

#endif
