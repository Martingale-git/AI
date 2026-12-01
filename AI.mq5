//+------------------------------------------------------------------+
//|                                                           AI.mq5 |
//|                 Independent deterministic trend-breakout EA      |
//+------------------------------------------------------------------+
#property copyright "Martingale-git"
#property version   "1.00"
#property strict

input string TradeSymbol1 = "BTCUSD";
input string TradeSymbol2 = "ETHUSD";
input string TradeSymbol3 = "NAS100";
input string TradeSymbol4 = "GDX.US";

input int    AtrPeriod = 14;
input int    FastEmaPeriod = 50;
input int    SlowEmaPeriod = 200;
input int    BreakoutBars = 20;
input double BreakoutAtrMinimum = 0.20;
input int    MaxPositions = 4;

input double RiskPerTradeUSD = 50.0;
input double InitialStopAtr = 1.10;
input double BreakEvenAtr = 1.00;
input double TrailActivationAtr = 1.50;
input double TrailAtr = 1.00;
input double ImmediateCostLimitUSD = 10.0;
input double MarginCapPercent = 50.0;
input double MaxDailyLossPercent = 5.0;
input double MaxDrawdownPercent = 50.0;
input int    MaxTickAgeSeconds = 300;
input int    DeviationPoints = 20;
input int    FridayCloseMinutes = 20;
input ulong  MagicNumber = 20261202;

#include "Include\AISignals.mqh"
#include "Include\AIRisk.mqh"
#include <Trade\Trade.mqh>

struct SAIState {
    string   symbol;
    datetime lastSignalBar;
    datetime lastExit;
    ulong    ticket;
    int      direction;
    double   entry;
    double   initialStop;
    double   atr;
    double   bestPrice;
    bool     breakEven;
};

string Symbols[];
SAIState States[];
CAIRisk Risk;
CTrade Trade;

int ManagedPositions() {
    int count = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--) {
        if(PositionGetTicket(i) == 0) continue;
        if((ulong)PositionGetInteger(POSITION_MAGIC) == MagicNumber) count++;
    }
    return count;
}

