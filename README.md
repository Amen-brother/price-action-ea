# PriceActionEA

**A MetaTrader 5 EA that trades liquidity sweeps across several symbols and timeframes, with the backtests that went badly shown next to the good ones.**

![MQL5](https://img.shields.io/badge/MQL5-MetaTrader_5-1f6feb) ![Status](https://img.shields.io/badge/status-research-orange)

## How it finds a trade

```mermaid
flowchart LR
    A[H4 structure gives the bias] --> B[H1 levels and targets]
    B --> C[M15 liquidity sweep]
    C --> D[Change of character]
    D --> E[Limit entry at the FVG or order block]
```

One chart scans every symbol on the list. The default list is gold, the major FX pairs, US30 and BTC.

- **Entry filters:** sweep, strong momentum candle, confluence score, session and spread
- **Risk limits:** % risk per trade, trades per symbol and per currency, daily loss stop
- **Trade management:** breakeven, partial close, swing trailing (all optional)
- **Trade journal** saved to CSV, plus a count of why setups were rejected

## Results so far

Every run started with 10,000 and risked 2% per trade.

| Run | Period | Data | Trades | Profit factor | Max drawdown |
|---|---|---|---|---|---|
| Breakeven at 1R | Jan 2025 to Oct 2026 | 1-min OHLC | 150 | 1.37 | 22.8% |
| Demo preset | Jan 2025 to Oct 2026 | 1-min OHLC | 214 | 1.50 | 16.3% |
| Breakeven at 1R, with BTC | Jul to Oct 2026 | Real ticks | 21 | 1.22 | 15.1% |
| Demo preset, stricter trend filter | Jul to Oct 2026 | Real ticks | 14 | **0.59** | 14.5% |

**Don't take the long runs at face value.** I tried more than 20 variations on that same period, so the better ones are partly fitted to it. A close relative of the best preset lost money on real ticks, although 14 trades is too few to settle it either way.

Other things that didn't work:

| Idea | Profit factor |
|---|---|
| M5 entries | 0.73 |
| M30 entries | 0.54 |
| Trend continuation setups | 0.75 |
| Zone recovery instead of stop losses | 0.90 to 0.92, wiped out the account |

The martingale and zone recovery inputs are left in as marked experiments and are off by default.

## Install

1. In MT5, open **File > Open Data Folder**, then `MQL5\Experts`.
2. Make a `PriceActionEA` folder and copy everything from [`src`](src) into it, including the `PA` folder.
3. Open `PriceActionEA.mq5` in MetaEditor and press **F7**.
4. Attach it to one chart and load a preset from [`presets`](presets) if you want one.

[`tools/make_tests.py`](tools/make_tests.py) writes Strategy Tester configs for the variations above. Run it from the repo root.

## Risk

This is a research project, not a proven system. Use it on a demo account. It isn't financial advice.
