# AGENTS.md

This workspace contains the independent AI multi-symbol trend-breakout EA.

## Entry points

- [AI.mq5](AI.mq5) orchestrates signals, execution, and position management.
- [Include/AIRisk.mqh](Include/AIRisk.mqh) owns sizing and portfolio guards.
- [Include/AISignals.mqh](Include/AISignals.mqh) owns trend and breakout data.
- [README.md](README.md) is the strategy and testing contract.

## Philosophy

- Keep one idea per function and one entry model for the EA.
- Prefer closed-bar signals, simple indicators, explicit state, and direct code.
- Never import Pepper or Sessions at runtime.
- Do not add ML, neural networks, or extra indicators merely to use the name AI.
- “AI” means this strategy was selected and implemented by automated analysis;
  the live trading rule remains deterministic and auditable.
- Preserve the stop, spread, stale-quote, margin, daily-loss, drawdown, and
  traditional-market flat disciplines.
- Fail closed when history, indicators, account properties, or quote data are
  missing.

## Strategy flow

1. Build a closed-bar H1 trend and M15 ATR/breakout snapshot.
2. Require H1 EMA-50 above or below EMA-200.
3. Require the completed M15 close to break the prior 20-bar range.
4. Require the breakout to be at least the configured ATR fraction.
5. Rank eligible candidates by breakout strength and risk/correlation similarity.
6. Risk-size and execute only one position per symbol.
7. Manage the initial ATR stop, break-even lock, ATR trail, reversal trend exit,
   and traditional-market flat deadline.

## Change workflow

Compile with `tools\windows\compile.ps1` and test with
`tools\windows\run_tester.ps1`. Every material strategy change needs tester
evidence. Do not promote a one-week result to live use; validate on another
period and preserve the rejection evidence.

MQL5 documentation: https://www.mql5.com/en/docs