bool ManagedPosition(string symbol, ulong &ticket) {
    for(int i = PositionsTotal() - 1; i >= 0; i--) {
        ulong current = PositionGetTicket(i);
        if(current == 0) continue;
        if(PositionGetString(POSITION_SYMBOL) != symbol) continue;
        if((ulong)PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
        ticket = current;
        return true;
    }
    return false;
}

void ClearPosition(int index) {
    States[index].ticket = 0;
    States[index].direction = 0;
    States[index].entry = 0.0;
    States[index].initialStop = 0.0;
    States[index].atr = 0.0;
    States[index].bestPrice = 0.0;
    States[index].breakEven = false;
}

bool IsTradableNow(string symbol) {
    MqlTick tick;
    if(!SymbolInfoTick(symbol, tick) ||
       TimeTradeServer() - tick.time > MaxTickAgeSeconds) return false;
    MqlDateTime now;
    TimeToStruct(TimeTradeServer(), now);
    if(symbol == "BTCUSD" || symbol == "ETHUSD") return true;
    if(now.day_of_week == 0 || now.day_of_week == 6) return false;
    datetime dayStart = TimeTradeServer() - TimeTradeServer() % 86400;
    datetime from, to;
    for(int i = 0;
        SymbolInfoSessionTrade(symbol, (ENUM_DAY_OF_WEEK)now.day_of_week, i, from, to);
        i++) {
        long end = (long)to;
        if(end <= (long)from) end += 86400;
        datetime startTime = (datetime)((long)dayStart + (long)from);
        datetime endTime = (datetime)((long)dayStart + end);
        if(TimeTradeServer() >= startTime && TimeTradeServer() < endTime) return true;
    }
    return false;
}

bool ClosePosition(int index, string reason) {
    SAIState state = States[index];
    if(state.ticket == 0 || !PositionSelectByTicket(state.ticket)) {
        ClearPosition(index);
        return true;
    }
    if(!Trade.PositionClose(state.ticket, DeviationPoints)) {
        PrintFormat("[AI][EXIT-ERROR] %s | %s", state.symbol,
                    Trade.ResultRetcodeDescription());
        return false;
    }
    PrintFormat("[AI][EXIT] %s %s | %s", state.symbol,
                state.direction > 0 ? "LONG" : "SHORT", reason);
    States[index].lastExit = TimeTradeServer();
    ClearPosition(index);
    return true;
}

void ManagePosition(int index) {
    SAIState state = States[index];
    if(state.ticket == 0) return;
    if(!PositionSelectByTicket(state.ticket)) {
        ClearPosition(index);
        return;
    }

    MqlTick tick;
    if(!SymbolInfoTick(state.symbol, tick)) return;
    double current = state.direction > 0 ? tick.bid : tick.ask;
    state.bestPrice = state.direction > 0
                    ? MathMax(state.bestPrice, current)
                    : MathMin(state.bestPrice, current);

    double favorable = state.direction > 0
                     ? current - state.entry
                     : state.entry - current;
    double oldStop = PositionGetDouble(POSITION_SL);
    double desiredStop = oldStop;
    if(favorable >= state.atr * BreakEvenAtr) {
        desiredStop = state.direction > 0
                    ? MathMax(state.entry, oldStop)
                    : oldStop > 0.0 ? MathMin(state.entry, oldStop) : state.entry;
        state.breakEven = true;
    }
    if(favorable >= state.atr * TrailActivationAtr) {
        double trail = state.direction > 0
                     ? state.bestPrice - state.atr * TrailAtr
                     : state.bestPrice + state.atr * TrailAtr;
        desiredStop = state.direction > 0
                    ? MathMax(desiredStop, trail)
                    : desiredStop > 0.0
                    ? MathMin(desiredStop, trail)
                    : trail;
    }
    int digits = (int)SymbolInfoInteger(state.symbol, SYMBOL_DIGITS);
    desiredStop = NormalizeDouble(desiredStop, digits);
    double point = SymbolInfoDouble(state.symbol, SYMBOL_POINT);
    bool improve = state.direction > 0
                 ? desiredStop > oldStop + point
                 : oldStop == 0.0 || desiredStop < oldStop - point;
    if(improve && desiredStop > 0.0)
        Trade.PositionModify(state.ticket, desiredStop, 0.0);

    MqlDateTime now;
    TimeToStruct(TimeTradeServer(), now);
    if(state.symbol != "BTCUSD" && state.symbol != "ETHUSD" &&
       now.day_of_week == 5) {
        double fast, slow;
        if(EmaPair(state.symbol, FastEmaPeriod, SlowEmaPeriod, fast, slow) &&
           iTime(state.symbol, PERIOD_D1, 0) + 86400 - TimeTradeServer() <=
           FridayCloseMinutes * 60) {
            ClosePosition(index, "Friday flat");
            return;
        }
    }

    double fast, slow;
    if(EmaPair(state.symbol, FastEmaPeriod, SlowEmaPeriod, fast, slow) &&
       ((state.direction > 0 && fast < slow) ||
        (state.direction < 0 && fast > slow))) {
        ClosePosition(index, "H1 trend reversed");
        return;
    }
    States[index] = state;
}

bool OpenPosition(int index, SAISnapshot &snapshot) {
    if(ManagedPositions() >= MaxPositions ||
       !IsTradableNow(snapshot.symbol)) return false;
    if(States[index].lastExit > 0 &&
       TimeTradeServer() - States[index].lastExit < PeriodSeconds(PERIOD_M15))
        return false;
    ulong ticket = 0;
    if(ManagedPosition(snapshot.symbol, ticket)) return false;

    MqlTick tick;
    if(!SymbolInfoTick(snapshot.symbol, tick)) return false;
    double entry = snapshot.direction > 0 ? tick.ask : tick.bid;
    double stop = snapshot.direction > 0
                ? entry - snapshot.atr * InitialStopAtr
                : entry + snapshot.atr * InitialStopAtr;
    int digits = (int)SymbolInfoInteger(snapshot.symbol, SYMBOL_DIGITS);
    stop = NormalizeDouble(stop, digits);

    double volume = 0.0;
    if(!Risk.CanEnter(snapshot.symbol, entry, stop, snapshot.direction, volume))
        return false;
    Trade.SetTypeFillingBySymbol(snapshot.symbol);
    bool sent = snapshot.direction > 0
              ? Trade.Buy(volume, snapshot.symbol, 0.0, stop, 0.0, "AI")
              : Trade.Sell(volume, snapshot.symbol, 0.0, stop, 0.0, "AI");
    if(!sent) {
        PrintFormat("[AI][ORDER-ERROR] %s | %s", snapshot.symbol,
                    Trade.ResultRetcodeDescription());
        return false;
    }
    if(!ManagedPosition(snapshot.symbol, ticket)) return false;
    PositionSelectByTicket(ticket);
    double actualEntry = PositionGetDouble(POSITION_PRICE_OPEN);
    States[index].ticket = ticket;
    States[index].direction = snapshot.direction;
    States[index].entry = actualEntry;
    States[index].initialStop = stop;
    States[index].atr = snapshot.atr;
    States[index].bestPrice = actualEntry;
    States[index].breakEven = false;
    States[index].lastSignalBar = snapshot.signalTime;
    PrintFormat("[AI][ENTRY] %s %s vol %.2f score %.2f ATR %.5f EMA %.5f/%.5f",
                snapshot.symbol,
                snapshot.direction > 0 ? "LONG" : "SHORT",
                volume, snapshot.breakoutScore, snapshot.atr,
                snapshot.fastEma, snapshot.slowEma);
    return true;
}

void CloseAll(string reason) {
    for(int i = 0; i < ArraySize(States); i++)
        if(States[i].ticket != 0) ClosePosition(i, reason);
}

void Process() {
    if(Risk.IsShutdown()) return;
    for(int i = 0; i < ArraySize(States); i++)
        ManagePosition(i);

    if(ManagedPositions() >= MaxPositions) return;
    SAISnapshot best[];
    for(int i = 0; i < ArraySize(Symbols); i++) {
        if(!IsTradableNow(Symbols[i])) continue;
        SAISnapshot snapshot;
        if(!GetAISnapshot(Symbols[i], FastEmaPeriod, SlowEmaPeriod,
                          BreakoutBars, BreakoutAtrMinimum, snapshot))
            continue;
        if(snapshot.signalTime == States[i].lastSignalBar) continue;
        int count = ArraySize(best);
        ArrayResize(best, count + 1);
        best[count] = snapshot;
    }

    bool used[];
    ArrayResize(used, ArraySize(best));
    ArrayInitialize(used, false);
    while(ManagedPositions() < MaxPositions) {
        int selected = -1;
        for(int i = 0; i < ArraySize(best); i++) {
            if(used[i]) continue;
            if(selected < 0 ||
               best[i].breakoutScore > best[selected].breakoutScore)
                selected = i;
        }
        if(selected < 0) break;
        used[selected] = true;
        for(int i = 0; i < ArraySize(States); i++) {
            if(States[i].symbol != best[selected].symbol) continue;
            if(!OpenPosition(i, best[selected]))
                States[i].lastSignalBar = best[selected].signalTime;
            break;
        }
    }
}

int OnInit() {
    if(FastEmaPeriod < 2 || SlowEmaPeriod <= FastEmaPeriod ||
       AtrPeriod < 2 || BreakoutBars < 5 || MaxPositions < 1 ||
       MaxPositions > 4 || InitialStopAtr <= 0.0 ||
       RiskPerTradeUSD <= 0.0 || TrailAtr <= 0.0) {
        Print("[AI] Invalid input parameters");
        return INIT_PARAMETERS_INCORRECT;
    }
    ArrayResize(Symbols, 4);
    Symbols[0] = TradeSymbol1;
    Symbols[1] = TradeSymbol2;
    Symbols[2] = TradeSymbol3;
    Symbols[3] = TradeSymbol4;
    ArrayResize(States, ArraySize(Symbols));
    for(int i = 0; i < ArraySize(Symbols); i++) {
        States[i].symbol = Symbols[i];
        States[i].lastSignalBar = 0;
        States[i].lastExit = 0;
        ClearPosition(i);
        SymbolSelect(Symbols[i], true);
    }
    Trade.SetExpertMagicNumber(MagicNumber);
    Trade.SetDeviationInPoints(DeviationPoints);
    if(!Risk.Initialize()) return INIT_FAILED;
    EventSetTimer(1);
    Print("[AI] Deterministic EMA trend + M15 breakout initialized");
    return INIT_SUCCEEDED;
}

void OnDeinit(const int reason) {
    EventKillTimer();
}

void OnTimer() {
    Process();
    if(Risk.IsShutdown()) CloseAll("risk shutdown");
}

void OnTick() {
    Process();
}
