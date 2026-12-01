#ifndef AI_SIGNALS_MQH
#define AI_SIGNALS_MQH

#property strict

struct SAISnapshot {
    bool     valid;
    string   symbol;
    int      direction;
    datetime signalTime;
    double   close;
    double   atr;
    double   breakoutDistance;
    double   breakoutScore;
    double   fastEma;
    double   slowEma;
};

double ClosedAtr(string symbol, ENUM_TIMEFRAMES timeframe, int period) {
    int handle = iATR(symbol, timeframe, period);
    if(handle == INVALID_HANDLE) return 0.0;
    double values[];
    ArraySetAsSeries(values, true);
    int copied = CopyBuffer(handle, 0, 1, 1, values);
    IndicatorRelease(handle);
    return copied == 1 ? values[0] : 0.0;
}

bool EmaPair(string symbol, int fastPeriod, int slowPeriod,
             double &fast, double &slow) {
    fast = 0.0;
    slow = 0.0;
    int fastHandle = iMA(symbol, PERIOD_H1, fastPeriod, 0, MODE_EMA, PRICE_CLOSE);
    int slowHandle = iMA(symbol, PERIOD_H1, slowPeriod, 0, MODE_EMA, PRICE_CLOSE);
    if(fastHandle == INVALID_HANDLE || slowHandle == INVALID_HANDLE) {
        if(fastHandle != INVALID_HANDLE) IndicatorRelease(fastHandle);
        if(slowHandle != INVALID_HANDLE) IndicatorRelease(slowHandle);
        return false;
    }
    double fastValues[], slowValues[];
    ArraySetAsSeries(fastValues, true);
    ArraySetAsSeries(slowValues, true);
    bool ready = CopyBuffer(fastHandle, 0, 1, 1, fastValues) == 1 &&
                 CopyBuffer(slowHandle, 0, 1, 1, slowValues) == 1;
    IndicatorRelease(fastHandle);
    IndicatorRelease(slowHandle);
    if(!ready) return false;
    fast = fastValues[0];
    slow = slowValues[0];
    return fast > 0.0 && slow > 0.0;
}

bool GetAISnapshot(string symbol, int fastPeriod, int slowPeriod,
                   int breakoutBars, double breakoutAtrMinimum,
                   SAISnapshot &snapshot) {
    snapshot.valid = false;
    snapshot.symbol = symbol;
    snapshot.direction = 0;

    MqlRates rates[];
    ArraySetAsSeries(rates, true);
    if(CopyRates(symbol, PERIOD_M15, 0, breakoutBars + 2, rates) != breakoutBars + 2)
        return false;

    double atr = ClosedAtr(symbol, PERIOD_M15, AtrPeriod);
    if(!MathIsValidNumber(atr) || atr <= 0.0) return false;
    double fast, slow;
    if(!EmaPair(symbol, fastPeriod, slowPeriod, fast, slow)) return false;

    double previousHigh = rates[2].high;
    double previousLow = rates[2].low;
    for(int i = 3; i < breakoutBars + 2; i++) {
        previousHigh = MathMax(previousHigh, rates[i].high);
        previousLow = MathMin(previousLow, rates[i].low);
    }

    double close = rates[1].close;
    double longDistance = close - previousHigh;
    double shortDistance = previousLow - close;
    int direction = 0;
    double distance = 0.0;
    if(fast > slow && longDistance >= atr * breakoutAtrMinimum) {
        direction = 1;
        distance = longDistance;
    } else if(fast < slow && shortDistance >= atr * breakoutAtrMinimum) {
        direction = -1;
        distance = shortDistance;
    }
    if(direction == 0) return false;

    snapshot.valid = true;
    snapshot.direction = direction;
    snapshot.signalTime = rates[1].time;
    snapshot.close = close;
    snapshot.atr = atr;
    snapshot.breakoutDistance = distance;
    snapshot.breakoutScore = distance / atr;
    snapshot.fastEma = fast;
    snapshot.slowEma = slow;
    return true;
}

#endif
