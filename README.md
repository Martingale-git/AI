# AI EA

AI is an independent deterministic MQL5 trend-breakout strategy. The name does
not imply a hidden model or opaque prediction. It means the strategy was
selected by automated analysis and then implemented as simple, inspectable
rules.

## Edge hypothesis

Markets with persistent higher-timeframe trend and a fresh M15 expansion beyond
recent price structure are more likely to continue than signals taken in
ordinary intraday noise. The EA therefore combines:

1. H1 EMA-50 direction agrees with EMA-200.
2. A completed M15 bar closes beyond the previous 20-bar high or low.
3. The breakout distance exceeds 0.20 ATR, so tiny breaches are ignored.
4. Candidates are ranked by breakout distance divided by ATR.
5. Risk per trade is fixed in USD and the initial stop is 1.10 ATR.
6. At +1.00 ATR, protection moves to break-even.
7. At +1.50 ATR, a 1.00 ATR trail lets profitable trends run.
8. H1 trend reversal closes the position.

## Risk disciplines

- One position per symbol, no automatic reversal.
- Portfolio position cap.
- Broker-side ATR stop.
- Spread-cost and projected-margin caps.
- Daily-loss and equity-drawdown shutdown.
- Stale quote rejection.
- Friday flat deadline for traditional instruments.
- Fail closed on missing history or broker properties.

## Compile

```powershell
powershell -ExecutionPolicy Bypass -File tools\windows\compile.ps1
```

## Test

```powershell
powershell -ExecutionPolicy Bypass -File tools\windows\run_tester.ps1
```

The default test is seven calendar days immediately before the current month,
BTCUSD M15, every tick based on real ticks, USD 50,000.

## Important limitation

No strategy is universally or permanently “most profitable.” This project
uses a short, transparent trend-following model chosen for asymmetry,
out-of-sample testability, low parameter count, and compatibility with the
existing execution disciplines. A one-week profit does not establish live
readiness; validate across multiple weeks before risk deployment.

## Test history

### Baseline: 2026.11.23-2026.11.29

The initial 0.20 ATR breakout / 1.10 ATR stop profile:

| Metric | Result |
| --- | ---: |
| Final balance | $49,510.68 |
| Net profit | -$489.32 |
| Profit factor | 0.43 |
| Trades | 32 |
| Maximum equity drawdown | 1.45% |

This run exposed one execution defect: a traditional symbol could reach an
entry attempt while its broker session was closed. The session guard now uses
`SymbolInfoSessionTrade` rather than only the weekday.

### Breakout selectivity search: 2026.11.16-2026.11.22

The best in-sample pass used a 0.60 ATR breakout, 0.90 ATR stop, and 1.00 ATR
trail:

| Metric | Result |
| --- | ---: |
| Final balance | $50,117.57 |
| Net profit | $117.57 |
| Profit factor | 1.20 |
| Trades | 22 |
| Expected payoff | $5.34 |
| Maximum equity drawdown | 0.70% |

### Out-of-sample rejection: 2026.11.23-2026.11.29

| Metric | Result |
| --- | ---: |
| Final balance | $49,824.86 |
| Net profit | -$175.14 |
| Profit factor | 0.50 |
| Trades | 14 |
| Expected payoff | -$12.51 |
| Maximum equity drawdown | 0.74% |

The optimized profile is retained in `tools/tester/AI-best.set` for
reproduction, but it is not promoted to the EA defaults. The next valid
research step is broader walk-forward testing across both bullish and bearish
weeks, not live deployment or further one-week curve fitting.
