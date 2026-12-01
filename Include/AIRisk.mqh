#ifndef AI_RISK_MQH
#define AI_RISK_MQH

#property strict

class CAIRisk {
private:
    double m_peakBalance;
    double m_dailyHighBalance;
    datetime m_dailyReset;
    bool m_shutdown;

public:
    bool Initialize() {
        m_peakBalance = AccountInfoDouble(ACCOUNT_BALANCE);
        m_dailyHighBalance = m_peakBalance;
        m_dailyReset = TimeTradeServer();
        m_shutdown = false;
        return m_peakBalance > 0.0;
    }

    bool IsShutdown() {
        return m_shutdown;
    }

    bool CanEnter(string symbol, double entry, double stop, int direction,
                  double &volume) {
        volume = 0.0;
        if(m_shutdown) return false;

        MqlDateTime now, reset;
        TimeToStruct(TimeTradeServer(), now);
        TimeToStruct(m_dailyReset, reset);
        double balance = AccountInfoDouble(ACCOUNT_BALANCE);
        double equity = AccountInfoDouble(ACCOUNT_EQUITY);
        if(!MathIsValidNumber(balance) || balance <= 0.0 ||
           !MathIsValidNumber(equity) || equity <= 0.0) return false;
        if(now.year != reset.year || now.mon != reset.mon || now.day != reset.day) {
            m_dailyHighBalance = balance;
            m_dailyReset = TimeTradeServer();
        }

        m_peakBalance = MathMax(m_peakBalance, balance);
        m_dailyHighBalance = MathMax(m_dailyHighBalance, balance);
        if((m_dailyHighBalance - balance) / m_dailyHighBalance * 100.0 >=
           MaxDailyLossPercent) return false;
        if((m_peakBalance - equity) / m_peakBalance * 100.0 >= MaxDrawdownPercent) {
            m_shutdown = true;
            PrintFormat("[AI][SHUTDOWN] equity drawdown reached %.2f%%",
                        MaxDrawdownPercent);
            return false;
        }

        MqlTick tick;
        if(!SymbolInfoTick(symbol, tick) ||
           TimeTradeServer() - tick.time > MaxTickAgeSeconds) return false;
        ENUM_ORDER_TYPE orderType =
            direction > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
        double lossAtOneLot = 0.0;
        if(!OrderCalcProfit(orderType, symbol, 1.0, entry, stop, lossAtOneLot))
            return false;
        lossAtOneLot = MathAbs(lossAtOneLot);
        if(lossAtOneLot <= 0.0) return false;

        double minimum = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
        double maximum = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
        double step = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
        if(minimum <= 0.0 || maximum < minimum || step <= 0.0) return false;
        volume = MathFloor(RiskPerTradeUSD / lossAtOneLot / step) * step;
        volume = MathMin(volume, maximum);
        if(volume < minimum) return false;

        double tickSize = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
        double tickValue = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
        if(tickValue <= 0.0)
            tickValue = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE);
        if(tickSize <= 0.0 || tickValue <= 0.0) return false;
        double spreadCost =
            (tick.ask - tick.bid) / tickSize * tickValue * volume;
        if(spreadCost > ImmediateCostLimitUSD) {
            PrintFormat("[AI][BLOCK] %s spread cost %.2f exceeds %.2f",
                        symbol, spreadCost, ImmediateCostLimitUSD);
            return false;
        }

        double margin = 0.0;
        if(!OrderCalcMargin(orderType, symbol, volume, entry, margin))
            return false;
        double projected =
            (AccountInfoDouble(ACCOUNT_MARGIN) + margin) / balance * 100.0;
        if(projected > MarginCapPercent) {
            PrintFormat("[AI][BLOCK] %s projected margin %.2f%%", symbol, projected);
            return false;
        }
        return true;
    }
};

#endif
