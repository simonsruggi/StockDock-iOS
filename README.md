# StockDock for iOS

Real-time stock quotes, watchlists, and portfolio P&L on your iPhone — with
**no account, no API key, and no backend**. StockDock talks directly to Yahoo
Finance from the device while the app is open; everything you track stays local.

This is the iOS companion to the [StockDock macOS menu-bar
app](https://github.com/simonsruggi/StockDock).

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
- **Home widget** — small / medium WidgetKit widget with a snapshot of your
  watchlist.
- **Hide balances** — the eye button in the value card hides the total value
  (and the chart's value axis) in the app and in the portfolio widget.
- **Backup** — Settings → Backup exports the whole document (watchlist,
  portfolios, alerts, notification rules, settings, history) as one JSON file,
  and imports it back on another device. A portfolios-only export is kept for
  sharing a single portfolio; Import tells the two apart on its own.
- **Localized** — English, Italian, Spanish, French and German.

## How it works

- **Data source**: Yahoo Finance — WebSocket protobuf stream for live ticks plus
  REST v7/v8 for quotes, charts, and backfill. No login, no key.
- **Client-only**: the app is the only moving part. There is no server, no
  analytics backend, and notifications are delivered locally.
- The shared quote + portfolio engine lives in a separate package,
  [**StockDockCore**](https://github.com/simonsruggi/StockDockCore); this repo
  holds only the SwiftUI app and widget.

## Build

Requirements: **Xcode 16+**, **iOS 17+**, iPhone (the app is iPhone-only).

The Xcode project references `StockDockCore` as a **local Swift package** at
`../StockDockCore`, so clone the two repos **side by side**:

```sh
git clone https://github.com/simonsruggi/StockDockCore
git clone https://github.com/simonsruggi/StockDock-iOS
open StockDock-iOS/StockDock.xcodeproj
```

Resulting layout:

```
your-folder/
├── StockDockCore/     # shared engine (Swift package)
└── StockDock-iOS/     # this repo — open StockDock.xcodeproj
```

Then set your own **signing team** and, if you want to run on a device, a unique
**bundle identifier** for the app (`com.stockdock.app`) and widget
(`com.stockdock.app.widget`) targets.

## Project layout

- `Sources/` — SwiftUI views, `LiveFeed` (the tick pump), design system, models glue.
- `Widget/` — the WidgetKit extension.
- `Shared/` — snapshot type shared between app and widget (App Group).

## Notes

- There is **no iCloud sync** in this build: no CloudKit entitlement, and
  `StorageService.iCloudContainerIdentifier` is left nil. Settings says so, and
  moving between devices is done with the backup file above. (Record-level
  CloudKit code exists in the core, unused, for a future release.)
- If the saved document ever fails to decode, it is copied aside as
  `data-corrupt-<timestamp>.json` and the app tells you — it is never silently
  overwritten.
- Prices come from an unofficial Yahoo Finance endpoint and are provided as-is,
  with no guarantee of accuracy or availability. This app is for personal use
  and is **not** financial advice.

## License

[MIT](LICENSE) © Simone Ruggiero
