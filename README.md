# Bullish Square

An iOS stock and crypto app. Track tickers across synced watchlists, read market news, follow
calm long-term investing tools, and share ideas in a community — built in UIKit for iPhone.

Shipping as **Bullish Square** on the App Store (2.5.1). The repository, bundle id
(`com.jdev.MW-Watcher`) and Xcode target still carry the app's former name, MW Watcher.

## Features

- **Watchlists** — several named lists synced across devices, each with tickers, logos, live
  prices, sparklines and the analysts' consensus
- **Stock screen** — candlestick and line charts from 1D to 5Y, key stats, a Health card
  (trend, distance from the high, risk, momentum) and the analysts' consensus
- **Calm investing** — a trend badge per stock, "No change detected", a This Week summary with
  the market's mood, a written thesis per stock with check-ins and an exit plan, optional
  trend alerts, and a daily watchlist email
- **Markets** — Dow, S&P 500 and Nasdaq index charts, plus crypto quotes
- **News** — Markets, Economy and World topics, search, Ask AI, a daily "Why markets moved"
  brief, per-ticker news, and bookmarked articles saved on device
- **Community** — posts with photos and `$TICKERS`, comments, likes, reshares, follows,
  push notifications, reports and blocks
- **Simulated portfolio** — a paper-trading view over the active watchlist with a performance chart
- **Accounts** — email and Sign in with Apple, profile editing, in-app account deletion

## Tech stack

UIKit + Storyboards (one storyboard per tab), MVC, no dependency injection. Firebase for
auth and the user document; Core Data for everything the device keeps. Charts are drawn
with Swift Charts. Market, news and crypto data come from the Bullish Square server (`MarketDataServer`,
the separate `bullish-square-api` repo) over plain `URLSession`; the app holds no API keys.

Deployment target iOS 17.0. Dependencies are split across CocoaPods and Swift Package
Manager — `Pods/` is committed, so a clone builds without running `pod install` first.

## Building

```bash
open "Bullish Square.xcworkspace"
```

Always the **workspace**, never the `.xcodeproj` — CocoaPods will not link otherwise.
Then select the `Bullish Square` scheme and run.

**A fresh clone will not compile.** One file is deliberately untracked and must be put in
place by hand before the first build: `Bullish Square/Security/GoogleService-Info.plist`, the
Firebase config, downloaded from the Firebase console. The app holds no API keys; every data
provider is called through the server. There is no test target, so there is nothing to run
after the build.
