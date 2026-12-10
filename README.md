<p align="center">
  <img src="summit%20logo.svg" alt="Summit" width="120">
</p>

Summit is a Mac app that shows the full picture of your money: income, fixed costs, subscriptions, savings goals, portfolio and net worth. It is built for people in the Netherlands, so it knows about box 3, the deposit guarantee, and what a freelancer has to set aside for VAT and income tax. Everything stays on your Mac.

![Summit showing the overview page with demo data](docs/screenshot.png)

## What it does

- **Overview**: what comes in, what goes out, and what is left each month.
- **Growth graphs**: accounts and portfolio each have a graph of their value over time (total or per account / holding), with a yearly passive income estimate.
- **Monthly split**: you set what goes to savings and investments each month; fixed costs come from your recurring items and leisure is what is left.
- **Heads up**: tips on price changes, subscriptions to cancel, savings above the €100.000 deposit guarantee, and goals that are behind.
- **Goals and portfolio**: savings goals with deadlines, holdings, and a box 3 estimate.
- **Business view**: for an eenmanszaak. VAT per quarter, income tax reserve, and what is safe to take out.
- **Simulator**: what-if scenarios. Add a house, a new job, a car or anything else and compare your month, your split and your balance over time with how things are now.
- **Info**: a built-in knowledge base of Dutch money rules and tax deadlines, with sources.
- **Research** (optional): uses Claude Code to check official sources and update that knowledge base.

## Install

You need a Mac with macOS 15 or newer and Swift 6 (Xcode 16 or the Xcode command line tools).

```bash
git clone https://github.com/GianniMS/summit.git
cd summit
./scripts/build-app.sh
open build/Summit.app
```

The script builds a release version and puts `Summit.app` in `build/`. Drag it to Applications if you want to keep it.

## Try it with demo data

```bash
./scripts/demo.sh
```

This opens Summit with sample accounts in a separate database, so your own data is not touched.

## Run from source

```bash
swift run Summit
swift test
```

Notifications for tax deadlines only work in the built `Summit.app`, not with `swift run`.

## Your data

There is no account, no server and no API key. Summit never connects to your bank. You enter accounts and recurring items by hand, or import a CSV export from ING, Revolut, Knab or bunq.

Everything is stored in one SQLite file:

```
~/Library/Application Support/Summit/summit.sqlite
```

Set `SUMMIT_DB_PATH` to use a different file.

## Research with Claude (optional)

The rules in Summit were checked by hand, but they change every year. If you have [Claude Code](https://claude.com/claude-code) installed, the research button in Settings starts it in the background. Claude looks up the current rules on official sites and writes updates, with source links, into Summit's knowledge base.

Summit shares only today's date, which banks you use, your business form and the current facts. Your balances, transactions and names are never sent.

Summit also has an MCP server (`Summit --mcp`), so you can ask about the same knowledge base in your own Claude chats. Settings shows how to add it.

## How it's built

Swift and SwiftUI, with [GRDB](https://github.com/groue/GRDB.swift) for SQLite. No other dependencies.

```
Sources/SummitCore/   Models, database, Dutch rules, planning, importers, MCP server
Sources/Summit/       The SwiftUI app: views, theme, research runner
Tests/                Tests for the core, with made-up bank files
scripts/              Build the app, run the demo, make the icon
```

## Disclaimer

Summit is a personal tool, not financial or tax advice. The figures and rules can be out of date or wrong. Check the Belastingdienst or an advisor before you act on them.

## License

[MIT](LICENSE)
