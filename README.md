# StockDock for iOS

Real-time stock quotes, watchlists, and portfolio P&L on your iPhone — with
**no account, no API key, and no backend**. StockDock talks directly to Yahoo
Finance from the device while the app is open; everything you track stays local.

This is the iOS companion to the [StockDock macOS menu-bar
app](https://github.com/simonsruggi/StockDock).

**[Join the public beta on TestFlight](https://stockdockapp.com/beta)**: free, no account.

[![Sponsor](https://img.shields.io/badge/Sponsor-%E2%9D%A4-EA4AAA?logo=githubsponsors&logoColor=white)](https://github.com/sponsors/simonsruggi)
[![Buy Me a Coffee](https://img.shields.io/badge/Buy%20me%20a%20coffee-FFDD00?logo=buymeacoffee&logoColor=black)](https://buymeacoffee.com/simonsruggi)

<p align="center">
  <img src="docs/screenshots/watchlist.png" width="19%" alt="Watchlist">
  <img src="docs/screenshots/portfolios.png" width="19%" alt="Portfolios">
  <img src="docs/screenshots/symbol.png" width="19%" alt="Symbol detail">
  <img src="docs/screenshots/news.png" width="19%" alt="News">
  <img src="docs/screenshots/icloud.png" width="19%" alt="iCloud sync">
</p>

## Features

- **Watchlist** — live prices over Yahoo's WebSocket stream, day / 52-week
  range bars, extended-hours quotes, sort by symbol / type / performance, and
  per-symbol detail with Swift Charts (24H · 7D · 1M · 1Y · All).
- **Overnight & weekends** — optional, under extended hours: when there is no
  Pre/Post session (20:00–04:00 New York, weekends, holidays) the price comes
  from the Hyperliquid perpetual on trade.xyz, marked with a purple **24/7**
  badge; portfolios and the widget follow it, price alerts keep the official
  price. Hyperliquid is not affiliated with StockDock and its perpetuals are
  not official exchange quotes.
- **Portfolios** — holdings with FX-correct P&L, long/short + leverage,
  aggregate net-worth overview with a period picker, and per-holding detail.
- **Alerts & notifications** — local price alerts and portfolio-move
  notifications. Evaluated live while the app is open, and again on the
  system's background-refresh wake-ups (`BGAppRefreshTask`), so an alert
  doesn't have to wait for you to open the app. No push server.
- **Home Screen widgets** — two of them, small or medium: **Watchlist** (your
  top symbols with price and day change) and **Portfolio** (total value and
  today's change, hidden when you hide balances).

  <img src="docs/screenshots/widgets.png" width="360" alt="Watchlist and Portfolio widgets on the Home Screen">
- **Hide balances** — the eye button in the value card hides the total value
  (and the chart's value axis) in the app and in the portfolio widget.
- **Backup** — Settings → Backup exports the whole document (watchlist,
  portfolios, alerts, notification rules, settings, history) as one JSON file,
  and imports it back on another device. Portfolios and watchlist
  can also be exported on their own, and those files work in the Mac app too:
  importing one adds what's missing and leaves the rest alone. Import tells the
  kinds apart on its own.
- **iCloud sync with the Mac** — optional and off by default. Turn it on in
  Settings → iCloud here and in Settings → About on the Mac (1.14.1 or later):
  watchlist (its order too, since 1.15.0), portfolios and settings stay the same on both. When changes
  arrive from another device, StockDock asks before applying them; say no
  and this device keeps its data and sends it to the others.
- **News** — headlines for the symbols you follow.
- **Localized** — English, Italian, German, French, Spanish, Portuguese and
  Simplified Chinese, like the Mac app.

## How it works

- **Data source**: Yahoo Finance — WebSocket protobuf stream for live ticks plus
  REST v7/v8 for quotes, charts, and backfill. No login, no key.
- **Client-only**: the app is the only moving part. There is no server, no
  analytics backend, and notifications are delivered locally.
- **Sync**: CloudKit in your own private iCloud database (container
  `iCloud.com.stockdock.app`, zone `StockDock`), one record per portfolio,
  holding, watchlist symbol and settings, so edits on different devices merge.
  It goes through Apple only, never through a server of ours. The schema is in
  `cloudkit/schema.ckdb`. Price alerts stay on each device.
- The quote + portfolio engine is the `StockDockCore` Swift package in this
  repo; the SwiftUI app and widget sit next to it.

## Build

Requirements: **Xcode 16+**, **iOS 17+**, iPhone (the app is iPhone-only).

Everything needed is in this repo:

```sh
git clone https://github.com/simonsruggi/StockDock-iOS
open StockDock-iOS/StockDock.xcodeproj
```

Then set your own **signing team** and, if you want to run on a device, a unique
**bundle identifier** for the app (`com.stockdock.app`) and widget
(`com.stockdock.app.widget`) targets.

## Project layout

- `StockDockCore/` — the engine: Yahoo client, live feed protocol, models, storage.
- `Sources/` — SwiftUI views, `LiveFeed` (the tick pump), design system, models glue.
- `Widget/` — the WidgetKit extension.
- `Shared/` — snapshot type shared between app and widget (App Group).

## Notes

- If the saved document ever fails to decode, it is copied aside as
  `data-corrupt-<timestamp>.json` and the app tells you — it is never silently
  overwritten.
- Prices come from an unofficial Yahoo Finance endpoint and are provided as-is,
  with no guarantee of accuracy or availability. This app is for personal use
  and is **not** financial advice.

## Disclaimer

StockDock is an independent project, not affiliated with, endorsed by or
sponsored by Yahoo, Hyperliquid, trade.xyz or Apple. Names and trademarks
belong to their owners and are used only to describe where data comes from.

## License

[MIT](LICENSE) © Simone Ruggiero
