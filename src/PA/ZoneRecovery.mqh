//+------------------------------------------------------------------+
//| ZoneRecovery.mqh - EXPERIMENT: hedged zone recovery cycles       |
//| The setup trade opens without a stop. Zone = planned stop        |
//| distance. Price crossing the zone opens an opposite trade sized  |
//| so that either side's target closes the whole cycle at about the |
//| original profit target. Needs a hedging account.                 |
//+------------------------------------------------------------------+
#ifndef PA_ZONERECOVERY_MQH
#define PA_ZONERECOVERY_MQH

struct ZRCycle
  {
   string            sym;
   int               firstDir;
   double            p0;            // first fill price
   double            zone;          // zone width (planned stop distance)
   double            target;        // money target for the whole cycle
   int               lastDir;
   int               levels;
  };

ZRCycle g_cycles[];

string ZRKey(const long ticket)
  {
   return "PA_" + IntegerToString(InpMagic) + "_ZR_" + IntegerToString(ticket);
  }

// Called after a setup order is sent in zone recovery mode: remember its zone width
void ZRRemember(const long ticket, const double zone)
  {
   GlobalVariableSet(ZRKey(ticket), zone);
  }

int ZRFind(const string sym)
  {
   for(int i = 0; i < ArraySize(g_cycles); i++)
      if(g_cycles[i].sym == sym)
         return i;
   return -1;
  }

void ZRRemove(const int i)
  {
   int last = ArraySize(g_cycles) - 1;
   if(i != last)
      g_cycles[i] = g_cycles[last];
   ArrayResize(g_cycles, last);
  }

// Net profit of all our positions on `sym` if price were at `price` (closing value)
double ZRNetAt(const string sym, const double price)
  {
   double net = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      if(PositionGetTicket(i) == 0 || !IsOurs(PositionGetInteger(POSITION_MAGIC)) || PositionGetString(POSITION_SYMBOL) != sym)
         continue;
      bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
      double p = 0;
      if(OrderCalcProfit(buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, sym, PositionGetDouble(POSITION_VOLUME),
                         PositionGetDouble(POSITION_PRICE_OPEN), price, p))
         net += p + PositionGetDouble(POSITION_SWAP);
     }
   return net;
  }

void ZRCloseAll(const string sym)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t != 0 && IsOurs(PositionGetInteger(POSITION_MAGIC)) && PositionGetString(POSITION_SYMBOL) == sym)
         g_trade.PositionClose(t);
     }
  }

int ZRPositions(const string sym, ulong &firstTicket)
  {
   int cnt = 0;
   firstTicket = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !IsOurs(PositionGetInteger(POSITION_MAGIC)) || PositionGetString(POSITION_SYMBOL) != sym)
         continue;
      cnt++;
      firstTicket = t;
     }
   return cnt;
  }

// Start a cycle for a freshly filled setup position
void ZRStart(const string sym, const ulong ticket)
  {
   if(!PositionSelectByTicket(ticket))
      return;
   long id = PositionGetInteger(POSITION_IDENTIFIER);
   if(!GlobalVariableCheck(ZRKey(id)))
      return;
   int dir = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? 1 : -1;
   double p0 = PositionGetDouble(POSITION_PRICE_OPEN);
   double zone = GlobalVariableGet(ZRKey(id));
   double tgt = 0;
   if(!OrderCalcProfit(dir > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, sym, PositionGetDouble(POSITION_VOLUME),
                       p0, p0 + dir * InpZRTargetR * zone, tgt) || tgt <= 0)
      return;
   int k = ArraySize(g_cycles);
   ArrayResize(g_cycles, k + 1);
   g_cycles[k].sym = sym;
   g_cycles[k].firstDir = dir;
   g_cycles[k].p0 = p0;
   g_cycles[k].zone = zone;
   g_cycles[k].target = tgt;
   g_cycles[k].lastDir = dir;
   g_cycles[k].levels = 1;
  }

// Open the next hedge in `dir`, sized so that reaching that side's target nets the cycle target
bool ZRAddLevel(ZRCycle &c, const int dir, const double tpPrice)
  {
   double px = dir > 0 ? SymbolInfoDouble(c.sym, SYMBOL_ASK) : SymbolInfoDouble(c.sym, SYMBOL_BID);
   double perLot = 0;
   if(!OrderCalcProfit(dir > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, c.sym, 1.0, px, tpPrice, perLot) || perLot <= 0)
      return false;
   double need = c.target - ZRNetAt(c.sym, tpPrice);
   double lots = NormalizeLots(c.sym, MathMin(need / perLot, InpMaxLot));
   if(lots <= 0)
      return false;
   g_trade.SetTypeFillingBySymbol(c.sym);
   bool ok = dir > 0 ? g_trade.Buy(lots, c.sym, 0, 0, 0, "PA ZR") : g_trade.Sell(lots, c.sym, 0, 0, 0, "PA ZR");
   if(ok)
     {
      c.lastDir = dir;
      c.levels++;
      PrintFormat("%s ZR level %d: %s %.2f lots", c.sym, c.levels, dir > 0 ? "BUY" : "SELL", lots);
     }
   return ok;
  }

void ZRManageCycle(const int i)
  {
   ZRCycle c = g_cycles[i];
   double bid = SymbolInfoDouble(c.sym, SYMBOL_BID), ask = SymbolInfoDouble(c.sym, SYMBOL_ASK);
   double hiEdge = c.firstDir > 0 ? c.p0 : c.p0 + c.zone;  // buy side of the zone
   double loEdge = hiEdge - c.zone;                        // sell side of the zone
   double buyTp = hiEdge + InpZRTargetR * c.zone;
   double sellTp = loEdge - InpZRTargetR * c.zone;
   if(bid >= buyTp || ask <= sellTp)
     {
      PrintFormat("%s ZR cycle closed at target after %d levels", c.sym, c.levels);
      ZRCloseAll(c.sym);
      return;
     }
   bool needSell = c.lastDir > 0 && bid <= loEdge;
   bool needBuy = c.lastDir < 0 && ask >= hiEdge;
   if(!needSell && !needBuy)
      return;
   if(c.levels >= InpZRMaxLevels)
     {
      PrintFormat("%s ZR max levels (%d) reached - cycle closed at a loss", c.sym, c.levels);
      ZRCloseAll(c.sym);
      return;
     }
   if(!ZRAddLevel(c, needBuy ? 1 : -1, needBuy ? buyTp : sellTp))
     {
      PrintFormat("%s ZR could not size next level - cycle closed", c.sym);
      ZRCloseAll(c.sym);
      return;
     }
   g_cycles[i] = c;
  }

// Called every tick in zone recovery mode
void ZoneRecoveryManage()
  {
   for(int i = ArraySize(g_cycles) - 1; i >= 0; i--)
     {
      ulong t;
      if(ZRPositions(g_cycles[i].sym, t) == 0)
         ZRRemove(i);
      else
         ZRManageCycle(i);
     }
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !IsOurs(PositionGetInteger(POSITION_MAGIC)))
         continue;
      string sym = PositionGetString(POSITION_SYMBOL);
      if(ZRFind(sym) < 0)
         ZRStart(sym, t);
     }
  }

#endif
