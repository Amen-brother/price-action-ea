//+------------------------------------------------------------------+
//| Journal.mqh - per-trade CSV log with setup features and outcome  |
//| File: <Terminal>\Common\Files\PA_journal_<magic>.csv             |
//+------------------------------------------------------------------+
#ifndef PA_JOURNAL_MQH
#define PA_JOURNAL_MQH

#include "Types.mqh"

struct JournalRec
  {
   long              id;            // order ticket = resulting position identifier
   string            sym;
   int               dir;
   datetime          placed;
   datetime          filled;
   string            zone;
   int               score;
   string            reason;
   double            stopAtr;       // stop distance in entry-TF ATRs
   double            planRR;
   double            fillPrice;
   double            initSL;
   double            best;          // most favourable price while open
   double            worst;         // most adverse price while open
   bool              done;
  };

JournalRec g_journal[];

string JournalFile()
  {
   string name = "PA_journal_" + IntegerToString(InpMagic);
   if(StringLen(InpTag) > 0)
      name += "_" + InpTag;
   return name + ".csv";
  }

void JournalInit()
  {
   ArrayResize(g_journal, 0);
   if(!InpJournal)
      return;
   if(MQLInfoInteger(MQL_TESTER))
      FileDelete(JournalFile(), FILE_COMMON);       // fresh file per backtest
   if(FileIsExist(JournalFile(), FILE_COMMON))
      return;
   int h = FileOpen(JournalFile(), FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_COMMON, ',');
   if(h == INVALID_HANDLE)
      return;
   FileWrite(h, "id", "symbol", "dir", "placed", "filled", "closed", "hour", "weekday", "zone", "score",
             "keylvl", "pin", "engulf", "displ", "stop_atr", "plan_rr", "result_r", "mfe_r", "mae_r",
             "hours_held", "exit", "type");
   FileClose(h);
  }

void JournalAdd(const long id, const string sym, const Setup &st, const double atr)
  {
   if(!InpJournal || id <= 0)
      return;
   int k = ArraySize(g_journal);
   ArrayResize(g_journal, k + 1);
   g_journal[k].id = id;
   g_journal[k].sym = sym;
   g_journal[k].dir = st.dir;
   g_journal[k].placed = TimeCurrent();
   g_journal[k].filled = 0;
   g_journal[k].zone = st.zoneType;
   g_journal[k].score = st.score;
   g_journal[k].reason = st.reason;
   g_journal[k].stopAtr = atr > 0 ? MathAbs(st.entry - st.sl) / atr : 0;
   g_journal[k].planRR = st.rr;
   g_journal[k].fillPrice = 0;
   g_journal[k].initSL = 0;
   g_journal[k].best = 0;
   g_journal[k].worst = 0;
   g_journal[k].done = false;
  }

int JournalFind(const long id)
  {
   for(int i = ArraySize(g_journal) - 1; i >= 0; i--)
      if(g_journal[i].id == id && !g_journal[i].done)
         return i;
   return -1;
  }

// Called for every open position each tick: records fill and price excursions
void JournalTrack(const long id, const double open, const double sl, const double px)
  {
   int i = JournalFind(id);
   if(i < 0)
      return;
   if(g_journal[i].filled == 0)
     {
      g_journal[i].filled = TimeCurrent();
      g_journal[i].fillPrice = open;
      g_journal[i].initSL = sl;
      g_journal[i].best = open;
      g_journal[i].worst = open;
     }
   if(g_journal[i].dir > 0)
     {
      g_journal[i].best = MathMax(g_journal[i].best, px);
      g_journal[i].worst = MathMin(g_journal[i].worst, px);
     }
   else
     {
      g_journal[i].best = MathMin(g_journal[i].best, px);
      g_journal[i].worst = MathMax(g_journal[i].worst, px);
     }
  }

string Flag(const string reason, const string tag)
  {
   return StringFind(reason, tag) >= 0 ? "1" : "0";
  }

void JournalClose(const long id, const double exitPrice, const string exitReason)
  {
   int i = JournalFind(id);
   if(i < 0 || g_journal[i].filled == 0)
      return;
   g_journal[i].done = true;
   double risk = MathAbs(g_journal[i].fillPrice - g_journal[i].initSL);
   if(risk <= 0)
      return;
   int d = g_journal[i].dir;
   double resR = d * (exitPrice - g_journal[i].fillPrice) / risk;
   double mfeR = d * (g_journal[i].best - g_journal[i].fillPrice) / risk;
   double maeR = d * (g_journal[i].worst - g_journal[i].fillPrice) / risk;
   MqlDateTime t;
   TimeToStruct(g_journal[i].filled, t);
   int h = FileOpen(JournalFile(), FILE_READ | FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_COMMON, ',');
   if(h == INVALID_HANDLE)
      return;
   FileSeek(h, 0, SEEK_END);
   FileWrite(h, id, g_journal[i].sym, d > 0 ? "BUY" : "SELL",
             TimeToString(g_journal[i].placed), TimeToString(g_journal[i].filled), TimeToString(TimeCurrent()),
             t.hour, t.day_of_week, g_journal[i].zone, g_journal[i].score,
             Flag(g_journal[i].reason, "+KeyLvl"), Flag(g_journal[i].reason, "+Pin"),
             Flag(g_journal[i].reason, "+Engulf"), Flag(g_journal[i].reason, "+Displ"),
             DoubleToString(g_journal[i].stopAtr, 2), DoubleToString(g_journal[i].planRR, 2),
             DoubleToString(resR, 2), DoubleToString(mfeR, 2), DoubleToString(maeR, 2),
             DoubleToString((TimeCurrent() - g_journal[i].filled) / 3600.0, 1), exitReason,
             StringFind(g_journal[i].reason, "Cont") == 0 ? "cont" : "sweep");
   FileClose(h);
  }

// Hook from OnTradeTransaction: a closing deal of one of our journaled positions
void JournalOnDeal(const ulong deal)
  {
   if(!InpJournal || !HistoryDealSelect(deal))
      return;
   if(HistoryDealGetInteger(deal, DEAL_MAGIC) != InpMagic)
      return;
   long entry = HistoryDealGetInteger(deal, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY)
      return;
   long posId = HistoryDealGetInteger(deal, DEAL_POSITION_ID);
   if(PositionSelectByTicket((ulong)posId))
      return;                                        // partial close: wait for the final exit
   long reason = HistoryDealGetInteger(deal, DEAL_REASON);
   string why = reason == DEAL_REASON_TP ? "tp" : (reason == DEAL_REASON_SL ? "sl" : "other");
   JournalClose(posId, HistoryDealGetDouble(deal, DEAL_PRICE), why);
  }

#endif
